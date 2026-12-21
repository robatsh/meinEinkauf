part of 'accounts.dart';

/// Registrierung: offen, nur mit Einladung oder Registrierungscode, oder
/// geschlossen. Einstellbar unter `/admin`.
enum RegistrationMode {
  open,
  restricted,
  closed;

  static RegistrationMode? parse(String? value) =>
      values.where((m) => m.name == value).firstOrNull;
}

/// Zweck eines per E-Mail verschickten Codes.
enum CodePurpose { reset, verify }

enum CodeStatus {
  ok,
  invalid,
  expired,

  /// Konto mit Authenticator-App: Code fehlt oder ist falsch.
  secondFactor,
  secondFactorInvalid,
}

/// Ein ausgestellter Code; [token] nur beim Passwort-Reset (für den Link).
typedef IssuedCode = ({String code, String? token});

/// Ein Konto für Aufräum-Listen im Adminbereich.
typedef CleanupCandidate = ({
  String id,
  String email,
  int households,
  int lastActive,
});

/// Servereinstellungen, E-Mail-Bestätigung, Passwort-Reset und Aufräumen.
extension AccountRecovery on Accounts {
  /// Gültigkeit eines Codes.
  static const codeLifetime = Duration(minutes: 30);

  /// Falsche Eingaben, bevor ein Code verfällt.
  static const maxAttempts = 5;

  /// Frühestens nach dieser Zeit wird ein neuer Code verschickt.
  static const resendDelay = Duration(seconds: 60);

  // Einstellungen

  String? setting(String key) =>
      db.select('SELECT value FROM settings WHERE key = ?', [
            key,
          ]).firstOrNull?['value']
          as String?;

  void setSetting(String key, String? value) => value == null
      ? db.execute('DELETE FROM settings WHERE key = ?', [key])
      : db.execute(
          'INSERT INTO settings (key, value) VALUES (?, ?) '
          'ON CONFLICT(key) DO UPDATE SET value = excluded.value',
          [key, value],
        );

  bool flag(String key) => setting(key) == '1';

  // Codes per E-Mail

  /// Konto zu [email] (nicht gesperrt) oder `null`.
  Row? accountByEmail(String email) => db.select(
    'SELECT id, email, email_verified_at, is_admin FROM accounts '
    'WHERE email = ? AND disabled = 0',
    [email],
  ).firstOrNull;

  static String _codeHash(String accountId, String code) =>
      Accounts._tokenHash('$accountId:$code');

  /// Nach Passwortwechsel und Kontosperre gelten alte Links, E-Mail-Codes
  /// und noch nicht bestätigte Authenticator-Einrichtungen nicht mehr.
  void _invalidateCodes(String accountId) {
    db.execute('DELETE FROM email_codes WHERE account_id = ?', [accountId]);
    db.execute('DELETE FROM login_codes WHERE account_id = ?', [accountId]);
    db.execute(
      'UPDATE accounts SET totp_pending = NULL, totp_pending_session = NULL, totp_pending_until = NULL WHERE id = ?',
      [accountId],
    );
  }

  /// Stellt einen neuen sechsstelligen Code aus; `null`, wenn gerade erst
  /// einer verschickt wurde (gegen Mail-Fluten).
  IssuedCode? issueCode(String accountId, CodePurpose purpose) {
    final now = Accounts._now;
    final last = db.select(
      'SELECT sent_at FROM email_codes WHERE account_id = ? AND purpose = ?',
      [accountId, purpose.name],
    ).firstOrNull;
    if (last != null &&
        now - (last['sent_at'] as int) < resendDelay.inMilliseconds) {
      return null;
    }
    final code = (Accounts._random.nextInt(900000) + 100000).toString();
    final token = purpose == CodePurpose.reset
        ? Accounts.randomToken(32)
        : null;
    db.execute(
      'INSERT INTO email_codes (account_id, purpose, code_hash, token_hash, '
      'expires_at, attempts, sent_at) VALUES (?, ?, ?, ?, ?, 0, ?) '
      'ON CONFLICT(account_id, purpose) DO UPDATE SET '
      'code_hash = excluded.code_hash, token_hash = excluded.token_hash, '
      'expires_at = excluded.expires_at, attempts = 0, '
      'sent_at = excluded.sent_at',
      [
        accountId,
        purpose.name,
        _codeHash(accountId, code),
        token == null ? null : Accounts._tokenHash(token),
        now + codeLifetime.inMilliseconds,
        now,
      ],
    );
    return (code: code, token: token);
  }

  /// Prüft Code (zu [email]) oder Link-Token; bei Erfolg wird er verbraucht.
  /// Liefert die Konto-ID.
  ({CodeStatus status, String? accountId}) _redeem(
    CodePurpose purpose, {
    String? email,
    String? code,
    String? token,
    bool consume = true,
  }) => _transaction(() {
    const invalid = (status: CodeStatus.invalid, accountId: null);
    final Row? row;
    if (token != null) {
      if (token.length > 128) return invalid;
      row = db.select(
        'SELECT * FROM email_codes WHERE token_hash = ? AND purpose = ?',
        [Accounts._tokenHash(token), purpose.name],
      ).firstOrNull;
    } else {
      final account = email == null ? null : accountByEmail(email);
      row = account == null
          ? null
          : db.select(
              'SELECT * FROM email_codes WHERE account_id = ? AND purpose = ?',
              [account['id'], purpose.name],
            ).firstOrNull;
    }
    if (row == null) return invalid;
    final accountId = row['account_id'] as String;
    if (row['expires_at'] as int <= Accounts._now ||
        row['attempts'] as int >= maxAttempts) {
      return (status: CodeStatus.expired, accountId: null);
    }
    if (token == null) {
      final expected = row['code_hash'] as String;
      final given = _codeHash(accountId, code ?? '');
      var difference = expected.length ^ given.length;
      for (var i = 0; i < expected.length && i < given.length; i++) {
        difference |= expected.codeUnitAt(i) ^ given.codeUnitAt(i);
      }
      if (difference != 0) {
        db.execute(
          'UPDATE email_codes SET attempts = attempts + 1 '
          'WHERE account_id = ? AND purpose = ?',
          [accountId, purpose.name],
        );
        return invalid;
      }
    }
    if (consume) {
      db.execute(
        'DELETE FROM email_codes WHERE account_id = ? AND purpose = ?',
        [accountId, purpose.name],
      );
    }
    return (status: CodeStatus.ok, accountId: accountId);
  });

  /// Bestätigt die E-Mail-Adresse.
  CodeStatus verifyEmail(String email, String code) {
    final result = _redeem(CodePurpose.verify, email: email, code: code);
    if (result.status == CodeStatus.ok) {
      db.execute('UPDATE accounts SET email_verified_at = ? WHERE id = ?', [
        Accounts._now,
        result.accountId,
      ]);
    }
    return result.status;
  }

  /// Neues Passwort per Code (mit [email]) oder Link-[token]. Beendet alle
  /// Sitzungen; die E-Mail gilt damit auch als bestätigt.
  ///
  /// Mit einem Anmeldenachweis aus der App muss [email] auch beim Link
  /// dabei sein und zum Konto passen: Der Nachweis hängt an der Adresse.
  Future<CodeStatus> resetPassword({
    String? email,
    String? code,
    String? token,
    required Secret secret,
    String? otp,
  }) async {
    // Erst den Code prüfen (ohne ihn zu verbrauchen), dann bei einer
    // Authenticator-App deren Code: Sonst hebelte das Postfach allein den
    // zweiten Faktor aus. Per E-Mail als zweitem Faktor bringt das nichts.
    final peek = _redeem(
      CodePurpose.reset,
      email: email,
      code: code,
      token: token,
      consume: false,
    );
    if (peek.status != CodeStatus.ok) return peek.status;
    final accountId = peek.accountId!;
    final before = _credentials('id', accountId);
    if (before == null || before['disabled'] == 1) return CodeStatus.invalid;
    if (twoFactor(accountId) == TwoFactorMethod.totp) {
      if (otp == null || otp.isEmpty) return CodeStatus.secondFactor;
      if (!checkSecondFactor(peek.accountId!, otp)) {
        db.execute(
          'UPDATE email_codes SET attempts = attempts + 1 '
          'WHERE account_id = ? AND purpose = ?',
          [peek.accountId, CodePurpose.reset.name],
        );
        return CodeStatus.secondFactorInvalid;
      }
    }
    final owner = token == null ? null : _resetOwner(token);
    if (secret.auth != null &&
        token != null &&
        (owner == null || email == null || owner['email'] != email)) {
      return CodeStatus.invalid;
    }
    final resolved = await Accounts._resolve(before['email'] as String, secret);
    final salt = Accounts._salt();
    final hash = await Accounts._passwordHash(resolved.auth, salt);
    return _transaction(() {
      final current = _credentials('id', accountId);
      if (current == null ||
          current['disabled'] == 1 ||
          current['password_hash'] != before['password_hash'] ||
          current['two_factor'] != before['two_factor'])
        return CodeStatus.invalid;
      final result = _redeem(
        CodePurpose.reset,
        email: email,
        code: code,
        token: token,
      );
      if (result.status != CodeStatus.ok) return result.status;
      if (result.accountId != accountId) return CodeStatus.invalid;
      _invalidateCodes(accountId);
      db.execute(
        'UPDATE accounts SET salt = ?, password_hash = ?, kdf = ?, '
        'email_verified_at = COALESCE(email_verified_at, ?) WHERE id = ?',
        [
          salt,
          base64UrlEncode(hash),
          AccountSecret.version,
          Accounts._now,
          accountId,
        ],
      );
      _replaceAccountKey(accountId, resolved.accountKey);
      final devices = db.select(
        'SELECT 1 FROM sessions WHERE account_id = ? '
        'AND device_name IS NOT NULL AND recovery = 0 LIMIT 1',
        [accountId],
      );
      // Der Wiederherstellungsschlüssel bleibt – gerade nach „Passwort
      // vergessen“ auf einem neuen Gerät wird er gebraucht.
      db.execute('DELETE FROM sessions WHERE account_id = ? AND recovery = 0', [
        accountId,
      ]);
      if (devices.isNotEmpty) _requestRotation(accountId);
      // Neues Passwort: Anmeldesperren sind damit hinfällig.
      db.execute(
        'DELETE FROM login_failures WHERE email = '
        '(SELECT email FROM accounts WHERE id = ?)',
        [accountId],
      );
      return CodeStatus.ok;
    });
  }

  /// Konto zu einem Reset-Link, ohne ihn einzulösen.
  Row? _resetOwner(String token) => token.length > 128
      ? null
      : db.select(
          'SELECT a.email FROM email_codes c JOIN accounts a '
          'ON a.id = c.account_id WHERE c.token_hash = ? AND c.purpose = ? '
          'AND a.disabled = 0 AND c.attempts < $maxAttempts AND c.expires_at > ?',
          [Accounts._tokenHash(token), CodePurpose.reset.name, Accounts._now],
        ).firstOrNull;

  /// E-Mail-Adresse zu einem gültigen Reset-Link (die App braucht sie, um
  /// das neue Passwort abzuleiten); `null` bei ungültigem Link.
  String? resetEmail(String token) => _resetOwner(token)?['email'] as String?;

  /// Abgelaufene Codes entfernen.
  void purgeEmailCodes() => db.execute(
    'DELETE FROM email_codes WHERE expires_at <= ?',
    [Accounts._now],
  );

  /// Gültige, unbenutzte Haushalts-Einladung? (Erlaubt die Registrierung,
  /// wenn sie nur mit Einladung oder Code offen ist.)
  bool invitationValid(String token) =>
      Accounts._inviteToken.hasMatch(token) &&
      db.select(
        'SELECT 1 FROM invitations WHERE token_hash = ? AND used_at IS NULL '
        'AND registered_by IS NULL AND expires_at > ?',
        [Accounts._tokenHash(token), Accounts._now],
      ).isNotEmpty;

  List<String> adminEmails() => [
    for (final row in db.select(
      'SELECT email FROM accounts WHERE is_admin = 1 AND disabled = 0',
    ))
      row['email'] as String,
  ];

  // Aufräumen (ohne Betreiberkonten)

  static const _candidates =
      'SELECT a.id, a.email, a.last_active_at, '
      '(SELECT COUNT(*) FROM memberships m WHERE m.account_id = a.id) AS n '
      'FROM accounts a WHERE a.is_admin = 0';

  static CleanupCandidate _candidate(Row row) => (
    id: row['id'] as String,
    email: row['email'] as String,
    households: row['n'] as int,
    lastActive: row['last_active_at'] as int,
  );

  /// Konten mit E-Mail auf [domain] (z. B. `@example.net`).
  List<CleanupCandidate> cleanupByDomain(String domain) {
    final suffix = domain.toLowerCase();
    return [
      for (final row in db.select('$_candidates ORDER BY a.email'))
        if ((row['email'] as String).endsWith(suffix)) _candidate(row),
    ];
  }

  /// Konten, die seit [idle] auf keinem Gerät aktiv waren.
  List<CleanupCandidate> cleanupInactive(Duration idle) => [
    for (final row in db.select(
      '$_candidates AND a.last_active_at < ? ORDER BY a.last_active_at',
      [Accounts._now - idle.inMilliseconds],
    ))
      _candidate(row),
  ];

  /// Löscht die angegebenen Konten (Betreiberkonten nie); liefert die Zahl.
  int deleteAccounts(Iterable<String> ids) {
    var deleted = 0;
    for (final id in ids) {
      final admin = db.select('SELECT is_admin FROM accounts WHERE id = ?', [
        id,
      ]).firstOrNull;
      if (admin == null || admin['is_admin'] == 1) continue;
      if (deleteAccount(id)) deleted++;
    }
    return deleted;
  }
}
