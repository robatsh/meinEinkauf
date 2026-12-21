// Optionale Zwei-Faktor-Anmeldung: Authenticator-App, Code per E-Mail,
// Wiederherstellungscodes, Passwort vergessen und der Notausgang für den
// Betreiber.
import 'package:mein_einkauf_server/accounts.dart';
import 'package:mein_einkauf_server/mail.dart';
import 'package:mein_einkauf_server/server.dart';
import 'package:mein_einkauf_shared/mein_einkauf_shared.dart';
import 'package:shelf/shelf.dart' show Request, Response;
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'helpers.dart';

class _Outbox implements Mailer {
  final mails = <Mail>[];

  @override
  Future<void> send(SmtpSettings settings, Mail mail) async => mails.add(mail);

  String lastCode() =>
      RegExp(r'\b(\d{6})\b').firstMatch(mails.last.text)!.group(1)!;
}

void main() {
  const email = 'anna@example.net';
  late Accounts accounts;
  late EinkaufServer s;
  late _Outbox outbox;
  late String token;

  setUp(() async {
    outbox = _Outbox();
    accounts = Accounts(sqlite3.openInMemory());
    s = EinkaufServer(
      accounts,
      [Uri.parse('https://einkauf.example.net')],
      registrationOpen: true,
      mailer: outbox,
    );
    accounts.setSetting('smtp_host', 'smtp.example.net');
    accounts.setSetting('smtp_from', 'einkauf@example.net');
    token = await deviceAccount(s, email);
  });

  Future<Response> login({String? otp, String device = 'Neu'}) => call(
    s,
    'POST',
    '/api/v1/login',
    body: {'email': email, 'password': password, 'device': device, 'otp': ?otp},
  );

  Future<Response> post(String path, [Map<String, Object?> body = const {}]) =>
      call(s, 'POST', '/api/v1/$path', token: token, body: body);

  Future<String?> code(Response response) async =>
      (await json(response))['code'] as String?;

  /// Richtet die Authenticator-App ein; liefert Geheimnis und Codes.
  Future<({String secret, List<String> backup})> enableTotp() async {
    final started = await json(
      await post('account/two-factor/totp', {'password': password}),
    );
    final secret = started['secret'] as String;
    expect(started['uri'], startsWith('otpauth://totp/'));
    final confirmed = await post('account/two-factor/confirm', {
      'otp': TwoFactor.codeAt(secret, DateTime.now()),
    });
    expect(confirmed.statusCode, 200);
    final backup = ((await json(confirmed))['backup_codes'] as List)
        .cast<String>();
    return (secret: secret, backup: backup);
  }

  test('Einrichtung ist an Sitzung und Ablauf gebunden und begrenzt', () async {
    final started = await json(
      await post('account/two-factor/totp', {'password': password}),
    );
    final otp = TwoFactor.codeAt(started['secret'] as String, DateTime.now());
    final other = (await json(await login()))['token'] as String;
    const path = 'account/two-factor/confirm';
    expect(
      (await call(
        s,
        'POST',
        '/api/v1/$path',
        token: other,
        body: {'otp': otp},
      )).statusCode,
      400,
    );
    accounts.db.execute('UPDATE accounts SET totp_pending_until = 0');
    expect((await post(path, {'otp': otp})).statusCode, 400);
    for (var i = 0; i < 3; i++) {
      expect((await post(path, {'otp': 'falsch'})).statusCode, 400);
    }
    expect((await post(path, {'otp': otp})).statusCode, 429);
    expect(accounts.twoFactor(await accountId(s, token)), isNull);
  });

  test('Authenticator-App: ohne Code keine neue Anmeldung', () async {
    // Falsches Passwort beim Einrichten.
    expect(
      (await post('account/two-factor/totp', {
        'password': 'falsch',
      })).statusCode,
      403,
    );
    final totp = await enableTotp();
    expect(totp.backup, hasLength(10));
    expect(accounts.twoFactor(await accountId(s, token)), TwoFactorMethod.totp);

    final missing = await login();
    expect(missing.statusCode, 401);
    expect(await code(missing), AccountProtocol.codeSecondFactorTotp);
    final wrong = await login(otp: '000000');
    expect(await code(wrong), AccountProtocol.codeSecondFactorInvalid);

    // Der Code von eben ist beim Einrichten verbraucht: Erst der nächste
    // Zeitschritt gilt. Darum hier ein Wiederherstellungscode …
    final backup = totp.backup.first;
    expect((await login(otp: backup.toLowerCase())).statusCode, 200);
    // … und der gilt nur einmal.
    expect((await login(otp: backup)).statusCode, 401);
    // Der nächste App-Code gilt, aber auch er nur einmal.
    final next = TwoFactor.codeAt(
      totp.secret,
      DateTime.now().add(const Duration(seconds: 30)),
    );
    expect((await login(otp: next)).statusCode, 200);
    expect((await login(otp: next)).statusCode, 401);

    // Bereits angemeldete Geräte laufen weiter.
    expect((await call(s, 'GET', '/api/v1/me', token: token)).statusCode, 200);
    final state = await json(
      await call(s, 'GET', '/api/v1/account/two-factor', token: token),
    );
    expect(state['method'], 'totp');
    expect(state['backup_codes'], 9);
  });

  test('Code per E-Mail bei jeder neuen Anmeldung', () async {
    final enabled = await post('account/two-factor/email', {
      'password': password,
    });
    expect(enabled.statusCode, 200);
    final missing = await login();
    expect(await code(missing), AccountProtocol.codeSecondFactorEmail);
    await Future<void>.delayed(Duration.zero);
    final mailed = outbox.lastCode();
    expect(outbox.mails.last.subject, contains('Anmeldecode'));
    expect((await login(otp: mailed)).statusCode, 200);
    // Verbraucht.
    expect((await login(otp: mailed)).statusCode, 401);
  });

  test('Ausschalten nur mit Passwort', () async {
    await enableTotp();
    final off = await call(
      s,
      'DELETE',
      '/api/v1/account/two-factor',
      token: token,
      body: {'password': 'falsch'},
    );
    expect(off.statusCode, 403);
    expect(
      (await call(
        s,
        'DELETE',
        '/api/v1/account/two-factor',
        token: token,
        body: {'password': password},
      )).statusCode,
      204,
    );
    expect((await login()).statusCode, 200);
  });

  test('Passwort vergessen braucht bei der App deren Code', () async {
    final totp = await enableTotp();
    expect(
      (await call(
        s,
        'POST',
        '/api/v1/password/forgot',
        body: {'email': email},
      )).statusCode,
      204,
    );
    await Future<void>.delayed(Duration.zero);
    final mailCode = outbox.lastCode();
    Future<Response> reset([String? otp]) => call(
      s,
      'POST',
      '/api/v1/password/reset',
      body: {
        'email': email,
        'code': mailCode,
        'password': 'ganz-neues-passwort',
        'otp': ?otp,
      },
    );
    expect(await code(await reset()), AccountProtocol.codeSecondFactorTotp);
    expect(
      await code(await reset('000000')),
      AccountProtocol.codeSecondFactorInvalid,
    );
    // Der Mail-Code ist dabei nicht verbraucht.
    expect((await reset(totp.backup.first)).statusCode, 204);
  });

  test('Betreiber schaltet 2FA ab', () async {
    await enableTotp();
    final id = await accountId(s, token);
    expect(accounts.disableTwoFactor(id), isTrue);
    expect(accounts.disableTwoFactor(id), isFalse);
    expect((await login()).statusCode, 200);
  });

  test('Server-Webseite fragt nach dem Code', () async {
    final web = EinkaufServer(
      accounts,
      const [],
      registrationOpen: true,
      mailer: outbox,
    );
    final totp = await enableTotp();
    Future<Response> form(Map<String, String> fields) async => web.handle(
      Request(
        'POST',
        Uri.parse('http://127.0.0.1:8080/login'),
        body: Uri(queryParameters: fields).query,
        headers: {
          'host': '127.0.0.1:8080',
          'origin': 'http://127.0.0.1:8080',
          'content-type': 'application/x-www-form-urlencoded',
        },
      ),
    );
    final asked = await form({'email': email, 'password': password});
    final page = await asked.readAsString();
    expect(page, contains('name="otp"'));
    expect(page, contains('value="$email"'));
    final done = await form({
      'email': email,
      'password': password,
      'otp': totp.backup.last,
    });
    expect(done.statusCode, 303);
    expect(done.headers['set-cookie'], contains('session='));
  });

  test('TOTP nach RFC 6238 (Testvektor)', () {
    // Geheimnis "12345678901234567890", Zeit 59 s → 94287082 (8 Stellen),
    // also 287082 mit sechs Stellen.
    const secret = 'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ';
    expect(
      TwoFactor.codeAt(secret, DateTime.fromMillisecondsSinceEpoch(59000)),
      '287082',
    );
  });
}
