import 'dart:math';

/// Einmaliger Code für die Ersteinrichtung: Solange es keinen Serveradmin
/// gibt, schreibt der Server ihn ins Log. Wer sich unter `/admin` anmeldet
/// und ihn eingibt, wird Admin – ohne Kommandozeile im Container.
///
/// Der Code liegt nur im Arbeitsspeicher; nach einem Neustart gibt es einen
/// neuen. 80 Bit Zufall (16 Zeichen Crockford-Base32), nach
/// [maxAttempts] falschen Eingaben wird er ersetzt.
class SetupCode {
  SetupCode({Random? random}) : _random = random ?? Random.secure();

  final Random _random;
  String? _code;
  int _failures = 0;

  /// Falsche Eingaben, bevor der Code ersetzt wird.
  static const maxAttempts = 10;

  static const _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

  /// Aktueller Code, `null` ohne laufende Ersteinrichtung.
  String? get current => _code;

  /// Erzeugt einen Code, falls noch keiner läuft. Liefert ihn nur, wenn er
  /// neu ist (zum Schreiben ins Log), sonst `null`.
  String? ensure() {
    if (_code != null) return null;
    _failures = 0;
    final chars = List.generate(
      16,
      (_) => _alphabet[_random.nextInt(_alphabet.length)],
    );
    return _code = [
      for (var i = 0; i < 16; i += 4) chars.sublist(i, i + 4).join(),
    ].join('-');
  }

  /// Beendet die Ersteinrichtung (es gibt jetzt einen Admin).
  void clear() {
    _code = null;
    _failures = 0;
  }

  /// Prüft [input]; Groß-/Kleinschreibung, Leerzeichen und Bindestriche
  /// sind egal, O/I/L zählen wie 0/1/1. Nach [maxAttempts] Fehlern wird
  /// der Code verworfen: [check] liefert dann [SetupCheck.replaced], und
  /// [ensure] erzeugt einen neuen.
  SetupCheck check(String input) {
    final code = _code;
    if (code == null) return SetupCheck.inactive;
    final given = normalize(input);
    final expected = normalize(code);
    var diff = given.length ^ expected.length;
    for (var i = 0; i < expected.length; i++) {
      diff |=
          expected.codeUnitAt(i) ^ (i < given.length ? given.codeUnitAt(i) : 0);
    }
    if (diff == 0) return SetupCheck.ok;
    if (++_failures >= maxAttempts) {
      _code = null;
      return SetupCheck.replaced;
    }
    return SetupCheck.wrong;
  }

  /// Schreibweise vereinheitlichen (Crockford: O → 0, I/L → 1).
  static String normalize(String input) => input
      .toUpperCase()
      .replaceAll(RegExp(r'[\s-]'), '')
      .replaceAll('O', '0')
      .replaceAll(RegExp('[IL]'), '1');
}

enum SetupCheck { ok, wrong, replaced, inactive }
