import 'dart:async';
import 'dart:collection';

/// Begrenzt gleichzeitige Arbeit (z. B. Argon2) mit Warteschlange.
class Semaphore {
  Semaphore(this.max, this.timeout);

  final int max;
  final Duration timeout;
  int _active = 0;
  final _queue = Queue<Completer<bool>>();

  /// `false`, wenn innerhalb von [timeout] kein Platz frei wurde.
  Future<bool> acquire() async {
    if (_active < max) {
      _active++;
      return true;
    }
    final waiter = Completer<bool>();
    _queue.add(waiter);
    final timer = Timer(timeout, () {
      if (_queue.remove(waiter)) waiter.complete(false);
    });
    final acquired = await waiter.future;
    timer.cancel();
    return acquired;
  }

  void release() {
    if (_queue.isNotEmpty) {
      // Platz direkt an den nächsten Wartenden übergeben.
      _queue.removeFirst().complete(true);
    } else {
      _active--;
    }
  }
}

/// Gleitendes Zeitfenster pro Schlüssel (Client-IP).
class RateLimiter {
  RateLimiter(this.limit, {this.window = const Duration(minutes: 1)});

  final int limit;
  final Duration window;
  final _hits = <String, List<DateTime>>{};
  DateTime _lastSweep = DateTime.now();

  bool allow(String key) {
    final now = DateTime.now();
    final cutoff = now.subtract(window);
    if (now.difference(_lastSweep) > window) {
      // Veraltete Einträge entfernen, damit der Speicher nicht wächst.
      _hits.removeWhere((_, hits) => hits.last.isBefore(cutoff));
      _lastSweep = now;
    }
    final hits = _hits.putIfAbsent(key, () => [])
      ..removeWhere((hit) => hit.isBefore(cutoff));
    if (hits.length >= limit) return false;
    hits.add(now);
    return true;
  }
}
