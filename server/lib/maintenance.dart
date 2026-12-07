part of 'accounts.dart';

/// Ein Haushalt in der Verwaltung. [lastActive]: letzte Aktivität eines
/// Mitglieds (Anmeldung oder Abgleich), `0` ohne Mitglieder.
typedef HouseholdInfo = ({
  String id,
  String name,
  int createdAt,
  int members,
  int devices,
  int lastActive,
  int records,
  int bytes,
});

/// Haushalte in der Verwaltung und regelmäßiges Aufräumen.
///
/// Verwaist ist ein Haushalt, wenn bei keinem Mitglied mehr ein Gerät
/// angemeldet ist: Die Listen sind Ende-zu-Ende-verschlüsselt, der
/// Schlüssel liegt nur auf den Geräten. Ein Wiederherstellungsschlüssel
/// zählt als Gerät (mit ihm sind die Listen noch lesbar). Gesperrte
/// Mitglieder ohne ihn zählen mit, denn Sperren meldet ihre Geräte ab.
extension Maintenance on Accounts {
  /// Unbestätigte Konten ohne Gerät und Haushalt verschwinden danach.
  static const unverifiedRetention = Duration(days: 7);

  /// Wählbare Fristen für verwaiste Haushalte (Tage); Vorgabe 90.
  static const orphanChoices = [30, 90, 365];
  static const _orphanDefault = 90;

  static const _householdQuery = '''
    SELECT h.id, h.name, h.created_at,
      (SELECT COUNT(*) FROM memberships m WHERE m.household_id = h.id)
        AS members,
      (SELECT COUNT(*) FROM memberships m JOIN sessions s
        ON s.account_id = m.account_id AND s.device_name IS NOT NULL
        AND s.recovery != 2
        WHERE m.household_id = h.id) AS devices,
      (SELECT COALESCE(MAX(a.last_active_at), 0) FROM memberships m
        JOIN accounts a ON a.id = m.account_id
        WHERE m.household_id = h.id) AS last_active,
      (SELECT COUNT(*) FROM sync_records r WHERE r.household_id = h.id)
        AS records,
      (SELECT COALESCE(SUM(LENGTH(r.data)), 0) FROM sync_records r
        WHERE r.household_id = h.id) AS bytes
    FROM households h''';

  static HouseholdInfo _info(Row row) => (
    id: row['id'] as String,
    name: row['name'] as String,
    createdAt: row['created_at'] as int,
    members: row['members'] as int,
    devices: row['devices'] as int,
    lastActive: row['last_active'] as int,
    records: row['records'] as int,
    bytes: row['bytes'] as int,
  );

  /// Alle Haushalte, zuletzt aktive zuerst.
  List<HouseholdInfo> adminHouseholds() => [
    for (final row in db.select(
      '$_householdQuery ORDER BY last_active DESC, h.name',
    ))
      _info(row),
  ];

  /// Haushalte ohne angemeldetes Gerät, deren Mitglieder seit [idle] nicht
  /// aktiv waren (`Duration.zero`: alle ohne Gerät).
  List<HouseholdInfo> orphanedHouseholds([Duration idle = Duration.zero]) => [
    for (final row in db.select(
      'SELECT * FROM ($_householdQuery) WHERE devices = 0 AND last_active <= ? '
      'ORDER BY last_active',
      [Accounts._now - idle.inMilliseconds],
    ))
      _info(row),
  ];

  /// Löscht die angegebenen Haushalte samt Listen; liefert die Zahl.
  int deleteHouseholds(Iterable<String> ids) => _transaction(() {
    var deleted = 0;
    for (final id in ids) {
      db.execute('DELETE FROM households WHERE id = ?', [id]);
      deleted += db.updatedRows;
    }
    return deleted;
  });

  /// Frist für verwaiste Haushalte in Tagen; `null` = nicht automatisch.
  int? get orphanDays {
    final value = setting('orphan_days');
    if (value == null) return _orphanDefault;
    final days = int.tryParse(value);
    return orphanChoices.contains(days) ? days : null;
  }

  set orphanDays(int? days) =>
      setSetting('orphan_days', days == null ? 'aus' : '$days');

  /// Regelmäßiges Aufräumen; liefert, was gelöscht wurde (für das Protokoll).
  ({int households, int accounts}) purgeStale() {
    final now = Accounts._now;
    db.execute('DELETE FROM sessions WHERE expires_at <= ?', [now]);
    db.execute('DELETE FROM invitations WHERE expires_at <= ?', [now]);
    // Unbestätigt, nie angemeldet und in keinem Haushalt: Registrierung,
    // deren Code niemand eingegeben hat. Gibt die Adresse wieder frei.
    db.execute(
      'DELETE FROM accounts WHERE email_verified_at IS NULL AND is_admin = 0 '
      'AND created_at < ? '
      'AND NOT EXISTS (SELECT 1 FROM sessions s WHERE s.account_id = accounts.id '
      'AND s.recovery != 2) '
      'AND NOT EXISTS (SELECT 1 FROM memberships m '
      'WHERE m.account_id = accounts.id)',
      [now - unverifiedRetention.inMilliseconds],
    );
    final unverified = db.updatedRows;
    final days = orphanDays;
    final households = days == null
        ? 0
        : deleteHouseholds(
            orphanedHouseholds(Duration(days: days)).map((h) => h.id),
          );
    return (households: households, accounts: unverified);
  }
}
