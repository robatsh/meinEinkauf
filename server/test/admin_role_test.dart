// Serveradmins: Ersteinrichtung mit Setup-Code (ohne Kommandozeile),
// Adminrolle vergeben und entziehen, letzter Admin bleibt geschützt.
import 'dart:math';

import 'package:mein_einkauf_server/accounts.dart';
import 'package:mein_einkauf_server/setup_code.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

import 'helpers.dart';

/// Formular unter /admin, abgeschickt wie vom Browser; ohne [form] ein GET.
Future<Response> _admin(
  dynamic server,
  String token,
  String path, [
  Map<String, String> form = const {},
]) => server.handle(
  Request(
    form.isEmpty ? 'GET' : 'POST',
    Uri.parse('http://127.0.0.1:8080/$path'),
    body: form.entries
        .map(
          (e) =>
              '${Uri.encodeQueryComponent(e.key)}='
              '${Uri.encodeQueryComponent(e.value)}',
        )
        .join('&'),
    headers: {
      'host': '127.0.0.1:8080',
      'origin': 'http://127.0.0.1:8080',
      'cookie': 'session=$token',
      'content-type': 'application/x-www-form-urlencoded',
    },
  ),
);

String? _id(Accounts accounts, String email) =>
    accounts.accountByEmail(email)?['id'] as String?;

bool _isAdmin(Accounts accounts, String email) =>
    accounts.accountByEmail(email)?['is_admin'] == 1;

void main() {
  group('SetupCode', () {
    test('Format, einmalige Ausgabe und tolerante Eingabe', () {
      final setup = SetupCode(random: Random(1));
      final code = setup.ensure()!;
      expect(
        code,
        matches(RegExp(r'^([0-9A-HJKMNP-TV-Z]{4}-){3}[0-9A-HJKMNP-TV-Z]{4}$')),
      );
      expect(
        setup.ensure(),
        isNull,
        reason: 'läuft schon, nicht erneut loggen',
      );
      expect(setup.current, code);

      final sloppy = code.toLowerCase().replaceAll('-', ' ');
      expect(setup.check(sloppy), SetupCheck.ok);
      expect(
        setup.check(code.replaceAll('0', 'O').replaceAll('1', 'l')),
        SetupCheck.ok,
      );
    });

    test('nach zu vielen Fehlern verworfen, danach neuer Code', () {
      final setup = SetupCode();
      final first = setup.ensure()!;
      for (var i = 1; i < SetupCode.maxAttempts; i++) {
        expect(setup.check('falsch'), SetupCheck.wrong);
      }
      expect(setup.check('falsch'), SetupCheck.replaced);
      expect(setup.current, isNull);
      expect(setup.check(first), SetupCheck.inactive);
      final second = setup.ensure();
      expect(second, isNotNull);
      expect(setup.check(second!), SetupCheck.ok);
    });

    test('clear beendet die Ersteinrichtung', () {
      final setup = SetupCode()..ensure();
      setup.clear();
      expect(setup.current, isNull);
      expect(setup.check('egal'), SetupCheck.inactive);
    });
  });

  group('Adminrolle', () {
    test('letzter aktiver Admin bleibt, gesperrte zählen nicht', () async {
      final server = newServer();
      final accounts = server.accounts;
      await deviceAccount(server, 'a@example.net');
      await deviceAccount(server, 'b@example.net');
      final a = _id(accounts, 'a@example.net')!;
      final b = _id(accounts, 'b@example.net')!;

      expect(accounts.activeAdminCount, 0);
      expect(accounts.setAdmin(a, true), AdminChange.changed);
      expect(accounts.setAdmin(a, true), AdminChange.unchanged);
      expect(accounts.activeAdminCount, 1);
      expect(accounts.setAdmin(a, false), AdminChange.lastAdmin);
      expect(_isAdmin(accounts, 'a@example.net'), isTrue);
      expect(accounts.setAdmin('gibt-es-nicht', true), AdminChange.notFound);

      expect(accounts.setAdmin(b, true), AdminChange.changed);
      expect(accounts.setAdmin(a, false), AdminChange.changed);
      expect(accounts.activeAdminCount, 1);

      // Ein gesperrter Admin kommt nicht in die Verwaltung.
      accounts.setDisabled(b, true);
      expect(accounts.activeAdminCount, 0);
      // Seine Rolle darf dann weg, die Ersteinrichtung greift ohnehin.
      expect(accounts.setAdmin(b, false), AdminChange.changed);
    });

    test('Ersteinrichtung im Web mit Setup-Code', () async {
      final server = newServer();
      final accounts = server.accounts;
      final log = <String>[];
      server.announceSetup(log: log.add);
      expect(log.single, contains('Setup-Code: ${server.setupCode.current}'));
      // Weitere Aufrufe schreiben nicht erneut.
      server.announceSetup(log: log.add);
      expect(log, hasLength(1));

      final anna = await deviceAccount(server, 'anna@example.net');
      final ben = await deviceAccount(server, 'ben@example.net');

      final page = await _admin(server, anna, 'admin');
      expect(page.statusCode, 200);
      expect(await page.readAsString(), contains('Ersteinrichtung'));

      final wrong = await _admin(server, anna, 'admin/ersteinrichtung', {
        'code': 'AAAA-AAAA-AAAA-AAAA',
      });
      expect(wrong.statusCode, 400);
      expect(await wrong.readAsString(), contains('stimmt nicht'));
      expect(_isAdmin(accounts, 'anna@example.net'), isFalse);

      final code = server.setupCode.current!;
      final ok = await _admin(server, anna, 'admin/ersteinrichtung', {
        'code': code,
      });
      expect(ok.statusCode, 303);
      expect(ok.headers['location'], '/admin?ok=ersteinrichtung');
      expect(_isAdmin(accounts, 'anna@example.net'), isTrue);
      expect(server.setupCode.current, isNull);

      // Danach: Verwaltung für Anna, kein Zugang und keine Einrichtung
      // mehr für Ben – auch nicht mit dem alten Code.
      expect((await _admin(server, anna, 'admin')).statusCode, 200);
      expect((await _admin(server, ben, 'admin')).statusCode, 403);
      final late = await _admin(server, ben, 'admin/ersteinrichtung', {
        'code': code,
      });
      expect(late.statusCode, 303);
      expect(late.headers['location'], '/admin');
      expect(_isAdmin(accounts, 'ben@example.net'), isFalse);
      server.announceSetup(log: log.add);
      expect(log, hasLength(1), reason: 'es gibt einen Admin');
    });

    test('Ersteinrichtung braucht eine Anmeldung', () async {
      final server = newServer();
      server.announceSetup(log: (_) {});
      final response = await _admin(
        server,
        'kein-token',
        'admin/ersteinrichtung',
        {'code': server.setupCode.current!},
      );
      expect(response.statusCode, 303);
      expect(response.headers['location'], '/login');
      expect(server.accounts.activeAdminCount, 0);
    });

    test('Admins ernennen und entziehen unter /admin/konten', () async {
      final server = newServer();
      final accounts = server.accounts;
      final chef = await deviceAccount(server, 'chef@example.net');
      await deviceAccount(server, 'vize@example.net');
      accounts.grantAdmin('chef@example.net');
      final vize = _id(accounts, 'vize@example.net')!;
      final me = _id(accounts, 'chef@example.net')!;

      final list = await (await _admin(
        server,
        chef,
        'admin/konten',
      )).readAsString();
      expect(list, contains('Zum Serveradmin machen'));

      var response = await _admin(server, chef, 'admin/konto', {
        'id': vize,
        'aktion': 'admin-geben',
      });
      expect(response.headers['location'], '/admin/konten?ok=admin-ernannt');
      expect(_isAdmin(accounts, 'vize@example.net'), isTrue);

      response = await _admin(server, chef, 'admin/konto', {
        'id': vize,
        'aktion': 'admin-entziehen',
      });
      expect(response.headers['location'], '/admin/konten?ok=admin-entzogen');
      expect(_isAdmin(accounts, 'vize@example.net'), isFalse);

      // Die eigene Rolle lässt sich im Web nicht entziehen.
      response = await _admin(server, chef, 'admin/konto', {
        'id': me,
        'aktion': 'admin-entziehen',
      });
      expect(response.headers['location'], '/admin/konten');
      expect(_isAdmin(accounts, 'chef@example.net'), isTrue);
    });
  });
}
