import 'database.dart';

/// Rückblick auf einen Zeitraum: wie oft eingekauft, was am häufigsten,
/// was doppelt. Bewusst ohne Personen – es geht ums Sparen, nicht darum,
/// wer was kauft.
class Review {
  Review._({
    required this.trips,
    required this.items,
    required this.top,
    required this.duplicates,
    required this.previousTrips,
    required this.previousItems,
  });

  /// Wertet [purchases] (aufsteigend nach Zeit) für [from] bis [to] aus;
  /// Käufe ab [previousFrom] bis [from] dienen zum Vergleich (Standard:
  /// gleich langer Zeitraum davor).
  factory Review.compute(
    List<Purchase> purchases, {
    required DateTime from,
    required DateTime to,
    DateTime? previousFrom,
  }) {
    previousFrom ??= from.subtract(to.difference(from));
    bool within(Purchase p, DateTime start, DateTime end) {
      final at = DateTime.fromMillisecondsSinceEpoch(p.at, isUtc: true);
      return !at.isBefore(start) && at.isBefore(end);
    }

    final current = [
      for (final p in purchases)
        if (within(p, from, to)) p,
    ];
    final previous = [
      for (final p in purchases)
        if (within(p, previousFrom, from)) p,
    ];

    final counts = <String, ({String name, int count})>{};
    for (final p in current) {
      final key = _key(p.name);
      final known = counts[key];
      counts[key] = (
        name: known?.name ?? p.name,
        count: (known?.count ?? 0) + 1,
      );
    }
    final top = counts.values.where((c) => c.count > 1).toList()
      ..sort((a, b) => b.count.compareTo(a.count));

    // Doppelt: derselbe Artikel bei zwei verschiedenen Einkäufen innerhalb
    // von [duplicateWindow] – typisch, wenn zwei Leute getrennt einkaufen.
    final tripOf = _tripIndex(current);
    final duplicates = <String, String>{};
    final lastSeen = <String, Purchase>{};
    for (final p in current) {
      final key = _key(p.name);
      final before = lastSeen[key];
      if (before != null &&
          tripOf[before] != tripOf[p] &&
          p.at - before.at <= duplicateWindow.inMilliseconds) {
        duplicates[key] = p.name;
      }
      lastSeen[key] = p;
    }

    return Review._(
      trips: _tripCount(current),
      items: current.length,
      top: top.take(5).toList(),
      duplicates: duplicates.values.toList(),
      previousTrips: _tripCount(previous),
      previousItems: previous.length,
    );
  }

  /// Käufe mit weniger Abstand gehören zum selben Einkauf.
  static const tripGap = Duration(hours: 2);

  /// Zweimal gekauft innerhalb dieser Zeit gilt als doppelt.
  static const duplicateWindow = Duration(days: 3);

  final int trips;
  final int items;
  final List<({String name, int count})> top;
  final List<String> duplicates;
  final int previousTrips;
  final int previousItems;

  bool get isEmpty => items == 0;

  static String _key(String name) => name.trim().toLowerCase();

  static Map<Purchase, int> _tripIndex(List<Purchase> purchases) {
    final result = <Purchase, int>{};
    var trip = 0;
    Purchase? last;
    for (final p in purchases) {
      if (last != null && p.at - last.at > tripGap.inMilliseconds) trip++;
      result[p] = trip;
      last = p;
    }
    return result;
  }

  static int _tripCount(List<Purchase> purchases) =>
      purchases.isEmpty ? 0 : _tripIndex(purchases).values.last + 1;
}
