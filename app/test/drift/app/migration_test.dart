// dart format width=80
// ignore_for_file: unused_local_variable, unused_import
import 'package:drift/drift.dart';
import 'package:drift_dev/api/migrations_native.dart';
import 'package:mein_einkauf/data/database.dart';
import 'package:flutter_test/flutter_test.dart';

import 'generated/schema.dart';

import 'generated/schema_v1.dart' as v1;
import 'generated/schema_v2.dart' as v2;
import 'generated/schema_v3.dart' as v3;
import 'generated/schema_v4.dart' as v4;
import 'generated/schema_v5.dart' as v5;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late SchemaVerifier verifier;

  setUpAll(() {
    verifier = SchemaVerifier(GeneratedHelper());
  });

  group('simple database migrations', () {
    // These simple tests verify all possible schema updates with a simple (no
    // data) migration. This is a quick way to ensure that written database
    // migrations properly alter the schema.
    const versions = GeneratedHelper.versions;
    for (final (i, fromVersion) in versions.indexed) {
      group('from $fromVersion', () {
        for (final toVersion in versions.skip(i + 1)) {
          test('to $toVersion', () async {
            final schema = await verifier.schemaAt(fromVersion);
            final db = AppDatabase(schema.newConnection());
            await verifier.migrateAndValidate(db, toVersion);
            await db.close();
          });
        }
      });
    }
  });

  test(
    'v1 → v2: Zeitstempel übernommen, Einheiten auf Codes abgebildet',
    () async {
      const t0 = '2026-12-01T10:00:00.000Z';
      const t1 = '2026-12-02T11:30:00.000Z';
      const listId = '11111111-1111-4111-8111-111111111111';

      final oldShoppingListsData = <v1.ShoppingListsData>[
        v1.ShoppingListsData(
          id: listId,
          name: 'Wocheneinkauf',
          createdAt: t0,
          updatedAt: t1,
          deleted: 0,
        ),
      ];
      final expectedNewShoppingListsData = <v2.ShoppingListsData>[
        v2.ShoppingListsData(
          id: listId,
          name: 'Wocheneinkauf',
          createdAt: t0,
          updatedAt: t1,
          deleted: 0,
          deletedUpdatedAt: t1,
        ),
      ];

      v1.ItemsData oldItem(
        String id,
        String name,
        String? unit, {
        int checked = 0,
        int deleted = 0,
      }) => v1.ItemsData(
        id: id,
        listId: listId,
        name: name,
        quantity: 2,
        unit: unit,
        checked: checked,
        createdAt: t0,
        updatedAt: t1,
        deleted: deleted,
      );
      v2.ItemsData newItem(
        String id,
        String name,
        String? unit, {
        int checked = 0,
        int deleted = 0,
      }) => v2.ItemsData(
        id: id,
        listId: listId,
        name: name,
        quantity: 2,
        unit: unit,
        checked: checked,
        createdAt: t0,
        updatedAt: t1,
        checkedUpdatedAt: t1,
        deleted: deleted,
        deletedUpdatedAt: t1,
      );

      final oldItemsData = <v1.ItemsData>[
        oldItem('a', 'Mehl', 'kg'),
        oldItem('b', 'Wasser', 'Flaschen', checked: 1),
        oldItem('c', 'Butter', 'Stk', deleted: 1),
        oldItem('d', 'Kekse', 'Riegel'), // Freitext ohne Katalog-Entsprechung
        oldItem('e', 'Milch', null),
      ];
      final expectedNewItemsData = <v2.ItemsData>[
        newItem('a', 'Mehl', 'kg'),
        newItem('b', 'Wasser', 'bottle', checked: 1),
        newItem('c', 'Butter', 'pc', deleted: 1),
        newItem('d', 'Kekse', null),
        newItem('e', 'Milch', null),
      ];

      await verifier.testWithDataIntegrity(
        oldVersion: 1,
        newVersion: 2,
        createOld: v1.DatabaseAtV1.new,
        createNew: v2.DatabaseAtV2.new,
        openTestedDatabase: AppDatabase.new,
        createItems: (batch, oldDb) {
          batch.insertAll(oldDb.shoppingLists, oldShoppingListsData);
          batch.insertAll(oldDb.items, oldItemsData);
        },
        validateItems: (newDb) async {
          expect(
            expectedNewShoppingListsData,
            await newDb.select(newDb.shoppingLists).get(),
          );
          expect(expectedNewItemsData, await newDb.select(newDb.items).get());
        },
      );
    },
  );

  test(
    'v2 → v3: HLC aus bisherigen Zeitstempeln, Gerätekennung angelegt',
    () async {
      const t0 = '2026-12-01T10:00:00.000Z';
      const t1 = '2026-12-02T11:30:00.000Z';
      const t2 = '2026-12-03T08:15:00.000Z';
      const listId = '11111111-1111-4111-8111-111111111111';
      final ms1 = DateTime.parse(t1).millisecondsSinceEpoch;
      final ms2 = DateTime.parse(t2).millisecondsSinceEpoch;

      await verifier.testWithDataIntegrity(
        oldVersion: 2,
        newVersion: 3,
        createOld: v2.DatabaseAtV2.new,
        createNew: v3.DatabaseAtV3.new,
        openTestedDatabase: AppDatabase.new,
        createItems: (batch, oldDb) {
          batch.insert(
            oldDb.shoppingLists,
            v2.ShoppingListsData(
              id: listId,
              name: 'Wocheneinkauf',
              createdAt: t0,
              updatedAt: t1,
              deleted: 0,
              deletedUpdatedAt: t0,
            ),
          );
          batch.insert(
            oldDb.items,
            v2.ItemsData(
              id: 'a',
              listId: listId,
              name: 'Mehl',
              quantity: 2,
              unit: 'kg',
              checked: 1,
              createdAt: t0,
              updatedAt: t1,
              checkedUpdatedAt: t2,
              deleted: 0,
              deletedUpdatedAt: t0,
            ),
          );
        },
        validateItems: (newDb) async {
          final node = (await newDb.select(newDb.settings).getSingle()).value;
          expect(node, hasLength(16));
          String hlc(int ms) => '${ms.toString().padLeft(16, '0')}-0000-$node';
          final list = await newDb.select(newDb.shoppingLists).getSingle();
          expect(list.name, 'Wocheneinkauf');
          expect(list.contentHlc, hlc(ms1));
          final item = await newDb.select(newDb.items).getSingle();
          expect(item.unit, 'kg');
          expect(item.contentHlc, hlc(ms1));
          expect(item.checkedHlc, hlc(ms2));
          expect(await newDb.select(newDb.syncOutbox).get(), isEmpty);
        },
      );
    },
  );

  group('v3 → v4: Listen bekommen ihren Haushalt', () {
    const t0 = '2026-12-01T10:00:00.000Z';
    const listId = '22222222-2222-4222-8222-222222222222';

    Future<void> migrate({
      required bool connected,
      required Future<void> Function(v4.DatabaseAtV4) validate,
    }) => verifier.testWithDataIntegrity(
      oldVersion: 3,
      newVersion: 4,
      createOld: v3.DatabaseAtV3.new,
      createNew: v4.DatabaseAtV4.new,
      openTestedDatabase: AppDatabase.new,
      createItems: (batch, oldDb) {
        batch.insert(
          oldDb.shoppingLists,
          v3.ShoppingListsData(
            id: listId,
            name: 'Wocheneinkauf',
            createdAt: t0,
            updatedAt: t0,
            deleted: 0,
            deletedUpdatedAt: t0,
            contentHlc: '0000001764583200000-0000-abc',
            deletedHlc: '',
          ),
        );
        batch.insert(
          oldDb.syncOutbox,
          v3.SyncOutboxData(entity: 'list', recordId: listId, field: 'content'),
        );
        if (connected) {
          batch.insert(
            oldDb.settings,
            v3.SettingsData(key: 'sync.household', value: 'HaushaltA'),
          );
        }
      },
      validateItems: validate,
    );

    test('verbundenes Gerät: alle Listen gehören zum Haushalt', () async {
      await migrate(
        connected: true,
        validate: (db) async {
          final list = await db.select(db.shoppingLists).getSingle();
          expect(list.household, 'HaushaltA');
          expect(await db.select(db.syncOutbox).get(), hasLength(1));
        },
      );
    });

    test('nicht verbunden: Listen bleiben lokal, Ausgang leer', () async {
      await migrate(
        connected: false,
        validate: (db) async {
          final list = await db.select(db.shoppingLists).getSingle();
          expect(list.household, equals(null));
          expect(await db.select(db.syncOutbox).get(), isEmpty);
        },
      );
    });
  });

  test('v4 → v5: Artikel bleiben erhalten, ohne Wunschname und API-Key', () {
    const t0 = '2026-12-01T10:00:00.000Z';
    const listId = '33333333-3333-4333-8333-333333333333';
    const itemId = '44444444-4444-4444-8444-444444444444';
    const hlc = '0000001764583200000-0000-abc';
    return verifier.testWithDataIntegrity(
      oldVersion: 4,
      newVersion: 5,
      createOld: v4.DatabaseAtV4.new,
      createNew: v5.DatabaseAtV5.new,
      openTestedDatabase: AppDatabase.new,
      createItems: (batch, oldDb) {
        batch.insert(
          oldDb.shoppingLists,
          v4.ShoppingListsData(
            id: listId,
            name: 'Wocheneinkauf',
            createdAt: t0,
            updatedAt: t0,
            deleted: 0,
            deletedUpdatedAt: t0,
            contentHlc: hlc,
            deletedHlc: '',
            household: 'HaushaltA',
          ),
        );
        batch.insert(
          oldDb.items,
          v4.ItemsData(
            id: itemId,
            listId: listId,
            name: 'Mehl',
            quantity: 2,
            unit: 'kg',
            checked: 0,
            createdAt: t0,
            updatedAt: t0,
            checkedUpdatedAt: t0,
            deleted: 0,
            deletedUpdatedAt: t0,
            contentHlc: hlc,
            checkedHlc: '',
            deletedHlc: '',
          ),
        );
      },
      validateItems: (db) async {
        final item = await db.select(db.items).getSingle();
        expect(item.name, 'Mehl');
        expect(item.quantity, 2);
        expect(item.requestedBy, equals(null));
        expect(item.apiKeyId, equals(null));
        expect(await db.select(db.apiReports).get(), isEmpty);
      },
    );
  });
}
