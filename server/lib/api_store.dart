part of 'accounts.dart';

enum ApiStoreStatus { stored, duplicate, invalidKey, paused, dailyLimit }

/// API-Keys, Briefkasten und Rückmeldungen (siehe [ApiProtocol]).
///
/// Der Server speichert vom Key nur den Hash, von Artikeln nur die für die
/// Geräte verschlüsselten Umschläge sowie Status und Zeitpunkte. Statistik
/// entsteht aus `api_items`, das nach [ApiProtocol.retention] gelöscht wird.
extension ApiStore on Accounts {
  static const _keyColumns =
      'id, list_id, name, token_hint, created_by, created_at, expires_at, '
      'paused, feedback, daily_limit, last_used_at';

  /// UUID v4, damit die App die ID direkt als Artikel-ID übernehmen kann.
  static String uuid() {
    final b = List.generate(16, (_) => Accounts._random.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final hex = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  static int _dayStart(int millis) {
    final d = DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true);
    return DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch;
  }

  List<Row> apiKeys(String householdId) => db.select(
    'SELECT $_keyColumns, '
    '(SELECT COUNT(*) FROM api_items i WHERE i.key_id = k.id AND '
    'i.created_at >= ?) AS used_today '
    'FROM api_keys k WHERE household_id = ? ORDER BY created_at, id',
    [_dayStart(Accounts._now), householdId],
  );

  Row? apiKey(String householdId, String keyId) => db.select(
    'SELECT $_keyColumns FROM api_keys WHERE household_id = ? AND id = ?',
    [householdId, keyId],
  ).firstOrNull;

  /// Legt einen Key an; der Klartext-Key wird nur hier zurückgegeben.
  ({String id, String token}) createApiKey({
    required String householdId,
    required String accountId,
    required String listId,
    required String name,
    required int? expiresAt,
    required bool feedback,
    required int dailyLimit,
  }) {
    final id = uuid();
    final token = '${ApiProtocol.tokenPrefix}${Accounts.randomToken(32)}';
    db.execute(
      'INSERT INTO api_keys (id, household_id, list_id, name, token_hash, '
      'token_hint, created_by, created_at, expires_at, feedback, daily_limit) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        id,
        householdId,
        listId,
        name,
        Accounts._tokenHash(token),
        token.substring(token.length - 4),
        accountId,
        Accounts._now,
        expiresAt,
        feedback ? 1 : 0,
        dailyLimit,
      ],
    );
    return (id: id, token: token);
  }

  /// Ändert die übergebenen Felder; `expiresAt: (null,)` heißt unbegrenzt.
  bool updateApiKey(
    String householdId,
    String keyId, {
    String? name,
    bool? paused,
    bool? feedback,
    int? dailyLimit,
    (int?,)? expiresAt,
  }) {
    final sets = <String>[];
    final values = <Object?>[];
    void set(String column, Object? value) {
      sets.add('$column = ?');
      values.add(value);
    }

    if (name != null) set('name', name);
    if (paused != null) set('paused', paused ? 1 : 0);
    if (feedback != null) set('feedback', feedback ? 1 : 0);
    if (dailyLimit != null) set('daily_limit', dailyLimit);
    if (expiresAt != null) set('expires_at', expiresAt.$1);
    if (sets.isEmpty) return apiKey(householdId, keyId) != null;
    db.execute(
      'UPDATE api_keys SET ${sets.join(', ')} WHERE household_id = ? AND id = ?',
      [...values, householdId, keyId],
    );
    return db.updatedRows == 1;
  }

  /// Löscht den Key sofort samt Artikeln, Umschlägen und Statistik.
  bool deleteApiKey(String householdId, String keyId) {
    db.execute('DELETE FROM api_keys WHERE household_id = ? AND id = ?', [
      householdId,
      keyId,
    ]);
    return db.updatedRows == 1;
  }

  /// Tageszahlen (UTC) der letzten [ApiProtocol.retention].
  List<Map<String, Object?>> apiStats(String keyId) {
    final days = <String, Map<String, Object?>>{};
    Map<String, Object?> day(String d) => days.putIfAbsent(
      d,
      () => {'day': d, 'added': 0, 'bought': 0, 'deleted': 0},
    );
    const dayExpr = "strftime('%Y-%m-%d', {col} / 1000, 'unixepoch')";
    for (final row in db.select(
      'SELECT ${dayExpr.replaceAll('{col}', 'created_at')} AS d, COUNT(*) AS n '
      'FROM api_items WHERE key_id = ? GROUP BY d',
      [keyId],
    )) {
      day(row['d'] as String)['added'] = row['n'];
    }
    for (final row in db.select(
      'SELECT ${dayExpr.replaceAll('{col}', 'status_at')} AS d, status, '
      'COUNT(*) AS n FROM api_items WHERE key_id = ? AND status IN (?, ?) '
      'GROUP BY d, status',
      [keyId, ApiProtocol.statusBought, ApiProtocol.statusDeleted],
    )) {
      day(row['d'] as String)[row['status'] as String] = row['n'];
    }
    return days.values.toList()
      ..sort((a, b) => (a['day'] as String).compareTo(b['day'] as String));
  }

  // Externe Apps

  /// Key zum Klartext-Key; `null`, wenn unbekannt oder abgelaufen.
  Row? apiKeyByToken(String? token) {
    if (!ApiProtocol.isToken(token)) return null;
    final row = db.select(
      'SELECT household_id, $_keyColumns FROM api_keys WHERE token_hash = ?',
      [Accounts._tokenHash(token!)],
    ).firstOrNull;
    final expires = row?['expires_at'] as int?;
    if (row == null || (expires != null && expires <= Accounts._now)) {
      return null;
    }
    return row;
  }

  int apiUsedToday(String keyId) =>
      db.select(
            'SELECT COUNT(*) AS n FROM api_items WHERE key_id = ? AND created_at >= ?',
            [keyId, _dayStart(Accounts._now)],
          ).single['n']
          as int;

  Row? apiItem(String keyId, {String? id, String? idempotencyKey}) => db.select(
    'SELECT id, created_at, status, status_at FROM api_items '
    'WHERE key_id = ? AND ${id != null ? 'id' : 'idempotency_key'} = ?',
    [keyId, id ?? idempotencyKey],
  ).firstOrNull;

  /// Gerätesitzungen der Mitglieder mit öffentlichem Schlüssel (ohne
  /// Wiederherstellungsschlüssel: der holt nie Artikel ab).
  List<Row> apiRecipients(String householdId) => householdDevices(householdId)
      .where(
        (device) => device['public_key'] != null && device['recovery'] == 0,
      )
      .toList();

  /// Speichert Artikel und Umschläge, wenn der Key noch gilt.
  ApiStoreStatus storeApiItem({
    required String keyId,
    required String itemId,
    required String? idempotencyKey,
    required int createdAt,
    required Map<String, String> envelopes,
  }) => _transaction(() {
    final key = db.select(
      'SELECT household_id, paused, expires_at, daily_limit FROM api_keys '
      'WHERE id = ?',
      [keyId],
    ).firstOrNull;
    final expires = key?['expires_at'] as int?;
    if (key == null || (expires != null && expires <= Accounts._now)) {
      return ApiStoreStatus.invalidKey;
    }
    if (key['paused'] == 1) return ApiStoreStatus.paused;
    if (idempotencyKey != null &&
        apiItem(keyId, idempotencyKey: idempotencyKey) != null) {
      return ApiStoreStatus.duplicate;
    }
    if (apiUsedToday(keyId) >= (key['daily_limit'] as int)) {
      return ApiStoreStatus.dailyLimit;
    }
    final householdId = key['household_id'] as String;
    db.execute(
      'INSERT INTO api_items (id, key_id, household_id, idempotency_key, '
      'created_at) VALUES (?, ?, ?, ?, ?)',
      [itemId, keyId, householdId, idempotencyKey, createdAt],
    );
    final insert = db.prepare(
      'INSERT INTO api_envelopes (item_id, session_id, household_id, data) '
      'SELECT ?, ?, ?, ? WHERE EXISTS (SELECT 1 FROM sessions WHERE id = ?)',
    );
    try {
      for (final e in envelopes.entries) {
        insert.execute([itemId, e.key, householdId, e.value, e.key]);
      }
    } finally {
      insert.dispose();
    }
    db.execute('UPDATE api_keys SET last_used_at = ? WHERE id = ?', [
      Accounts._now,
      keyId,
    ]);
    return ApiStoreStatus.stored;
  });

  // Geräte

  List<Row> apiInbox(String householdId, String sessionId) => db.select(
    'SELECT e.item_id AS id, i.key_id, e.data, i.created_at '
    'FROM api_envelopes e JOIN api_items i ON i.id = e.item_id '
    'WHERE e.household_id = ? AND e.session_id = ? '
    'ORDER BY i.created_at, i.id LIMIT 200',
    [householdId, sessionId],
  );

  int apiInboxCount(String householdId, String sessionId) =>
      db.select(
            'SELECT COUNT(*) AS n FROM api_envelopes '
            'WHERE household_id = ? AND session_id = ?',
            [householdId, sessionId],
          ).single['n']
          as int;

  /// Quittung: Artikel steht auf der Liste; Umschläge aller Geräte weg.
  void ackApiItems(String householdId, List<String> ids) {
    for (final id in ids) {
      db.execute(
        'UPDATE api_items SET status = ?, status_at = ? '
        'WHERE id = ? AND household_id = ? AND status = ?',
        [
          ApiProtocol.statusOpen,
          Accounts._now,
          id,
          householdId,
          ApiProtocol.statusPending,
        ],
      );
      db.execute(
        'DELETE FROM api_envelopes WHERE item_id = ? AND household_id = ?',
        [id, householdId],
      );
    }
  }

  /// Meldungen der Geräte; die jüngste (nach Gerätezeit) gewinnt, Zeiten
  /// in der Zukunft werden auf jetzt begrenzt. Verglichen wird nur mit
  /// früheren Gerätemeldungen, nie mit der Serverzeit der Quittung: Geht
  /// die Uhr des Servers vor, ginge „gekauft“ sonst verloren.
  void reportApiStatus(
    String householdId,
    List<({String id, String status, int at})> reports,
  ) {
    final now = Accounts._now;
    for (final report in reports) {
      final at = min(report.at, now);
      db.execute(
        'UPDATE api_items SET status = ?, status_at = ?, reported_at = ? '
        'WHERE id = ? AND household_id = ? AND '
        '(reported_at IS NULL OR reported_at <= ?)',
        [report.status, now, at, report.id, householdId, at],
      );
      db.execute(
        'DELETE FROM api_envelopes WHERE item_id = ? AND household_id = ?',
        [report.id, householdId],
      );
    }
  }

  /// Löscht Artikel, Status und damit Statistik nach [ApiProtocol.retention].
  int purgeApiData() {
    db.execute('DELETE FROM api_items WHERE created_at < ?', [
      Accounts._now - ApiProtocol.retention.inMilliseconds,
    ]);
    return db.updatedRows;
  }
}
