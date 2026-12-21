// Anmeldesperre, Web-Firewall, Sicherheitsprotokoll und Sicherheits-Header.
import 'package:mein_einkauf_server/accounts.dart';
import 'package:mein_einkauf_server/firewall.dart';
import 'package:mein_einkauf_server/mail.dart';
import 'package:mein_einkauf_server/limits.dart';
import 'package:mein_einkauf_server/server.dart';
import 'package:mein_einkauf_shared/mein_einkauf_shared.dart';
import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'helpers.dart';

class _Outbox implements Mailer {
  final mails = <Mail>[];

  @override
  Future<void> send(SmtpSettings settings, Mail mail) async => mails.add(mail);
}

const _password = 'richtig-langes-passwort';

void main() {
  late Accounts accounts;
  late EinkaufServer server;
  late _Outbox outbox;

  setUp(() {
    outbox = _Outbox();
    accounts = Accounts(sqlite3.openInMemory())
      ..setSetting('smtp_host', 'smtp.example.net')
      ..setSetting('smtp_from', 'einkauf@example.net')
      // Kleine Werte, damit der Test schnell bleibt (Argon2).
      ..setSetting('lock_attempts', '3')
      ..setSetting('lock_account_attempts', '5');
    server = EinkaufServer(
      accounts,
      [Uri.parse('https://einkauf.example.net')],
      registrationOpen: true,
      trustProxy: ProxyTrust.always,
      mailer: outbox,
    );
  });

  Future<Response> login(String email, String password, String ip) => call(
    server,
    'POST',
    '/api/v1/login',
    body: {'email': email, 'password': password, 'device': 'Test'},
    headers: {'x-forwarded-for': ip},
  );

  test(
    'Begrenzte Warteschlange und begrenzte Anzahl aktiver Schlüssel',
    () async {
      final work = Semaphore(1, const Duration(seconds: 1), maxQueued: 1);
      expect(await work.acquire(), isTrue);
      final waiting = work.acquire();
      expect(await work.acquire(), isFalse);
      work.release();
      expect(await waiting, isTrue);
      work.release();
      final limiter = RateLimiter(2, maxKeys: 1);
      expect(limiter.allow('A'), isTrue);
      expect(limiter.allow('B'), isFalse);
      expect(limiter.allow('A'), isTrue);
      expect(limiter.allow('A'), isFalse);
    },
  );

  test(
    'Proxy-Adressen werden normalisiert, ungültige Werte ignoriert',
    () async {
      final limited = EinkaufServer(
        accounts,
        const [],
        registrationOpen: true,
        trustProxy: ProxyTrust.always,
        authAttemptsPerMinute: 1,
      );
      Future<int> check(String address) async => (await call(
        limited,
        'POST',
        '/api/v1/password/forgot',
        body: {'email': 'neu@example.net'},
        headers: {'x-forwarded-for': address},
      )).statusCode;
      expect(await check('2001:db8::1'), 204);
      expect(await check('192.0.2.1, 2001:0db8:0:0:0:0:0:1'), 429);
      expect(await check('192.0.2.1'), 204);
      expect(await check('::ffff:192.0.2.1'), 429);
      expect(await check('kein-host'), 204);
      expect(await check('ungueltig'), 429);
    },
  );

  test('Adresslisten, Steuerzeichen und mehrzeilige Namen ablehnen', () async {
    for (final email in [
      'a,b@example.org',
      'a@-example.org',
      'a\u0000@example.org',
      'a@example..org',
    ]) {
      expect(
        (await call(
          server,
          'POST',
          '/api/v1/register',
          body: {'email': email, 'password': password},
        )).statusCode,
        400,
      );
      expect(
        (await call(
          server,
          'POST',
          '/api/v1/password/forgot',
          body: {'email': email},
        )).statusCode,
        400,
      );
    }
    final token = await deviceAccount(server, 'anna+test@example.org');
    expect(
      (await call(
        server,
        'POST',
        '/api/v1/login',
        body: {
          'email': 'anna+test@example.org',
          'password': password,
          'device': 'A\nB',
        },
      )).statusCode,
      400,
    );
    expect(
      (await call(
        server,
        'POST',
        '/api/v1/households',
        token: token,
        body: {'name': 'Haus\u202e1'},
      )).statusCode,
      400,
    );
  });

  test(
    'Erstellung pro Konto begrenzt, normale Lesezugriffe bleiben möglich',
    () async {
      final token = await deviceAccount(server, 'anna@example.org');
      final id = await createHousehold(server, token);
      for (var i = 1; i < 30; i++) {
        expect((await invite(server, id, token))['token'], isNotNull);
      }
      final limited = await call(
        server,
        'POST',
        '/api/v1/devices/current/session',
        token: token,
      );
      expect(limited.statusCode, 429);
      expect(limited.headers['retry-after'], '60');
      expect(
        (await call(server, 'GET', '/api/v1/me', token: token)).statusCode,
        200,
      );
    },
  );

  test(
    'Long-Polling begrenzt offene Anfragen und gibt Plätze wieder frei',
    () async {
      final token = await deviceAccount(server, 'longpoll@example.org');
      final id = await createHousehold(server, token);
      Future<Response> wait() => call(
        server,
        'GET',
        '/api/v1/households/$id/wait?since=0',
        token: token,
      );
      final waiting = List.generate(32, (_) => wait());
      await Future<void>.delayed(Duration.zero);
      expect((await wait()).statusCode, 429);
      await sync(server, id, token, {
        'since': 0,
        'changes': [
          change('a', hlc(DateTime.now().millisecondsSinceEpoch), 'data'),
        ],
      });
      expect(
        (await Future.wait(waiting)).map((r) => r.statusCode),
        everyElement(200),
      );
      expect((await wait()).statusCode, 200);
    },
  );

  test(
    'Registrierung mit Code wird pro Anfrage genau einmal gezählt',
    () async {
      accounts
        ..setSetting('registration', 'restricted')
        ..setSetting('registration_code', 'sicherer-code');
      final limited = EinkaufServer(
        accounts,
        const [],
        registrationOpen: true,
        authAttemptsPerMinute: 1,
      );
      Future<int> register() async => (await call(
        limited,
        'POST',
        '/api/v1/register',
        body: {
          'email': 'neu@example.org',
          'password': password,
          'code': 'sicherer-code',
        },
      )).statusCode;
      expect(await register(), 201);
      expect(await register(), 429);
    },
  );

  test('Anmeldesperre gilt auch in der Warteschlange', () async {
    accounts.setSetting('lock_attempts', '1');
    final results = await Future.wait(
      List.generate(
        4,
        (_) => login('parallel@example.org', 'falsch', '192.0.2.3'),
      ),
    );
    expect(
      results.where((r) => r.statusCode == 429).length,
      greaterThanOrEqualTo(2),
    );
  });

  test('Sperre je Konto und Adresse, aufgehoben durch Admin', () async {
    await call(
      server,
      'POST',
      '/api/v1/register',
      body: {'email': 'anna@example.org', 'password': _password},
    );
    for (var i = 0; i < 3; i++) {
      expect(
        (await login('anna@example.org', 'falsch!', '203.0.113.5')).statusCode,
        401,
      );
    }
    // Jetzt gesperrt – auch mit richtigem Passwort, ohne Hash-Prüfung.
    final locked = await login('anna@example.org', _password, '203.0.113.5');
    expect(locked.statusCode, 429);
    expect((await json(locked))['code'], AccountProtocol.codeLoginLocked);
    // Von anderer Adresse geht es (Fremde sperren den Inhaber nicht aus).
    expect(
      (await login('anna@example.org', _password, '198.51.100.7')).statusCode,
      200,
    );
    await Future<void>.delayed(Duration.zero);
    expect(
      outbox.mails.map((m) => m.subject),
      containsAll([
        'meinEinkauf: viele falsche Anmeldeversuche',
        'meinEinkauf: neue Anmeldung',
      ]),
    );
    final locks = accounts.activeLoginLocks();
    expect(locks.single.ip, '203.0.113.5');
    expect(accounts.securityEvents().first.kind, 'sperre');

    accounts.clearLoginFailures('anna@example.org', ip: '203.0.113.5');
    expect(
      (await login('anna@example.org', _password, '203.0.113.5')).statusCode,
      200,
    );
  });

  test('Viele Adressen: Sperre für alle; Unbekannte wie Bekannte', () async {
    for (var i = 0; i < 5; i++) {
      expect(
        (await login(
          'niemand@example.org',
          'falsch!',
          '203.0.113.${i + 1}',
        )).statusCode,
        401,
      );
    }
    final locked = await login('niemand@example.org', 'x', '192.0.2.99');
    expect(locked.statusCode, 429);
    expect(accounts.activeLoginLocks().single.ip, isNull);
    // Kein Konto, also keine Mail – die Antwort verrät das aber nicht.
    expect(outbox.mails, isEmpty);
  });

  test('Abschalten wirkt sofort', () async {
    accounts.setSetting('lock_off', '1');
    for (var i = 0; i < 4; i++) {
      expect(
        (await login('x@example.org', 'falsch!', '203.0.113.5')).statusCode,
        401,
      );
    }
    expect(accounts.loginLockedUntil('x@example.org', '203.0.113.5'), isNull);
  });

  test('Firewall sperrt Scanner, nie das Heimnetz', () async {
    Future<int> get(String path, String ip) async => (await call(
      server,
      'GET',
      path,
      headers: {'x-forwarded-for': ip},
    )).statusCode;
    for (final path in ['/.env', '/wp-login.php', '/.git/config']) {
      await get(path, '203.0.113.9');
    }
    expect(await get('/health', '203.0.113.9'), 403);
    expect(server.firewall.bans.keys, ['203.0.113.9']);
    expect(accounts.securityEvents().first.kind, 'firewall');
    // Heimnetz und Proxy: nie gesperrt.
    for (var i = 0; i < 5; i++) {
      await get('/.env', '192.168.1.20');
    }
    expect(await get('/health', '192.168.1.20'), 200);
    // Abgeschaltet: auch die bestehende Sperre gilt nicht mehr.
    accounts.setSetting('firewall_off', '1');
    expect(await get('/health', '203.0.113.9'), 200);
    expect(Firewall.isBait('app/main.dart.js'), isFalse);
    expect(Firewall.isBait('admin/sicherheit'), isFalse);
  });

  test('Sicherheits-Header an jeder Antwort', () async {
    final response = await call(server, 'GET', '/health');
    // `no-referrer` würde den Origin eigener Formulare zu `null` machen.
    expect(response.headers['referrer-policy'], 'same-origin');
    expect(response.headers['x-content-type-options'], 'nosniff');
    expect(response.headers['permissions-policy'], contains('camera=()'));
    // Kein HSTS: Entwicklung per HTTP im Heimnetz bleibt möglich.
    expect(response.headers, isNot(contains('strict-transport-security')));
  });

  test('Neues Passwort hebt die Sperre auf', () async {
    await call(
      server,
      'POST',
      '/api/v1/register',
      body: {'email': 'ben@example.org', 'password': _password},
    );
    for (var i = 0; i < 3; i++) {
      await login('ben@example.org', 'falsch!', '203.0.113.5');
    }
    expect(
      accounts.loginLockedUntil('ben@example.org', '203.0.113.5'),
      isNotNull,
    );
    await call(
      server,
      'POST',
      '/api/v1/password/forgot',
      body: {'email': 'ben@example.org'},
    );
    await Future<void>.delayed(Duration.zero);
    final code = RegExp(
      r'\b(\d{6})\b',
    ).firstMatch(outbox.mails.last.text)!.group(1)!;
    final reset = await call(
      server,
      'POST',
      '/api/v1/password/reset',
      body: {
        'email': 'ben@example.org',
        'code': code,
        'password': 'ein-ganz-neues-passwort',
      },
    );
    expect(reset.statusCode, 204);
    expect(accounts.loginLockedUntil('ben@example.org', '203.0.113.5'), isNull);
  });
}
