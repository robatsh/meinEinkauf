import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mein_einkauf/sync/server_api.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() {
    TransportPolicy.lanHttp.value = false;
    TransportPolicy.vpnHosts.value = const {};
  });

  test('Keine mehrdeutigen Serveradressen oder ungültigen lokalen IPs', () {
    for (final address in [
      'https://name@host.example',
      'https://host.example?x=y',
      'https://host.example#token',
      'https://host.example:65536',
      r'https://host.example\path',
    ]) {
      expect(parseServerAddress(address), isNull, reason: address);
    }
    TransportPolicy.lanHttp.value = true;
    for (final host in ['127.1.2.999', '127.01.2.3', '010.1.2.3']) {
      expect(
        TransportPolicy.check(Uri.parse('http://$host')),
        isNotNull,
        reason: host,
      );
    }
  });

  test('HTTPS und lokale Entwicklung sind immer erlaubt', () {
    for (final address in [
      'https://einkauf.example.net',
      'https://192.168.1.20:18080',
      'http://10.0.2.2:8080',
      'http://127.0.0.1:8099',
      'http://localhost:8080',
    ]) {
      expect(
        TransportPolicy.check(Uri.parse(address)),
        isNull,
        reason: address,
      );
    }
  });

  test('HTTP ins Heimnetz nur im Entwicklungsmodus', () {
    final lan = [
      'http://192.168.1.20:18080',
      'http://10.1.2.3',
      'http://172.16.0.5',
      'http://172.31.255.1',
    ];
    for (final address in lan) {
      expect(TransportPolicy.check(Uri.parse(address)), isNotNull);
    }
    TransportPolicy.lanHttp.value = true;
    for (final address in lan) {
      expect(
        TransportPolicy.check(Uri.parse(address)),
        isNull,
        reason: address,
      );
    }
  });

  test('Öffentliches HTTP bleibt auch im Entwicklungsmodus gesperrt', () {
    TransportPolicy.lanHttp.value = true;
    for (final address in [
      'http://einkauf.example.net',
      'http://172.32.0.1',
      'http://8.8.8.8',
      'http://192.169.1.1',
      'http://300.168.1.1',
    ]) {
      expect(
        TransportPolicy.check(Uri.parse(address)),
        isNotNull,
        reason: address,
      );
    }
  });

  test('Adresse ohne Schema: http nur lokal oder im Entwicklungsmodus', () {
    expect(parseServerAddress('einkauf.example.net')!.scheme, 'https');
    expect(parseServerAddress('10.0.2.2:8080')!.scheme, 'http');
    expect(parseServerAddress('192.168.1.20:18080')!.scheme, 'https');
    TransportPolicy.lanHttp.value = true;
    expect(
      '${parseServerAddress('192.168.1.20:18080/')}',
      'http://192.168.1.20:18080',
    );
  });

  test('Gesperrte Adresse: keine Anfrage, verständlicher Fehler', () async {
    final api = ServerApi(Uri.parse('http://192.168.1.20:18080'));
    await expectLater(
      api.login('a@example.net', 'geheimgeheim12', 'Test'),
      throwsA(
        isA<ApiException>()
            .having((e) => e.code, 'code', TransportPolicy.blockedCode)
            .having((e) => e.offline, 'offline', isFalse),
      ),
    );
    api.close();
  });

  test('Webversion: die eigene Adresse der Seite ist immer erlaubt', () {
    TransportPolicy.pageOrigin = Uri.parse('http://192.168.1.20:18080/app/');
    addTearDown(() => TransportPolicy.pageOrigin = null);
    expect(
      TransportPolicy.check(Uri.parse('http://192.168.1.20:18080')),
      isNull,
    );
    // Andere Adressen im Heimnetz bleiben gesperrt.
    expect(
      TransportPolicy.check(Uri.parse('http://192.168.10.253:18080')),
      isNotNull,
    );
  });

  group('VPN', () {
    const channel = MethodChannel('mein_einkauf/system');
    var tunnel = true;
    final asked = <Object?>[];
    setUp(() {
      asked.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            asked.add(call.arguments);
            return call.method == 'routesViaVpn' ? tunnel : null;
          });
    });
    tearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );

    test('Heimnetz per Tunnel: HTTP ohne Entwicklungsmodus', () async {
      final server = Uri.parse('http://192.168.1.20:18080');
      expect(TransportPolicy.check(server), isNotNull);
      tunnel = true;
      expect(await TransportPolicy.refreshVpn('192.168.1.20'), isTrue);
      expect(TransportPolicy.check(server), isNull);
      expect(TransportPolicy.viaVpn('192.168.1.20'), isTrue);
      expect(
        parseServerAddress('192.168.1.20:18080')?.scheme,
        'http',
        reason: 'ohne Schema per Tunnel: http',
      );
      // Tunnel weg: wieder gesperrt.
      tunnel = false;
      expect(await TransportPolicy.refreshVpn('192.168.1.20'), isFalse);
      expect(TransportPolicy.check(server), isNotNull);
    });

    test('nur private IPv4-Adressen werden gefragt', () async {
      tunnel = true;
      expect(await TransportPolicy.refreshVpn('einkauf.example.net'), isFalse);
      expect(await TransportPolicy.refreshVpn('8.8.8.8'), isFalse);
      expect(asked, isEmpty);
      expect(
        TransportPolicy.check(Uri.parse('http://einkauf.example.net')),
        isNotNull,
      );
    });
  });
}
