import 'package:flutter/services.dart';

/// Kleine, plugin-freie Brücke zum Betriebssystem (siehe MainActivity.kt).
///
/// Auf Plattformen ohne Umsetzung (Tests, später Windows/Linux) liefern die
/// Aufrufe einfach nichts bzw. tun nichts.
class SystemBridge {
  static const _channel = MethodChannel('mein_einkauf/system');

  /// Akzentfarbe des Systems (Android 12+: „Material You“ aus Hintergrund
  /// bzw. gewähltem Farbschema); `null`, wenn nicht verfügbar.
  static Future<Color?> accentColor() async {
    final value = await _call<int>('accentColor');
    return value == null ? null : Color(value);
  }

  /// Bildschirm anlassen (Einkaufsmodus).
  static Future<void> keepScreenOn(bool on) => _call<void>('keepScreenOn', on);

  /// Läuft der Verkehr zu [host] (IPv4) gerade durch einen VPN-Tunnel?
  /// Geprüft wird das aktive Netz dieser App und dessen Route zum Host –
  /// „irgendein VPN ist an“ reicht nicht (Split-Tunnel, ausgenommene Apps).
  static Future<bool> routesViaVpn(String host) async =>
      await _call<bool>('routesViaVpn', host) ?? false;

  /// Adresse, mit der die App geöffnet wurde (Einladung aus der
  /// Webversion), einmalig; sonst `null`.
  static Future<String?> takeLink() => _call<String>('takeLink');

  /// Link im Browser des Systems öffnen.
  static Future<void> openUrl(Uri url) => _call<void>('openUrl', '$url');

  static Future<T?> _call<T>(String method, [Object? argument]) async {
    try {
      return await _channel.invokeMethod<T>(method, argument);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
