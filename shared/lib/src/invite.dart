import 'crypto.dart';
import 'keys.dart';

/// Einladungslink für einen Haushalt:
///
///     https://einkauf.example.net/join#t=<einladungs-token>&k=<schlüssel>
///
/// `k` ist ein zufälliges Einladungsgeheimnis. Damit ist der
/// Schlüsselbund des Haushalts verschlüsselt, den das einladende Gerät
/// zusammen mit der Einladung beim Server hinterlegt ([KeySeal.withSecret]).
/// Der Teil nach `#` wird von Browsern nie an den Server geschickt; der
/// Server kennt nur das (einmalige, befristete) Token und den
/// verschlüsselten Schlüsselbund. Derselbe Link funktioniert in der App
/// (einfügen) und im Browser (öffnet die Webversion).
class InviteLink {
  const InviteLink({
    required this.server,
    required this.token,
    required this.key,
  });

  /// Serveradresse ohne Pfad, z. B. `https://einkauf.example.net`.
  final Uri server;
  final String token;
  final HouseholdKey key;

  static final _token = RegExp(r'^[A-Za-z0-9_-]{20,128}$');

  /// Schema, unter dem die Android-App Einladungen entgegennimmt:
  ///
  ///     meineinkauf://join?s=<server>&t=<token>&k=<schlüssel>
  ///
  /// Die Webversion öffnet damit die installierte App, statt selbst
  /// beizutreten. Hier stehen Token und Schlüssel in der Abfrage, weil
  /// Androids `intent://`-Adressen das Fragment selbst belegen; die Adresse
  /// verlässt das Gerät nie.
  static const appScheme = 'meineinkauf';

  static InviteLink parse(String text) {
    final uri = Uri.tryParse(text.trim());
    if (uri != null && uri.scheme == appScheme) return _parseApp(uri);
    if (uri == null ||
        !uri.hasAuthority ||
        !['http', 'https'].contains(uri.scheme) ||
        !uri.path.endsWith('/join')) {
      throw const FormatException('Kein Einladungslink');
    }
    final params = Uri.splitQueryString(uri.fragment);
    final token = params['t'];
    final key = params['k'];
    if (token == null || key == null || !_token.hasMatch(token)) {
      throw const FormatException('Einladungslink unvollständig');
    }
    final base = uri.path.substring(0, uri.path.length - '/join'.length);
    return InviteLink(
      server: Uri(
        scheme: uri.scheme,
        host: uri.host,
        port: uri.hasPort ? uri.port : null,
        path: base,
      ),
      token: token,
      key: HouseholdKey.decode(key),
    );
  }

  static InviteLink _parseApp(Uri uri) {
    if (uri.host != 'join') throw const FormatException('Kein Einladungslink');
    final params = uri.queryParameters;
    final server = Uri.tryParse(params['s'] ?? '');
    if (server == null ||
        !server.hasAuthority ||
        !['http', 'https'].contains(server.scheme) ||
        server.hasQuery ||
        server.hasFragment) {
      throw const FormatException('Einladungslink unvollständig');
    }
    final base = server.toString().replaceAll(RegExp(r'/+$'), '');
    return parse('$base/join#t=${params['t'] ?? ''}&k=${params['k'] ?? ''}');
  }

  /// Dieselbe Einladung als Adresse für die App ([appScheme]).
  Uri toAppUri() => Uri(
    scheme: appScheme,
    host: 'join',
    queryParameters: {
      's': server.toString().replaceAll(RegExp(r'/+$'), ''),
      't': token,
      'k': key.encoded,
    },
  );

  /// Für Chrome auf Android: öffnet die App; ist sie nicht installiert,
  /// lädt der Browser [fallback] (statt in den Play Store zu wechseln).
  String toAndroidIntent({required String package, required Uri fallback}) {
    final app = toAppUri().toString();
    final rest = app.substring('$appScheme://'.length);
    return 'intent://$rest#Intent;scheme=$appScheme;package=$package;'
        'S.browser_fallback_url=${Uri.encodeComponent('$fallback')};end';
  }

  static InviteLink? tryParse(String text) {
    try {
      return parse(text);
    } on FormatException {
      return null;
    }
  }

  @override
  String toString() {
    final base = server.toString().replaceAll(RegExp(r'/+$'), '');
    return '$base/join#t=$token&k=${key.encoded}';
  }
}
