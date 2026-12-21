part of 'accounts.dart';

/// Zweiter Faktor eines Kontos (Spalte `accounts.two_factor`).
enum TwoFactorMethod {
  /// Code aus einer Authenticator-App (TOTP nach RFC 6238).
  totp,

  /// Code per E-Mail bei jeder neuen Anmeldung.
  email;

  static TwoFactorMethod? parse(Object? value) =>
      values.where((m) => m.name == value).firstOrNull;
}

/// Optionale Zwei-Faktor-Anmeldung.
///
/// Gefragt wird nur bei einer neuen Anmeldung; angemeldete Geräte, Sync
/// und API-Keys laufen weiter. Wiederherstellungscodes (zehn, je einmal)
/// helfen, wenn das Handy mit der Authenticator-App weg ist. Ein Konto mit
/// Authenticator-App braucht den Code auch zum Zurücksetzen des Passworts,
/// sonst hebelte ein übernommenes Postfach den Schutz aus.
extension TwoFactor on Accounts {
  /// Zeitschritt und Länge der TOTP-Codes (Standard der Authenticator-Apps).
  static const totpPeriod = 30;
  static const totpDigits = 6;

  /// Gültigkeit eines Anmeldecodes per E-Mail.
  static const loginCodeLifetime = Duration(minutes: 10);

  static const backupCodeCount = 10;

  TwoFactorMethod? twoFactor(String accountId) => TwoFactorMethod.parse(
    db.select('SELECT two_factor FROM accounts WHERE id = ?', [
      accountId,
    ]).firstOrNull?['two_factor'],
  );

  int backupCodesLeft(String accountId) =>
      db.select('SELECT COUNT(*) AS n FROM backup_codes WHERE account_id = ?', [
            accountId,
          ]).single['n']
          as int;

  /// Neues TOTP-Geheimnis (Base32) für die Einrichtung; gilt erst nach
  /// [confirmTotp]. Eine bestehende App-Anmeldung bleibt bis dahin.
  String startTotp(String accountId, String sessionId) {
    final secret = _base32(
      List.generate(20, (_) => Accounts._random.nextInt(256)),
    );
    db.execute(
      'UPDATE accounts SET totp_pending = ?, totp_pending_session = ?, '
      'totp_pending_until = ? WHERE id = ?',
      [
        secret,
        sessionId,
        Accounts._now + const Duration(minutes: 10).inMilliseconds,
        accountId,
      ],
    );
    return secret;
  }

  /// Schaltet die Authenticator-App ein, wenn [code] zum vorbereiteten
  /// Geheimnis passt. Liefert neue Wiederherstellungscodes, sonst `null`.
  List<String>? confirmTotp(
    String accountId,
    String sessionId,
    String code,
  ) => _transaction(() {
    final pending =
        db.select(
              'SELECT totp_pending FROM accounts WHERE id = ? '
              'AND totp_pending_session = ? AND totp_pending_until > ?',
              [accountId, sessionId, Accounts._now],
            ).firstOrNull?['totp_pending']
            as String?;
    if (pending == null) return null;
    final step = _matchingStep(pending, code, 0);
    if (step == null) return null;
    db.execute(
      "UPDATE accounts SET two_factor = 'totp', totp_secret = totp_pending, "
      'totp_pending = NULL, totp_pending_session = NULL, totp_pending_until = NULL, totp_last_step = ? WHERE id = ?',
      [step, accountId],
    );
    db.execute('DELETE FROM login_codes WHERE account_id = ?', [accountId]);
    return _newBackupCodes(accountId);
  });

  /// Schaltet Codes per E-Mail ein; liefert Wiederherstellungscodes.
  List<String> enableEmailTwoFactor(String accountId) => _transaction(() {
    db.execute(
      "UPDATE accounts SET two_factor = 'email', totp_secret = NULL, "
      'totp_pending = NULL, totp_pending_session = NULL, totp_pending_until = NULL WHERE id = ?',
      [accountId],
    );
    return _newBackupCodes(accountId);
  });

  /// Neue Wiederherstellungscodes; die alten gelten nicht mehr.
  List<String>? renewBackupCodes(String accountId) => _transaction(
    () => twoFactor(accountId) == null ? null : _newBackupCodes(accountId),
  );

  /// Schaltet den zweiten Faktor ab (auch durch den Betreiber).
  bool disableTwoFactor(String accountId) => _transaction(() {
    db.execute(
      'UPDATE accounts SET two_factor = NULL, totp_secret = NULL, '
      'totp_pending = NULL, totp_pending_session = NULL, totp_pending_until = NULL WHERE id = ? AND two_factor IS NOT NULL',
      [accountId],
    );
    final changed = db.updatedRows == 1;
    db.execute('DELETE FROM backup_codes WHERE account_id = ?', [accountId]);
    db.execute('DELETE FROM login_codes WHERE account_id = ?', [accountId]);
    return changed;
  });

  /// Neuer Anmeldecode per E-Mail; `null`, wenn gerade erst einer
  /// verschickt wurde (gegen Mail-Fluten; der alte gilt weiter).
  String? issueLoginCode(String accountId) {
    final now = Accounts._now;
    final last = db.select(
      'SELECT sent_at FROM login_codes WHERE account_id = ?',
      [accountId],
    ).firstOrNull;
    if (last != null &&
        now - (last['sent_at'] as int) <
            AccountRecovery.resendDelay.inMilliseconds) {
      return null;
    }
    final code = (Accounts._random.nextInt(900000) + 100000).toString();
    db.execute(
      'INSERT INTO login_codes (account_id, code_hash, expires_at, attempts, '
      'sent_at) VALUES (?, ?, ?, 0, ?) ON CONFLICT(account_id) DO UPDATE SET '
      'code_hash = excluded.code_hash, expires_at = excluded.expires_at, '
      'attempts = 0, sent_at = excluded.sent_at',
      [
        accountId,
        AccountRecovery._codeHash(accountId, code),
        now + loginCodeLifetime.inMilliseconds,
        now,
      ],
    );
    return code;
  }

  /// Prüft den zweiten Faktor und verbraucht ihn: TOTP (je Zeitschritt
  /// nur einmal), Code per E-Mail oder einen Wiederherstellungscode.
  bool checkSecondFactor(String accountId, String code) => _transaction(() {
    final row = db.select(
      'SELECT two_factor, totp_secret, totp_last_step FROM accounts '
      'WHERE id = ?',
      [accountId],
    ).firstOrNull;
    final method = TwoFactorMethod.parse(row?['two_factor']);
    if (method == null) return false;
    final clean = code.replaceAll(RegExp(r'[\s-]'), '').toUpperCase();
    if (clean.length == totpDigits && RegExp(r'^\d+$').hasMatch(clean)) {
      if (method == TwoFactorMethod.totp) {
        final step = _matchingStep(
          row!['totp_secret'] as String,
          clean,
          row['totp_last_step'] as int,
        );
        if (step == null) return false;
        db.execute('UPDATE accounts SET totp_last_step = ? WHERE id = ?', [
          step,
          accountId,
        ]);
        return true;
      }
      final stored = db.select(
        'SELECT code_hash, expires_at, attempts FROM login_codes '
        'WHERE account_id = ?',
        [accountId],
      ).firstOrNull;
      if (stored == null ||
          stored['expires_at'] as int <= Accounts._now ||
          stored['attempts'] as int >= AccountRecovery.maxAttempts) {
        return false;
      }
      if (stored['code_hash'] != AccountRecovery._codeHash(accountId, clean)) {
        db.execute(
          'UPDATE login_codes SET attempts = attempts + 1 WHERE account_id = ?',
          [accountId],
        );
        return false;
      }
      db.execute('DELETE FROM login_codes WHERE account_id = ?', [accountId]);
      return true;
    }
    db.execute(
      'DELETE FROM backup_codes WHERE account_id = ? AND code_hash = ?',
      [accountId, AccountRecovery._codeHash(accountId, clean)],
    );
    return db.updatedRows == 1;
  });

  List<String> _newBackupCodes(String accountId) {
    db.execute('DELETE FROM backup_codes WHERE account_id = ?', [accountId]);
    final codes = <String>[];
    for (var i = 0; i < backupCodeCount; i++) {
      // 50 Bit Zufall, als XXXXX-XXXXX gut abzuschreiben.
      final text = _base32(
        List.generate(7, (_) => Accounts._random.nextInt(256)),
      ).substring(0, 10);
      codes.add('${text.substring(0, 5)}-${text.substring(5)}');
      db.execute(
        'INSERT OR IGNORE INTO backup_codes (account_id, code_hash) '
        'VALUES (?, ?)',
        [accountId, AccountRecovery._codeHash(accountId, text)],
      );
    }
    return codes;
  }

  /// Zeitschritt, zu dem [code] passt (±1 Schritt Toleranz für ungenaue
  /// Uhren), aber nur nach [after]: ein Code gilt nur einmal.
  static int? _matchingStep(String secret, String code, int after) {
    final key = _base32Decode(secret);
    final now = Accounts._now ~/ 1000 ~/ totpPeriod;
    for (final step in [now - 1, now, now + 1]) {
      if (step > after && totpCode(key, step) == code) return step;
    }
    return null;
  }

  /// TOTP-Code zu einem Zeitschritt (RFC 6238 mit HMAC-SHA1, RFC 4226).
  static String totpCode(List<int> key, int step) {
    final counter = List.generate(8, (i) => (step >> (56 - 8 * i)) & 0xff);
    final hash = crypto.Hmac(crypto.sha1, key).convert(counter).bytes;
    final offset = hash.last & 0x0f;
    final value =
        ((hash[offset] & 0x7f) << 24) |
        (hash[offset + 1] << 16) |
        (hash[offset + 2] << 8) |
        hash[offset + 3];
    return (value % 1000000).toString().padLeft(totpDigits, '0');
  }

  /// Code einer Authenticator-App für [secret] (Base32) zum Zeitpunkt
  /// [time]; so rechnet auch die App.
  static String codeAt(String secret, DateTime time) => totpCode(
    _base32Decode(secret),
    time.millisecondsSinceEpoch ~/ 1000 ~/ totpPeriod,
  );

  /// Link für Authenticator-Apps (als QR-Code oder zum Antippen).
  static Uri otpauthUri(String secret, String email, String issuer) => Uri(
    scheme: 'otpauth',
    host: 'totp',
    path: '/$issuer:$email',
    queryParameters: {
      'secret': secret,
      'issuer': issuer,
      'digits': '$totpDigits',
      'period': '$totpPeriod',
    },
  );
}

const _base32Alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

/// Base32 nach RFC 4648 ohne Auffüllung (so erwarten es die Apps).
String _base32(List<int> bytes) {
  final out = StringBuffer();
  var buffer = 0;
  var bits = 0;
  for (final byte in bytes) {
    buffer = (buffer << 8) | byte;
    bits += 8;
    while (bits >= 5) {
      bits -= 5;
      out.write(_base32Alphabet[(buffer >> bits) & 31]);
    }
    buffer &= (1 << bits) - 1;
  }
  if (bits > 0) out.write(_base32Alphabet[(buffer << (5 - bits)) & 31]);
  return out.toString();
}

List<int> _base32Decode(String text) {
  final bytes = <int>[];
  var buffer = 0;
  var bits = 0;
  for (final char in text.toUpperCase().split('')) {
    final value = _base32Alphabet.indexOf(char);
    if (value < 0) continue;
    buffer = (buffer << 5) | value;
    bits += 5;
    if (bits >= 8) {
      bits -= 8;
      bytes.add((buffer >> bits) & 0xff);
      buffer &= (1 << bits) - 1;
    }
  }
  return bytes;
}
