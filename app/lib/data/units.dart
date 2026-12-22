/// Messgröße einer Einheit – Grundlage für Umrechnung und Auswertung.
enum Dimension { mass, volume, count }

/// Fester Katalog der Einheiten.
///
/// Gespeichert (und später synchronisiert) wird nur [code]. Der Code ist
/// sprachneutral und darf sich nie ändern; die Anzeige ([label]) kann
/// später übersetzt werden, ohne Daten anzufassen. Neue Einheiten nur
/// hinzufügen, nie umbenennen oder entfernen.
enum Unit {
  piece('pc', 'Stk', Dimension.count, ['stk', 'stk.', 'stück']),
  gram('g', 'g', Dimension.mass, ['g', 'gramm'], factor: 1),
  kilogram('kg', 'kg', Dimension.mass, ['kg', 'kilo'], factor: 1000),
  milliliter('ml', 'ml', Dimension.volume, ['ml'], factor: 1),
  liter('l', 'l', Dimension.volume, ['l', 'liter'], factor: 1000),
  pack('pack', 'Packung', Dimension.count, [
    'pck',
    'pck.',
    'packung',
    'packungen',
    'pkg',
  ]),
  can('can', 'Dose', Dimension.count, ['dose', 'dosen']),
  bottle('bottle', 'Fl', Dimension.count, ['fl', 'fl.', 'flasche', 'flaschen']),
  jar('jar', 'Glas', Dimension.count, ['glas', 'gläser']),
  cup('cup', 'Becher', Dimension.count, ['becher']),
  bunch('bunch', 'Bund', Dimension.count, ['bund']),
  bag('bag', 'Beutel', Dimension.count, ['beutel', 'tüte', 'tüten']),
  net('net', 'Netz', Dimension.count, ['netz']),
  crate('crate', 'Kiste', Dimension.count, ['kiste', 'kisten']),
  bar('bar', 'Tafel', Dimension.count, ['tafel', 'tafeln']),
  roll('roll', 'Rolle', Dimension.count, ['rolle', 'rollen']);

  const Unit(
    this.code,
    this.label,
    this.dimension,
    this.aliases, {
    this.factor,
  });

  /// Gespeicherter, unveränderlicher Code.
  final String code;

  /// Deutsche Kurzanzeige.
  final String label;

  final Dimension dimension;

  /// Schreibweisen, die die Schnelleingabe erkennt (klein geschrieben).
  final List<String> aliases;

  /// Umrechnung in die Basiseinheit der [dimension] (g bzw. ml);
  /// `null` bei Zähleinheiten wie „Packung“.
  final double? factor;

  static final Map<String, Unit> _byCode = {for (final u in values) u.code: u};
  static final Map<String, Unit> _byAlias = {
    for (final u in values)
      for (final a in u.aliases) a: u,
  };

  /// `null` für leere oder unbekannte Codes (z. B. von einer neueren
  /// App-Version per Synchronisierung).
  static Unit? fromCode(String? code) => code == null ? null : _byCode[code];

  /// Erkennt eine eingetippte Einheit wie „Flaschen“ oder „KG“.
  static Unit? fromAlias(String text) => _byAlias[text.toLowerCase()];

  /// Alle Schreibweisen, längste zuerst (für reguläre Ausdrücke).
  static List<String> get allAliases =>
      _byAlias.keys.toList()..sort((a, b) => b.length.compareTo(a.length));
}
