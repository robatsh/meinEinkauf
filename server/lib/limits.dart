import 'dart:async';
import 'dart:collection';

/// Begrenzt gleichzeitige Arbeit (z. B. Argon2) mit Warteschlange.
class Semaphore {
  Semaphore(this.max, this.timeout, {this.maxQueued = 32});

  final int maxQueued;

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
    if (_queue.length >= maxQueued) return false;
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
  RateLimiter(
    this.limit, {
    this.window = const Duration(minutes: 1),
    this.maxKeys = 10000,
  });

  final int limit;
  final Duration window;
  final int maxKeys;
  final _hits = <String, Queue<int>>{};
  final _clock = Stopwatch()..start();

  bool allow(String key) {
    if (limit <= 0) return false;
    final now = _clock.elapsedMilliseconds;
    final cutoff = now - window.inMilliseconds;
    // Reihenfolge nach dem letzten erlaubten Aufruf. Auch bei vielen
    // wechselnden Adressen weder unbegrenzt wachsen noch aktive Limits verdrängen.
    while (_hits.isNotEmpty && _hits.values.first.last <= cutoff) {
      _hits.remove(_hits.keys.first);
    }
    final hits = _hits[key] ?? Queue<int>();
    if (hits.isEmpty && _hits.length >= maxKeys) return false;
    while (hits.isNotEmpty && hits.first <= cutoff) {
      hits.removeFirst();
    }
    if (hits.length >= limit) return false;
    hits.addLast(now);
    _hits.remove(key);
    _hits[key] = hits;
    return true;
  }
}
