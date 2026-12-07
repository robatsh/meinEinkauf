// Herkunftsprüfung der Browser-Formulare (CSRF-Schutz) bei mehreren
// Adressen: Domain hinter Proxy, IP im Heimnetz, localhost.
import 'dart:io';

import 'package:mein_einkauf_server/accounts.dart';
import 'package:mein_einkauf_server/server.dart';
import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'helpers.dart';

const email = 'web@example.net';

Future<EinkaufServer> _server({
  List<Uri> origins = const [],
  ProxyTrust trustProxy = ProxyTrust.never,
}) async {
  final server = EinkaufServer(
    Accounts(sqlite3.openInMemory()),
    origins,
    registrationOpen: true,
    trustProxy: trustProxy,
  );
  final registered = await call(
    server,
    'POST',
    '/api/v1/register',
    body: {'email': email, 'password': password},
  );
  expect(registered.statusCode, 201);
  return server;
}

/// Login-Formular, wie ein Browser es abschickt.
Future<Response> _login(
  EinkaufServer server, {
  required String host,
  String? origin,
  Map<String, String> headers = const {},
  String? peer,
}) => server.handle(
  Request(
    'POST',
    Uri.parse('http://$host/login'),
    body:
        'email=${Uri.encodeQueryComponent(email)}'
        '&password=${Uri.encodeQueryComponent(password)}',
    headers: {
      'content-type': 'application/x-www-form-urlencoded',
      'host': host,
      if (origin != null) 'origin': origin,
      ...headers,
    },
    context: {if (peer != null) 'shelf.io.connection_info': _Peer(peer)},
  ),
);

/// Direkte Gegenstelle der Verbindung (Proxy oder Client).
class _Peer implements HttpConnectionInfo {
  _Peer(String address) : remoteAddress = InternetAddress(address);

  @override
  final InternetAddress remoteAddress;

  @override
  int get remotePort => 40000;

  @override
  int get localPort => 8080;
}

void main() {
  test(
    'Eigene Adresse per HTTPS gilt ohne Konfiguration, mit Secure-Cookie',
    () async {
      final server = await _server();
      final response = await _login(
        server,
        host: 'einkauf.example.net',
        origin: 'https://einkauf.example.net',
      );
      expect(response.statusCode, 303);
      expect(response.headers['location'], '/konto');
      expect(response.headers['set-cookie'], contains('Secure'));
    },
  );

  test(
    'Mehrere Namen gleichzeitig: Domain und gelistete Heimnetz-IP',
    () async {
      final server = await _server(
        origins: [Uri.parse('http://192.168.1.20:18080')],
      );
      final domain = await _login(
        server,
        host: 'einkauf.example.net',
        origin: 'https://einkauf.example.net',
      );
      expect(domain.statusCode, 303);
      final lan = await _login(
        server,
        host: '192.168.1.20:18080',
        origin: 'http://192.168.1.20:18080',
      );
      expect(lan.statusCode, 303);
      expect(lan.headers['set-cookie'], isNot(contains('Secure')));
    },
  );

  test('HTTP im Heimnetz nur, wenn die Adresse gelistet ist', () async {
    final server = await _server();
    final response = await _login(
      server,
      host: '192.168.1.20:18080',
      origin: 'http://192.168.1.20:18080',
    );
    expect(response.statusCode, 403);
    final local = await _login(
      server,
      host: '127.0.0.1:18080',
      origin: 'http://127.0.0.1:18080',
    );
    expect(local.statusCode, 303);
  });

  test(
    'Fremde Seiten, fehlender Origin und anderer Port werden abgewiesen',
    () async {
      final server = await _server();
      for (final (host, origin) in [
        ('einkauf.example.net', 'https://boese.example.org'),
        ('einkauf.example.net', null),
        ('einkauf.example.net', 'null'),
        ('einkauf.example.net', 'https://einkauf.example.net:8443'),
        ('einkauf.example.net:8443', 'https://einkauf.example.net'),
        ('einkauf.example.net', 'https://einkauf.example.net.boese.org'),
      ]) {
        final response = await _login(server, host: host, origin: origin);
        expect(response.statusCode, 403, reason: '$host ← $origin');
      }
      final port = await _login(
        server,
        host: 'einkauf.example.net:8443',
        origin: 'https://einkauf.example.net:8443',
      );
      expect(port.statusCode, 303);
    },
  );

  test('X-Forwarded-Host zählt nur hinter eigenem Proxy', () async {
    const headers = {'x-forwarded-host': 'einkauf.example.net'};
    final direct = await _server();
    expect(
      (await _login(
        direct,
        host: '127.0.0.1:18080',
        origin: 'https://einkauf.example.net',
        headers: headers,
      )).statusCode,
      403,
    );
    final proxied = await _server(trustProxy: ProxyTrust.always);
    // Automatik: nur der Proxy im Docker-Netz oder auf localhost zählt,
    // ein Client im Heimnetz kann die Kopfzeile nicht unterschieben.
    final auto = await _server(trustProxy: ProxyTrust.auto);
    for (final (peer, expected) in [
      ('172.18.0.5', 303),
      ('127.0.0.1', 303),
      ('::ffff:172.20.0.2', 303),
      ('192.168.10.50', 403),
      ('10.0.0.7', 403),
    ]) {
      expect(
        (await _login(
          auto,
          host: '127.0.0.1:18080',
          origin: 'https://einkauf.example.net',
          headers: headers,
          peer: peer,
        )).statusCode,
        expected,
        reason: peer,
      );
    }
    expect(
      (await _login(
        proxied,
        host: '127.0.0.1:18080',
        origin: 'https://einkauf.example.net',
        headers: headers,
      )).statusCode,
      303,
    );
  });
}
