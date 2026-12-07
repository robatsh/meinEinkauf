import 'dart:convert';
import 'dart:io';

import 'package:mein_einkauf_server/accounts.dart';
import 'package:mein_einkauf_server/schema.dart';
import 'package:mein_einkauf_server/server.dart';
import 'package:mein_einkauf_shared/mein_einkauf_shared.dart';
import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  test('Migration hebt eine v1-Datenbank mit Daten auf v2', () {
    final db = sqlite3.openInMemory();
    db.execute(migrations.first);
    db.execute('''
      INSERT INTO accounts VALUES ('a1', 'a@example.net', 's', 'h', 1);
      INSERT INTO sessions VALUES ('t', 'a1', 9999999999999);
      INSERT INTO households VALUES ('h1', 'Zuhause');
      INSERT INTO memberships VALUES ('h1', 'a1', 'owner');
    ''');
    expect(userVersion(db), 0);
    final accounts = Accounts(db);
    expect(userVersion(db), schemaVersion);
    final account = db.select('SELECT * FROM accounts').single;
    expect(account['email'], 'a@example.net');
    expect(account['is_admin'], 1);
    expect(account['disabled'], 0);
    expect(account['created_at'], greaterThan(0));
    // Bestandskonten gelten als bestätigt (Schema 7), sonst sperrte die
    // E-Mail-Bestätigung alle aus.
    expect(account['email_verified_at'], isNotNull);
    expect(account['last_active_at'], greaterThan(0));
    expect(db.select('SELECT * FROM sessions'), isEmpty);
    expect(accounts.householdSeq('h1'), 0);
    expect(accounts.households('a1').single['members'], 1);
    expect(accounts.role('h1', 'a1'), 'owner');
    expect(db.select('SELECT * FROM sync_records'), isEmpty);
    expect(db.select('SELECT * FROM invitations'), isEmpty);
    // Erneuter Start ändert nichts.
    Accounts(db);
    expect(userVersion(db), schemaVersion);
  });

  test('Migration hebt eine v2-Datenbank mit Daten auf v3', () {
    final db = sqlite3.openInMemory();
    db.execute(migrations[0]);
    db.execute(migrations[1]);
    db.execute('PRAGMA user_version = 2');
    db.execute('''
      INSERT INTO accounts (id, email, salt, password_hash, created_at)
        VALUES ('a1', 'a@example.net', 's', 'h', 1);
      INSERT INTO sessions VALUES ('t', 's1', 'a1', 'Telefon', 1, 1, NULL);
      INSERT INTO households (id, name, created_at, seq)
        VALUES ('h1', 'Zuhause', 1, 7);
      INSERT INTO memberships VALUES ('h1', 'a1', 'owner', 1);
      INSERT INTO invitations VALUES ('i', 'h1', 'a1', 9999999999999, NULL, NULL);
      INSERT INTO sync_records VALUES ('h1', 'item', 'x', 'content', 'z', 'd', 7);
    ''');
    final accounts = Accounts(db);
    expect(userVersion(db), schemaVersion);
    final household = db.select('SELECT * FROM households').single;
    expect(household['seq'], 7);
    expect(household['key_epoch'], 1);
    expect(household['rotation_needed'], 0);
    expect(household['purge_seq'], 0);
    expect(
      db.select('SELECT public_key FROM sessions').single['public_key'],
      isNull,
    );
    expect(
      db.select('SELECT keyring FROM invitations').single['keyring'],
      isNull,
    );
    expect(accounts.householdDevices('h1').single['name'], 'Telefon');
    expect(db.select('SELECT * FROM key_envelopes'), isEmpty);
    expect(db.select('SELECT * FROM sync_records'), hasLength(1));
  });

  test(
    'Anmeldung bindet die Sitzung an die geprüfte Passwortversion',
    () async {
      final accounts = Accounts(sqlite3.openInMemory());
      addTearDown(accounts.db.dispose);
      await accounts.register('test@example.net', Secret.password(password));
      final login = accounts.login(
        'test@example.net',
        Secret.password(password),
        device: 'Telefon',
      );
      // Simuliert eine bereits abgeschlossene Änderung während der Hashprüfung.
      accounts.db.execute("UPDATE accounts SET password_hash = 'geändert'");
      expect((await login).status, LoginStatus.invalid);
      expect(accounts.deviceCount, 0);
    },
  );

  group('API', () {
    late EinkaufServer s;
    late String a, b, c;

    setUpAll(() async {
      s = newServer(pageSize: 2);
      a = await deviceAccount(s, 'a@example.net');
      b = await deviceAccount(s, 'b@example.net');
      c = await deviceAccount(s, 'c@example.net');
    });

    test('Gerätesitzung auflisten und widerrufen', () async {
      final me = await json(await call(s, 'GET', '/api/v1/me', token: a));
      expect(me['email'], 'a@example.net');
      expect(me['created_at'], isA<String>());
      final web = await json(
        await call(
          s,
          'POST',
          '/api/v1/login',
          body: {'email': 'a@example.net', 'password': password},
        ),
      );
      expect(web['expires_in'], Accounts.sessionLifetime.inSeconds);
      final devices =
          (await json(
                await call(s, 'GET', '/api/v1/devices', token: a),
              ))['devices']
              as List;
      expect(devices, hasLength(1));
      final device = devices.single as Map;
      expect(device['name'], 'Testgerät');
      expect(device['current'], isTrue);
      final webToken = web['token'] as String;
      final revoked = await call(
        s,
        'DELETE',
        '/api/v1/devices/${device['id']}',
        token: webToken,
      );
      expect(revoked.statusCode, 204);
      expect((await call(s, 'GET', '/api/v1/me', token: a)).statusCode, 401);
      final again = await call(
        s,
        'DELETE',
        '/api/v1/devices/${device['id']}',
        token: webToken,
      );
      expect(again.statusCode, 404);
      a = webToken;
    });

    test('4 gleichzeitige Anmeldungen warten statt 429', () async {
      final results = await Future.wait([
        for (var i = 0; i < 4; i++)
          call(
            s,
            'POST',
            '/api/v1/login',
            body: {'email': 'b@example.net', 'password': password},
          ),
      ]);
      expect(results.map((r) => r.statusCode), everyElement(200));
    });

    test('Einladung erstellen und einmalig einlösen', () async {
      final id = await createHousehold(s, a);
      final missing = await call(
        s,
        'POST',
        '/api/v1/households/$id/invitations',
        body: {},
        token: a,
      );
      expect(missing.statusCode, 400);
      final invite = await json(
        await call(
          s,
          'POST',
          '/api/v1/households/$id/invitations',
          body: {'keyring': 'ring_1-A'},
          token: a,
        ),
      );
      expect(invite['token'], hasLength(43));
      expect(DateTime.parse(invite['expires_at'] as String).isUtc, isTrue);
      final accepted = await call(
        s,
        'POST',
        '/api/v1/invitations/accept',
        body: {'token': invite['token']},
        token: b,
      );
      expect(await json(accepted), {
        'id': id,
        'name': 'Zuhause',
        'role': 'member',
        'keyring': 'ring_1-A',
      });
      final second = await call(
        s,
        'POST',
        '/api/v1/invitations/accept',
        body: {'token': invite['token']},
        token: c,
      );
      expect(second.statusCode, 404);
      // Abgebrochener Beitritt: dasselbe Konto bekommt den Schlüsselbund
      // noch einmal.
      final retry = await call(
        s,
        'POST',
        '/api/v1/invitations/accept',
        body: {'token': invite['token']},
        token: b,
      );
      expect((await json(retry))['keyring'], 'ring_1-A');
      final members =
          (await json(
                await call(
                  s,
                  'GET',
                  '/api/v1/households/$id/members',
                  token: b,
                ),
              ))['members']
              as List;
      expect(members.map((m) => (m as Map)['role']), ['owner', 'member']);

      // Entfernt: erneutes Einlösen holt ihn nicht zurück.
      final bId = (members[1] as Map)['account_id'];
      expect(
        (await call(
          s,
          'DELETE',
          '/api/v1/households/$id/members/$bId',
          token: a,
        )).statusCode,
        204,
      );
      final again = await call(
        s,
        'POST',
        '/api/v1/invitations/accept',
        body: {'token': invite['token']},
        token: b,
      );
      expect(again.statusCode, 404);
    });

    test('Sync: LWW, Seiten, Nichtmitglied, cursor_ahead', () async {
      final id = await createHousehold(s, a);
      await join(s, id, a, b);
      final path = '/api/v1/households/$id/sync';
      var response = await json(
        await call(
          s,
          'POST',
          path,
          token: a,
          body: {
            'since': 0,
            'changes': [
              change('x', hlc(2000), 'neu'),
              change('y', hlc(1000), 'y1'),
              change('z', hlc(1000), 'z1'),
            ],
          },
        ),
      );
      expect(response['more'], isTrue);
      expect(response['cursor'], 2);
      expect((response['changes'] as List), hasLength(2));

      // Älterer HLC von b wird ignoriert, neuerer übernommen.
      response = await json(
        await call(
          s,
          'POST',
          path,
          token: b,
          body: {
            'since': 2,
            'changes': [
              change('x', hlc(1500), 'alt'),
              change('y', hlc(3000), 'y2'),
            ],
          },
        ),
      );
      final sync = SyncResponse.fromJson(response);
      expect(sync.more, isFalse);
      expect(sync.cursor, 4);
      expect(sync.changes.map((c) => '${c.id}=${c.data}@${c.seq}'), [
        'z=z1@3',
        'y=y2@4',
      ]);
      final all = SyncResponse.fromJson(
        await json(await call(s, 'POST', path, token: b, body: {'since': 3})),
      );
      expect(all.changes.single.data, 'y2');
      final x = await json(
        await call(s, 'POST', path, token: a, body: {'since': 0}),
      );
      expect((x['changes'] as List).first, containsPair('data', 'neu'));

      final stranger = await call(
        s,
        'POST',
        path,
        token: c,
        body: {'since': 0},
      );
      expect(stranger.statusCode, 404);
      final ahead = await call(s, 'POST', path, token: a, body: {'since': 99});
      expect(ahead.statusCode, 409);
      expect((await json(ahead))['code'], 'cursor_ahead');
      final invalid = await call(
        s,
        'POST',
        path,
        token: a,
        body: {
          'since': 0,
          'changes': [change('x', 'kaputt', 'd')],
        },
      );
      expect(invalid.statusCode, 400);
    });

    test('wait wird durch Sync geweckt', () async {
      final id = await createHousehold(s, a);
      final watch = Stopwatch()..start();
      final waiting = call(
        s,
        'GET',
        '/api/v1/households/$id/wait?since=0',
        token: a,
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await call(
        s,
        'POST',
        '/api/v1/households/$id/sync',
        token: a,
        body: {
          'since': 0,
          'changes': [change('w', hlc(1), 'd')],
        },
      );
      expect(await json(await waiting), {'cursor': 1, 'inbox': 0});
      expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
      // Ohne Änderung nach Ablauf der Wartezeit die aktuelle seq.
      final idle = await call(
        s,
        'GET',
        '/api/v1/households/$id/wait?since=1',
        token: a,
      );
      expect(await json(idle), {'cursor': 1, 'inbox': 0});
    });

    test(
      'Letzter Verwalter kann nicht gehen, solange andere da sind',
      () async {
        final id = await createHousehold(s, a);
        await join(s, id, a, b);
        final members = '/api/v1/households/$id/members';
        final me = (await json(
          await call(s, 'GET', '/api/v1/me', token: a),
        ))['id'];
        final other = (await json(
          await call(s, 'GET', '/api/v1/me', token: b),
        ))['id'];
        final leave = await call(s, 'DELETE', '$members/$me', token: a);
        expect(leave.statusCode, 409);
        expect(
          (await call(s, 'DELETE', '$members/$me', token: b)).statusCode,
          403,
        );
        expect(
          (await call(s, 'DELETE', '$members/$other', token: b)).statusCode,
          204,
        );
        expect(
          (await call(s, 'DELETE', '$members/$me', token: a)).statusCode,
          204,
        );
        expect(s.accounts.householdSeq(id), isNull);
      },
    );

    test('Geräteschlüssel und Schlüsselwechsel', () async {
      final key = 'A' * 43;
      final putKey = '/api/v1/devices/current/key';
      expect(
        (await call(
          s,
          'PUT',
          putKey,
          body: {'public_key': key},
          token: a,
        )).statusCode,
        400,
      );
      expect(
        (await call(
          s,
          'PUT',
          putKey,
          body: {'public_key': 'kurz'},
          token: b,
        )).statusCode,
        400,
      );
      expect(
        (await call(
          s,
          'PUT',
          putKey,
          body: {'public_key': key},
          token: b,
        )).statusCode,
        204,
      );
      expect(
        (await call(
          s,
          'PUT',
          putKey,
          token: b,
          body: {'public_key': (await DeviceKeyPair.generate()).publicKey},
        )).statusCode,
        409,
      );
      final id = await createHousehold(s, b);
      await join(s, id, b, c);
      final bDevice = await deviceId(s, b);
      final cDevice = await deviceId(s, c);
      final devices =
          (await json(
                await call(
                  s,
                  'GET',
                  '/api/v1/households/$id/devices',
                  token: c,
                ),
              ))['devices']
              as List;
      // Kontoschlüssel (vom Server bei der Registrierung angelegt) sind
      // Empfänger wie Geräte, hier aber nicht gemeint.
      final accountKeys = {
        for (final d in devices.cast<Map>())
          if (d['account_key'] == true) d['device_id'] as String: 'ak',
      };
      expect(accountKeys, hasLength(2));
      expect(devices.where((d) => (d as Map)['account_key'] == false), [
        {
          'device_id': bDevice,
          'account_id': await accountId(s, b),
          'email': 'b@example.net',
          'name': 'Testgerät',
          'public_key': key,
          'recovery': false,
          'account_key': false,
        },
        containsPair('public_key', null),
      ]);
      expect(
        (await call(
          s,
          'GET',
          '/api/v1/households/$id/devices',
          token: a,
        )).statusCode,
        404,
      );

      expect(
        (await call(
          s,
          'PUT',
          putKey,
          token: c,
          body: {'public_key': key},
        )).statusCode,
        204,
      );
      final open = await invite(s, id, b);
      final keys = '/api/v1/households/$id/keys';
      Future<Response> rotate(int epoch, Map<String, String> envelopes) => call(
        s,
        'POST',
        keys,
        token: b,
        body: {
          'epoch': epoch,
          'envelopes': [
            for (final MapEntry(:key, :value) in {
              ...accountKeys,
              ...envelopes,
            }.entries)
              {'device_id': key, 'data': value},
          ],
        },
      );
      final conflict = await rotate(3, {bDevice: 'eb'});
      expect(conflict.statusCode, 409);
      expect((await json(conflict))['code'], SyncProtocol.codeEpochConflict);
      expect((await rotate(2, {'fremd': 'x'})).statusCode, 400);
      expect((await rotate(2, {bDevice: 'eb'})).statusCode, 409);
      expect((await rotate(2, {bDevice: 'eb', cDevice: 'ec'})).statusCode, 204);
      expect((await rotate(2, {bDevice: 'eb'})).statusCode, 409);

      Future<List<Object?>> envelopes(String token, int after) async =>
          (await json(
                await call(s, 'GET', '$keys?after=$after', token: token),
              ))['envelopes']
              as List;
      expect(await envelopes(b, 0), [
        {'epoch': 2, 'data': 'eb'},
      ]);
      expect(await envelopes(c, 1), [
        {'epoch': 2, 'data': 'ec'},
      ]);
      expect(await envelopes(c, 2), isEmpty);
      final accepted = await call(
        s,
        'POST',
        '/api/v1/invitations/accept',
        body: {'token': open['token']},
        token: a,
      );
      expect(accepted.statusCode, 404);
      final households =
          (await json(
                await call(s, 'GET', '/api/v1/households', token: c),
              ))['households']
              as List;
      expect(
        households.firstWhere((h) => (h as Map)['id'] == id),
        containsPair('key_epoch', 2),
      );
    });

    test('Rollenwechsel und Rotation nach Entfernen', () async {
      final id = await createHousehold(s, b);
      await join(s, id, b, c);
      final bId = await accountId(s, b);
      final cId = await accountId(s, c);
      final members = '/api/v1/households/$id/members';
      Future<Response> setRole(String token, String target, String role) =>
          call(
            s,
            'PATCH',
            '$members/$target',
            token: token,
            body: {'role': role},
          );
      expect((await setRole(c, cId, 'owner')).statusCode, 403);
      final last = await setRole(b, bId, 'member');
      expect(last.statusCode, 409);
      expect((await json(last))['code'], SyncProtocol.codeLastOwner);
      expect(await json(await setRole(b, cId, 'owner')), {
        'account_id': cId,
        'email': 'c@example.net',
        'role': 'owner',
        'me': false,
      });
      expect((await setRole(b, bId, 'member')).statusCode, 200);
      expect((await setRole(c, 'niemand', 'member')).statusCode, 404);

      var response = await sync(s, id, c, {'since': 0});
      expect(response['rotate'], isFalse);
      final oldLink = await invite(s, id, b);
      expect(
        (await call(s, 'DELETE', '$members/$bId', token: c)).statusCode,
        204,
      );
      final expired = await call(
        s,
        'POST',
        '/api/v1/invitations/accept',
        token: b,
        body: {'token': oldLink['token']},
      );
      expect(expired.statusCode, 404);
      expect(
        (await call(
          s,
          'POST',
          '/api/v1/households/$id/invitations',
          token: c,
          body: {'keyring': 'alt'},
        )).statusCode,
        409,
      );
      response = await sync(s, id, c, {'since': 0});
      expect(response['rotate'], isTrue);
      expect(response['key_epoch'], 1);
      expect(
        (await call(
          s,
          'PUT',
          '/api/v1/devices/current/key',
          token: c,
          body: {'public_key': 'A' * 43},
        )).statusCode,
        204,
      );
      final stored = await call(
        s,
        'POST',
        '/api/v1/households/$id/keys',
        token: c,
        body: {
          'epoch': 2,
          'envelopes': [
            {'device_id': await deviceId(s, c), 'data': 'neu'},
            ...await accountKeyEnvelopes(s, id, c),
          ],
        },
      );
      expect(stored.statusCode, 204);
      response = await sync(s, id, c, {'since': 0});
      expect(response['rotate'], isFalse);
      expect(response['key_epoch'], 2);
    });

    test(
      'Schreibzugriffe beachten die Mitgliedschaft bei der Verarbeitung',
      () async {
        final id = await createHousehold(s, b);
        await join(s, id, b, c);
        final member = await accountId(s, c);
        final owner = await accountId(s, b);
        s.accounts.setRole(id, member, 'owner');
        Future<Response> pending(
          String method,
          String path,
          Map<String, Object?> data,
          void Function() changeAccess,
        ) {
          Stream<List<int>> body() async* {
            changeAccess();
            yield utf8.encode(jsonEncode(data));
          }

          return s.handle(
            Request(
              method,
              origin.resolve('/api/v1/households/$id/$path'),
              body: body(),
              headers: {
                'authorization': 'Bearer $c',
                'content-type': 'application/json',
              },
            ),
          );
        }

        final role = await pending('PATCH', 'members/$owner', {
          'role': 'member',
        }, () => s.accounts.setRole(id, member, 'member'));
        expect(role.statusCode, 403);
        expect(s.accounts.role(id, owner), 'owner');

        final write = await pending('POST', 'sync', {
          'since': 0,
          'changes': [change('x', hlc(1), 'abc')],
        }, () => s.accounts.removeMember(id, member));
        expect(write.statusCode, 404);
        expect(s.accounts.householdSeq(id), 0);
      },
    );

    test(
      'Sync weist Zukunftswerte atomar ab und ersetzt bereits gespeicherte',
      () async {
        final id = await createHousehold(s, b);
        final future = hlc(
          DateTime.now().add(const Duration(days: 1)).millisecondsSinceEpoch,
        );
        final invalid = await call(
          s,
          'POST',
          '/api/v1/households/$id/sync',
          token: b,
          body: {
            'since': 0,
            'changes': [change('a', hlc(1), 'alt'), change('b', future, 'neu')],
          },
        );
        expect(invalid.statusCode, 422);
        expect(s.accounts.householdSeq(id), 0);
        await sync(s, id, b, {
          'since': 0,
          'changes': [change('a', hlc(1), 'alt')],
        });
        s.accounts.db.execute(
          'UPDATE sync_records SET hlc = ? WHERE household_id = ?',
          [future, id],
        );
        final repaired = await sync(s, id, b, {
          'since': 1,
          'changes': [change('a', hlc(2), 'neu')],
        });
        expect(
          (repaired['changes'] as List).single,
          containsPair('data', 'neu'),
        );
      },
    );

    test('Aufräumen: purge, resync_required und Cursor', () async {
      final id = await createHousehold(s, b);
      await join(s, id, b, c);
      Map<String, Object?> deleted(String hlc) => {
        ...change('p', hlc, 'd'),
        'field': 'deleted',
      };
      var response = await sync(s, id, b, {
        'since': 0,
        'changes': [
          change('p', hlc(1), 'p'),
          deleted(hlc(2)),
          change('q', hlc(1), 'q'),
        ],
      });
      expect(response['more'], isTrue);
      expect(response['cursor'], 2);
      response = await sync(s, id, c, {'since': 2});
      expect(response['cursor'], 3);

      response = await sync(s, id, b, {
        'since': 3,
        'changes': [deleted(hlc(3))],
        'purge': [
          {'entity': 'item', 'id': 'p'},
        ],
      });
      expect(response['changes'], isEmpty);
      expect(response['cursor'], 4);
      expect(
        s.accounts.db.select(
          "SELECT * FROM sync_records WHERE household_id = ? AND record_id = 'p'",
          [id],
        ),
        isEmpty,
      );

      response = await sync(s, id, c, {
        'since': 3,
        'changes': [change('z', hlc(5), 'z')],
      }, status: 409);
      expect(response['code'], SyncProtocol.codeResyncRequired);
      expect(s.accounts.householdSeq(id), 4);
      final full = SyncResponse.fromJson(await sync(s, id, c, {'since': 0}));
      expect(full.changes.map((c) => '${c.id}@${c.seq}'), ['q@3']);
      expect(full.more, isFalse);
      expect(full.cursor, 4);
    });

    test('Konto löschen: Verwalter-Übergabe und Haushaltslöschung', () async {
      final shared = await createHousehold(s, c);
      final alone = await createHousehold(s, c);
      await join(s, shared, c, a);
      await join(s, shared, c, b);
      await call(
        s,
        'POST',
        '/api/v1/households/$alone/sync',
        token: c,
        body: {
          'since': 0,
          'changes': [change('q', hlc(1), 'd')],
        },
      );
      final wrong = await call(
        s,
        'DELETE',
        '/api/v1/account',
        token: c,
        body: {'password': 'falsches-passwort'},
      );
      expect(wrong.statusCode, 403);
      final deleted = await call(
        s,
        'DELETE',
        '/api/v1/account',
        token: c,
        body: {'password': password},
      );
      expect(deleted.statusCode, 204);
      expect((await call(s, 'GET', '/api/v1/me', token: c)).statusCode, 401);
      expect(s.accounts.householdSeq(alone), isNull);
      expect(
        s.accounts.db.select(
          'SELECT * FROM sync_records WHERE household_id = ?',
          [alone],
        ),
        isEmpty,
      );
      // a ist zuerst beigetreten und wird Verwalter.
      final households =
          (await json(
                await call(s, 'GET', '/api/v1/households', token: a),
              ))['households']
              as List;
      final household = households.firstWhere(
        (h) => (h as Map)['id'] == shared,
      );
      expect(household, containsPair('role', 'owner'));
      expect(household, containsPair('members', 2));
    });
  });

  test('Webseiten und Webversion', () async {
    final dir = await Directory.systemTemp.createTemp('einkauf_web');
    addTearDown(() => dir.delete(recursive: true));
    File('${dir.path}/index.html').writeAsStringSync('<p>App</p>');
    File('${dir.path}/main.dart.wasm').writeAsBytesSync([0, 97, 115, 109]);
    File('${dir.path}/.geheim').writeAsStringSync('x');
    final s = newServer(web: dir);
    // Eine Oberfläche: Start, Registrierung und Konto liegen in der App.
    for (final path in ['/', '/register', '/konto', '/konto/export']) {
      final response = await call(s, 'GET', path);
      expect(response.statusCode, 303, reason: path);
      expect(response.headers['location'], '/app/', reason: path);
    }
    final login = await call(s, 'GET', '/login');
    expect(login.statusCode, 200);
    expect(await login.readAsString(), contains('Serververwaltung'));
    expect((await call(s, 'GET', '/admin')).headers['location'], '/login');
    expect((await call(s, 'GET', '/datenschutz')).statusCode, 200);
    expect((await call(s, 'GET', '/app')).headers['location'], '/app/');
    expect((await call(s, 'GET', '/join')).headers['location'], '/app/');
    final index = await call(s, 'GET', '/app/');
    expect(await index.readAsString(), '<p>App</p>');
    expect(index.headers['cache-control'], 'no-cache');
    expect(
      index.headers['content-security-policy'],
      contains('wasm-unsafe-eval'),
    );
    final wasm = await call(s, 'GET', '/app/main.dart.wasm');
    expect(wasm.headers['content-type'], 'application/wasm');
    // Feste Dateinamen: nach einem Update sofort die neue Version, sonst 304.
    expect(wasm.headers['cache-control'], 'no-cache');
    final etag = wasm.headers['etag']!;
    final again = await call(
      s,
      'GET',
      '/app/main.dart.wasm',
      headers: {'if-none-match': etag},
    );
    expect(again.statusCode, 304);
    expect(await again.readAsString(), isEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    File('${dir.path}/main.dart.wasm').writeAsBytesSync([0, 97, 115, 109, 1]);
    final changed = await call(
      s,
      'GET',
      '/app/main.dart.wasm',
      headers: {'if-none-match': etag},
    );
    expect(changed.statusCode, 200);
    expect(changed.headers['etag'], isNot(etag));
    for (final path in ['/app/.geheim', '/app/..%2F..%2Fx', '/app/%2e%2e/x']) {
      expect((await call(s, 'GET', path)).statusCode, 404, reason: path);
    }
    final plain = newServer();
    final home = await call(plain, 'GET', '/');
    expect(await home.readAsString(), contains('Anmelden'));
    expect((await call(plain, 'GET', '/join')).statusCode, 200);
    expect((await call(plain, 'GET', '/konto')).statusCode, 303);
  });

  test('Datenexport für die App', () async {
    final s = newServer();
    final token = await deviceAccount(s, 'export@example.net');
    final response = await call(
      s,
      'GET',
      '/api/v1/account/export',
      token: token,
    );
    expect(response.statusCode, 200);
    final data = await json(response);
    expect((data['account']! as Map)['email'], 'export@example.net');
    expect(data['devices'], hasLength(1));
    expect((await call(s, 'GET', '/api/v1/account/export')).statusCode, 401);
  });
}
