import 'package:flutter_test/flutter_test.dart';
import 'package:mein_einkauf/data/database.dart';
import 'package:mein_einkauf/data/item_groups.dart';

Item item(
  String name, {
  double? quantity,
  String? unit,
  String? from,
  bool checked = false,
}) {
  final t = DateTime.utc(2026, 12, 4);
  return Item(
    id: newId(),
    listId: 'l',
    name: name,
    quantity: quantity,
    unitCode: unit,
    requestedBy: from,
    checked: checked,
    createdAt: t,
    updatedAt: t,
    checkedUpdatedAt: t,
    deleted: false,
    deletedUpdatedAt: t,
    contentHlc: 'h',
    checkedHlc: '',
    deletedHlc: '',
  );
}

void main() {
  test('Arthur und Oma wünschen beide Schokolade', () {
    final groups = groupItems([
      item('Schokolade', quantity: 1, from: 'Arthur'),
      item('Milch'),
      item('schokolade ', quantity: 1, from: 'Oma'),
    ]);
    expect(groups.map((g) => g.name), ['Schokolade', 'Milch']);
    final schoko = groups.first;
    expect(schoko.amount, '2');
    expect(schoko.breakdown, 'Arthur 1 · Oma 1');
    expect(schoko.ids, hasLength(2));
    expect(groups.last.breakdown, isNull);
  });

  test('einzelner Wunsch zeigt, von wem er kommt', () {
    expect(
      groupItems([item('Brot', from: 'Arthur')]).single.breakdown,
      'von Arthur',
    );
  });

  test('Mengen werden über die Einheit umgerechnet', () {
    String sum(List<Item> items) => groupItems(items).single.amount;
    expect(
      sum([
        item('Mehl', quantity: 500, unit: 'g'),
        item('Mehl', quantity: 0.7, unit: 'kg'),
      ]),
      '1,2 kg',
    );
    expect(
      sum([
        item('Milch', quantity: 1, unit: 'l'),
        item('Milch', quantity: 250, unit: 'ml'),
      ]),
      '1,25 l',
    );
    expect(
      sum([
        item('Schokolade', quantity: 1, unit: 'bar'),
        item('Schokolade', quantity: 100, unit: 'g'),
      ]),
      '1 Tafel + 100 g',
    );
    expect(
      sum([item('Petersilie', unit: 'bunch'), item('Petersilie')]),
      'Bund',
    );
  });

  test('Gruppe gilt erst als erledigt, wenn alles abgehakt ist', () {
    final group = groupItems([item('Eier', checked: true), item('Eier')])
        .single;
    expect(group.checked, isFalse);
  });

  test('dieselbe Person wird nur einmal genannt', () {
    final group = groupItems([
      item('Test', from: 'Arthur'),
      item('Test', from: 'Arthur'),
      item('Test', quantity: 2, from: 'Oma'),
      item('Test', quantity: 1, from: 'Oma'),
    ]).single;
    expect(group.breakdown, 'Arthur 2× · Oma 3');
  });

  test('eigene Einträge bleiben einzeln und behalten ihre Einheit', () {
    final group = groupItems([
      item('Hafer', quantity: 500, unit: 'g', from: 'Arthur'),
      item('Hafer', quantity: 0.5, unit: 'kg'),
      item('Hafer', quantity: 2, unit: 'l'),
    ]).single;
    expect(group.breakdown, 'Arthur 500 g · 0,5 kg · 2 l');
  });

  test('viele Wünsche werden gekürzt', () {
    final group = groupItems([
      for (var i = 1; i <= 20; i++)
        item('Tomaten', quantity: 1, from: 'Rezept $i'),
    ]).single;
    expect(group.amount, '20');
    expect(
      group.breakdown,
      'Rezept 1 1 · Rezept 2 1 · Rezept 3 1 + 17 weitere',
    );
  });
}
