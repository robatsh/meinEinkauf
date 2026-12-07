import 'dart:io';

/// Grund einer IP-Sperre.
enum BanReason {
  bait('suchte nach typischen Angriffszielen'),
  notFound('fragte sehr viele nicht vorhandene Seiten ab');

  const BanReason(this.label);
  final String label;
}

typedef Ban = ({DateTime until, BanReason reason, int hits});

/// Kleine Web-Firewall: sperrt IPs von Scannern für eine Weile.
///
/// Scanner fragen Pfade ab, die es hier nie gibt (`/.env`, `/wp-login.php`,
/// `/.git/config` …), oder probieren in kurzer Zeit sehr viele Adressen
/// durch. Normale Nutzung kommt an beides nicht heran.
///
/// Nie gesperrt werden lokale und private Adressen (Heimnetz, eigener
/// Proxy): Ist der Proxy nicht als vertrauenswürdig eingestellt, sähe der
/// Server alle Anfragen von dessen Adresse – eine Sperre träfe dann alle.
///
/// Die Sperren liegen nur im Speicher; ein Neustart hebt sie auf.
class Firewall {
  Firewall({
    this.baitLimit = 3,
    this.notFoundLimit = 60,
    this.window = const Duration(minutes: 10),
    this.banDuration = const Duration(hours: 1),
  });

  /// Treffer auf Köder-Pfade bis zur Sperre.
  final int baitLimit;

  /// Nicht gefundene Seiten (außerhalb von App und API) bis zur Sperre.
  final int notFoundLimit;
  final Duration window;
  final Duration banDuration;

  final _bans = <String, Ban>{};
  final _bait = <String, List<DateTime>>{};
  final _notFound = <String, List<DateTime>>{};
  DateTime _lastSweep = DateTime.now();

  /// Gerade gesperrte Adressen.
  Map<String, Ban> get bans {
    _sweep(DateTime.now());
    return Map.unmodifiable(_bans);
  }

  bool isBanned(String ip) {
    final ban = _bans[ip];
    if (ban == null) return false;
    if (ban.until.isAfter(DateTime.now())) return true;
    _bans.remove(ip);
    return false;
  }

  void lift(String ip) {
    _bans.remove(ip);
    _bait.remove(ip);
    _notFound.remove(ip);
  }

  /// Wertet eine beantwortete Anfrage aus. Liefert die neue Sperre, wenn
  /// diese Anfrage sie ausgelöst hat.
  Ban? observe(String ip, String path, int status) {
    if (exempt(ip) || _bans.containsKey(ip)) return null;
    final now = DateTime.now();
    _sweep(now);
    if (isBait(path) && status >= 400) {
      if (_count(_bait, ip, now) >= baitLimit) {
        return _ban(ip, BanReason.bait, baitLimit, now);
      }
    } else if (status == 404 &&
        !path.startsWith('app/') &&
        !path.startsWith('api/')) {
      // App und API nicht: Eine ältere App-Version oder ein entfernter
      // Haushalt kann beim Abgleich wiederholt 404 bekommen.
      if (_count(_notFound, ip, now) >= notFoundLimit) {
        return _ban(ip, BanReason.notFound, notFoundLimit, now);
      }
    }
    return null;
  }

  int _count(Map<String, List<DateTime>> hits, String ip, DateTime now) {
    final list = hits.putIfAbsent(ip, () => [])
      ..removeWhere((t) => now.difference(t) > window)
      ..add(now);
    return list.length;
  }

  Ban _ban(String ip, BanReason reason, int hits, DateTime now) {
    _bait.remove(ip);
    _notFound.remove(ip);
    return _bans[ip] = (
      until: now.add(banDuration),
      reason: reason,
      hits: hits,
    );
  }

  void _sweep(DateTime now) {
    if (now.difference(_lastSweep) < window) return;
    _lastSweep = now;
    _bans.removeWhere((_, ban) => !ban.until.isAfter(now));
    for (final hits in [_bait, _notFound]) {
      hits.removeWhere(
        (_, list) => list.isEmpty || now.difference(list.last) > window,
      );
    }
  }

  static final _baitPattern = RegExp(
    r'(^|/)(\.env|\.git|\.svn|\.hg|\.ds_store|\.aws|\.ssh|\.htaccess|'
    r'\.htpasswd|wp-admin|wp-login|wp-content|wp-includes|xmlrpc|'
    r'phpmyadmin|pma|myadmin|cgi-bin|vendor/phpunit|boaform|actuator|'
    r'server-status|config\.json|web\.config|id_rsa|shell|setup\.cgi)'
    r'|\.(php\d?|asp|aspx|jsp|cgi|pl|sql|bak|old|swp)$',
    caseSensitive: false,
  );

  /// Pfad, den es auf diesem Server nie gibt und nach dem nur Scanner
  /// suchen.
  static bool isBait(String path) => _baitPattern.hasMatch(path);

  /// Lokale und private Adressen sperrt die Firewall nie.
  static bool exempt(String ip) {
    var address = InternetAddress.tryParse(ip);
    if (address == null) return true;
    if (address.type == InternetAddressType.IPv6 &&
        address.address.toLowerCase().startsWith('::ffff:')) {
      address = InternetAddress.tryParse(address.address.substring(7));
      if (address == null) return true;
    }
    if (address.isLoopback || address.isLinkLocal) return true;
    final b = address.rawAddress;
    if (address.type == InternetAddressType.IPv4) {
      return b[0] == 10 ||
          (b[0] == 172 && b[1] >= 16 && b[1] <= 31) ||
          (b[0] == 192 && b[1] == 168) ||
          (b[0] == 100 && b[1] >= 64 && b[1] <= 127);
    }
    // IPv6: eindeutige lokale Adressen (fc00::/7).
    return (b[0] & 0xfe) == 0xfc;
  }
}
