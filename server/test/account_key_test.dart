import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:mein_einkauf_server/accounts.dart';
import 'package:shelf/shelf.dart' show Response;
import 'package:mein_einkauf_server/server.dart';
import 'package:mein_einkauf_shared/mein_einkauf_shared.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'helpers.dart';

/// Anmeldung wie bei Bitwarden: Die App schickt statt des Passworts einen
/// daraus abgeleiteten Nachweis; der Kontoschlüssel öffnet auf neuen
/// Geräten alle Haushalte.
void main() {
  late Accounts accounts;
  late EinkaufServer s;
  const email = 'anna@example.net';
  late AccountSecret secret;

  setUpAll(() async => secret = await AccountSecret.derive(email, password));

  setUp(() {
    accounts = Accounts(sqlite3.openInMemory());
    s = EinkaufServer(accounts, [
      Uri.parse('https://einkauf.example.net'),
    ], registrationOpen: true);
  });

  Map<String, Object?> proof(AccountSecret secret) => {
    AccountProtocol.fieldAuth: secret.auth,
    AccountProtocol.fieldAccountKey: secret.keyPair.publicKey,
  };

  Future<Response> login(Map<String, Object?> body) => call(
    s,
    'POST',
    '/api/v1/login',
    body: {'email': email, 'device': 'Browser', ...body},
  );

  Future<String> registerWithProof() async {
    final created = await call(
      s,
      'POST',
      '/api/v1/register',
      body: {'email': email, ...proof(secret)},
    );
    expect(created.statusCode, 201);
    final response = await login(proof(secret));
    expect(response.statusCode, 200);
    return (await json(response))['token'] as String;
  }

  Map<String, Object?> row() => accounts.db.select(
    'SELECT kdf, password_hash FROM accounts WHERE email = ?',
    [email],
  ).single;

  test('Registrieren und anmelden ohne Passwort beim Server', () async {
    final token = await registerWithProof();
    expect(row()['kdf'], AccountSecret.version);
    // Das Passwort selbst passt genauso: Der Server leitet gleich ab.
    expect((await login({'password': password})).statusCode, 200);
    expect(
      (await login({AccountProtocol.fieldAuth: 'A' * 43})).statusCode,
      401,
    );
    // Kontoschlüssel angelegt, aber kein Gerät in der Liste.
    final info = await json(
      await call(s, 'GET', '/api/v1/account-key', token: token),
    );
    expect(info['public_key'], secret.keyPair.publicKey);
    final devices =
        (await json(
              await call(s, 'GET', '/api/v1/devices', token: token),
            ))['devices']!
            as List;
    expect(devices.map((d) => (d as Map)['name']), ['Browser', 'Browser']);
  });

  test('Unvollständige Anmeldung ändert keinen Kontoschlüssel', () async {
    final token = await registerWithProof();
    final id = await accountId(s, token);
    accounts.enableEmailTwoFactor(id);
    final other = await DeviceKeyPair.generate();
    final input = {
      ...proof(secret),
      AccountProtocol.fieldAccountKey: other.publicKey,
    };
    expect((await login(input)).statusCode, 401);
    expect((await login({...input, 'otp': 'falsch'})).statusCode, 401);
    expect(
      accounts.recoveryKey(id, accountKeyKind)?['public_key'],
      secret.keyPair.publicKey,
    );
    expect(
      await accounts.verifySecret(
        id,
        Secret.auth(secret.auth, accountKey: other.publicKey),
      ),
      SecretCheck.ok,
    );
    expect(
      accounts.recoveryKey(id, accountKeyKind)?['public_key'],
      secret.keyPair.publicKey,
    );
  });

  test('Älteres Konto: einmal mit Passwort, danach mit Nachweis', () async {
    // Wie vor der Umstellung: Hash des Passworts selbst, kein Kontoschlüssel.
    await accounts.register(email, const Secret.password(password));
    final salt = base64Url.encode(List.filled(16, 7));
    final hash = await Argon2id(
      parallelism: 1,
      memory: 19456,
      iterations: 2,
      hashLength: 32,
    ).deriveKeyFromPassword(password: password, nonce: base64Url.decode(salt));
    accounts.db.execute(
      'UPDATE accounts SET kdf = 0, salt = ?, password_hash = ?',
      [salt, base64UrlEncode(await hash.extractBytes())],
    );
    accounts.db.execute('DELETE FROM sessions');

    final upgrade = await login(proof(secret));
    expect(upgrade.statusCode, 409);
    expect((await json(upgrade))['code'], AccountProtocol.codePasswordUpgrade);
    expect((await login({'password': 'falsches-passwort'})).statusCode, 401);
    expect(row()['kdf'], 0);

    final token =
        (await json(await login({'password': password})))['token'] as String;
    expect(row()['kdf'], AccountSecret.version);
    expect((await login(proof(secret))).statusCode, 200);
    final info = await json(
      await call(s, 'GET', '/api/v1/account-key', token: token),
    );
    expect(info['public_key'], secret.keyPair.publicKey);
  });

  test('Neues Gerät öffnet den Haushalt mit dem Kontoschlüssel', () async {
    final phone = await registerWithProof();
    final id = await createHousehold(s, phone);
    final ring = KeyRing.single(HouseholdKey.generate());
    // Das Handy legt den Schlüsselbund für den Kontoschlüssel ab.
    final info = await json(
      await call(s, 'GET', '/api/v1/account-key', token: phone),
    );
    expect(info['households'], isEmpty);
    expect(
      (await call(
        s,
        'PUT',
        '/api/v1/households/$id/account-key',
        body: {
          'epoch': ring.currentEpoch,
          'data': await KeySeal.forDevice(ring, info['public_key']! as String),
        },
        token: phone,
      )).statusCode,
      204,
    );

    // Browser: anmelden, ableiten, öffnen.
    final again = await AccountSecret.derive(email, password);
    final browser = (await json(await login(proof(again))))['token'] as String;
    final listed = await json(
      await call(s, 'GET', '/api/v1/account-key', token: browser),
    );
    expect(listed['households'], [id]);
    final found = await json(
      await call(
        s,
        'GET',
        '/api/v1/households/$id/account-key',
        token: browser,
      ),
    );
    final opened = await KeySeal.openForDevice(
      (found['ring']! as Map)['data'] as String,
      again.keyPair,
    );
    expect(opened.currentEpoch, ring.currentEpoch);

    // Zweiter Haushalt auf demselben Gerät: weitere Sitzung ohne Passwort.
    final cloned = await call(
      s,
      'POST',
      '/api/v1/devices/current/session',
      token: browser,
    );
    expect(cloned.statusCode, 200);
    final second = (await json(cloned))['token'] as String;
    expect((await call(s, 'GET', '/api/v1/me', token: second)).statusCode, 200);
  });

  test(
    'Passwort ändern und zurücksetzen ersetzen den Kontoschlüssel',
    () async {
      final phone = await registerWithProof();
      final id = await createHousehold(s, phone);
      final ring = KeyRing.single(HouseholdKey.generate());
      await call(
        s,
        'PUT',
        '/api/v1/households/$id/account-key',
        body: {
          'epoch': ring.currentEpoch,
          'data': await KeySeal.forDevice(ring, secret.keyPair.publicKey),
        },
        token: phone,
      );
      const neu = 'ein-neues-passwort';
      final next = await AccountSecret.derive(email, neu);
      final changed = await call(
        s,
        'POST',
        '/api/v1/account/password',
        body: {
          'current_auth': secret.auth,
          'new_auth': next.auth,
          AccountProtocol.fieldAccountKey: next.keyPair.publicKey,
        },
        token: phone,
      );
      expect(changed.statusCode, 204);
      final info = await json(
        await call(s, 'GET', '/api/v1/account-key', token: phone),
      );
      expect(info['public_key'], next.keyPair.publicKey);
      // Der alte Schlüsselbund ist weg; das Gerät legt ihn neu ab.
      expect(info['households'], isEmpty);
      expect((await login(proof(next))).statusCode, 200);

      // Zurücksetzen per Link: Die App braucht dazu die E-Mail-Adresse.
      final account = accounts.accountByEmail(email)!;
      final issued = accounts.issueCode(
        account['id'] as String,
        CodePurpose.reset,
      )!;
      expect(accounts.resetEmail(issued.token!), email);
      final third = await AccountSecret.derive(email, 'drittes-passwort');
      expect(
        await accounts.resetPassword(
          token: issued.token!,
          email: 'jemand@example.net',
          secret: Secret.auth(third.auth, accountKey: third.keyPair.publicKey),
        ),
        CodeStatus.invalid,
      );
      expect(
        await accounts.resetPassword(
          token: issued.token!,
          email: email,
          secret: Secret.auth(third.auth, accountKey: third.keyPair.publicKey),
        ),
        CodeStatus.ok,
      );
      expect(
        accounts.recoveryKey(
          account['id'] as String,
          accountKeyKind,
        )?['public_key'],
        third.keyPair.publicKey,
      );
      expect((await login(proof(third))).statusCode, 200);
    },
  );
}
