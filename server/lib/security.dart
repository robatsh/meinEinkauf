part of 'accounts.dart';

/// Einstellungen der Anmeldesperre (unter `/admin/sicherheit`).
typedef LockPolicy = ({
  bool enabled,
  int attempts,
  Duration duration,
  int accountAttempts,
});

/// Eine aktive Anmeldesperre; [ip] `null` heißt: für alle Adressen.
typedef LoginLock = ({String email, String? ip, int failures, DateTime until});

/// Ein Eintrag im Sicherheitsprotokoll.
typedef SecurityEvent = ({DateTime at, String kind, String detail});

/// Anmeldesperre nach falschen Passwörtern und Sicherheitsprotokoll.
///
/// Gesperrt wird die Anmeldung für eine E-Mail-Adresse von einer IP aus –
/// nicht das Konto. Angemeldete Geräte laufen weiter, und wer nur die
/// E-Mail-Adresse kennt, sperrt den Inhaber nicht von überall aus. Erst
/// bei sehr vielen Fehlversuchen von verschiedenen Adressen gilt die Sperre
/// für alle (abschaltbar). „Passwort vergessen“ hebt jede Sperre auf.
extension Security on Accounts {
  static const defaultAttempts = 10;
  static const defaultMinutes = 15;
  static const defaultAccountAttempts = 50;

  /// So lange bleiben Fehlversuche liegen (mindestens die Sperrdauer).
  static const failureRetention = Duration(hours: 24);

  /// So lange bleibt das Sicherheitsprotokoll.
  static const eventRetention = Duration(days: 90);

  LockPolicy get lockPolicy {
    int number(String key, int fallback) =>
        int.tryParse(setting(key) ?? '') ?? fallback;
    return (
      enabled: !flag('lock_off'),
      attempts: number('lock_attempts', defaultAttempts),
      duration: Duration(minutes: number('lock_minutes', defaultMinutes)),
      accountAttempts: number('lock_account_attempts', defaultAccountAttempts),
    );
  }

  /// Bis wann die Anmeldung für [email] von [ip] gesperrt ist, sonst `null`.
  DateTime? loginLockedUntil(String email, String ip) {
    final policy = lockPolicy;
    if (!policy.enabled) return null;
    final pair = _lockedUntil(
      'email = ? AND ip = ?',
      [email, ip],
      policy.attempts,
      policy.duration,
    );
    final all = policy.accountAttempts <= 0
        ? null
        : _lockedUntil(
            'email = ?',
            [email],
            policy.accountAttempts,
            policy.duration,
          );
    if (pair == null) return all;
    if (all == null) return pair;
    return pair.isAfter(all) ? pair : all;
  }

  /// Gesperrt, solange die letzten [limit] Fehlversuche alle in [window]
  /// liegen – also bis der älteste davon herausfällt.
  DateTime? _lockedUntil(
    String where,
    List<Object?> args,
    int limit,
    Duration window,
  ) {
    final now = Accounts._now;
    final rows = db.select(
      'SELECT at FROM login_failures WHERE $where AND at > ? '
      'ORDER BY at DESC LIMIT ?',
      [...args, now - window.inMilliseconds, limit],
    );
    if (rows.length < limit) return null;
    return DateTime.fromMillisecondsSinceEpoch(
      (rows.last['at'] as int) + window.inMilliseconds,
      isUtc: true,
    );
  }

  /// Merkt sich einen Fehlversuch. `true`, wenn er gerade eine Sperre
  /// ausgelöst hat (für Protokoll und Hinweis an den Kontoinhaber).
  bool recordLoginFailure(String email, String ip) {
    final policy = lockPolicy;
    db.execute('INSERT INTO login_failures (email, ip, at) VALUES (?, ?, ?)', [
      email,
      ip,
      Accounts._now,
    ]);
    if (!policy.enabled) return false;
    final since = Accounts._now - policy.duration.inMilliseconds;
    int count(String where, List<Object?> args) =>
        db.select(
              'SELECT COUNT(*) AS n FROM login_failures '
              'WHERE $where AND at > ?',
              [...args, since],
            ).single['n']
            as int;
    final triggered =
        count('email = ? AND ip = ?', [email, ip]) == policy.attempts ||
        (policy.accountAttempts > 0 &&
            count('email = ?', [email]) == policy.accountAttempts);
    if (triggered) {
      logSecurityEvent('sperre', '$email von $ip');
    }
    return triggered;
  }

  /// Fehlversuche vergessen: nach erfolgreicher Anmeldung (nur [ip]), nach
  /// neuem Passwort oder wenn ein Admin die Sperre aufhebt (alle).
  void clearLoginFailures(String email, {String? ip}) => ip == null
      ? db.execute('DELETE FROM login_failures WHERE email = ?', [email])
      : db.execute('DELETE FROM login_failures WHERE email = ? AND ip = ?', [
          email,
          ip,
        ]);

  /// Alle gerade aktiven Sperren, neueste zuerst.
  List<LoginLock> activeLoginLocks() {
    final policy = lockPolicy;
    if (!policy.enabled) return const [];
    final since = Accounts._now - policy.duration.inMilliseconds;
    final locks = <LoginLock>[];
    final lockedEmails = <String>{};
    if (policy.accountAttempts > 0) {
      for (final row in db.select(
        'SELECT email, COUNT(*) AS n FROM login_failures WHERE at > ? '
        'GROUP BY email HAVING n >= ?',
        [since, policy.accountAttempts],
      )) {
        final email = row['email'] as String;
        final until = _lockedUntil(
          'email = ?',
          [email],
          policy.accountAttempts,
          policy.duration,
        );
        if (until == null) continue;
        lockedEmails.add(email);
        locks.add((
          email: email,
          ip: null,
          failures: row['n'] as int,
          until: until,
        ));
      }
    }
    for (final row in db.select(
      'SELECT email, ip, COUNT(*) AS n FROM login_failures WHERE at > ? '
      'GROUP BY email, ip HAVING n >= ?',
      [since, policy.attempts],
    )) {
      final email = row['email'] as String;
      if (lockedEmails.contains(email)) continue;
      final ip = row['ip'] as String;
      final until = _lockedUntil(
        'email = ? AND ip = ?',
        [email, ip],
        policy.attempts,
        policy.duration,
      );
      if (until == null) continue;
      locks.add((
        email: email,
        ip: ip,
        failures: row['n'] as int,
        until: until,
      ));
    }
    locks.sort((a, b) => b.until.compareTo(a.until));
    return locks;
  }

  /// Fehlversuche der letzten 24 Stunden (Übersicht).
  int get recentLoginFailures =>
      db.select('SELECT COUNT(*) AS n FROM login_failures WHERE at > ?', [
            Accounts._now - failureRetention.inMilliseconds,
          ]).single['n']
          as int;

  // Sicherheitsprotokoll

  /// Hält sicherheitsrelevante Vorgänge fest: Sperren, Änderungen in der
  /// Verwaltung, Adminrechte. Keine Anmeldungen, keine Listeninhalte.
  void logSecurityEvent(String kind, String detail) => db.execute(
    'INSERT INTO security_events (at, kind, detail) VALUES (?, ?, ?)',
    [Accounts._now, kind, detail],
  );

  List<SecurityEvent> securityEvents({int limit = 50}) => [
    for (final row in db.select(
      'SELECT at, kind, detail FROM security_events '
      'ORDER BY at DESC, rowid DESC LIMIT ?',
      [limit],
    ))
      (
        at: DateTime.fromMillisecondsSinceEpoch(row['at'] as int, isUtc: true),
        kind: row['kind'] as String,
        detail: row['detail'] as String,
      ),
  ];

  /// Alte Fehlversuche und Protokolleinträge entfernen.
  void purgeSecurityData() {
    final now = Accounts._now;
    final keepFailures = lockPolicy.duration > failureRetention
        ? lockPolicy.duration
        : failureRetention;
    db.execute('DELETE FROM login_failures WHERE at <= ?', [
      now - keepFailures.inMilliseconds,
    ]);
    db.execute('DELETE FROM security_events WHERE at <= ?', [
      now - eventRetention.inMilliseconds,
    ]);
  }
}
