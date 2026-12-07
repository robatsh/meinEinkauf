import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mein_einkauf/data/database.dart';
import 'package:mein_einkauf/data/units.dart';
import 'package:mein_einkauf/sync/sync_store.dart';
import 'package:mein_einkauf_shared/mein_einkauf_shared.dart';

void main() {
  late AppDatabase db;

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  test('newId erzeugt UUID v4', () {
    final id = newId();
    expect(
      id,
      matches(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ),
      ),
    );
    expect(newId(), isNot(id));
  });

  test(
    'Abgewiesener Zukunftswert wird für den nächsten Abgleich korrigiert',
    () async {
      final id = await db.createList('Familie');
      final future = Hlc.fromDateTime(
        DateTime.now().add(const Duration(days: 1)),
        'test',
      ).toString();
      await db.customStatement(
        'UPDATE shopping_lists SET content_hlc = ? WHERE id = ?',
        [future, id],
      );
      final sent = [
        SyncChange(
          entity: SyncEntity.list,
          id: id,
          field: SyncField.content,
          hlc: future,
          data: 'test',
        ),
      ];
      expect(await db.repairRejectedTimestamps(sent), isTrue);
      final list = await db.select(db.shoppingLists).getSingle();
      expect(list.name, 'Familie');
      expect(
        Hlc.parse(list.contentHlc).isTooFarAheadOf(DateTime.now()),
        isFalse,
      );
      expect(await db.repairRejectedTimestamps(sent), isFalse);
    },
  );

  test('Listenübersicht zählt offene und alle Artikel', () async {
    final id = await db.createList('Wocheneinkauf');
    await db.addItem(id, 'Milch');
    await db.addItem(id, 'Mehl', quantity: 2, unit: Unit.kilogram);
    final items = await db.watchItems(id).first;
    await db.setChecked(items.first.id, true);

    final summaries = await db.watchListSummaries().first;
    expect(summaries, hasLength(1));
    expect(summaries.single.list.name, 'Wocheneinkauf');
    expect(summaries.single.openCount, 1);
    expect(summaries.single.totalCount, 2);
  });

  test('Abgehakte stehen hinten', () async {
    final id = await db.createList('L');
    await db.addItem(id, 'A');
    await db.addItem(id, 'B');
    var items = await db.watchItems(id).first;
    await db.setChecked(items.firstWhere((i) => i.name == 'A').id, true);
    items = await db.watchItems(id).first;
    expect(items.map((i) => i.name), ['B', 'A']);
  });

  test('Abgehakte entfernen und rückgängig machen', () async {
    final id = await db.createList('L');
    await db.addItem(id, 'A');
    await db.addItem(id, 'B');
    final a = (await db.watchItems(id).first).firstWhere((i) => i.name == 'A');
    await db.setChecked(a.id, true);

    final removed = await db.removeChecked(id);
    expect(removed, [a.id]);
    expect((await db.watchItems(id).first).map((i) => i.name), ['B']);

    await db.restoreItems(removed);
    expect((await db.watchItems(id).first).map((i) => i.name), ['B', 'A']);
  });

  test('Liste löschen markiert nur und blendet sie aus', () async {
    final id = await db.createList('Weg');
    await db.addItem(id, 'A');
    await db.deleteList(id);

    expect(await db.watchListSummaries().first, isEmpty);
    expect(await db.watchList(id).first, isNull);
    // Datensätze bleiben für die spätere Synchronisierung erhalten
    final raw = await db.select(db.items).get();
    expect(raw.single.deleted, isTrue);
  });

  test('Einheit wird als Katalog-Code gespeichert', () async {
    final id = await db.createList('L');
    await db.addItem(id, 'Wasser', quantity: 6, unit: Unit.bottle);
    final item = (await db.watchItems(id).first).single;
    expect(item.unitCode, 'bottle');
    expect(item.unit, Unit.bottle);

    await db.updateItem(item.id, name: ' Sprudel ', quantity: 2, unit: null);
    final updated = (await db.watchItems(id).first).single;
    expect(updated.name, 'Sprudel');
    expect(updated.quantity, 2);
    expect(updated.unitCode, isNull);
  });

  test(
    'Unbekannter Einheiten-Code (neuere App-Version) bleibt erhalten',
    () async {
      final id = await db.createList('L');
      await db.addItem(id, 'Kekse');
      await db.customStatement("UPDATE items SET unit = 'future_unit'");
      final item = (await db.watchItems(id).first).single;
      expect(item.unitCode, 'future_unit');
      expect(item.unit, isNull);
    },
  );

  test('Abhaken, Inhalt und Löschen haben eigene Zeitstempel', () async {
    final id = await db.createList('L');
    await db.addItem(id, 'Mehl');
    final before = (await db.watchItems(id).first).single;

    // Zeitstempel haben Millisekunden-Auflösung.
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await db.setChecked(before.id, true);
    final checked = (await db.select(db.items).get()).single;
    expect(checked.checkedUpdatedAt.isAfter(before.checkedUpdatedAt), isTrue);
    expect(checked.updatedAt, before.updatedAt, reason: 'Inhalt unverändert');
    expect(checked.deletedUpdatedAt, before.deletedUpdatedAt);

    await Future<void>.delayed(const Duration(milliseconds: 5));
    await db.updateItem(
      before.id,
      name: 'Mehl',
      quantity: 1,
      unit: Unit.kilogram,
    );
    final edited = (await db.select(db.items).get()).single;
    expect(edited.updatedAt.isAfter(before.updatedAt), isTrue);
    expect(edited.checkedUpdatedAt, checked.checkedUpdatedAt);
    expect(edited.checked, isTrue, reason: 'Bearbeiten lässt Haken stehen');

    await Future<void>.delayed(const Duration(milliseconds: 5));
    await db.deleteItems([before.id]);
    final deleted = (await db.select(db.items).get()).single;
    expect(deleted.deletedUpdatedAt.isAfter(before.deletedUpdatedAt), isTrue);
    expect(deleted.updatedAt, edited.updatedAt);
  });

  test('Lokale Liste in einen Haushalt verschieben', () async {
    final id = await db.createList('Privat');
    await db.addItem(id, 'Brot');
    expect(await db.select(db.syncOutbox).get(), isEmpty);
    expect(await db.moveList(id, 'h1'), id);
    final list = await (db.select(
      db.shoppingLists,
    )..where((l) => l.id.equals(id))).getSingle();
    expect(list.household, 'h1');
    final outbox = await db.select(db.syncOutbox).get();
    expect(outbox.map((o) => o.entity).toSet(), {'list', 'item'});
  });

  test('Geteilte Liste in anderen Haushalt verschieben', () async {
    final id = await db.createList('Wocheneinkauf', household: 'h1');
    await db.addItem(id, 'Milch', quantity: 2, unit: Unit.liter);
    await db.addItem(id, 'Brot');
    final brot = (await db.watchItems(id).first).last;
    await db.setChecked(brot.id, true);
    await db.delete(db.syncOutbox).go();

    final moved = await db.moveList(id, 'h2');
    expect(moved, isNot(id));
    final items = await db.watchItems(moved).first;
    expect(items.map((i) => i.name), ['Milch', 'Brot']);
    expect(items.first.quantity, 2);
    expect(items.last.checked, isTrue);
    // Im alten Haushalt gelöscht, damit die anderen sie nicht behalten.
    final old = await (db.select(
      db.shoppingLists,
    )..where((l) => l.id.equals(id))).getSingle();
    expect(old.deleted, isTrue);
    final newList = await (db.select(
      db.shoppingLists,
    )..where((l) => l.id.equals(moved))).getSingle();
    expect(newList.household, 'h2');
    final outbox = await db.select(db.syncOutbox).get();
    expect(
      outbox.where((o) => o.recordId == id).map((o) => o.field),
      contains('deleted'),
    );
    expect(outbox.where((o) => o.recordId == moved), isNotEmpty);
  });
}
