// „Von wem“ an Artikeln und der Rückblick (Einkaufsprotokoll).
import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mein_einkauf/data/database.dart';
import 'package:mein_einkauf/data/item_groups.dart';
import 'package:mein_einkauf/data/review.dart';
import 'package:mein_einkauf/sync/sync_store.dart';
import 'package:mein_einkauf_shared/mein_einkauf_shared.dart';

void main() {
  late AppDatabase db;

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<void> connect(String household, String email) =>
      db.setSetting('sync.h.$household', jsonEncode({'email': email}));

  Future<Item> only(String listId) async =>
      (await db.watchItems(listId).first).single;

  test('Haushaltslisten merken, wer eingetragen und abgehakt hat', () async {
    await connect('h1', 'anna.mueller@example.org');
    final shared = await db.createList('Familie', household: 'h1');
    final local = await db.createList('Nur hier');
    await db.addItem(shared, 'Milch');
    await db.addItem(local, 'Brot');
    var milk = await only(shared);
    expect(milk.addedBy, 'anna.mueller@example.org');
    expect((await only(local)).addedBy, isNull);

    await db.setChecked(milk.id, true);
    milk = await only(shared);
    expect(milk.checkedBy, 'anna.mueller@example.org');
    final record = await db.outgoing(
      OutboxEntry(entity: 'item', recordId: milk.id, field: 'checked'),
    );
    expect(record!.content['by'], 'anna.mueller@example.org');
    final content = await db.outgoing(
      OutboxEntry(entity: 'item', recordId: milk.id, field: 'content'),
    );
    expect(content!.content['by'], 'anna.mueller@example.org');

    // Bearbeiten ändert nicht, wer eingetragen hat.
    await db.updateItem(milk.id, name: 'Hafermilch', quantity: 2, unit: null);
    expect((await only(shared)).addedBy, 'anna.mueller@example.org');

    final group = groupItems([await only(shared)]).single;
    expect(
      group.authors('anna.mueller@example.org'),
      'von dir · abgehakt von dir',
    );
    expect(group.authors('ben@example.org'), 'von Anna · abgehakt von Anna');
  });

  test('Abgleich übernimmt „by“; ältere Versionen ohne bleiben ohne', () async {
    final hlc = Hlc.fromDateTime(DateTime.now(), 'remote').toString();
    SyncChange change(String id, String field) =>
        SyncChange(entity: 'item', id: id, field: field, hlc: hlc, data: 'x');
    await db.applySync(
      household: 'h1',
      incoming: [
        (
          change: change('i1', 'content'),
          content: {'list': 'l1', 'name': 'Eier', 'by': 'ben@example.org'},
        ),
        (
          change: change('i1', 'checked'),
          content: {'list': 'l1', 'checked': true, 'by': 'ben@example.org'},
        ),
        (
          change: change('i2', 'content'),
          content: {'list': 'l1', 'name': 'Butter'},
        ),
      ],
      sent: const [],
      cursor: 1,
      cursorKey: 'c',
    );
    final rows = await db.select(db.items).get();
    final eggs = rows.firstWhere((i) => i.id == 'i1');
    expect(eggs.addedBy, 'ben@example.org');
    expect(eggs.checkedBy, 'ben@example.org');
    expect(rows.firstWhere((i) => i.id == 'i2').addedBy, isNull);
    // Gekauft landet im Protokoll für den Rückblick, ohne Namen.
    final purchases = await db.purchasesSince(DateTime.utc(2000));
    expect(purchases.single.name, 'Eier');
  });

  test('Protokoll: Versehen zurücknehmen, Entfernen behält den Kauf', () async {
    final list = await db.createList('Wocheneinkauf');
    await db.addItem(list, 'Kaffee');
    final coffee = await only(list);
    await db.setChecked(coffee.id, true);
    await db.setChecked(coffee.id, false); // Versehen
    expect(await db.purchasesSince(DateTime.utc(2000)), isEmpty);
    await db.setChecked(coffee.id, true);
    await db.removeChecked(list);
    expect((await db.purchasesSince(DateTime.utc(2000))).single.name, 'Kaffee');
  });

  test('Rückblick zählt Einkäufe, Häufigstes und Doppeltes', () {
    var n = 0;
    Purchase buy(String name, DateTime at) =>
        Purchase(itemId: 'i${n++}', at: at.millisecondsSinceEpoch, name: name);
    final march = DateTime.utc(2026, 3);
    final purchases = [
      buy('Milch', DateTime.utc(2026, 2, 20, 10)),
      // Einkauf 1
      buy('Milch', DateTime.utc(2026, 3, 2, 10)),
      buy('Brot', DateTime.utc(2026, 3, 2, 10, 5)),
      // Einkauf 2, einen Tag später: Brot doppelt
      buy('brot', DateTime.utc(2026, 3, 3, 18)),
      // Einkauf 3
      buy('Milch', DateTime.utc(2026, 3, 20, 9)),
    ];
    final review = Review.compute(
      purchases,
      from: march,
      to: DateTime.utc(2026, 4),
      previousFrom: DateTime.utc(2026, 2),
    );
    expect(review.trips, 3);
    expect(review.items, 4);
    expect(review.top.first, (name: 'Milch', count: 2));
    expect(review.duplicates, ['brot']);
    expect(review.previousTrips, 1);
    expect(review.previousItems, 1);
  });

  test('Anzeigename aus der E-Mail', () {
    expect(personName('anna.mueller@example.org'), 'Anna');
    expect(personName('ben_1@example.org'), 'Ben');
    expect(personName('x@example.org'), 'X');
  });
}
