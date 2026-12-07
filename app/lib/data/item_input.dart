import 'units.dart';

/// Ergebnis der Schnelleingabe, z. B. „2 kg Mehl“.
class ParsedItem {
  const ParsedItem(this.name, {this.quantity, this.unit});

  final String name;
  final double? quantity;
  final Unit? unit;

  @override
  bool operator ==(Object other) =>
      other is ParsedItem &&
      other.name == name &&
      other.quantity == quantity &&
      other.unit == unit;

  @override
  int get hashCode => Object.hash(name, quantity, unit);

  @override
  String toString() => 'ParsedItem($name, $quantity, $unit)';
}

final _unitPattern = Unit.allAliases.map(RegExp.escape).join('|');

const _number = r'(\d+(?:[.,]\d+)?)';

// „2 kg Mehl“, „500g Hack“, „3x Milch“, „3 Eier“
final _leading = RegExp(
  '^$_number\\s*(?:(?:x|×)|($_unitPattern))?\\s+(.+)\$',
  caseSensitive: false,
);

// „Mehl 2 kg“, „Hack 500g“, „Milch 3x“ (nur mit Einheit oder x, damit
// z. B. „Mehl Type 405“ ein Name bleibt)
final _trailing = RegExp(
  '^(.+?)\\s+$_number\\s*(?:(x|×)|($_unitPattern))\$',
  caseSensitive: false,
);

/// Zerlegt eine Eingabe wie „2 kg Mehl“ in Name, Menge und Einheit.
///
/// Komfort für das Artikelfeld: Wer Menge und Einheit gleich mit eintippt,
/// bekommt sie trotzdem in die eigenen Felder.
ParsedItem parseItemInput(String input) {
  final text = input.trim().replaceAll(RegExp(r'\s+'), ' ');

  final lead = _leading.firstMatch(text);
  if (lead != null) {
    return ParsedItem(
      lead.group(3)!,
      quantity: parseQuantity(lead.group(1)),
      unit: _unit(lead.group(2)),
    );
  }

  final trail = _trailing.firstMatch(text);
  if (trail != null) {
    return ParsedItem(
      trail.group(1)!,
      quantity: parseQuantity(trail.group(2)),
      unit: _unit(trail.group(4)),
    );
  }

  return ParsedItem(text);
}

Unit? _unit(String? text) => text == null ? null : Unit.fromAlias(text);

/// Liest eine Menge mit Komma oder Punkt; leer oder ungültig → `null`.
double? parseQuantity(String? value) {
  if (value == null) return null;
  final parsed = double.tryParse(value.trim().replaceAll(',', '.'));
  return (parsed == null || parsed <= 0) ? null : parsed;
}

/// „1,5“ statt „1.5“, „2“ statt „2.0“.
String formatNumber(double value) {
  if (value == value.roundToDouble()) return value.toInt().toString();
  return value
      .toStringAsFixed(3)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceAll('.', ',');
}

/// „2 kg“, „3“, „Bund“ oder leer.
String formatAmount(double? quantity, Unit? unit) {
  return [
    if (quantity != null) formatNumber(quantity),
    if (unit != null) unit.label,
  ].join(' ');
}
