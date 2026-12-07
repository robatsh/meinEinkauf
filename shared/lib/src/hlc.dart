/// Hybride logische Uhr (HLC).
///
/// Ein Zeitstempel besteht aus Wanduhr-Millisekunden (UTC), einem Zähler
/// und der Geräte-ID. Die Textform ist so gebaut, dass ein einfacher
/// Zeichenkettenvergleich die zeitliche Reihenfolge ergibt:
///
///     0001733250000000-0000-<geräte-id>
///
/// Falsch gehende Geräteuhren können damit keine Änderung „überholen“, die
/// das Gerät bereits gesehen hat; bei gleicher Zeit entscheidet der Zähler,
/// danach die Geräte-ID (deterministisch auf allen Geräten).
class Hlc implements Comparable<Hlc> {
  const Hlc(this.millis, this.counter, this.node)
    : assert(millis >= 0),
      assert(counter >= 0 && counter <= maxCounter);

  /// Kleinster Zeitstempel. Platzhalter verlieren damit gegen jede echte
  /// Änderung.
  static const zero = Hlc(0, 0, '');

  static const maxCounter = 0xFFFF;

  /// Erlaubte Abweichung einer fremden Uhr in die Zukunft.
  static const maxDrift = Duration(minutes: 5);

  bool isTooFarAheadOf(DateTime time) =>
      millis > time.millisecondsSinceEpoch + maxDrift.inMilliseconds;

  final int millis;
  final int counter;
  final String node;

  static final _pattern = RegExp(
    r'^(\d{16})-([0-9a-f]{4})-([A-Za-z0-9_-]{0,64})$',
  );

  static Hlc parse(String text) {
    final match = _pattern.firstMatch(text);
    if (match == null) throw FormatException('Ungültiger HLC', text);
    return Hlc(
      int.parse(match[1]!),
      int.parse(match[2]!, radix: 16),
      match[3]!,
    );
  }

  static Hlc? tryParse(String? text) {
    if (text == null) return null;
    try {
      return parse(text);
    } on FormatException {
      return null;
    }
  }

  static bool isValid(String text) => _pattern.hasMatch(text);

  /// Startwert aus einem bisherigen Zeitstempel (Datenübernahme).
  factory Hlc.fromDateTime(DateTime time, String node) =>
      Hlc(time.toUtc().millisecondsSinceEpoch, 0, node);

  DateTime get dateTime =>
      DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true);

  @override
  int compareTo(Hlc other) => toString().compareTo(other.toString());

  bool operator >(Hlc other) => compareTo(other) > 0;
  bool operator <(Hlc other) => compareTo(other) < 0;

  @override
  bool operator ==(Object other) =>
      other is Hlc &&
      other.millis == millis &&
      other.counter == counter &&
      other.node == node;

  @override
  int get hashCode => Object.hash(millis, counter, node);

  @override
  String toString() =>
      '${millis.toString().padLeft(16, '0')}-'
      '${counter.toRadixString(16).padLeft(4, '0')}-$node';
}

/// Erzeugt fortlaufende HLC-Zeitstempel für ein Gerät.
class HlcClock {
  HlcClock(this.node, {Hlc? last, DateTime Function()? wallClock})
    : _last = last ?? Hlc(0, 0, node),
      _wall = wallClock ?? DateTime.now;

  final String node;
  final DateTime Function() _wall;
  Hlc _last;

  Hlc get last => _last;

  /// Zeitstempel für eine lokale Änderung.
  Hlc now() {
    final wall = _wall().toUtc().millisecondsSinceEpoch;
    if (wall > _last.millis) {
      _last = Hlc(wall, 0, node);
    } else {
      _last = _increment(_last.millis, _last.counter);
    }
    return _last;
  }

  /// Fremden Zeitstempel einarbeiten, damit spätere lokale Änderungen
  /// danach einsortiert werden. Zeitstempel, die zu weit in der Zukunft
  /// liegen, werden ignoriert (sonst zöge eine kaputte Uhr alle mit).
  void receive(Hlc remote) {
    final wall = _wall().toUtc().millisecondsSinceEpoch;
    if (remote.millis > wall + Hlc.maxDrift.inMilliseconds) return;
    if (remote.millis > _last.millis ||
        (remote.millis == _last.millis && remote.counter > _last.counter)) {
      _last = Hlc(remote.millis, remote.counter, node);
    }
  }

  Hlc _increment(int millis, int counter) => counter < Hlc.maxCounter
      ? Hlc(millis, counter + 1, node)
      : Hlc(millis + 1, 0, node);
}
