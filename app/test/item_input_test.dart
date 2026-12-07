import 'package:flutter_test/flutter_test.dart';
import 'package:mein_einkauf/data/item_input.dart';
import 'package:mein_einkauf/data/units.dart';

void main() {
  group('parseItemInput', () {
    final cases = {
      'Milch': ParsedItem('Milch'),
      '  Milch  ': ParsedItem('Milch'),
      '2 kg Mehl': ParsedItem('Mehl', quantity: 2, unit: Unit.kilogram),
      '500g Hackfleisch': ParsedItem(
        'Hackfleisch',
        quantity: 500,
        unit: Unit.gram,
      ),
      '1,5 l Milch': ParsedItem('Milch', quantity: 1.5, unit: Unit.liter),
      '6 Eier': ParsedItem('Eier', quantity: 6),
      '3x Joghurt': ParsedItem('Joghurt', quantity: 3),
      '3 x Joghurt': ParsedItem('Joghurt', quantity: 3),
      '2 Flaschen Wasser': ParsedItem('Wasser', quantity: 2, unit: Unit.bottle),
      '1 Stück Butter': ParsedItem('Butter', quantity: 1, unit: Unit.piece),
      'Hack 500g': ParsedItem('Hack', quantity: 500, unit: Unit.gram),
      'Milch 2x': ParsedItem('Milch', quantity: 2),
      // Kein Einheiten-Fehlgriff bei Wörtern, die mit einer Einheit beginnen
      '2 Lauch': ParsedItem('Lauch', quantity: 2),
      '4 Gurken': ParsedItem('Gurken', quantity: 4),
      // Zahlen im Namen bleiben erhalten
      'Mehl Type 405': ParsedItem('Mehl Type 405'),
      '7up': ParsedItem('7up'),
    };
    cases.forEach((input, expected) {
      test('„$input“', () => expect(parseItemInput(input), expected));
    });
  });

  test('formatAmount', () {
    expect(formatAmount(2, Unit.kilogram), '2 kg');
    expect(formatAmount(1.5, null), '1,5');
    expect(formatAmount(null, Unit.bunch), 'Bund');
    expect(formatAmount(null, null), '');
  });

  test('parseQuantity', () {
    expect(parseQuantity('1,25'), 1.25);
    expect(parseQuantity(''), isNull);
    expect(parseQuantity('abc'), isNull);
    expect(parseQuantity('0'), isNull);
  });
}
