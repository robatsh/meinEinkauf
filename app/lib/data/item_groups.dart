import 'database.dart';
import 'item_input.dart';
import 'units.dart';

/// Gleiche Artikel, in der Anzeige zu einer Zeile zusammengefasst.
///
/// Jeder Wunsch bleibt ein eigener Eintrag (eigener Abgleich, eigene
/// Rückmeldung an fremde Apps); zusammengefasst wird nur beim Anzeigen:
/// „Schokolade 2“, darunter „Arthur 1 · Oma 1“.
class ItemGroup {
  ItemGroup(this.items) : assert(items.isNotEmpty);

  final List<Item> items;

  Item get first => items.first;
  String get name => first.name;
  bool get checked => items.every((i) => i.checked);
  List<String> get ids => [for (final i in items) i.id];

  /// Summe der Mengen; umrechenbare Einheiten (g/kg, ml/l) werden addiert,
  /// sonst „1 Tafel + 100 g“.
  String get amount => sumAmounts(items);

  /// Wer was wünscht; `null`, wenn es nichts zu erklären gibt.
  ///
  /// Mehrere Wünsche derselben Person werden addiert („Arthur 2×“); bei
  /// vielen Personen stehen die ersten [maxPeople] da, dann „+ n weitere“.
  String? get breakdown {
    if (items.length == 1) {
      final from = first.requestedBy;
      return from == null ? null : 'von $from';
    }
    // Wünsche nach Person; eigene Einträge ohne Namen bleiben einzeln.
    final byPerson = <Object, List<Item>>{};
    for (final item in items) {
      byPerson.putIfAbsent(item.requestedBy ?? Object(), () => []).add(item);
    }
    final parts = [
      for (final MapEntry(key: from, value: wishes) in byPerson.entries)
        [
          if (from is String) from,
          switch (wishes) {
            [final one] => formatAmount(one.quantity, one.unit),
            _ when sumAmounts(wishes).isEmpty => '${wishes.length}×',
            _ => sumAmounts(wishes),
          },
        ].where((part) => part.isNotEmpty).join(' '),
    ].where((part) => part.isNotEmpty).toList();
    if (parts.length <= maxPeople) return parts.join(' · ');
    final rest = parts.length - (maxPeople - 1);
    return '${parts.take(maxPeople - 1).join(' · ')} + $rest weitere';
  }

  static const maxPeople = 4;

  /// Wer eingetragen und wer abgehakt hat, z. B. „von Anna · abgehakt von
  /// dir“; `null`, wenn nichts bekannt ist. [me] ist das eigene Konto.
  /// Nur der aktuelle Stand, keine Historie.
  String? authors(String? me) {
    String name(String email) => email == me ? 'dir' : personName(email);
    final added = {
      for (final item in items)
        if (item.addedBy != null) name(item.addedBy!),
    };
    final checkedBy = {
      for (final item in items)
        if (item.checked && item.checkedBy != null) name(item.checkedBy!),
    };
    final parts = [
      if (added.isNotEmpty) 'von ${added.join(', ')}',
      if (checkedBy.isNotEmpty) 'abgehakt von ${checkedBy.join(', ')}',
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }
}

/// Einstellung je Gerät: Namen an Artikeln zeigen (`'0'` = aus).
const showAuthorsKey = 'ui.show_authors';

/// Anzeigename aus einer E-Mail-Adresse: „anna.mueller@…“ → „Anna“.
String personName(String email) {
  final local = email.split('@').first;
  final first = local
      .split(RegExp(r'[._+\-]'))
      .firstWhere((part) => part.isNotEmpty, orElse: () => local);
  if (first.isEmpty) return email;
  return first[0].toUpperCase() + first.substring(1);
}

/// Fasst Artikel mit gleichem Namen (ohne Groß-/Kleinschreibung) zusammen;
/// Reihenfolge nach dem ersten Vorkommen.
List<ItemGroup> groupItems(Iterable<Item> items) {
  final groups = <String, List<Item>>{};
  for (final item in items) {
    groups.putIfAbsent(item.name.trim().toLowerCase(), () => []).add(item);
  }
  return [for (final group in groups.values) ItemGroup(group)];
}

/// Addiert Mengen je Einheit; Gewichte und Volumen über ihre Basiseinheit.
String sumAmounts(List<Item> items) {
  final mass = <double>[];
  final volume = <double>[];
  final counts = <String, double>{}; // Code ('' = ohne Einheit) → Summe
  final labelOnly = <String>{}; // Einheit ohne Menge, z. B. „Bund“
  for (final item in items) {
    final unit = item.unit;
    final quantity = item.quantity;
    final factor = unit?.factor;
    if (quantity == null) {
      if (unit != null) labelOnly.add(unit.label);
      continue;
    }
    if (factor != null && unit!.dimension == Dimension.mass) {
      mass.add(quantity * factor);
    } else if (factor != null && unit!.dimension == Dimension.volume) {
      volume.add(quantity * factor);
    } else {
      final code = unit?.code ?? item.unitCode ?? '';
      counts[code] = (counts[code] ?? 0) + quantity;
    }
  }
  String scaled(double base, Unit small, Unit large) => base >= 1000
      ? formatAmount(base / 1000, large)
      : formatAmount(base, small);
  final parts = <String>[
    for (final e in counts.entries)
      [
        formatNumber(e.value),
        if (e.key.isNotEmpty) Unit.fromCode(e.key)?.label ?? e.key,
      ].join(' '),
    if (mass.isNotEmpty)
      scaled(mass.reduce((a, b) => a + b), Unit.gram, Unit.kilogram),
    if (volume.isNotEmpty)
      scaled(volume.reduce((a, b) => a + b), Unit.milliliter, Unit.liter),
    for (final label in labelOnly)
      if (!counts.keys.any((code) => Unit.fromCode(code)?.label == label))
        label,
  ];
  return parts.join(' + ');
}
