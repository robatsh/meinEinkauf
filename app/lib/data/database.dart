import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:mein_einkauf_shared/mein_einkauf_shared.dart';

import '../platform/android_settings_cipher.dart';
import 'database.steps.dart';
import 'units.dart';

part 'database.g.dart';

final _random = Random.secure();

/// Erzeugt eine zufällige UUID (Version 4).
///
/// Jeder Datensatz bekommt schon lokal eine weltweit eindeutige ID, damit
/// er ohne Umnummerieren mit anderen Geräten abgeglichen werden kann.
String newId() {
  final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

DateTime _now() => DateTime.now().toUtc();

// Synchronisierung (siehe docs/architektur.md): Jede unabhängig änderbare
// Feldgruppe hat einen eigenen HLC-Zeitstempel (`…Hlc`). Beim Abgleich
// gewinnt pro Gruppe die neuere Änderung. So überschreibt z. B. eine
// Mengenänderung auf Gerät A nicht das gleichzeitige Abhaken auf Gerät B.
// Gelöscht wird nie wirklich, sondern nur markiert (Tombstone).
//
// Die DateTime-Spalten bleiben für Anzeige und Auswertung erhalten
// (z. B. `checkedUpdatedAt` = wann gekauft). Ein leerer HLC bedeutet
// „noch nie gesetzt“ – er verliert gegen jede echte Änderung. Datensätze
// mit leerem `contentHlc` sind Platzhalter aus dem Abgleich, deren Inhalt
// noch nicht angekommen ist; sie werden nicht angezeigt.

/// Eine Einkaufsliste.
///
/// Feldgruppen: Inhalt (`name` → [contentHlc]) und Löschen
/// (`deleted` → [deletedHlc]).
@DataClassName('ShoppingList')
class ShoppingLists extends Table {
  TextColumn get id => text().clientDefault(newId)();
  TextColumn get name => text()();
  DateTimeColumn get createdAt => dateTime().clientDefault(_now)();
  DateTimeColumn get updatedAt => dateTime().clientDefault(_now)();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();
  DateTimeColumn get deletedUpdatedAt => dateTime().clientDefault(_now)();
  TextColumn get contentHlc => text().withDefault(const Constant(''))();
  TextColumn get deletedHlc => text().withDefault(const Constant(''))();

  /// Haushalt, mit dem die Liste geteilt wird; `null` = nur auf diesem
  /// Gerät. Die Artikel gehören über ihre Liste zum selben Haushalt.
  TextColumn get household => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Ein Artikel auf einer Einkaufsliste.
///
/// Feldgruppen: Inhalt (`name`, `quantity`, `unit`, `requestedBy`,
/// `apiKeyId`, `addedBy` → [contentHlc]),
/// Abhaken (`checked`, `checkedBy` → [checkedHlc]) und Löschen
/// (`deleted` → [deletedHlc]).
@DataClassName('Item')
class Items extends Table {
  TextColumn get id => text().clientDefault(newId)();
  TextColumn get listId => text().references(ShoppingLists, #id)();
  TextColumn get name => text()();

  /// Menge als Zahl; `null` = keine Menge angegeben.
  RealColumn get quantity => real().nullable()();

  /// Code aus dem Einheiten-Katalog ([Unit.code]), z. B. `kg` oder `pack`.
  TextColumn get unitCode => text().named('unit').nullable()();

  /// Wer den Artikel wünscht (z. B. „Arthur“); `null` = ohne Angabe.
  TextColumn get requestedBy => text().nullable()();

  /// API-Key, über den eine fremde App den Artikel eingetragen hat.
  TextColumn get apiKeyId => text().nullable()();

  /// Konto (E-Mail), das den Artikel eingetragen hat – nur in Listen eines
  /// Haushalts. Bearbeiten ändert es nicht.
  TextColumn get addedBy => text().nullable()();

  /// Konto (E-Mail), das den Artikel abgehakt hat; `null` = unbekannt oder
  /// nicht abgehakt.
  TextColumn get checkedBy => text().nullable()();

  BoolColumn get checked => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime().clientDefault(_now)();
  DateTimeColumn get updatedAt => dateTime().clientDefault(_now)();
  DateTimeColumn get checkedUpdatedAt => dateTime().clientDefault(_now)();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();
  DateTimeColumn get deletedUpdatedAt => dateTime().clientDefault(_now)();
  TextColumn get contentHlc => text().withDefault(const Constant(''))();
  TextColumn get checkedHlc => text().withDefault(const Constant(''))();
  TextColumn get deletedHlc => text().withDefault(const Constant(''))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Lokale Änderungen, die noch an den Server gehen müssen: eine Zeile je
/// (Typ, ID, Feldgruppe). Der Inhalt wird beim Senden aus der aktuellen
/// Zeile gelesen, mehrere Änderungen derselben Gruppe fallen zusammen.
@DataClassName('OutboxEntry')
class SyncOutbox extends Table {
  TextColumn get entity => text()();
  TextColumn get recordId => text()();
  TextColumn get field => text()();

  @override
  Set<Column> get primaryKey => {entity, recordId, field};
}

/// Zuletzt an den Server gemeldeter Status von API-Artikeln, damit nur
/// Änderungen gemeldet werden.
@DataClassName('ApiReport')
class ApiReports extends Table {
  TextColumn get itemId => text()();
  TextColumn get status => text()();
  IntColumn get at => integer()();

  @override
  Set<Column> get primaryKey => {itemId};
}

/// Gekaufte Artikel für den Rückblick – ohne Personen, nur auf diesem
/// Gerät, höchstens [AppDatabase.purchaseRetention] lang. Bleibt erhalten,
/// wenn der Artikel von der Liste entfernt wird.
@DataClassName('Purchase')
class Purchases extends Table {
  TextColumn get itemId => text()();

  /// Zeitpunkt des Abhakens (ms UTC, aus dem HLC).
  IntColumn get at => integer()();

  /// Haushalt der Liste; `null` = lokale Liste.
  TextColumn get household => text().nullable()();
  TextColumn get name => text()();
  RealColumn get quantity => real().nullable()();
  TextColumn get unitCode => text().named('unit').nullable()();

  @override
  Set<Column> get primaryKey => {itemId, at};
}

/// Einstellungen und Sync-Zustand als Schlüssel/Wert.
@DataClassName('Setting')
class Settings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

extension ItemUnit on Item {
  /// Einheit aus dem Katalog; `null` wenn keine oder unbekannt.
  Unit? get unit => Unit.fromCode(unitCode);
}

/// Liste mit Artikelzählern für die Übersicht.
class ListSummary {
  const ListSummary(
    this.list, {
    required this.openCount,
    required this.totalCount,
  });

  final ShoppingList list;
  final int openCount;
  final int totalCount;
}

@DriftDatabase(
  tables: [ShoppingLists, Items, SyncOutbox, Settings, ApiReports, Purchases],
)
class AppDatabase extends _$AppDatabase {
  final AndroidSettingsCipher? _settingsCipher;

  AppDatabase([QueryExecutor? executor, AndroidSettingsCipher? settingsCipher])
    : _settingsCipher = settingsCipher ?? AndroidSettingsCipher.forPlatform(),
      super(
        executor ??
            driftDatabase(
              name: 'mein_einkauf',
              web: DriftWebOptions(
                sqlite3Wasm: Uri.parse('sqlite3.wasm'),
                driftWorker: Uri.parse('drift_worker.js'),
              ),
            ),
      );

  @override
  int get schemaVersion => 6;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: stepByStep(
      from1To2: _migrateFrom1To2,
      from2To3: _migrateFrom2To3,
      from3To4: _migrateFrom3To4,
      from4To5: _migrateFrom4To5,
      from5To6: _migrateFrom5To6,
    ),
    beforeOpen: (details) async {
      await customStatement('PRAGMA trusted_schema = OFF');
      await customStatement('PRAGMA foreign_keys = ON');
      final cipher = _settingsCipher;
      if (cipher != null) {
        await customStatement('PRAGMA secure_delete = ON');
        const marker = 'android.settings.encrypted.v1';
        final cleanup = await transaction(() async {
          final state = await setting(marker);
          if (state != null) return state == 'cleanup';
          for (final row in await select(settings).get()) {
            if (cipher.protects(row.key)) await setSetting(row.key, row.value);
          }
          await setSetting(marker, details.wasCreated ? 'done' : 'cleanup');
          return !details.wasCreated;
        });
        if (cleanup) {
          // Auch freie Seiten und alte WAL-Frames können Klartext enthalten.
          await customStatement('VACUUM');
          final result = await customSelect('PRAGMA wal_checkpoint(TRUNCATE)')
              .getSingle();
          if (result.read<int>('busy') == 0) await setSetting(marker, 'done');
        }
      }
    },
  );

  /// v2: eigene Zeitstempel für Abhaken und Löschen, Einheit als Katalog-Code.
  static Future<void> _migrateFrom1To2(Migrator m, Schema2 schema) async {
    // Tabellen neu aufbauen; die neuen Zeitstempel übernehmen den bisherigen
    // einzigen Zeitstempel updated_at.
    final lists = schema.shoppingLists;
    await m.alterTable(
      TableMigration(
        lists,
        newColumns: [lists.deletedUpdatedAt],
        columnTransformer: {lists.deletedUpdatedAt: lists.updatedAt},
      ),
    );
    final items = schema.items;
    await m.alterTable(
      TableMigration(
        items,
        newColumns: [items.checkedUpdatedAt, items.deletedUpdatedAt],
        columnTransformer: {
          items.checkedUpdatedAt: items.updatedAt,
          items.deletedUpdatedAt: items.updatedAt,
        },
      ),
    );

    // Freitext-Einheiten („Stk“, „Flaschen“ …) auf Katalog-Codes abbilden;
    // Unbekanntes entfällt.
    final rows = await m.database
        .customSelect('SELECT DISTINCT unit FROM items WHERE unit IS NOT NULL')
        .get();
    for (final row in rows) {
      final old = row.read<String>('unit');
      await m.database.customStatement(
        'UPDATE items SET unit = ? WHERE unit = ?',
        [Unit.fromAlias(old.trim())?.code, old],
      );
    }
  }

  /// v3: HLC-Zeitstempel je Feldgruppe, Ausgangswarteschlange, Einstellungen.
  static Future<void> _migrateFrom2To3(Migrator m, Schema3 schema) async {
    final lists = schema.shoppingLists;
    final items = schema.items;
    await m.addColumn(lists, lists.contentHlc);
    await m.addColumn(lists, lists.deletedHlc);
    await m.addColumn(items, items.contentHlc);
    await m.addColumn(items, items.checkedHlc);
    await m.addColumn(items, items.deletedHlc);
    await m.createTable(schema.syncOutbox);
    await m.createTable(schema.settings);

    // Gerätekennung anlegen und bisherige Zeitstempel als HLC übernehmen.
    final node = newNodeId();
    await m.database.customStatement(
      "INSERT INTO settings (key, value) VALUES ('node', ?)",
      [node],
    );
    String hlc(String time) =>
        Hlc.fromDateTime(DateTime.parse(time), node).toString();
    final db = m.database;
    for (final row
        in await db
            .customSelect(
              'SELECT id, updated_at, deleted_updated_at FROM shopping_lists',
            )
            .get()) {
      await db.customStatement(
        'UPDATE shopping_lists SET content_hlc = ?, deleted_hlc = ? '
        'WHERE id = ?',
        [
          hlc(row.read<String>('updated_at')),
          hlc(row.read<String>('deleted_updated_at')),
          row.read<String>('id'),
        ],
      );
    }
    for (final row
        in await db
            .customSelect(
              'SELECT id, updated_at, checked_updated_at, deleted_updated_at '
              'FROM items',
            )
            .get()) {
      await db.customStatement(
        'UPDATE items SET content_hlc = ?, checked_hlc = ?, deleted_hlc = ? '
        'WHERE id = ?',
        [
          hlc(row.read<String>('updated_at')),
          hlc(row.read<String>('checked_updated_at')),
          hlc(row.read<String>('deleted_updated_at')),
          row.read<String>('id'),
        ],
      );
    }
  }

  /// v4: Listen gehören zu einem Haushalt (mehrere Haushalte möglich).
  static Future<void> _migrateFrom3To4(Migrator m, Schema4 schema) async {
    await m.addColumn(schema.shoppingLists, schema.shoppingLists.household);
    final db = m.database;
    final row = await db
        .customSelect("SELECT value FROM settings WHERE key = 'sync.household'")
        .getSingleOrNull();
    if (row != null) {
      // Bisher: verbunden = alle Listen gehören zu diesem einen Haushalt.
      await db.customStatement('UPDATE shopping_lists SET household = ?', [
        row.read<String>('value'),
      ]);
    } else {
      // Nur lokale Listen: nichts zu senden (beim Verbinden wird alles
      // neu vorgemerkt).
      await db.customStatement('DELETE FROM sync_outbox');
    }
  }

  /// v5: Wünsche mit Namen und Artikel aus fremden Apps (API-Keys).
  static Future<void> _migrateFrom4To5(Migrator m, Schema5 schema) async {
    await m.addColumn(schema.items, schema.items.requestedBy);
    await m.addColumn(schema.items, schema.items.apiKeyId);
    await m.createTable(schema.apiReports);
  }

  /// v6: wer eingetragen und abgehakt hat; Einkaufsprotokoll für den
  /// Rückblick, gefüllt mit dem, was schon abgehakt ist.
  static Future<void> _migrateFrom5To6(Migrator m, Schema6 schema) async {
    await m.addColumn(schema.items, schema.items.addedBy);
    await m.addColumn(schema.items, schema.items.checkedBy);
    await m.createTable(schema.purchases);
    final db = m.database;
    final rows = await db
        .customSelect(
          'SELECT i.id, i.checked_hlc, i.name, i.quantity, i.unit, '
          'l.household FROM items i JOIN shopping_lists l ON l.id = i.list_id '
          "WHERE i.checked = 1 AND i.content_hlc <> ''",
        )
        .get();
    for (final row in rows) {
      final at = Hlc.tryParse(row.read<String>('checked_hlc'))?.millis;
      if (at == null) continue;
      await db.customStatement(
        'INSERT OR IGNORE INTO purchases '
        '(item_id, at, household, name, quantity, unit) '
        'VALUES (?, ?, ?, ?, ?, ?)',
        [
          row.read<String>('id'),
          at,
          row.readNullable<String>('household'),
          row.read<String>('name'),
          row.readNullable<double>('quantity'),
          row.readNullable<String>('unit'),
        ],
      );
    }
  }

  /// Kennung dieses Geräts in HLC-Zeitstempeln (zufällig, ohne Bezug zur
  /// Person oder Hardware).
  static String newNodeId() => newId().replaceAll('-', '').substring(0, 16);

  // ------------------------------------------------------------------- Uhr

  late Future<HlcClock> _clock = _loadClock();

  Future<HlcClock> clock() => _clock;

  Future<HlcClock> clockAfterCorrection() async {
    final current = await clock();
    return current.last.isTooFarAheadOf(DateTime.now())
        ? (_clock = _loadClock())
        : current;
  }

  Future<HlcClock> _loadClock() async {
    var node = await setting('node');
    if (node == null) {
      node = newNodeId();
      await setSetting('node', node);
    }
    // Die Uhr setzt beim höchsten bekannten Zeitstempel fort, damit sie
    // auch nach einem Neustart mit zurückgestellter Geräteuhr monoton bleibt.
    final row = await customSelect(
      'SELECT MAX(h) AS h FROM ('
      'SELECT content_hlc AS h FROM shopping_lists UNION ALL '
      'SELECT deleted_hlc FROM shopping_lists UNION ALL '
      'SELECT content_hlc FROM items UNION ALL '
      'SELECT checked_hlc FROM items UNION ALL '
      'SELECT deleted_hlc FROM items) WHERE h < ?',
      variables: [
        Variable(
          Hlc(
            DateTime.now().millisecondsSinceEpoch +
                Hlc.maxDrift.inMilliseconds +
                1,
            0,
            '',
          ).toString(),
        ),
      ],
    ).getSingle();
    final last = Hlc.tryParse(row.read<String?>('h'));
    return HlcClock(
      node,
      last: last == null ? null : Hlc(last.millis, last.counter, node),
    );
  }

  Future<String> _tick() async => (await clock()).now().toString();

  /// Änderung zum Senden vormerken – nur bei Listen eines Haushalts.
  Future<void> _enqueue(String entity, String id, String field) async {
    final shared = await customSelect(
      'SELECT 1 FROM shopping_lists WHERE household IS NOT NULL AND id = '
      "CASE WHEN ?1 = 'list' THEN ?2 "
      'ELSE (SELECT list_id FROM items WHERE id = ?2) END',
      variables: [Variable(entity), Variable(id)],
      readsFrom: {shoppingLists, items},
    ).getSingleOrNull();
    if (shared == null) return;
    await into(syncOutbox).insert(
      SyncOutboxCompanion.insert(entity: entity, recordId: id, field: field),
      mode: InsertMode.insertOrIgnore,
    );
  }

  // ---------------------------------------------------------- Einstellungen

  Future<String?> setting(String key) async {
    final row = await (select(
      settings,
    )..where((s) => s.key.equals(key))).getSingleOrNull();
    if (row == null) return null;
    return (await _decodedSetting(row)).value;
  }

  Future<Setting> _decodedSetting(Setting row) async {
    final cipher = _settingsCipher;
    return cipher != null && cipher.protects(row.key)
        ? row.copyWith(value: await cipher.decrypt(row.key, row.value))
        : row;
  }

  Future<List<Setting>> settingsWithPrefix(String prefix) async {
    final rows = await (select(
      settings,
    )..where((s) => s.key.like('$prefix%'))).get();
    return [for (final row in rows) await _decodedSetting(row)];
  }

  Future<void> setSetting(String key, String? value) async {
    if (value == null) {
      await (delete(settings)..where((s) => s.key.equals(key))).go();
    } else {
      final cipher = _settingsCipher;
      if (cipher != null && cipher.protects(key)) {
        await transaction(() async {
          await into(settings).insertOnConflictUpdate(
            SettingsCompanion.insert(
              key: key,
              value: await cipher.encrypt(key, value),
            ),
          );
        });
      } else {
        await into(settings).insertOnConflictUpdate(
          SettingsCompanion.insert(key: key, value: value),
        );
      }
    }
  }

  // ---------------------------------------------------------------- Listen

  Stream<List<ListSummary>> watchListSummaries() {
    return customSelect(
      'SELECT l.*, '
      '(SELECT COUNT(*) FROM items i WHERE i.list_id = l.id '
      "AND i.deleted = 0 AND i.checked = 0 AND i.content_hlc <> '') "
      'AS open_count, '
      '(SELECT COUNT(*) FROM items i WHERE i.list_id = l.id '
      "AND i.deleted = 0 AND i.content_hlc <> '') AS total_count "
      "FROM shopping_lists l WHERE l.deleted = 0 AND l.content_hlc <> '' "
      'ORDER BY l.created_at',
      readsFrom: {shoppingLists, items},
    ).watch().map(
      (rows) => [
        for (final row in rows)
          ListSummary(
            shoppingLists.map(row.data),
            openCount: row.read<int>('open_count'),
            totalCount: row.read<int>('total_count'),
          ),
      ],
    );
  }

  /// Beobachtet eine Liste; liefert `null`, sobald sie gelöscht ist.
  Stream<ShoppingList?> watchList(String id) {
    return (select(shoppingLists)
          ..where((l) => l.id.equals(id) & l.deleted.equals(false)))
        .watchSingleOrNull();
  }

  /// Legt eine Liste an; mit [household] wird sie mit diesem Haushalt
  /// geteilt, sonst bleibt sie auf dem Gerät.
  Future<String> createList(String name, {String? household}) async {
    final hlc = await _tick();
    return transaction(() async {
      final list = await into(shoppingLists).insertReturning(
        ShoppingListsCompanion.insert(
          name: name.trim(),
          contentHlc: Value(hlc),
          household: Value(household),
        ),
      );
      await _enqueue(SyncEntity.list, list.id, SyncField.content);
      return list.id;
    });
  }

  Future<void> renameList(String id, String name) async {
    final hlc = await _tick();
    await transaction(() async {
      await (update(shoppingLists)..where((l) => l.id.equals(id))).write(
        ShoppingListsCompanion(
          name: Value(name.trim()),
          updatedAt: Value(_now()),
          contentHlc: Value(hlc),
        ),
      );
      await _enqueue(SyncEntity.list, id, SyncField.content);
    });
  }

  /// Markiert die Liste und alle ihre Artikel als gelöscht.
  Future<void> deleteList(String id) async {
    final clock = await this.clock();
    await transaction(() async {
      final itemIds =
          await (selectOnly(items)
                ..addColumns([items.id])
                ..where(items.listId.equals(id) & items.deleted.equals(false)))
              .map((row) => row.read(items.id)!)
              .get();
      await _setItemsDeleted(itemIds, true, clock);
      await (update(shoppingLists)..where((l) => l.id.equals(id))).write(
        ShoppingListsCompanion(
          deleted: const Value(true),
          deletedUpdatedAt: Value(_now()),
          deletedHlc: Value(clock.now().toString()),
        ),
      );
      await _enqueue(SyncEntity.list, id, SyncField.deleted);
    });
  }

  /// Verschiebt eine Liste in [household] (`null` = nur auf diesem Gerät)
  /// und liefert ihre ID danach.
  ///
  /// Eine nur lokale Liste wird einfach geteilt. Eine Liste, die schon zu
  /// einem Haushalt gehört, wird mit neuen IDs kopiert und im alten
  /// Haushalt gelöscht – sonst behielten die anderen Mitglieder sie.
  Future<String> moveList(String id, String? household) async {
    final list = await (select(
      shoppingLists,
    )..where((l) => l.id.equals(id))).getSingle();
    if (list.household == household) return id;
    if (list.household == null) {
      await transaction(() async {
        await (update(shoppingLists)..where((l) => l.id.equals(id))).write(
          ShoppingListsCompanion(household: Value(household)),
        );
        await _enqueue(SyncEntity.list, id, SyncField.content);
        final ids =
            await (selectOnly(items)
                  ..addColumns([items.id])
                  ..where(items.listId.equals(id)))
                .map((row) => row.read(items.id)!)
                .get();
        for (final itemId in ids) {
          for (final field in const [
            SyncField.content,
            SyncField.checked,
            SyncField.deleted,
          ]) {
            await _enqueue(SyncEntity.item, itemId, field);
          }
        }
      });
      return id;
    }
    final hlc = await _tick();
    final copy = await transaction(() async {
      final newList = await into(shoppingLists).insertReturning(
        ShoppingListsCompanion.insert(
          name: list.name,
          contentHlc: Value(hlc),
          household: Value(household),
        ),
      );
      await _enqueue(SyncEntity.list, newList.id, SyncField.content);
      final old =
          await (select(items)..where(
                (i) =>
                    i.listId.equals(id) &
                    i.deleted.equals(false) &
                    i.contentHlc.equals('').not(),
              ))
              .get();
      for (final item in old) {
        final moved = await into(items).insertReturning(
          ItemsCompanion.insert(
            listId: newList.id,
            name: item.name,
            quantity: Value(item.quantity),
            unitCode: Value(item.unitCode),
            requestedBy: Value(item.requestedBy),
            // Namen nur in Haushaltslisten.
            addedBy: Value(household == null ? null : item.addedBy),
            checkedBy: Value(household == null ? null : item.checkedBy),
            // Rückmeldungen gehören zum Key des alten Haushalts.
            checked: Value(item.checked),
            createdAt: Value(item.createdAt),
            contentHlc: Value(hlc),
            checkedHlc: Value(item.checked ? hlc : ''),
          ),
        );
        await _enqueue(SyncEntity.item, moved.id, SyncField.content);
        if (item.checked) {
          await _enqueue(SyncEntity.item, moved.id, SyncField.checked);
        }
      }
      return newList.id;
    });
    await deleteList(id);
    return copy;
  }

  // --------------------------------------------------------------- Artikel

  /// Offene Artikel in Eingabereihenfolge, danach die abgehakten.
  Stream<List<Item>> watchItems(String listId) {
    return (select(items)
          ..where(
            (i) =>
                i.listId.equals(listId) &
                i.deleted.equals(false) &
                i.contentHlc.equals('').not(),
          )
          ..orderBy([
            (i) => OrderingTerm.asc(i.checked),
            (i) => OrderingTerm.asc(i.createdAt),
            (_) => OrderingTerm.asc(const CustomExpression<int>('rowid')),
          ]))
        .watch();
  }

  Future<void> addItem(
    String listId,
    String name, {
    double? quantity,
    Unit? unit,
  }) async {
    final hlc = await _tick();
    final me = await _author(listId: listId);
    await transaction(() async {
      final item = await into(items).insertReturning(
        ItemsCompanion.insert(
          listId: listId,
          name: name.trim(),
          quantity: Value(quantity),
          unitCode: Value(unit?.code),
          addedBy: Value(me),
          contentHlc: Value(hlc),
        ),
      );
      await _enqueue(SyncEntity.item, item.id, SyncField.content);
    });
  }

  Future<void> updateItem(
    String id, {
    required String name,
    required double? quantity,
    required Unit? unit,
  }) async {
    final hlc = await _tick();
    await transaction(() async {
      // Wer den Artikel eingetragen hat, bleibt beim Bearbeiten erhalten.
      await (update(items)..where((i) => i.id.equals(id))).write(
        ItemsCompanion(
          name: Value(name.trim()),
          quantity: Value(quantity),
          unitCode: Value(unit?.code),
          updatedAt: Value(_now()),
          contentHlc: Value(hlc),
        ),
      );
      await _enqueue(SyncEntity.item, id, SyncField.content);
    });
  }

  Future<void> setChecked(String id, bool checked) async {
    final hlc = await _tick();
    final me = checked ? await _author(itemId: id) : null;
    await transaction(() async {
      await (update(items)..where((i) => i.id.equals(id))).write(
        ItemsCompanion(
          checked: Value(checked),
          checkedBy: Value(me),
          checkedUpdatedAt: Value(_now()),
          checkedHlc: Value(hlc),
        ),
      );
      await logPurchase(id, checked, hlc);
      await _enqueue(SyncEntity.item, id, SyncField.checked);
    });
  }

  /// Eigenes Konto für „von wem“ – nur bei Listen eines Haushalts, sonst
  /// `null` (lokale Listen brauchen keinen Namen).
  Future<String?> _author({String? listId, String? itemId}) async {
    final row = await customSelect(
      'SELECT household FROM shopping_lists WHERE id = '
      'COALESCE(?1, (SELECT list_id FROM items WHERE id = ?2))',
      variables: [Variable(listId), Variable(itemId)],
      readsFrom: {shoppingLists, items},
    ).getSingleOrNull();
    final household = row?.readNullable<String>('household');
    if (household == null) return null;
    // Verbindung des Haushalts (siehe SyncConfig): {"email": …}.
    try {
      final config = jsonDecode(await setting('sync.h.$household') ?? '');
      final email = config is Map ? config['email'] : null;
      return email is String ? email : null;
    } on FormatException {
      return null;
    }
  }

  // ---------------------------------------------------------- Rückblick

  /// So lange bleibt das Einkaufsprotokoll für den Rückblick.
  static const purchaseRetention = Duration(days: 400);

  /// Abhaken ins Einkaufsprotokoll übernehmen (lokal und aus dem
  /// Abgleich). Zurücknehmen innerhalb eines Tages gilt als Versehen und
  /// löscht den Eintrag wieder; ältere Käufe bleiben.
  Future<void> logPurchase(String itemId, bool checked, String hlc) async {
    final at = Hlc.tryParse(hlc)?.millis;
    if (at == null) return;
    if (!checked) {
      await customStatement(
        'DELETE FROM purchases WHERE item_id = ? AND at > ?',
        [itemId, at - const Duration(days: 1).inMilliseconds],
      );
      return;
    }
    await customInsert(
      'INSERT OR REPLACE INTO purchases '
      '(item_id, at, household, name, quantity, unit) '
      'SELECT i.id, ?2, l.household, i.name, i.quantity, i.unit '
      'FROM items i JOIN shopping_lists l ON l.id = i.list_id '
      "WHERE i.id = ?1 AND i.content_hlc <> ''",
      variables: [Variable(itemId), Variable(at)],
      updates: {purchases},
    );
  }

  /// Käufe seit [since] (ms UTC), ältere Einträge werden dabei entfernt.
  Future<List<Purchase>> purchasesSince(DateTime since) async {
    final cutoff = DateTime.now().toUtc().subtract(purchaseRetention);
    await (delete(
          purchases,
        )..where((p) => p.at.isSmallerThanValue(cutoff.millisecondsSinceEpoch)))
        .go();
    return (select(purchases)
          ..where(
            (p) => p.at.isBiggerOrEqualValue(since.millisecondsSinceEpoch),
          )
          ..orderBy([(p) => OrderingTerm.asc(p.at)]))
        .get();
  }

  /// Offene Artikel (nicht abgehakt), die seit [before] auf einer Liste
  /// stehen.
  Future<List<Item>> longOpenItems(DateTime before) =>
      (select(items)..where(
            (i) =>
                i.checked.equals(false) &
                i.deleted.equals(false) &
                i.contentHlc.equals('').not() &
                i.createdAt.isSmallerThanValue(before) &
                i.listId.isInQuery(
                  selectOnly(shoppingLists)
                    ..addColumns([shoppingLists.id])
                    ..where(shoppingLists.deleted.equals(false)),
                ),
          ))
          .get();

  Future<void> deleteItems(Iterable<String> ids) => _setDeleted(ids, true);

  /// Macht ein Löschen rückgängig.
  Future<void> restoreItems(Iterable<String> ids) => _setDeleted(ids, false);

  /// Entfernt alle abgehakten Artikel der Liste und gibt deren IDs zurück
  /// (für „Rückgängig“).
  Future<List<String>> removeChecked(String listId) async {
    final clock = await this.clock();
    return transaction(() async {
      final ids =
          await (selectOnly(items)
                ..addColumns([items.id])
                ..where(
                  items.listId.equals(listId) &
                      items.checked.equals(true) &
                      items.deleted.equals(false),
                ))
              .map((row) => row.read(items.id)!)
              .get();
      await _setItemsDeleted(ids, true, clock);
      return ids;
    });
  }

  Future<void> _setDeleted(Iterable<String> ids, bool deleted) async {
    final clock = await this.clock();
    await transaction(() => _setItemsDeleted(ids, deleted, clock));
  }

  Future<void> _setItemsDeleted(
    Iterable<String> ids,
    bool deleted,
    HlcClock clock,
  ) async {
    final now = _now();
    for (final id in ids) {
      await (update(items)..where((i) => i.id.equals(id))).write(
        ItemsCompanion(
          deleted: Value(deleted),
          deletedUpdatedAt: Value(now),
          deletedHlc: Value(clock.now().toString()),
        ),
      );
      await _enqueue(SyncEntity.item, id, SyncField.deleted);
    }
  }

  // ---------------------------------------------------------- Externe Apps

  /// Setzt einen Artikel aus dem Briefkasten auf seine Liste. `false`, wenn
  /// die Liste in [household] nicht (mehr) existiert. Eine doppelte
  /// Abholung legt keinen zweiten Eintrag an (die ID kommt vom Server).
  Future<bool> insertApiItem(ApiItem item, String household) async {
    final hlc = await _tick();
    return transaction(() async {
      final list =
          await (select(shoppingLists)..where(
                (l) =>
                    l.id.equals(item.listId) &
                    l.household.equals(household) &
                    l.deleted.equals(false),
              ))
              .getSingleOrNull();
      if (list == null) return false;
      final existing = await (select(
        items,
      )..where((i) => i.id.equals(item.id))).getSingleOrNull();
      if (existing != null) return true;
      await into(items).insert(
        ItemsCompanion.insert(
          id: Value(item.id),
          listId: item.listId,
          name: item.name,
          quantity: Value(item.quantity),
          // Unbekannte Codes bleiben erhalten, wie beim Abgleich.
          unitCode: Value(item.unit),
          requestedBy: Value(item.from),
          apiKeyId: Value(item.keyId),
          createdAt: Value(item.createdAt),
          contentHlc: Value(hlc),
        ),
      );
      await _enqueue(SyncEntity.item, item.id, SyncField.content);
      return true;
    });
  }

  /// API-Artikel des Haushalts, deren Status sich seit der letzten Meldung
  /// geändert hat. Abgehakt gilt als gekauft, auch wenn der Artikel danach
  /// entfernt wurde.
  Future<List<ApiReport>> dueApiReports(String household) async {
    final rows = await customSelect(
      'SELECT i.id, i.checked, i.deleted, i.content_hlc, i.checked_hlc, '
      'i.deleted_hlc, r.status AS reported FROM items i '
      'JOIN shopping_lists l ON l.id = i.list_id '
      'LEFT JOIN api_reports r ON r.item_id = i.id '
      "WHERE l.household = ? AND i.api_key_id IS NOT NULL AND i.content_hlc <> ''",
      variables: [Variable(household)],
      readsFrom: {items, shoppingLists, apiReports},
    ).get();
    final due = <ApiReport>[];
    for (final row in rows) {
      final status = row.read<bool>('checked')
          ? ApiProtocol.statusBought
          : row.read<bool>('deleted')
          ? ApiProtocol.statusDeleted
          : ApiProtocol.statusOpen;
      if (status == row.read<String?>('reported')) continue;
      final at = [
        row.read<String>('content_hlc'),
        row.read<String>('checked_hlc'),
        row.read<String>('deleted_hlc'),
      ].map(Hlc.tryParse).whereType<Hlc>().fold(0, (m, h) => max(m, h.millis));
      due.add(
        ApiReport(itemId: row.read<String>('id'), status: status, at: at),
      );
    }
    return due;
  }

  Future<void> markApiReported(List<ApiReport> reports) =>
      batch((b) => b.insertAllOnConflictUpdate(apiReports, reports));
}
