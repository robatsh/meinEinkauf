// Registrierung (offen, mit Einladung oder Code, geschlossen), Bestätigung
// der E-Mail, Passwort vergessen und der Adminbereich dazu.
import 'dart:io';

import 'package:mein_einkauf_server/accounts.dart';
import 'package:mein_einkauf_server/mail.dart';
import 'package:mein_einkauf_server/server.dart';
import 'package:mein_einkauf_shared/mein_einkauf_shared.dart';
import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'helpers.dart';

/// Sammelt E-Mails, statt sie zu verschicken.
class _Outbox implements Mailer {
  final mails = <Mail>[];
  Object? fail;

  @override
  Future<void> send(SmtpSettings settings, Mail mail) async {
    if (fail != null) throw MailException('$fail');
    mails.add(mail);
  }

  String codeFor(String to) {
    final text = mails.lastWhere((m) => m.to == to).text;
    return RegExp(r'\b(\d{6})\b').firstMatch(text)!.group(1)!;
  }
}

class _Setup {
  _Setup({List<Uri>? origins})
    : outbox = _Outbox(),
      db = sqlite3.openInMemory() {
    accounts = Accounts(db);
    server = EinkaufServer(
      accounts,
      origins ?? [Uri.parse('https://einkauf.example.net')],
      registrationOpen: true,
      mailer: outbox,
    );
  }

  final _Outbox outbox;
  final Database db;
  late final Accounts accounts;
  late final EinkaufServer server;

  void enableMail() {
    accounts.setSetting('smtp_host', 'smtp.example.net');
    accounts.setSetting('smtp_from', 'einkauf@example.net');
  }

  Future<Response> register(
    String email, {
    String? code,
    String? invite,
    String pw = password,
  }) => call(
    server,
    'POST',
    '/api/v1/register',
    body: {'email': email, 'password': pw, 'code': ?code, 'invite': ?invite},
  );

  Future<Response> login(String email, [String pw = password]) => call(
    server,
    'POST',
    '/api/v1/login',
    body: {'email': email, 'password': pw, 'device': 'Test'},
  );

  Future<Response> post(String path, Map<String, Object?> body) =>
      call(server, 'POST', '/api/v1/$path', body: body);

  Future<Map<String, Object?>> info() async =>
      json(await call(server, 'GET', '/api/v1/server-info'));

  /// Formular unter /admin, abgeschickt wie vom Browser.
  Future<Response> admin(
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
}

Future<Directory> createTempWeb() async {
  final dir = await Directory.systemTemp.createTemp('einkauf_web');
  File('${dir.path}/index.html').writeAsStringSync('<p>App</p>');
  return dir;
}

Future<String> _token(Response response) async =>
    (await json(response))['token']! as String;

void main() {
  test('Registrierung: offen, mit Einladung oder Code, geschlossen', () async {
    final s = _Setup();
    expect((await s.info())['registration'], AccountProtocol.registrationOpen);
    expect((await s.info())['password_reset'], isFalse);
    expect((await s.register('offen@example.net')).statusCode, 201);

    s.accounts.setSetting('registration', 'restricted');
    s.accounts.setSetting('registration_code', 'Sommerwiese-42');
    expect(
      (await s.info())['registration'],
      AccountProtocol.registrationRestricted,
    );
    final denied = await s.register('ohne@example.net');
    expect(denied.statusCode, 403);
    expect(
      (await json(denied))['code'],
      AccountProtocol.codeRegistrationRestricted,
    );
    final wrong = await s.register('falsch@example.net', code: 'Winter');
    expect(wrong.statusCode, 403);
    expect((await json(wrong))['error'], contains('stimmt nicht'));
    expect(
      (await s.register(
        'code@example.net',
        code: ' Sommerwiese-42 ',
      )).statusCode,
      201,
    );

    // Einladung zu einem Haushalt erlaubt die Registrierung auch ohne Code.
    final owner = await _token(await s.login('offen@example.net'));
    final household = await createHousehold(s.server, owner);
    final invite = await json(
      await call(
        s.server,
        'POST',
        '/api/v1/households/$household/invitations',
        body: {'keyring': 'ring_1-A'},
        token: owner,
      ),
    );
    expect(
      (await s.register(
        'gast@example.net',
        invite: invite['token'] as String,
      )).statusCode,
      201,
    );
    expect(
      (await s.register('gast2@example.net', invite: 'x' * 43)).statusCode,
      403,
    );

    s.accounts.setSetting('registration', 'closed');
    final closed = await s.register('zu@example.net', code: 'Sommerwiese-42');
    expect(closed.statusCode, 403);
    expect(
      (await json(closed))['code'],
      AccountProtocol.codeRegistrationClosed,
    );
  });

  test(
    'Eingeschränkte Registrierung reserviert die Einladung atomar',
    () async {
      final s = _Setup();
      final owner = await deviceAccount(s.server, 'owner@example.net');
      final id = await createHousehold(s.server, owner);
      final ticket = (await invite(s.server, id, owner))['token'] as String;
      s.accounts.setSetting('registration', 'restricted');
      final results = await Future.wait([
        s.register('a@example.net', invite: ticket),
        s.register('b@example.net', invite: ticket),
      ]);
      expect(results.map((r) => r.statusCode), unorderedEquals([201, 403]));
      expect(s.db.select('SELECT * FROM accounts'), hasLength(2));
      expect(
        (await s.register('c@example.net', invite: ticket)).statusCode,
        403,
      );
      final email = results.first.statusCode == 201
          ? 'a@example.net'
          : 'b@example.net';
      final guest = await _token(await s.login(email));
      Future<int> accept(String token) async => (await call(
        s.server,
        'POST',
        '/api/v1/invitations/accept',
        token: token,
        body: {'token': ticket},
      )).statusCode;
      expect(await accept(owner), 404);
      expect(await accept(guest), 200);
      expect(await accept(guest), 200);
    },
  );

  test(
    'Passwortwechsel und Sperre machen vorhandene Reset-Links ungültig',
    () async {
      final s = _Setup();
      const email = 'konto@example.net';
      final token = await deviceAccount(s.server, email);
      final id = await accountId(s.server, token);
      final first = s.accounts.issueCode(id, CodePurpose.reset)!;
      expect(
        (await call(
          s.server,
          'POST',
          '/api/v1/account/password',
          token: token,
          body: {'current': password, 'new': 'anderes-passwort'},
        )).statusCode,
        204,
      );
      expect(s.accounts.resetEmail(first.token!), isNull);
      final next = s.accounts.issueCode(id, CodePurpose.reset)!;
      s.accounts.setDisabled(id, true);
      s.accounts.setDisabled(id, false);
      expect(s.accounts.resetEmail(next.token!), isNull);
    },
  );

  test('E-Mail bestätigen, bevor man sich anmeldet', () async {
    final s = _Setup()..enableMail();
    s.accounts.setSetting('verify_email', '1');
    expect((await s.info())['email_verification'], isTrue);
    const email = 'neu@example.net';
    final registered = await s.register(email);
    expect(registered.statusCode, 201);
    expect((await json(registered))['verify'], isTrue);
    await Future<void>.delayed(Duration.zero);
    final code = s.outbox.codeFor(email);

    final blocked = await s.login(email);
    expect(blocked.statusCode, 403);
    expect((await json(blocked))['code'], AccountProtocol.codeEmailUnverified);
    final wrong = await s.post('email/verify', {
      'email': email,
      'code': code == '111111' ? '222222' : '111111',
    });
    expect(wrong.statusCode, 400);
    expect((await json(wrong))['code'], AccountProtocol.codeInvalidCode);
    // Gleich nochmal schicken geht erst nach einer Minute.
    final sent = s.outbox.mails.length;
    expect((await s.post('email/resend', {'email': email})).statusCode, 204);
    expect(
      (await s.post('email/resend', {
        'email': 'unbekannt@example.net',
      })).statusCode,
      204,
    );
    expect(s.outbox.mails, hasLength(sent));
    expect(
      (await s.post('email/verify', {'email': email, 'code': code})).statusCode,
      204,
    );
    expect((await s.login(email)).statusCode, 200);
    // Bestandskonten und Konten ohne Mailversand brauchen keine Bestätigung.
    s.accounts.setSetting('smtp_host', null);
    final plain = await s.register('ohne-mail@example.net');
    expect((await json(plain))['verify'], isFalse);
    expect((await s.login('ohne-mail@example.net')).statusCode, 200);
  });

  test('Passwort vergessen: per Code und per Link', () async {
    final s = _Setup();
    const email = 'vergesslich@example.net';
    expect((await s.register(email)).statusCode, 201);
    final old = await _token(await s.login(email));

    final noMail = await s.post('password/forgot', {'email': email});
    expect(noMail.statusCode, 503);
    expect((await json(noMail))['code'], AccountProtocol.codeMailUnavailable);

    s.enableMail();
    expect((await s.info())['password_reset'], isTrue);
    // Unbekannte Adresse: gleiche Antwort, keine Mail.
    expect(
      (await s.post('password/forgot', {
        'email': 'wer@example.net',
      })).statusCode,
      204,
    );
    expect((await s.post('password/forgot', {'email': email})).statusCode, 204);
    await Future<void>.delayed(Duration.zero);
    expect(s.outbox.mails, hasLength(1));
    final code = s.outbox.codeFor(email);
    // Ohne Webversion kein Link, nur der Code.
    expect(s.outbox.mails.single.text, isNot(contains('#reset=')));

    final short = await s.post('password/reset', {
      'email': email,
      'code': code,
      'password': 'kurz',
    });
    expect(short.statusCode, 400);
    expect(
      (await s.post('password/reset', {
        'email': email,
        'code': code,
        'password': 'ganz-neues-passwort',
      })).statusCode,
      204,
    );
    // Alte Sitzungen sind beendet, das neue Passwort gilt.
    expect(
      (await call(s.server, 'GET', '/api/v1/me', token: old)).statusCode,
      401,
    );
    expect((await s.login(email)).statusCode, 401);
    expect((await s.login(email, 'ganz-neues-passwort')).statusCode, 200);
    // Ein Code gilt nur einmal.
    expect(
      (await s.post('password/reset', {
        'email': email,
        'code': code,
        'password': 'noch-ein-passwort',
      })).statusCode,
      400,
    );
  });

  test(
    'Passwort-Link der Webversion; Code verfällt nach 5 Fehlversuchen',
    () async {
      final web = await createTempWeb();
      final outbox = _Outbox();
      final accounts = Accounts(sqlite3.openInMemory());
      final server = EinkaufServer(
        accounts,
        [Uri.parse('https://einkauf.example.net')],
        registrationOpen: true,
        webRoot: web,
        mailer: outbox,
      );
      accounts.setSetting('smtp_host', 'smtp.example.net');
      accounts.setSetting('smtp_from', 'einkauf@example.net');
      const email = 'link@example.net';
      await call(
        server,
        'POST',
        '/api/v1/register',
        body: {'email': email, 'password': password},
      );
      await call(
        server,
        'POST',
        '/api/v1/password/forgot',
        body: {'email': email},
      );
      await Future<void>.delayed(Duration.zero);
      final text = outbox.mails.single.text;
      final token = RegExp(
        r'https://einkauf\.example\.net/app/#reset=([A-Za-z0-9_-]+)',
      ).firstMatch(text)!.group(1)!;
      final code = outbox.codeFor(email);
      // Fünf falsche Codes machen ihn ungültig, auch den richtigen.
      for (var i = 0; i < AccountRecovery.maxAttempts; i++) {
        await call(
          server,
          'POST',
          '/api/v1/password/reset',
          body: {
            'email': email,
            'code': code == '111111' ? '222222' : '111111',
            'password': 'ganz-neues-passwort',
          },
        );
      }
      final locked = await call(
        server,
        'POST',
        '/api/v1/password/reset',
        body: {'email': email, 'code': code, 'password': 'ganz-neues-passwort'},
      );
      expect((await json(locked))['code'], AccountProtocol.codeExpiredCode);
      // Der Link hängt am selben Eintrag und ist damit ebenfalls verbraucht.
      final viaLink = await call(
        server,
        'POST',
        '/api/v1/password/reset',
        body: {'token': token, 'password': 'ganz-neues-passwort'},
      );
      expect(viaLink.statusCode, 400);
      await web.delete(recursive: true);
    },
  );

  test('Ohne eingestellte Adresse nie eine IP in E-Mails', () async {
    final s = _Setup(
      origins: [
        Uri.parse('http://192.168.1.20:18080'),
        Uri.parse('https://einkauf.example.net'),
      ],
    );
    s.enableMail();
    expect((await s.info())['public_url'], 'https://einkauf.example.net');

    final lan = _Setup(origins: [Uri.parse('http://192.168.1.20:18080')]);
    lan.enableMail();
    expect((await lan.info()).containsKey('public_url'), isFalse);
    expect((await lan.register('a@example.org')).statusCode, 201);
    expect(
      (await lan.post('password/forgot', {
        'email': 'a@example.org',
      })).statusCode,
      204,
    );
    await Future<void>.delayed(Duration.zero);
    final text = lan.outbox.mails.single.text;
    expect(text, isNot(contains('192.168')));
    expect(text, isNot(contains('#reset=')));
  });

  test('Adminbereich: Einstellungen, Testmail, Aufräumen, Hinweis', () async {
    final s = _Setup();
    expect((await s.register('chef@example.org')).statusCode, 201);
    s.accounts.grantAdmin('chef@example.org');
    final admin = await _token(await s.login('chef@example.org'));
    for (final e in [
      't1@example.net',
      't2@example.net',
      'bleibt@example.org',
    ]) {
      expect((await s.register(e)).statusCode, 201);
    }

    // Ein Menüpunkt je Thema, jede Seite einzeln erreichbar.
    final page = await s.admin(admin, 'admin');
    expect(page.statusCode, 200);
    final html = await page.readAsString();
    expect(html, contains('Zu prüfen'));
    expect(html, contains('href="/admin/sicherheit"'));
    Future<String> section(String slug) async {
      final response = await s.admin(admin, 'admin/$slug');
      expect(response.statusCode, 200, reason: slug);
      return response.readAsString();
    }

    expect(await section('registrierung'), contains('Registrierungscode'));
    expect(await section('mail'), contains('E-Mail-Versand'));
    expect(await section('konten'), contains('Aufräumen'));
    expect(await section('adresse'), contains('Adresse der App'));
    expect(await section('sicherheit'), contains('Anmeldesperre'));
    expect((await s.admin(admin, 'admin/gibtsnicht')).statusCode, 404);

    // Registrierung einschränken.
    final saved = await s.admin(admin, 'admin/registrierung', {
      'modus': 'restricted',
      'code': 'Sommerwiese-42',
      'notify_admin': '1',
    });
    expect(saved.statusCode, 303);
    expect(s.accounts.setting('registration'), 'restricted');
    expect(s.accounts.setting('registration_code'), 'Sommerwiese-42');
    expect(s.accounts.flag('notify_admin'), isTrue);
    final tooShort = await s.admin(admin, 'admin/registrierung', {
      'modus': 'restricted',
      'code': 'kurz',
    });
    expect(await tooShort.readAsString(), contains('mindestens 8 Zeichen'));

    // Mailserver eintragen; Passwort bleibt beim nächsten Speichern erhalten.
    Map<String, String> mail([String password = '']) => {
      'host': 'smtp.example.net',
      'port': '465',
      'security': 'ssl',
      'user': 'einkauf',
      'password': password,
      'from': 'einkauf@example.net',
    };
    expect(
      (await s.admin(admin, 'admin/mail', mail('geheim'))).statusCode,
      303,
    );
    expect((await s.admin(admin, 'admin/mail', mail())).statusCode, 303);
    expect(s.accounts.setting('smtp_password'), 'geheim');

    // Adresse der App: nur Ursprung ohne Pfad.
    expect(
      (await s.admin(admin, 'admin/adresse', {
        'public_url': 'https://app.example.net/',
      })).statusCode,
      303,
    );
    expect(s.accounts.setting('public_url'), 'https://app.example.net');
    expect((await s.info())['public_url'], 'https://app.example.net');
    final wrong = await s.admin(admin, 'admin/adresse', {
      'public_url': 'https://app.example.net/pfad',
    });
    expect(await wrong.readAsString(), contains('Die Adresse sieht so aus'));
    final bad = await s.admin(admin, 'admin/mail', {
      ...mail(),
      'port': '99999',
    });
    expect(await bad.readAsString(), contains('1 bis 65535'));

    final test = await s.admin(admin, 'admin/testmail', {'x': '1'});
    expect(
      await test.readAsString(),
      contains('Test-E-Mail an chef@example.org'),
    );
    s.outbox.fail = 'Anmeldung fehlgeschlagen';
    final failed = await s.admin(admin, 'admin/testmail', {'x': '1'});
    expect(await failed.readAsString(), contains('Anmeldung fehlgeschlagen'));
    s.outbox.fail = null;

    // Neue Registrierung meldet sich bei den Admins.
    s.outbox.mails.clear();
    expect(
      (await s.register('t3@example.net', code: 'Sommerwiese-42')).statusCode,
      201,
    );
    await Future<void>.delayed(Duration.zero);
    expect(s.outbox.mails.single.to, 'chef@example.org');
    expect(s.outbox.mails.single.subject, contains('t3@example.net'));
    expect(
      s.outbox.mails.single.text,
      contains('https://app.example.net/admin'),
    );

    // Aufräumen: erst anzeigen, dann genau diese Konten löschen.
    final preview = await (await s.admin(
      admin,
      'admin/konten?aufraeumen=domain&domain=%40example.net',
    )).readAsString();
    expect(preview, contains('3 Konten mit E-Mail auf'));
    // Serveradmins sind ausgenommen, auch mit passender Domain.
    expect(
      (await s.register(
        'admin2@example.net',
        code: 'Sommerwiese-42',
      )).statusCode,
      201,
    );
    s.accounts.grantAdmin('admin2@example.net');
    expect(
      s.accounts.cleanupByDomain('@example.net').map((c) => c.email),
      isNot(contains('admin2@example.net')),
    );
    final ids = s.accounts
        .cleanupByDomain('@example.net')
        .map((c) => c.id)
        .join(',');
    final cleaned = await s.admin(admin, 'admin/aufraeumen', {'ids': ids});
    expect(await cleaned.readAsString(), contains('3 Konten gelöscht'));
    expect(s.accounts.cleanupByDomain('@example.net'), isEmpty);
    expect(s.accounts.accountByEmail('bleibt@example.org'), isNotNull);

    // Inaktiv: ein Konto, das seit 13 Monaten nichts getan hat.
    s.db.execute('UPDATE accounts SET last_active_at = ? WHERE email = ?', [
      DateTime.now().subtract(const Duration(days: 400)).millisecondsSinceEpoch,
      'bleibt@example.org',
    ]);
    final idle = await (await s.admin(
      admin,
      'admin/konten?aufraeumen=inaktiv&monate=12',
    )).readAsString();
    expect(idle, contains('bleibt@example.org'));
    expect(
      s.accounts.cleanupInactive(const Duration(days: 360)).single.email,
      'bleibt@example.org',
    );

    // Sicherheit: Werte prüfen, speichern, im Protokoll vermerken.
    final tooFew = await s.admin(admin, 'admin/sicherheit', {
      'lock': '1',
      'attempts': '2',
      'minutes': '15',
      'account_attempts': '50',
    });
    expect(await tooFew.readAsString(), contains('3 bis 100'));
    final secured = await s.admin(admin, 'admin/sicherheit', {
      'lock': '1',
      'attempts': '5',
      'minutes': '30',
      'account_attempts': '0',
      'firewall': '1',
    });
    expect(secured.headers['location'], '/admin/sicherheit?ok=sicherheit');
    expect(s.accounts.lockPolicy.attempts, 5);
    expect(s.accounts.lockPolicy.accountAttempts, 0);
    expect(s.accounts.flag('login_notify_off'), isTrue);
    expect(s.accounts.flag('firewall_off'), isFalse);
    final log = await (await s.admin(admin, 'admin/sicherheit')).readAsString();
    expect(log, contains('chef@example.org'));
    expect(log, contains('Einstellung geändert'));

    // Nur Admins dürfen das alles.
    final user = await _token(await s.login('bleibt@example.org'));
    expect((await s.admin(user, 'admin')).statusCode, 403);
    expect(
      (await s.admin(user, 'admin/registrierung', {
        'modus': 'open',
      })).statusCode,
      403,
    );
  });
}
