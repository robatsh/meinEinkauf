import 'package:drift/drift.dart';
import 'package:mein_einkauf_shared/mein_einkauf_shared.dart';

import '../data/database.dart';

/// Inhalt einer Feldgruppe, wie er verschlüsselt gesendet wird.
typedef OutgoingRecord = ({String hlc, Map<String, Object?> content});

/// Eine empfangene, entschlüsselte Änderung.
typedef IncomingRecord = ({SyncChange change, Map<String, Object?> content});

int _ms(DateTime time) => time.toUtc().millisecondsSinceEpoch;

DateTime _time(String hlc) =>
    Hlc.tryParse(hlc)?.dateTime ?? DateTime.now().toUtc();

/// Haushalt eines Datensatzes im Ausgang (Liste direkt, Artikel über
/// ihre Liste). Erwartet die Aliase `o` (Ausgang) in der Abfrage.
const _outboxHousehold =
    'COALESCE('
    "(SELECT household FROM shopping_lists WHERE o.entity = 'list' "
    'AND id = o.record_id), '
    "(SELECT l.household FROM items i JOIN shopping_lists l ON l.id = i.list_id "
    "WHERE o.entity = 'item' AND i.id = o.record_id))";

/// Datenbankseite des Abgleichs. Jeder Haushalt sieht nur seine eigenen
/// Listen und deren Artikel.
extension SyncStore on AppDatabase {
  Future<List<OutboxEntry>> pendingChanges(String household, int limit) =>
      customSelect(
        'SELECT o.* FROM sync_outbox o WHERE $_outboxHousehold = ?1 LIMIT ?2',
        variables: [Variable(household), Variable(limit)],
        readsFrom: {syncOutbox, shoppingLists, items},
      ).map((row) => syncOutbox.map(row.data)).get();

  /// Alle lokalen Listen (ohne Haushalt) in den Haushalt übernehmen und zum
  /// Senden vormerken.
  Future<void> adoptLocalLists(String household) => transaction(() async {
    await (update(shoppingLists)..where((l) => l.household.isNull())).write(
      ShoppingListsCompanion(household: Value(household)),
    );
    await enqueueAll(household);
  });

  /// Haushalt getrennt: seine Listen bleiben nur noch lokal, nichts mehr
  /// zu senden.
  Future<void> releaseHousehold(String household) => transaction(() async {
    await customUpdate(
      'DELETE FROM sync_outbox AS o WHERE $_outboxHousehold = ?1',
      variables: [Variable(household)],
      updates: {syncOutbox},
      updateKind: UpdateKind.delete,
    );
    await (update(shoppingLists)..where((l) => l.household.equals(household)))
        .write(const ShoppingListsCompanion(household: Value(null)));
  });

  Future<void> dropPending(OutboxEntry entry) =>
      (delete(syncOutbox)..where(
            (o) =>
                o.entity.equals(entry.entity) &
                o.recordId.equals(entry.recordId) &
                o.field.equals(entry.field),
          ))
          .go();

  /// Aktueller Inhalt der Feldgruppe; `null`, wenn es den Datensatz nicht
  /// (mehr) gibt oder die Gruppe nie gesetzt wurde.
  Future<OutgoingRecord?> outgoing(OutboxEntry entry) async {
    if (entry.entity == SyncEntity.list) {
      final list = await (select(
        shoppingLists,
      )..where((l) => l.id.equals(entry.recordId))).getSingleOrNull();
      if (list == null) return null;
      return switch (entry.field) {
        SyncField.content when list.contentHlc.isNotEmpty => (
          hlc: list.contentHlc,
          content: {'name': list.name, 'created': _ms(list.createdAt)},
        ),
        SyncField.deleted when list.deletedHlc.isNotEmpty => (
          hlc: list.deletedHlc,
          content: {'deleted': list.deleted},
        ),
        _ => null,
      };
    }
    if (entry.entity == SyncEntity.item) {
      final item = await (select(
        items,
      )..where((i) => i.id.equals(entry.recordId))).getSingleOrNull();
      if (item == null) return null;
      return switch (entry.field) {
        SyncField.content when item.contentHlc.isNotEmpty => (
          hlc: item.contentHlc,
          content: {
            'list': item.listId,
            'name': item.name,
            'quantity': item.quantity,
            'unit': item.unitCode,
            if (item.requestedBy != null) 'from': item.requestedBy,
            if (item.apiKeyId != null) 'api_key': item.apiKeyId,
            if (item.addedBy != null) 'by': item.addedBy,
            'created': _ms(item.createdAt),
          },
        ),
        SyncField.checked when item.checkedHlc.isNotEmpty => (
          hlc: item.checkedHlc,
          content: {
            'list': item.listId,
            'checked': item.checked,
            if (item.checked && item.checkedBy != null) 'by': item.checkedBy,
          },
        ),
        SyncField.deleted when item.deletedHlc.isNotEmpty => (
          hlc: item.deletedHlc,
          content: {'list': item.listId, 'deleted': item.deleted},
        ),
        _ => null,
      };
    }
    return null;
  }

  /// Nach einer Zeitkorrektur abgewiesene lokale Änderungen neu stempeln.
  /// Der Vergleich mit dem gesendeten HLC schützt zwischenzeitliche Bearbeitungen.
  Future<bool> repairRejectedTimestamps(List<SyncChange> sent) =>
      transaction(() async {
        final now = DateTime.now();
        final clock = await clockAfterCorrection();
        var changed = false;
        for (final change in sent) {
          if (!Hlc.parse(change.hlc).isTooFarAheadOf(now)) continue;
          if (!SyncField.isValid(change.entity, change.field)) continue;
          final table = change.entity == SyncEntity.list
              ? 'shopping_lists'
              : 'items';
          final column = '${change.field}_hlc';
          final count = await customUpdate(
            'UPDATE $table SET $column = ? WHERE id = ? AND $column = ?',
            variables: [
              Variable(clock.now().toString()),
              Variable(change.id),
              Variable(change.hlc),
            ],
          );
          if (count != 0) changed = true;
        }
        return changed;
      });

  /// Alle Daten des Haushalts zum Senden vormerken (beim Verbinden oder
  /// wenn der Server seinen Stand verloren hat).
  Future<void> enqueueAll(String household) async {
    await transaction(() async {
      for (final (entity, field, column) in const [
        ('list', 'content', 'content_hlc'),
        ('list', 'deleted', 'deleted_hlc'),
        ('item', 'content', 'content_hlc'),
        ('item', 'checked', 'checked_hlc'),
        ('item', 'deleted', 'deleted_hlc'),
      ]) {
        final source = entity == 'list'
            ? 'SELECT ?1, id, ?2 FROM shopping_lists '
                  "WHERE household = ?3 AND $column <> ''"
            : 'SELECT ?1, i.id, ?2 FROM items i '
                  'JOIN shopping_lists l ON l.id = i.list_id '
                  "WHERE l.household = ?3 AND i.$column <> ''";
        await customInsert(
          'INSERT OR IGNORE INTO sync_outbox (entity, record_id, field) '
          '$source',
          variables: [Variable(entity), Variable(field), Variable(household)],
          updates: {syncOutbox},
        );
      }
    });
  }

  /// Seit [cutoff] gelöschte Datensätze des Haushalts ([household] `null`
  /// = nur lokale Listen), die entfernt werden dürfen (ohne solche mit
  /// noch nicht gesendeten Änderungen). Zu einer gelöschten Liste gehören
  /// immer alle ihre Artikel.
  Future<List<SyncRecordRef>> expiredTombstones(
    DateTime cutoff, {
    required String? household,
    int limit = SyncProtocol.maxChanges,
  }) async {
    final rows = await customSelect(
      "SELECT 'list' AS entity, id FROM shopping_lists "
      'WHERE deleted = 1 AND deleted_updated_at < ?1 AND household IS ?3 '
      "AND id NOT IN (SELECT record_id FROM sync_outbox WHERE entity = 'list') "
      'UNION '
      "SELECT 'item', i.id FROM items i "
      'JOIN shopping_lists l ON l.id = i.list_id '
      'WHERE ((i.deleted = 1 AND i.deleted_updated_at < ?1) '
      'OR (l.deleted = 1 AND l.deleted_updated_at < ?1)) '
      'AND l.household IS ?3 '
      "AND i.id NOT IN (SELECT record_id FROM sync_outbox WHERE entity = 'item') "
      'LIMIT ?2',
      variables: [
        Variable(cutoff.toUtc()),
        Variable(limit),
        Variable(household),
      ],
      readsFrom: {shoppingLists, items, syncOutbox},
    ).get();
    return [
      for (final row in rows)
        SyncRecordRef(row.read<String>('entity'), row.read<String>('id')),
    ];
  }

  /// Entfernt Datensätze endgültig (nur lokal). Listen, an denen noch
  /// Artikel hängen, bleiben stehen.
  Future<void> deleteRecords(Iterable<SyncRecordRef> refs) async {
    await transaction(() async {
      final itemIds = [
        for (final r in refs)
          if (r.entity == SyncEntity.item) r.id,
      ];
      final listIds = [
        for (final r in refs)
          if (r.entity == SyncEntity.list) r.id,
      ];
      if (itemIds.isNotEmpty) {
        await (delete(items)..where((i) => i.id.isIn(itemIds))).go();
      }
      for (final id in listIds) {
        final used =
            await (select(items)
                  ..where((i) => i.listId.equals(id))
                  ..limit(1))
                .getSingleOrNull();
        if (used == null) {
          await (delete(shoppingLists)..where((l) => l.id.equals(id))).go();
        }
      }
    });
  }

  /// Nach einem vollständigen Neuabgleich: lokale Datensätze entfernen,
  /// die der Server nicht mehr kennt (dort aufgeräumt) – außer solchen mit
  /// noch nicht gesendeten Änderungen.
  Future<void> pruneUnseen(String household, Set<String> seenKeys) async {
    final pending = {
      for (final e in await select(syncOutbox).get())
        '${e.entity}/${e.recordId}',
    };
    bool keep(String entity, String id) =>
        seenKeys.contains('$entity/$id') || pending.contains('$entity/$id');
    final lists = await (select(
      shoppingLists,
    )..where((l) => l.household.equals(household))).get();
    final listIds = [for (final l in lists) l.id];
    final itemRows = await (select(
      items,
    )..where((i) => i.listId.isIn(listIds))).get();
    final refs = <SyncRecordRef>[
      for (final i in itemRows)
        if (!keep(SyncEntity.item, i.id)) SyncRecordRef(SyncEntity.item, i.id),
      for (final l in lists)
        if (!keep(SyncEntity.list, l.id)) SyncRecordRef(SyncEntity.list, l.id),
    ];
    if (refs.isNotEmpty) await deleteRecords(refs);
  }

  /// Spielt empfangene Änderungen ein, entfernt erfolgreich gesendete aus
  /// dem Ausgang und speichert den neuen Cursor – alles in einer Transaktion.
  ///
  /// Pro Feldgruppe gewinnt der größere HLC. Gewinnt die fremde Änderung,
  /// verfällt eine noch nicht gesendete lokale Änderung derselben Gruppe.
  /// Ungültige Inhalte werden übersprungen.
  /// Datensätze, die zu einem anderen Haushalt gehören, werden ignoriert.
  Future<void> applySync({
    required String household,
    required List<IncomingRecord> incoming,
    required List<SyncChange> sent,
    required int cursor,
    required String cursorKey,
  }) async {
    final clock = await this.clock();
    await transaction(() async {
      for (final record in incoming) {
        final applied = await _apply(household, record.change, record.content);
        if (applied) {
          clock.receive(Hlc.parse(record.change.hlc));
          await dropPending(
            OutboxEntry(
              entity: record.change.entity,
              recordId: record.change.id,
              field: record.change.field,
            ),
          );
        }
      }
      for (final change in sent) {
        final entry = OutboxEntry(
          entity: change.entity,
          recordId: change.id,
          field: change.field,
        );
        // Nur entfernen, wenn sich die Gruppe seit dem Senden nicht
        // wieder geändert hat.
        if ((await outgoing(entry))?.hlc == change.hlc) {
          await dropPending(entry);
        }
      }
      await setSetting(cursorKey, '$cursor');
    });
  }

  Future<bool> _apply(
    String household,
    SyncChange change,
    Map<String, Object?> content,
  ) async {
    final time = _time(change.hlc);
    if (change.entity == SyncEntity.list) {
      final list = await _ensureList(change.id, time, household);
      if (list == null) return false;
      switch (change.field) {
        case SyncField.content:
          final name = content['name'];
          if (name is! String || !_newer(change.hlc, list.contentHlc)) {
            return false;
          }
          final created = content['created'];
          await (update(
            shoppingLists,
          )..where((l) => l.id.equals(change.id))).write(
            ShoppingListsCompanion(
              name: Value(name),
              updatedAt: Value(time),
              contentHlc: Value(change.hlc),
              createdAt: created is int
                  ? Value(
                      DateTime.fromMillisecondsSinceEpoch(created, isUtc: true),
                    )
                  : const Value.absent(),
            ),
          );
          return true;
        case SyncField.deleted:
          final deleted = content['deleted'];
          if (deleted is! bool || !_newer(change.hlc, list.deletedHlc)) {
            return false;
          }
          await (update(
            shoppingLists,
          )..where((l) => l.id.equals(change.id))).write(
            ShoppingListsCompanion(
              deleted: Value(deleted),
              deletedUpdatedAt: Value(time),
              deletedHlc: Value(change.hlc),
            ),
          );
          return true;
      }
      return false;
    }

    if (change.entity != SyncEntity.item) return false;
    final listId = content['list'];
    if (listId is! String || !SyncProtocol.isValidId(listId)) return false;
    if (await _ensureList(listId, time, household) == null) return false;
    final item = await _ensureItem(change.id, listId, time);
    if (item.listId != listId &&
        (await _ensureList(item.listId, time, household)) == null) {
      return false; // Artikel gehört zu einer Liste eines anderen Haushalts.
    }
    final where = update(items)..where((i) => i.id.equals(change.id));
    switch (change.field) {
      case SyncField.content:
        final name = content['name'];
        final quantity = content['quantity'];
        final unit = content['unit'];
        final from = content['from'];
        final apiKey = content['api_key'];
        final by = content['by'];
        final created = content['created'];
        if (name is! String ||
            (quantity != null && quantity is! num) ||
            (unit != null && unit is! String) ||
            (from != null && from is! String) ||
            (apiKey != null && apiKey is! String) ||
            !_newer(change.hlc, item.contentHlc)) {
          return false;
        }
        await where.write(
          ItemsCompanion(
            name: Value(name),
            quantity: Value((quantity as num?)?.toDouble()),
            // Unbekannte Codes neuerer App-Versionen bleiben erhalten.
            unitCode: Value(unit as String?),
            requestedBy: Value(from as String?),
            apiKeyId: Value(apiKey as String?),
            // Ältere App-Versionen kennen „by“ nicht: dann unbekannt.
            addedBy: Value(_author(by)),
            updatedAt: Value(time),
            contentHlc: Value(change.hlc),
            createdAt: created is int
                ? Value(
                    DateTime.fromMillisecondsSinceEpoch(created, isUtc: true),
                  )
                : const Value.absent(),
          ),
        );
        // Kam das Abhaken vor dem Inhalt an, fehlt der Kauf noch.
        if (item.checked) await logPurchase(change.id, true, item.checkedHlc);
        return true;
      case SyncField.checked:
        final checked = content['checked'];
        if (checked is! bool || !_newer(change.hlc, item.checkedHlc)) {
          return false;
        }
        await where.write(
          ItemsCompanion(
            checked: Value(checked),
            checkedBy: Value(checked ? _author(content['by']) : null),
            checkedUpdatedAt: Value(time),
            checkedHlc: Value(change.hlc),
          ),
        );
        await logPurchase(change.id, checked, change.hlc);
        return true;
      case SyncField.deleted:
        final deleted = content['deleted'];
        if (deleted is! bool || !_newer(change.hlc, item.deletedHlc)) {
          return false;
        }
        await where.write(
          ItemsCompanion(
            deleted: Value(deleted),
            deletedUpdatedAt: Value(time),
            deletedHlc: Value(change.hlc),
          ),
        );
        return true;
    }
    return false;
  }

  /// Name aus „by“: eine E-Mail-Adresse, sonst nichts.
  static String? _author(Object? by) =>
      by is String && by.length <= 254 && by.contains('@') ? by : null;

  static bool _newer(String incoming, String local) =>
      incoming.compareTo(local) > 0 ||
      ((Hlc.tryParse(local)?.isTooFarAheadOf(DateTime.now()) ?? false) &&
          !Hlc.parse(incoming).isTooFarAheadOf(DateTime.now()));

  /// Liste des Haushalts holen oder als unsichtbaren Platzhalter anlegen.
  /// `null`, wenn sie zu einem anderen Haushalt gehört.
  ///
  /// Eine lokale Liste mit derselben ID stammt aus diesem Haushalt (das
  /// Gerät war schon einmal verbunden) und wird wieder übernommen.
  Future<ShoppingList?> _ensureList(
    String id,
    DateTime time,
    String household,
  ) async {
    final existing = await (select(
      shoppingLists,
    )..where((l) => l.id.equals(id))).getSingleOrNull();
    if (existing != null) {
      if (existing.household == household) return existing;
      if (existing.household != null) return null;
      await (update(shoppingLists)..where((l) => l.id.equals(id))).write(
        ShoppingListsCompanion(household: Value(household)),
      );
      return existing.copyWith(household: Value(household));
    }
    return into(shoppingLists).insertReturning(
      ShoppingListsCompanion.insert(
        id: Value(id),
        name: '',
        createdAt: Value(time),
        updatedAt: Value(time),
        deletedUpdatedAt: Value(time),
        household: Value(household),
      ),
    );
  }

  Future<Item> _ensureItem(String id, String listId, DateTime time) async {
    final existing = await (select(
      items,
    )..where((i) => i.id.equals(id))).getSingleOrNull();
    if (existing != null) return existing;
    return into(items).insertReturning(
      ItemsCompanion.insert(
        id: Value(id),
        listId: listId,
        name: '',
        createdAt: Value(time),
        updatedAt: Value(time),
        checkedUpdatedAt: Value(time),
        deletedUpdatedAt: Value(time),
      ),
    );
  }
}
