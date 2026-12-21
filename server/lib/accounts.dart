import 'dart:convert';
import 'dart:isolate';
import 'dart:math';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';
import 'package:mein_einkauf_shared/mein_einkauf_shared.dart';
import 'package:mein_einkauf_shared/mein_einkauf_shared.dart'
    as mein_einkauf_shared
    show normalizeEmail;
import 'package:sqlite3/sqlite3.dart';

import 'schema.dart';

part 'api_store.dart';
part 'maintenance.dart';
part 'recovery.dart';
part 'recovery_key.dart';
part 'security.dart';
part 'two_factor.dart';

class SessionExpired implements Exception {}

class InvitationExpired implements Exception {}

enum LoginStatus {
  ok,
  invalid,
  disabled,
  unverified,
  upgrade,

  /// Passwort stimmt, es fehlt der zweite Faktor.
  secondFactor,

  /// Passwort stimmt, der zweite Faktor nicht.
  secondFactorInvalid,
}

/// Ergebnis von [Accounts.login]; bei [LoginStatus.secondFactor] die
/// Methode und (per E-Mail) der frisch ausgestellte Code zum Verschicken.
typedef LoginResult = ({
  LoginStatus status,
  String? token,
  String? sessionId,
  TwoFactorMethod? method,
  String? mailCode,
});

LoginResult _loginFail(LoginStatus status, [TwoFactorMethod? method]) => (
  status: status,
  token: null,
  sessionId: null,
  method: method,
  mailCode: null,
);

/// Ergebnis einer Passwortprüfung.
enum SecretCheck { ok, invalid, upgrade }

typedef _CheckedSecret = ({
  SecretCheck status,
  String? accountKey,
  ({String salt, String hash})? migration,
});

/// Nachweis des Passworts: der in der App abgeleitete Anmeldenachweis
/// ([AccountSecret.auth], samt öffentlichem Kontoschlüssel) – oder das
/// Passwort selbst (Webseiten des Servers, ältere Apps); dann leitet der
/// Server beides wie die App ab.
final class Secret {
  const Secret.password(String this.password) : auth = null, accountKey = null;
  const Secret.auth(String this.auth, {this.accountKey}) : password = null;

  final String? password;
  final String? auth;
  final String? accountKey;
}

enum RemoveStatus { removed, householdDeleted, notMember, lastOwner }

enum RoleStatus { changed, notMember, lastOwner }

/// Ergebnis von [Accounts.setAdmin].
enum AdminChange { changed, unchanged, notFound, lastAdmin }

enum KeyStatus { stored, epochConflict, unknownDevice, missingDevice }

enum SyncStatus { ok, cursorAhead, resyncRequired, futureTimestamp }

class Accounts {
  Accounts(this.db) {
    db.execute('PRAGMA trusted_schema = OFF');
    db.execute('PRAGMA foreign_keys = ON');
    db.execute('PRAGMA journal_mode = WAL');
    db.execute('PRAGMA busy_timeout = 5000');
    migrate(db);
  }

  final Database db;
  static const sessionLifetime = Duration(hours: 12);
  static const invitationLifetime = Duration(days: 7);
  static final _random = Random.secure();
  static final _sessionToken = RegExp(r'^[A-Za-z0-9_-]{43}$');
  static final _inviteToken = RegExp(r'^[A-Za-z0-9_-]{20,128}$');

  static int get _now => DateTime.now().millisecondsSinceEpoch;

  static String normalizeEmail(String email) =>
      mein_einkauf_shared.normalizeEmail(email);

  static String randomToken(int bytes) => base64UrlEncode(
    List.generate(bytes, (_) => _random.nextInt(256)),
  ).replaceAll('=', '');

  static String _salt() =>
      base64UrlEncode(List.generate(16, (_) => _random.nextInt(256)));

  static Future<List<int>> _passwordHash(String password, String salt) {
    return Isolate.run(() async {
      final key =
          await Argon2id(
            parallelism: 1,
            memory: 19456,
            iterations: 2,
            hashLength: 32,
          ).deriveKeyFromPassword(
            password: password,
            nonce: base64Url.decode(salt),
          );
      return key.extractBytes();
    });
  }

  static String _tokenHash(String token) =>
      base64UrlEncode(crypto.sha256.convert(utf8.encode(token)).bytes);

  /// Führt [body] synchron in einer Schreibtransaktion aus.
  T _transaction<T>(T Function() body) {
    if (!db.autocommit) return body();
    db.execute('BEGIN IMMEDIATE');
    try {
      final result = body();
      db.execute('COMMIT');
      return result;
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  /// Prüft die Sitzung unter derselben Schreibsperre wie die Aktion.
  T inSession<T>(String sessionId, T Function() action) => _transaction(() {
    final active = db.select(
      'SELECT 1 FROM sessions s JOIN accounts a ON a.id = s.account_id '
      'WHERE s.id = ? AND a.disabled = 0 AND '
      '(s.expires_at IS NULL OR s.expires_at > ?)',
      [sessionId, _now],
    );
    if (active.isEmpty) throw SessionExpired();
    return action();
  });

  /// Fordert in allen Haushalten von [accountId] einen Schlüsselwechsel an.
  void _requestRotation(String accountId) => db.execute(
    'UPDATE households SET rotation_needed = 1 WHERE id IN '
    '(SELECT household_id FROM memberships WHERE account_id = ?)',
    [accountId],
  );

  Row? _credentials(String column, String value) => db.select(
    'SELECT id, email, salt, password_hash, kdf, disabled, is_admin, '
    'email_verified_at, two_factor FROM accounts WHERE $column = ?',
    [value],
  ).firstOrNull;

  /// Anmeldenachweis und Kontoschlüssel zu [secret]; aus dem Passwort
  /// selbst abgeleitet, wenn es die App nicht schon getan hat.
  static Future<({String auth, String? accountKey})> _resolve(
    String email,
    Secret secret,
  ) async {
    final password = secret.password;
    if (password == null) {
      return (auth: secret.auth!, accountKey: secret.accountKey);
    }
    final (auth, key) = await Isolate.run(() async {
      final derived = await AccountSecret.derive(email, password);
      return (derived.auth, derived.keyPair.publicKey);
    });
    return (auth: auth, accountKey: key);
  }

  static bool _sameHash(List<int> hash, Object? stored) {
    final expected = base64Url.decode(stored as String);
    var difference = hash.length ^ expected.length;
    for (var i = 0; i < hash.length && i < expected.length; i++) {
      difference |= hash[i] ^ expected[i];
    }
    return difference == 0;
  }

  /// Prüft nur den Nachweis, auch ohne Konto (gegen Timing). Änderungen
  /// an Passwort und Schlüssel erst nach vollständiger Anmeldung übernehmen.
  Future<_CheckedSecret> _check(Row? row, String email, Secret secret) async {
    const invalid = (
      status: SecretCheck.invalid,
      accountKey: null,
      migration: null,
    );
    final salt = row?['salt'] as String? ?? base64UrlEncode(List.filled(16, 0));
    if (row != null && row['kdf'] == 0) {
      final password = secret.password;
      if (password == null) {
        await _passwordHash(secret.auth!, salt);
        return (status: SecretCheck.upgrade, accountKey: null, migration: null);
      }
      if (!_sameHash(
        await _passwordHash(password, salt),
        row['password_hash'],
      )) {
        return invalid;
      }
      final resolved = await _resolve(email, secret);
      final next = _salt();
      final hash = await _passwordHash(resolved.auth, next);
      return (
        status: SecretCheck.ok,
        accountKey: resolved.accountKey,
        migration: (salt: next, hash: base64UrlEncode(hash)),
      );
    }
    final resolved = await _resolve(email, secret);
    final hash = await _passwordHash(resolved.auth, salt);
    if (row == null || !_sameHash(hash, row['password_hash'])) return invalid;
    return (
      status: SecretCheck.ok,
      accountKey: resolved.accountKey,
      migration: null,
    );
  }

  // Konten und Sitzungen

  /// Mit [verified] `false` muss die E-Mail erst bestätigt werden.
  Future<bool> register(
    String email,
    Secret secret, {
    bool verified = true,
    String? invitation,
  }) async {
    final resolved = await _resolve(email, secret);
    final salt = _salt();
    final hash = await _passwordHash(resolved.auth, salt);
    final now = _now;
    final id = randomToken(16);
    return _transaction(() {
      db.execute(
        'INSERT INTO accounts (id, email, salt, password_hash, kdf, '
        'created_at, email_verified_at, last_active_at) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT(email) DO NOTHING',
        [
          id,
          email,
          salt,
          base64UrlEncode(hash),
          AccountSecret.version,
          now,
          verified ? now : null,
          now,
        ],
      );
      if (db.updatedRows != 1) return false;
      if (invitation != null) {
        // Unter derselben Schreibsperre wie das INSERT. Bei einer
        // konkurrierenden Registrierung auch das Konto zurückrollen.
        db.execute(
          'UPDATE invitations SET registered_by = ? WHERE token_hash = ? '
          'AND registered_by IS NULL AND used_at IS NULL AND expires_at > ?',
          [id, _tokenHash(invitation), now],
        );
        if (db.updatedRows != 1) throw InvitationExpired();
      }
      final key = resolved.accountKey;
      if (key != null) setAccountKey(id, key);
      return true;
    });
  }

  /// Ohne [device] eine Web-Sitzung mit Ablauf, sonst eine Gerätesitzung.
  ///
  /// Mit Zwei-Faktor-Anmeldung braucht es [otp]; fehlt er, lautet der
  /// Status [LoginStatus.secondFactor] (per E-Mail mit neuem Code).
  Future<LoginResult> login(
    String email,
    Secret secret, {
    String? device,
    String? otp,
  }) async {
    final checked = _credentials('email', email);
    final result = await _check(checked, email, secret);
    switch (result.status) {
      case SecretCheck.invalid:
        return _loginFail(LoginStatus.invalid);
      case SecretCheck.upgrade:
        return _loginFail(LoginStatus.upgrade);
      case SecretCheck.ok:
    }
    return _transaction(() {
      // Während der Passwortprüfung können sich Sperre, Passwort oder
      // zweiter Faktor ändern. Unter Schreibsperre erneut lesen.
      final row = _credentials('id', checked!['id'] as String);
      if (row == null || row['password_hash'] != checked['password_hash']) {
        return _loginFail(LoginStatus.invalid);
      }
      if (row['disabled'] == 1) {
        return _loginFail(LoginStatus.disabled);
      }
      // E-Mail noch nicht bestätigt (nur solange die Bestätigung verlangt
      // wird; Betreiber dürfen immer).
      if (row['email_verified_at'] == null &&
          row['is_admin'] != 1 &&
          flag('verify_email')) {
        return _loginFail(LoginStatus.unverified);
      }
      final method = TwoFactorMethod.parse(row['two_factor']);
      if (method != null) {
        final accountId = row['id'] as String;
        if (otp == null || otp.isEmpty) {
          return (
            status: LoginStatus.secondFactor,
            token: null,
            sessionId: null,
            method: method,
            mailCode: method == TwoFactorMethod.email
                ? issueLoginCode(accountId)
                : null,
          );
        }
        if (!checkSecondFactor(accountId, otp)) {
          return _loginFail(LoginStatus.secondFactorInvalid, method);
        }
      }
      final token = randomToken(32);
      final tokenHash = _tokenHash(token);
      final id = randomToken(16);
      final now = _now;
      db.execute('DELETE FROM sessions WHERE expires_at <= ?', [now]);
      db.execute(
        'INSERT INTO sessions (token_hash, id, account_id, device_name, '
        'created_at, last_seen_at, expires_at) SELECT ?, ?, id, ?, ?, ?, ? '
        'FROM accounts WHERE id = ? AND salt = ? AND password_hash = ? AND disabled = 0',
        [
          tokenHash,
          id,
          device,
          now,
          now,
          device == null ? now + sessionLifetime.inMilliseconds : null,
          row['id'],
          row['salt'],
          row['password_hash'],
        ],
      );
      if (db.updatedRows == 0) {
        return _loginFail(LoginStatus.invalid);
      }
      if (result.migration case final migration?) {
        db.execute(
          'UPDATE accounts SET salt = ?, password_hash = ?, kdf = ? WHERE id = ?',
          [migration.salt, migration.hash, AccountSecret.version, row['id']],
        );
      }
      if (result.accountKey case final key?) {
        setAccountKey(row['id'] as String, key);
      }
      db.execute('UPDATE accounts SET last_active_at = ? WHERE id = ?', [
        now,
        row['id'],
      ]);
      return (
        status: LoginStatus.ok,
        token: token,
        sessionId: id,
        method: method,
        mailCode: null,
      );
    });
  }

  /// Angemeldetes, nicht gesperrtes Konto samt `session_id`.
  Future<Row?> account(String? token) async {
    if (token == null || !_sessionToken.hasMatch(token)) return null;
    final now = _now;
    final row = db
        .select(
          '''
      SELECT a.id, a.email, a.is_admin, a.created_at,
        s.id AS session_id, s.device_name, s.last_seen_at
      FROM sessions s JOIN accounts a ON a.id = s.account_id
      WHERE s.token_hash = ? AND (s.expires_at IS NULL OR s.expires_at > ?)
        AND a.disabled = 0
    ''',
          [_tokenHash(token), now],
        )
        .firstOrNull;
    if (row != null && now - (row['last_seen_at'] as int) >= 60000) {
      db.execute('UPDATE sessions SET last_seen_at = ? WHERE id = ?', [
        now,
        row['session_id'],
      ]);
      db.execute('UPDATE accounts SET last_active_at = ? WHERE id = ?', [
        now,
        row['id'],
      ]);
    }
    return row;
  }

  /// Das Abmelden eines Geräts fordert einen Schlüsselwechsel an.
  Future<void> logout(String token) async {
    final tokenHash = _tokenHash(token);
    _transaction(() {
      final session = db.select(
        'SELECT account_id, device_name FROM sessions WHERE token_hash = ?',
        [tokenHash],
      ).firstOrNull;
      if (session == null) return;
      db.execute('DELETE FROM sessions WHERE token_hash = ?', [tokenHash]);
      if (session['device_name'] != null) {
        _requestRotation(session['account_id'] as String);
      }
    });
  }

  /// Geräte des Kontos samt Wiederherstellungsschlüssel; ohne den
  /// Kontoschlüssel, der kein Gerät ist, das man abmelden könnte.
  List<Row> devices(String accountId) => db.select(
    'SELECT id, device_name, created_at, last_seen_at, recovery FROM sessions '
    'WHERE account_id = ? AND device_name IS NOT NULL AND recovery != 2 '
    'ORDER BY created_at, id',
    [accountId],
  );

  /// Weitere Sitzung desselben Geräts (gleicher Name, gleicher Schlüssel),
  /// etwa um einen zweiten Haushalt zu verbinden, ohne erneut das Passwort
  /// zu prüfen. `null`, wenn [sessionId] kein Gerät ist.
  String? cloneSession(String sessionId) => _transaction(() {
    final row = db.select(
      'SELECT account_id, device_name, public_key FROM sessions '
      'WHERE id = ? AND device_name IS NOT NULL AND recovery = 0',
      [sessionId],
    ).firstOrNull;
    if (row == null) return null;
    final token = randomToken(32);
    final now = _now;
    db.execute(
      'INSERT INTO sessions (token_hash, id, account_id, device_name, '
      'created_at, last_seen_at, expires_at, public_key) '
      'VALUES (?, ?, ?, ?, ?, ?, NULL, ?)',
      [
        _tokenHash(token),
        randomToken(16),
        row['account_id'],
        row['device_name'],
        now,
        now,
        row['public_key'],
      ],
    );
    return token;
  });

  bool revokeDevice(String accountId, String id) => _transaction(() {
    db.execute(
      'DELETE FROM sessions WHERE account_id = ? AND id = ? '
      'AND device_name IS NOT NULL',
      [accountId, id],
    );
    if (db.updatedRows != 1) return false;
    _requestRotation(accountId);
    return true;
  });

  /// Hinterlegt den öffentlichen Schlüssel einer Gerätesitzung.
  bool setPublicKey(String sessionId, String publicKey) {
    // Eine Geräte-ID bleibt an denselben Empfängerschlüssel gebunden, auch
    // wenn parallel ein anderes Gerät die nächste Epoche vorbereitet.
    db.execute(
      'UPDATE sessions SET public_key = ? WHERE id = ? AND device_name IS NOT NULL '
      'AND recovery = 0 AND (public_key IS NULL OR public_key = ?)',
      [publicKey, sessionId, publicKey],
    );
    return db.updatedRows == 1;
  }

  /// Prüft nur das Passwort (für Einstellungen wie die Zwei-Faktor-
  /// Anmeldung).
  Future<SecretCheck> verifySecret(String accountId, Secret secret) async {
    final found = _credentials('id', accountId);
    if (found == null) return SecretCheck.invalid;
    final result = await _check(found, found['email'] as String, secret);
    return _credentials('id', accountId)?['password_hash'] ==
            found['password_hash']
        ? result.status
        : SecretCheck.invalid;
  }

  Future<SecretCheck> deleteWithPassword(
    String accountId,
    String sessionId,
    Secret secret,
  ) async {
    final found = _credentials('id', accountId);
    if (found == null) return SecretCheck.invalid;
    final check = await _check(found, found['email'] as String, secret);
    if (check.status != SecretCheck.ok) return check.status;
    return inSession(sessionId, () {
      final current = _credentials('id', accountId);
      return current?['password_hash'] == found['password_hash'] &&
              deleteAccount(accountId)
          ? SecretCheck.ok
          : SecretCheck.invalid;
    });
  }

  /// Beendet alle anderen Sitzungen außer [sessionId]. Der Kontoschlüssel
  /// folgt dem neuen Passwort; die Schlüsselbunde für ihn legen die Geräte
  /// beim nächsten Abgleich neu ab.
  Future<SecretCheck> changePassword(
    String accountId,
    String sessionId,
    Secret current,
    Secret next,
  ) async {
    final found = _credentials('id', accountId);
    if (found == null) return SecretCheck.invalid;
    final email = found['email'] as String;
    final check = await _check(found, email, current);
    if (check.status != SecretCheck.ok) return check.status;
    final resolved = await _resolve(email, next);
    final salt = _salt();
    final hash = await _passwordHash(resolved.auth, salt);
    final changed = inSession(sessionId, () {
      db.execute(
        'UPDATE accounts SET salt = ?, password_hash = ?, kdf = ? '
        'WHERE id = ? AND password_hash = ?',
        [
          salt,
          base64UrlEncode(hash),
          AccountSecret.version,
          accountId,
          found['password_hash'],
        ],
      );
      if (db.updatedRows != 1) return false;
      _invalidateCodes(accountId);
      _replaceAccountKey(accountId, resolved.accountKey);
      final devices = db.select(
        'SELECT 1 FROM sessions WHERE account_id = ? AND id != ? '
        'AND device_name IS NOT NULL AND recovery = 0 LIMIT 1',
        [accountId, sessionId],
      );
      // Der Wiederherstellungsschlüssel bleibt: Er hängt nicht am Passwort.
      db.execute(
        'DELETE FROM sessions WHERE account_id = ? AND id != ? AND recovery = 0',
        [accountId, sessionId],
      );
      if (devices.isNotEmpty) _requestRotation(accountId);
      return true;
    });
    return changed ? SecretCheck.ok : SecretCheck.invalid;
  }

  /// Konten, deren E-Mail auf [domain] (z. B. `@example.net`) endet –
  /// für das Aufräumen von Testkonten per Server-Befehl.
  List<({String id, String email, int households})> accountsWithDomain(
    String domain,
  ) {
    final suffix = domain.toLowerCase();
    return [
      for (final row in db.select(
        'SELECT a.id, a.email, '
        '(SELECT COUNT(*) FROM memberships m WHERE m.account_id = a.id) AS n '
        'FROM accounts a ORDER BY a.email',
      ))
        if ((row['email'] as String).toLowerCase().endsWith(suffix))
          (
            id: row['id'] as String,
            email: row['email'] as String,
            households: row['n'] as int,
          ),
    ];
  }

  /// Löscht Konto, Sitzungen und Mitgliedschaften. Leere Haushalte werden
  /// gelöscht; ohne verbleibenden Verwalter wird das am längsten
  /// beigetretene Mitglied Verwalter.
  bool deleteAccount(String accountId) => _transaction(() {
    final memberships = db.select(
      'SELECT household_id, role FROM memberships WHERE account_id = ?',
      [accountId],
    );
    for (final membership in memberships) {
      final householdId = membership['household_id'];
      final others = db.select(
        'SELECT account_id, role FROM memberships '
        'WHERE household_id = ? AND account_id != ? ORDER BY created_at, rowid',
        [householdId, accountId],
      );
      if (others.isEmpty) {
        db.execute('DELETE FROM households WHERE id = ?', [householdId]);
        continue;
      }
      db.execute('UPDATE households SET rotation_needed = 1 WHERE id = ?', [
        householdId,
      ]);
      if (membership['role'] == 'owner' &&
          !others.any((other) => other['role'] == 'owner')) {
        db.execute(
          "UPDATE memberships SET role = 'owner' "
          'WHERE household_id = ? AND account_id = ?',
          [householdId, others.first['account_id']],
        );
      }
    }
    db.execute('DELETE FROM accounts WHERE id = ?', [accountId]);
    return db.updatedRows == 1;
  });

  /// Sperren beendet alle Sitzungen des Kontos.
  bool setDisabled(String accountId, bool disabled) => _transaction(() {
    db.execute('UPDATE accounts SET disabled = ? WHERE id = ?', [
      disabled ? 1 : 0,
      accountId,
    ]);
    final found = db.updatedRows == 1;
    if (disabled) {
      _invalidateCodes(accountId);
      db.execute('DELETE FROM sessions WHERE account_id = ? AND recovery = 0', [
        accountId,
      ]);
      _requestRotation(accountId);
    }
    return found;
  });

  bool grantAdmin(String email) {
    db.execute('UPDATE accounts SET is_admin = 1 WHERE email = ?', [email]);
    return db.updatedRows == 1;
  }

  /// Serveradmins, die sich anmelden können (nicht gesperrt). Ist es
  /// keiner, bietet der Server die Ersteinrichtung mit Setup-Code an.
  int get activeAdminCount =>
      db
              .select(
                'SELECT COUNT(*) AS n FROM accounts '
                'WHERE is_admin = 1 AND disabled = 0',
              )
              .first['n']
          as int;

  /// Adminrolle von [accountId] setzen oder entziehen. Den letzten
  /// aktiven Admin entzieht sie nie, sonst käme niemand mehr in die
  /// Verwaltung.
  AdminChange setAdmin(String accountId, bool admin) => _transaction(() {
    final row = db.select(
      'SELECT is_admin, disabled FROM accounts WHERE id = ?',
      [accountId],
    ).firstOrNull;
    if (row == null) return AdminChange.notFound;
    if ((row['is_admin'] == 1) == admin) return AdminChange.unchanged;
    if (!admin && row['disabled'] == 0 && activeAdminCount <= 1) {
      return AdminChange.lastAdmin;
    }
    db.execute('UPDATE accounts SET is_admin = ? WHERE id = ?', [
      admin ? 1 : 0,
      accountId,
    ]);
    return AdminChange.changed;
  });

  // Haushalte

  List<Row> households(String accountId) => db.select(
    '''
      SELECT h.id, h.name, m.role, h.key_epoch,
        (SELECT count(*) FROM memberships o WHERE o.household_id = h.id)
          AS members
      FROM households h JOIN memberships m ON m.household_id = h.id
      WHERE m.account_id = ? ORDER BY h.name, h.id
    ''',
    [accountId],
  );

  /// `{id, name, role}` aus Sicht von [accountId] oder `null`.
  Map<String, Object?>? household(String id, String accountId) {
    final row = db.select(
      'SELECT h.id, h.name, m.role FROM households h '
      'JOIN memberships m ON m.household_id = h.id AND m.account_id = ? '
      'WHERE h.id = ?',
      [accountId, id],
    ).firstOrNull;
    return row == null ? null : Map.of(row);
  }

  String? role(String householdId, String accountId) =>
      db.select(
            'SELECT role FROM memberships '
            'WHERE household_id = ? AND account_id = ?',
            [householdId, accountId],
          ).firstOrNull?['role']
          as String?;

  Map<String, String> createHousehold(String accountId, String name) {
    final id = randomToken(16);
    final now = _now;
    _transaction(() {
      db.execute(
        'INSERT INTO households (id, name, created_at) VALUES (?, ?, ?)',
        [id, name, now],
      );
      db.execute(
        'INSERT INTO memberships (household_id, account_id, role, created_at) '
        "VALUES (?, ?, 'owner', ?)",
        [id, accountId, now],
      );
    });
    return {'id': id, 'name': name, 'role': 'owner'};
  }

  void renameHousehold(String id, String name) =>
      db.execute('UPDATE households SET name = ? WHERE id = ?', [name, id]);

  List<Row> members(String householdId) => db.select(
    'SELECT m.account_id, a.email, m.role FROM memberships m '
    'JOIN accounts a ON a.id = m.account_id WHERE m.household_id = ? '
    'ORDER BY m.created_at, m.rowid',
    [householdId],
  );

  /// Entfernt eine Mitgliedschaft. Das letzte Mitglied löscht den Haushalt.
  RemoveStatus removeMember(String householdId, String accountId) =>
      _transaction(() {
        final members = db.select(
          'SELECT account_id, role FROM memberships WHERE household_id = ?',
          [householdId],
        );
        final target = members
            .where((m) => m['account_id'] == accountId)
            .firstOrNull;
        if (target == null) return RemoveStatus.notMember;
        if (members.length == 1) {
          db.execute('DELETE FROM households WHERE id = ?', [householdId]);
          return RemoveStatus.householdDeleted;
        }
        if (target['role'] == 'owner' &&
            members.where((m) => m['role'] == 'owner').length == 1) {
          return RemoveStatus.lastOwner;
        }
        db.execute(
          'DELETE FROM memberships WHERE household_id = ? AND account_id = ?',
          [householdId, accountId],
        );
        db.execute(
          'DELETE FROM recovery_rings WHERE household_id = ? AND session_id IN '
          '(SELECT id FROM sessions WHERE account_id = ?)',
          [householdId, accountId],
        );
        db.execute('UPDATE households SET rotation_needed = 1 WHERE id = ?', [
          householdId,
        ]);
        return RemoveStatus.removed;
      });

  /// Ändert die Rolle eines Mitglieds; mindestens ein Verwalter bleibt.
  RoleStatus setRole(String householdId, String accountId, String role) =>
      _transaction(() {
        final current = this.role(householdId, accountId);
        if (current == null) return RoleStatus.notMember;
        if (current == 'owner' && role != 'owner') {
          final owners =
              db.select(
                    "SELECT count(*) AS total FROM memberships "
                    "WHERE household_id = ? AND role = 'owner'",
                    [householdId],
                  ).single['total']
                  as int;
          if (owners == 1) return RoleStatus.lastOwner;
        }
        db.execute(
          'UPDATE memberships SET role = ? '
          'WHERE household_id = ? AND account_id = ?',
          [role, householdId, accountId],
        );
        return RoleStatus.changed;
      });

  // Schlüssel

  /// Alle Gerätesitzungen der aktuellen Mitglieder.
  List<Row> householdDevices(String householdId) => db.select(
    'SELECT s.id AS device_id, s.account_id, a.email, s.device_name AS name, '
    's.public_key, s.recovery FROM memberships m '
    'JOIN accounts a ON a.id = m.account_id '
    'JOIN sessions s ON s.account_id = m.account_id '
    'WHERE m.household_id = ? AND s.device_name IS NOT NULL '
    'ORDER BY m.created_at, m.rowid, s.created_at, s.id',
    [householdId],
  );

  /// Speichert Umschläge (Geräte-ID → Daten) für die nächste Epoche,
  /// beendet die Rotationsanforderung und verwirft offene Einladungen.
  KeyStatus storeKeys(
    String householdId,
    int epoch,
    Map<String, String> envelopes,
  ) => _transaction(() {
    final current =
        db.select('SELECT key_epoch FROM households WHERE id = ?', [
              householdId,
            ]).single['key_epoch']
            as int;
    if (epoch != current + 1) return KeyStatus.epochConflict;
    final devices = {
      for (final row in householdDevices(householdId))
        if (row['public_key'] != null) row['device_id'] as String,
    };
    if (!envelopes.keys.every(devices.contains)) return KeyStatus.unknownDevice;
    if (devices.length != envelopes.length) return KeyStatus.missingDevice;
    final insert = db.prepare(
      'INSERT INTO key_envelopes (household_id, epoch, session_id, data) '
      'VALUES (?, ?, ?, ?)',
    );
    try {
      for (final MapEntry(:key, :value) in envelopes.entries) {
        insert.execute([householdId, epoch, key, value]);
      }
    } finally {
      insert.dispose();
    }
    db.execute(
      'UPDATE households SET key_epoch = ?, rotation_needed = 0 WHERE id = ?',
      [epoch, householdId],
    );
    db.execute(
      'DELETE FROM invitations WHERE household_id = ? AND used_at IS NULL',
      [householdId],
    );
    return KeyStatus.stored;
  });

  /// Umschläge für [sessionId] mit Epoche größer [after], aufsteigend.
  List<Row> keyEnvelopes(String householdId, String sessionId, int after) =>
      db.select(
        'SELECT epoch, data FROM key_envelopes WHERE household_id = ? '
        'AND session_id = ? AND epoch > ? ORDER BY epoch',
        [householdId, sessionId, after],
      );

  // Einladungen

  /// [keyring] ist der mit dem Einladungsgeheimnis verschlüsselte
  /// Schlüsselbund (opak für den Server).
  ({String token, DateTime expiresAt})? createInvitation(
    String householdId,
    String accountId,
    String keyring,
    int? epoch,
  ) {
    final token = randomToken(32);
    final tokenHash = _tokenHash(token);
    final now = _now;
    final expires = now + invitationLifetime.inMilliseconds;
    db.execute('DELETE FROM invitations WHERE expires_at <= ?', [now]);
    db.execute(
      'INSERT INTO invitations (token_hash, household_id, created_by, '
      'expires_at, keyring, epoch) SELECT ?, id, ?, ?, ?, key_epoch '
      'FROM households '
      'WHERE id = ? AND rotation_needed = 0 AND (? IS NULL OR key_epoch = ?)',
      [tokenHash, accountId, expires, keyring, householdId, epoch, epoch],
    );
    if (db.updatedRows == 0) return null;
    return (
      token: token,
      expiresAt: DateTime.fromMillisecondsSinceEpoch(expires, isUtc: true),
    );
  }

  /// Löst eine Einladung einmalig ein; `null` bei ungültigem Token.
  /// Liefert den Haushalt samt `keyring` (bei alten Einladungen `null`).
  ///
  /// Dasselbe Konto darf sie erneut einlösen, wenn der Beitritt auf dem
  /// Gerät abgebrochen ist (Netz weg, App geschlossen) – solange es noch
  /// Mitglied ist und der Schlüsselbund der Einladung noch aktuell ist.
  Map<String, Object?>? acceptInvitation(String token, String accountId) {
    if (!_inviteToken.hasMatch(token)) return null;
    final tokenHash = _tokenHash(token);
    return _transaction(() {
      final now = _now;
      final invitation = db.select(
        'SELECT i.household_id, i.keyring, i.used_at FROM invitations i '
        'JOIN households h ON h.id = i.household_id '
        'WHERE i.token_hash = ? AND i.expires_at > ? AND h.rotation_needed = 0 '
        'AND (i.registered_by IS NULL OR i.registered_by = ?) '
        'AND (i.used_at IS NULL OR (i.used_by = ? AND i.epoch = h.key_epoch '
        'AND EXISTS (SELECT 1 FROM memberships m WHERE '
        'm.household_id = i.household_id AND m.account_id = ?)))',
        [tokenHash, now, accountId, accountId, accountId],
      ).firstOrNull;
      if (invitation == null) return null;
      final householdId = invitation['household_id'] as String;
      if (invitation['used_at'] != null) {
        return {
          ...?household(householdId, accountId),
          'keyring': invitation['keyring'],
        };
      }
      db.execute(
        'UPDATE invitations SET used_at = ?, used_by = ? WHERE token_hash = ?',
        [now, accountId, tokenHash],
      );
      db.execute(
        'INSERT INTO memberships (household_id, account_id, role, created_at) '
        "VALUES (?, ?, 'member', ?) ON CONFLICT DO NOTHING",
        [householdId, accountId, now],
      );
      return {
        ...?household(householdId, accountId),
        'keyring': invitation['keyring'],
      };
    });
  }

  // Synchronisierung

  int? householdSeq(String id) =>
      db.select('SELECT seq FROM households WHERE id = ?', [
            id,
          ]).firstOrNull?['seq']
          as int?;

  /// Übernimmt Änderungen (LWW pro Feldgruppe), entfernt Datensätze aus
  /// `purge` und liefert alles nach `since`. Ohne Antwort, wenn `since`
  /// größer als die Haushalts-seq ist oder vor einem Aufräumen liegt.
  ({SyncStatus status, SyncResponse? response, bool changed}) sync(
    String householdId,
    SyncRequest request, {
    int pageSize = SyncProtocol.maxChanges,
  }) => _transaction(() {
    final household = db.select(
      'SELECT seq, purge_seq, key_epoch, rotation_needed FROM households '
      'WHERE id = ?',
      [householdId],
    ).single;
    final start = household['seq'] as int;
    final since = request.since;
    if (since > 0 && since < (household['purge_seq'] as int)) {
      return (
        status: SyncStatus.resyncRequired,
        response: null,
        changed: false,
      );
    }
    if (since > start) {
      return (status: SyncStatus.cursorAhead, response: null, changed: false);
    }
    final maxMillis = _now + Hlc.maxDrift.inMilliseconds;
    if (request.changes.any(
      (change) => Hlc.parse(change.hlc).millis > maxMillis,
    )) {
      return (
        status: SyncStatus.futureTimestamp,
        response: null,
        changed: false,
      );
    }
    var seq = start;
    final read = db.prepare(
      'SELECT hlc FROM sync_records WHERE household_id = ? AND entity = ? '
      'AND record_id = ? AND field = ?',
    );
    final write = db.prepare(
      'INSERT INTO sync_records '
      '(household_id, entity, record_id, field, hlc, data, seq) '
      'VALUES (?, ?, ?, ?, ?, ?, ?) '
      'ON CONFLICT (household_id, entity, record_id, field) DO UPDATE SET '
      'hlc = excluded.hlc, data = excluded.data, seq = excluded.seq',
    );
    final purge = db.prepare(
      'DELETE FROM sync_records WHERE household_id = ? AND entity = ? '
      'AND record_id = ?',
    );
    var purged = 0;
    try {
      for (final change in request.changes) {
        final key = [householdId, change.entity, change.id, change.field];
        final current = read.select(key).firstOrNull?['hlc'] as String?;
        // Vor dem Update gespeicherte Zukunftswerte dürfen korrigiert werden.
        if (current != null &&
            change.hlc.compareTo(current) <= 0 &&
            Hlc.parse(current).millis <= maxMillis)
          continue;
        write.execute([...key, change.hlc, change.data, ++seq]);
      }
      for (final record in request.purge) {
        purge.execute([householdId, record.entity, record.id]);
        purged += db.updatedRows;
      }
    } finally {
      read.dispose();
      write.dispose();
      purge.dispose();
    }
    if (seq != start || purged > 0) {
      db.execute(
        'UPDATE households SET seq = ?, '
        'purge_seq = CASE WHEN ? THEN ? ELSE purge_seq END WHERE id = ?',
        [seq, purged > 0 ? 1 : 0, seq, householdId],
      );
    }
    final rows = db.select(
      'SELECT entity, record_id, field, hlc, data, seq FROM sync_records '
      'WHERE household_id = ? AND seq > ? ORDER BY seq LIMIT ?',
      [householdId, since, pageSize + 1],
    );
    final changes = [
      for (final row in rows.take(pageSize))
        SyncChange(
          entity: row['entity'] as String,
          id: row['record_id'] as String,
          field: row['field'] as String,
          hlc: row['hlc'] as String,
          data: row['data'] as String,
          seq: row['seq'] as int,
        ),
    ];
    final more = rows.length > pageSize;
    return (
      status: SyncStatus.ok,
      response: SyncResponse(
        changes: changes,
        cursor: more ? changes.last.seq! : seq,
        more: more,
        keyEpoch: household['key_epoch'] as int,
        rotate: household['rotation_needed'] == 1,
      ),
      changed: seq != start,
    );
  });

  // Verwaltung

  List<Row> adminAccounts() => db.select(
    'SELECT id, email, is_admin, created_at, disabled, email_verified_at, '
    'last_active_at, two_factor FROM accounts '
    'ORDER BY email',
  );

  int _count(String sql) =>
      db.select('SELECT count(*) AS total $sql').single['total'] as int;

  int get accountCount => _count('FROM accounts');
  int get householdCount => _count('FROM households');
  int get deviceCount =>
      _count('FROM sessions WHERE device_name IS NOT NULL AND recovery = 0');
}
