import 'package:mein_einkauf_server/accounts.dart';
import 'package:mein_einkauf_server/server.dart';
import 'package:mein_einkauf_shared/mein_einkauf_shared.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  late Accounts accounts;
  late EinkaufServer s;

  setUp(() {
    accounts = Accounts(sqlite3.openInMemory());
    s = EinkaufServer(accounts, [
      Uri.parse('https://einkauf.example.net'),
    ], registrationOpen: true);
  });

  Future<Map<String, Object?>> recovery(String token) async =>
      json(await call(s, 'GET', '/api/v1/recovery', token: token));

  /// Legt einen Wiederherstellungsschlüssel an; liefert Code und Geräte-ID.
  Future<({RecoveryCode code, String deviceId})> createKey(String token) async {
    final code = RecoveryCode.generate();
    final created = await call(
      s,
      'PUT',
      '/api/v1/recovery',
      body: {'public_key': (await code.keyPair()).publicKey},
      token: token,
    );
    expect(created.statusCode, 200);
    return (code: code, deviceId: (await json(created))['device_id'] as String);
  }

  Future<int> epochOf(String id) async =>
      accounts.db.select('SELECT key_epoch FROM households WHERE id = ?', [
            id,
          ]).single['key_epoch']
          as int;

  test('Anlegen, Schlüsselbund ablegen, auf neuem Gerät öffnen', () async {
    final phone = await deviceAccount(s, 'solo@example.net');
    final id = await createHousehold(s, phone);
    // Wie die App: eigenen Geräteschlüssel hinterlegen.
    await call(
      s,
      'PUT',
      '/api/v1/devices/current/key',
      body: {'public_key': (await DeviceKeyPair.generate()).publicKey},
      token: phone,
    );
    expect((await recovery(phone))['public_key'], isNull);

    final key = await createKey(phone);
    final info = await recovery(phone);
    expect(info['device_id'], key.deviceId);
    expect(info['households'], isEmpty);
    // In der Geräteliste sichtbar und gekennzeichnet, in der Statistik nicht.
    final devices =
        (await json(
              await call(s, 'GET', '/api/v1/devices', token: phone),
            ))['devices']!
            as List;
    expect(
      devices.where((d) => (d as Map)['recovery'] == true).single['name'],
      recoveryDeviceName,
    );
    expect(accounts.deviceCount, 1);

    // Ganzen Schlüsselbund für den Wiederherstellungsschlüssel ablegen.
    final ring = KeyRing.single(HouseholdKey.generate());
    final pair = await key.code.keyPair();
    final sealed = await KeySeal.forDevice(ring, pair.publicKey);
    final wrongEpoch = await call(
      s,
      'PUT',
      '/api/v1/households/$id/recovery',
      body: {'epoch': 5, 'data': sealed},
      token: phone,
    );
    expect(wrongEpoch.statusCode, 409);
    expect(
      (await call(
        s,
        'PUT',
        '/api/v1/households/$id/recovery',
        body: {'epoch': await epochOf(id), 'data': sealed},
        token: phone,
      )).statusCode,
      204,
    );
    expect((await recovery(phone))['households'], [id]);

    // Schlüsselwechsel: Der Wiederherstellungsschlüssel ist ein Empfänger
    // wie jedes Gerät; ohne seinen Umschlag lehnt der Server ab.
    final members =
        (await json(
              await call(
                s,
                'GET',
                '/api/v1/households/$id/devices',
                token: phone,
              ),
            ))['devices']!
            as List;
    expect(members.map((d) => (d as Map)['device_id']), contains(key.deviceId));
    final next = HouseholdKey.generate();
    final epoch = await epochOf(id) + 1;
    final phoneDevice = members
        .map((d) => d as Map)
        .firstWhere(
          (d) => d['recovery'] == false && d['account_key'] == false,
        )['device_id'];
    // Den Kontoschlüssel legt der Server bei der Registrierung an; auch er
    // bekommt einen Umschlag.
    final accountDevice = members
        .map((d) => d as Map)
        .firstWhere((d) => d['account_key'] == true)['device_id'];
    final withoutRecovery = await call(
      s,
      'POST',
      '/api/v1/households/$id/keys',
      body: {
        'epoch': epoch,
        'envelopes': [
          {'device_id': phoneDevice, 'data': 'AAAA'},
          {'device_id': accountDevice, 'data': 'AAAA'},
        ],
      },
      token: phone,
    );
    expect(withoutRecovery.statusCode, 409);
    final rotated = await call(
      s,
      'POST',
      '/api/v1/households/$id/keys',
      body: {
        'epoch': epoch,
        'envelopes': [
          {'device_id': phoneDevice, 'data': 'AAAA'},
          {'device_id': accountDevice, 'data': 'AAAA'},
          {
            'device_id': key.deviceId,
            'data': await KeySeal.forDevice(
              KeyRing({epoch: next}),
              pair.publicKey,
            ),
          },
        ],
      },
      token: phone,
    );
    expect(rotated.statusCode, 204);

    // Handy weg: abmelden. Passwort vergessen löscht Sitzungen, aber nicht
    // den Wiederherstellungsschlüssel.
    await call(s, 'POST', '/api/v1/logout', token: phone);
    final account = accounts.accountByEmail('solo@example.net')!;
    final issued = accounts.issueCode(
      account['id'] as String,
      CodePurpose.reset,
    )!;
    expect(
      await accounts.resetPassword(
        email: 'solo@example.net',
        code: issued.code,
        secret: const Secret.password('ganz-neues-passwort'),
      ),
      CodeStatus.ok,
    );
    expect(accounts.recoveryKey(account['id'] as String), isNotNull);
    // Kein Gerät mehr, aber noch lesbar: nicht verwaist.
    expect(accounts.orphanedHouseholds(), isEmpty);

    // Neues Gerät: anmelden, Umschläge holen, mit dem Code öffnen.
    final login = await call(
      s,
      'POST',
      '/api/v1/login',
      body: {
        'email': 'solo@example.net',
        'password': 'ganz-neues-passwort',
        'device': 'Neues Handy',
      },
    );
    final fresh = (await json(login))['token'] as String;
    final stored = await json(
      await call(s, 'GET', '/api/v1/households/$id/recovery', token: fresh),
    );
    final typed = RecoveryCode.parse(key.code.format())!;
    final device = await typed.keyPair();
    var restored = await KeySeal.openForDevice(
      (stored['ring']! as Map)['data'] as String,
      device,
    );
    for (final envelope in stored['envelopes']! as List) {
      restored = restored.merge(
        await KeySeal.openForDevice(
          (envelope as Map)['data'] as String,
          device,
        ),
      );
    }
    expect(restored.keys.keys, [1, epoch]);
    expect(restored.keys[1]!.bytes, ring.keys[1]!.bytes);
    expect(restored.keys[epoch]!.bytes, next.bytes);
  });

  test('Passwort ändern und Sperren behalten ihn, Löschen nicht', () async {
    final phone = await deviceAccount(s, 'solo@example.net');
    final id = await createHousehold(s, phone);
    await createKey(phone);
    final accountId =
        accounts.accountByEmail('solo@example.net')!['id'] as String;

    expect(
      (await call(
        s,
        'POST',
        '/api/v1/account/password',
        body: {'current': password, 'new': 'noch-ein-passwort'},
        token: phone,
      )).statusCode,
      204,
    );
    expect(accounts.recoveryKey(accountId), isNotNull);
    accounts.setDisabled(accountId, true);
    accounts.setDisabled(accountId, false);
    expect(accounts.recoveryKey(accountId), isNotNull);

    // Ein Token für ihn gibt es nicht; er hinterlegt auch keinen Schlüssel.
    expect(
      (await call(
        s,
        'PUT',
        '/api/v1/recovery',
        body: {'public_key': 'kurz'},
        token: await deviceAccount(s, 'zweiter@example.net'),
      )).statusCode,
      400,
    );

    final again =
        (await json(
              await call(
                s,
                'POST',
                '/api/v1/login',
                body: {
                  'email': 'solo@example.net',
                  'password': 'noch-ein-passwort',
                  'device': 'Handy',
                },
              ),
            ))['token']
            as String;
    accounts.db.execute('UPDATE households SET rotation_needed = 0');
    expect(
      (await call(s, 'DELETE', '/api/v1/recovery', token: again)).statusCode,
      204,
    );
    expect(accounts.recoveryKey(accountId), isNull);
    // Alter Code soll nichts Neues mehr bekommen: Schlüsselwechsel.
    expect(
      accounts.db.select(
        'SELECT rotation_needed FROM households WHERE id = ?',
        [id],
      ).single['rotation_needed'],
      1,
    );
    expect(
      (await call(
        s,
        'GET',
        '/api/v1/households/$id/recovery',
        token: again,
      )).statusCode,
      404,
    );
    expect(
      (await call(s, 'DELETE', '/api/v1/recovery', token: again)).statusCode,
      404,
    );
  });

  test(
    'Mitglied verlässt den Haushalt: sein Schlüsselbund dort ist weg',
    () async {
      final owner = await deviceAccount(s, 'chef@example.net');
      final member = await deviceAccount(s, 'mit@example.net');
      final id = await createHousehold(s, owner);
      await join(s, id, owner, member);
      final key = await createKey(member);
      final sealed = await KeySeal.forDevice(
        KeyRing.single(HouseholdKey.generate()),
        (await key.code.keyPair()).publicKey,
      );
      await call(
        s,
        'PUT',
        '/api/v1/households/$id/recovery',
        body: {'epoch': await epochOf(id), 'data': sealed},
        token: member,
      );
      expect((await recovery(member))['households'], [id]);
      // Fremde Apps bekommen für ihn keine Umschläge.
      expect(
        accounts.apiRecipients(id).map((d) => d['device_id']),
        isNot(contains(key.deviceId)),
      );
      final memberId = accounts.accountByEmail('mit@example.net')!['id'];
      expect(
        (await call(
          s,
          'DELETE',
          '/api/v1/households/$id/members/$memberId',
          token: owner,
        )).statusCode,
        204,
      );
      expect((await recovery(member))['households'], isEmpty);
    },
  );
}
