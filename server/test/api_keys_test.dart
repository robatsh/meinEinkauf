import 'dart:convert';

import 'package:mein_einkauf_server/accounts.dart';
import 'package:mein_einkauf_server/server.dart';
import 'package:mein_einkauf_shared/mein_einkauf_shared.dart';
import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'helpers.dart';

/// Haushalt mit Verwalter (Gerät A) und Mitglied (Gerät B), beide mit
/// Geräteschlüssel.
class Setup {
  Setup._(
    this.db,
    this.server,
    this.household,
    this.owner,
    this.member,
    this.ownerKeys,
    this.memberKeys,
  );

  final Database db;
  final EinkaufServer server;
  final String household;
  final String owner;
  final String member;
  final DeviceKeyPair ownerKeys;
  final DeviceKeyPair memberKeys;

  static Future<Setup> create({bool memberKey = true}) async {
    final db = sqlite3.openInMemory();
    final server = EinkaufServer(
      Accounts(db),
      const [],
      registrationOpen: true,
      waitTimeout: const Duration(seconds: 2),
    );
    final owner = await deviceAccount(server, 'oma@example.net');
    final member = await deviceAccount(server, 'arthur@example.net');
    final household = await createHousehold(server, owner);
    await join(server, household, owner, member);
    final ownerKeys = await DeviceKeyPair.generate();
    final memberKeys = await DeviceKeyPair.generate();
    for (final (token, keys) in [
      (owner, ownerKeys),
      if (memberKey) (member, memberKeys),
    ]) {
      final put = await call(
        server,
        'PUT',
        '/api/v1/devices/current/key',
        body: {'public_key': keys.publicKey},
        token: token,
      );
      expect(put.statusCode, 204);
    }
    return Setup._(db, server, household, owner, member, ownerKeys, memberKeys);
  }

  String get base => '/api/v1/households/$household';

  Future<({String id, String token})> createKey(
    Map<String, Object?> body,
  ) async {
    final response = await call(
      server,
      'POST',
      '$base/api-keys',
      body: {'list_id': 'liste-1', 'name': 'Arthur', ...body},
      token: owner,
    );
    expect(response.statusCode, 201);
    final result = await json(response);
    return (
      id: (result['key'] as Map)['id'] as String,
      token: result['token'] as String,
    );
  }

  Future<Response> add(String key, Map<String, Object?> item) =>
      call(server, 'POST', '/api/ext/v1/items', body: item, token: key);

  Future<Map<String, Object?>> status(String key, String id) async =>
      json(await call(server, 'GET', '/api/ext/v1/items/$id', token: key));

  Future<List<Map>> inbox(String token) async =>
      ((await json(
                await call(server, 'GET', '$base/api-inbox', token: token),
              ))['items']
              as List)
          .cast<Map>();
}

void main() {
  test('Minutenlimits trennen ungültige Anfragen und einzelne Keys', () async {
    final s = await Setup.create();
    final first = await s.createKey({});
    final second = await s.createKey({});
    Future<int> status(String token) async => (await call(
      s.server,
      'GET',
      '/api/ext/v1/key',
      token: token,
    )).statusCode;
    for (var i = 0; i < 60; i++) {
      expect(await status('ungueltig'), 401);
    }
    expect(await status('ungueltig'), 429);
    for (var i = 0; i < 120; i++) {
      expect(await status(first.token), 200);
    }
    expect(await status(first.token), 429);
    expect(await status(second.token), 200);
  });

  test(
    'Key anlegen, Artikel eintragen, abholen, Rückmeldung, Statistik',
    () async {
      final s = await Setup.create();
      final key = await s.createKey({});
      expect(ApiProtocol.isToken(key.token), isTrue);

      // Der Key steht nie wieder im Klartext in einer Antwort.
      final listed = await call(
        s.server,
        'GET',
        '${s.base}/api-keys',
        token: s.member,
      );
      final keys = (await json(listed))['keys'] as List;
      expect(
        keys.single['hint'],
        '…${key.token.substring(key.token.length - 4)}',
      );
      expect(jsonEncode(keys), isNot(contains(key.token)));

      // Mitglieder dürfen sehen, aber nicht anlegen.
      final denied = await call(
        s.server,
        'POST',
        '${s.base}/api-keys',
        body: {'list_id': 'liste-1', 'name': 'X'},
        token: s.member,
      );
      expect(denied.statusCode, 403);

      final info = await json(
        await call(s.server, 'GET', '/api/ext/v1/key', token: key.token),
      );
      expect(info['name'], 'Arthur');
      expect(info['feedback'], isFalse);

      final added = await s.add(key.token, {
        'name': 'Schokolade',
        'quantity': 1,
        'idempotency_key': 'rezept-42',
      });
      expect(added.statusCode, 201);
      final item = await json(added);
      expect(item['status'], ApiProtocol.statusAccepted);

      // Wiederholung mit demselben Idempotenzschlüssel: derselbe Eintrag.
      final again = await s.add(key.token, {
        'name': 'Schokolade',
        'idempotency_key': 'rezept-42',
      });
      expect(again.statusCode, 200);
      expect((await json(again))['id'], item['id']);

      // Kein Klartext in der Datenbank.
      for (final table in ['api_keys', 'api_items', 'api_envelopes']) {
        final dump = jsonEncode([
          for (final row in s.db.select('SELECT * FROM $table')) row.values,
        ]);
        expect(dump, isNot(contains('Schokolade')), reason: table);
        expect(dump, isNot(contains(key.token)), reason: table);
      }

      // Beide Geräte bekommen einen eigenen Umschlag.
      for (final (token, keys) in [
        (s.owner, s.ownerKeys),
        (s.member, s.memberKeys),
      ]) {
        final box = (await s.inbox(token)).single;
        final opened = await ItemSeal.openForDevice(
          box['data'] as String,
          keys,
        );
        expect(opened.id, item['id']);
        expect(opened.name, 'Schokolade');
        expect(opened.quantity, 1);
        expect(opened.from, 'Arthur');
        expect(opened.listId, 'liste-1');
      }

      // Quittung entfernt die Umschläge aller Geräte.
      final ack = await call(
        s.server,
        'POST',
        '${s.base}/api-inbox/ack',
        body: {
          'ids': [item['id']],
        },
        token: s.member,
      );
      expect(ack.statusCode, 204);
      expect(await s.inbox(s.owner), isEmpty);

      // Ohne erlaubte Rückmeldung bleibt der Status verborgen.
      expect(
        (await s.status(key.token, item['id'] as String))['status'],
        ApiProtocol.statusAccepted,
      );

      final patched = await call(
        s.server,
        'PATCH',
        '${s.base}/api-keys/${key.id}',
        body: {'feedback': true},
        token: s.owner,
      );
      expect(patched.statusCode, 200);
      expect(
        (await s.status(key.token, item['id'] as String))['status'],
        ApiProtocol.statusOpen,
      );

      final bought = DateTime.now().toUtc();
      final report = await call(
        s.server,
        'POST',
        '${s.base}/api-status',
        body: {
          'items': [
            {
              'id': item['id'],
              'status': ApiProtocol.statusBought,
              'at': bought.toIso8601String(),
            },
          ],
        },
        token: s.owner,
      );
      expect(report.statusCode, 204);
      final status = await s.status(key.token, item['id'] as String);
      expect(status['status'], ApiProtocol.statusBought);
      expect(status['status_at'], isNotNull);

      // Eine ältere Meldung überschreibt die neuere nicht.
      // (Verglichen wird mit der Gerätezeit der vorigen Meldung.)
      await call(
        s.server,
        'POST',
        '${s.base}/api-status',
        body: {
          'items': [
            {
              'id': item['id'],
              'status': ApiProtocol.statusOpen,
              'at': bought
                  .subtract(const Duration(minutes: 1))
                  .toIso8601String(),
            },
          ],
        },
        token: s.member,
      );
      expect(
        (await s.status(key.token, item['id'] as String))['status'],
        ApiProtocol.statusBought,
      );

      final stats = await json(
        await call(
          s.server,
          'GET',
          '${s.base}/api-keys/${key.id}/stats',
          token: s.member,
        ),
      );
      final today = (stats['days'] as List).single as Map;
      expect(today['added'], 1);
      expect(today['bought'], 1);
      expect(today['deleted'], 0);
    },
  );

  test('Geräteuhr geht nach: „gekauft“ nach der Quittung kommt an', () async {
    final s = await Setup.create();
    final key = await s.createKey({'feedback': true});
    final item = await json(await s.add(key.token, {'name': 'Milch'}));
    final id = item['id'] as String;
    // Quittung mit Serverzeit …
    await call(
      s.server,
      'POST',
      '${s.base}/api-inbox/ack',
      body: {
        'ids': [id],
      },
      token: s.member,
    );
    expect((await s.status(key.token, id))['status'], ApiProtocol.statusOpen);
    // … dann „gekauft“ von einem Gerät, dessen Uhr eine Minute nachgeht.
    Future<void> report(String status, Duration behind) async {
      final response = await call(
        s.server,
        'POST',
        '${s.base}/api-status',
        body: {
          'items': [
            {
              'id': id,
              'status': status,
              'at': DateTime.now().toUtc().subtract(behind).toIso8601String(),
            },
          ],
        },
        token: s.member,
      );
      expect(response.statusCode, 204);
    }

    await report(ApiProtocol.statusBought, const Duration(minutes: 1));
    final status = await s.status(key.token, id);
    expect(status['status'], ApiProtocol.statusBought);
    // Angezeigt wird die Serverzeit, nicht die falsche Gerätezeit.
    expect(
      DateTime.parse(
        status['status_at'] as String,
      ).difference(DateTime.now()).inSeconds.abs(),
      lessThan(5),
    );
    // Gerätemeldungen untereinander: die ältere verliert weiter.
    await report(ApiProtocol.statusOpen, const Duration(minutes: 2));
    expect((await s.status(key.token, id))['status'], ApiProtocol.statusBought);
  });

  test('wait meldet neue Artikel im Briefkasten', () async {
    final s = await Setup.create();
    final key = await s.createKey({});
    final cursor = (await json(
      await call(s.server, 'GET', '${s.base}/wait?since=0', token: s.owner),
    ))['cursor'];
    final waiting = call(
      s.server,
      'GET',
      '${s.base}/wait?since=$cursor',
      token: s.owner,
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final started = DateTime.now();
    expect((await s.add(key.token, {'name': 'Milch'})).statusCode, 201);
    final result = await json(await waiting);
    expect(result['inbox'], 1);
    expect(DateTime.now().difference(started).inMilliseconds, lessThan(1500));
    // Liegt noch etwas im Briefkasten, antwortet wait sofort.
    final immediate = await json(
      await call(
        s.server,
        'GET',
        '${s.base}/wait?since=$cursor',
        token: s.owner,
      ),
    );
    expect(immediate['inbox'], 1);
  });

  test('Pause, Tageslimit, Ablauf, Löschen und ungültige Eingaben', () async {
    final s = await Setup.create();
    final key = await s.createKey({'daily_limit': 2});

    expect((await s.add(key.token, {'name': ''})).statusCode, 400);
    expect(
      (await s.add(key.token, {'name': 'A', 'quantity': -1})).statusCode,
      400,
    );
    expect(
      (await s.add(key.token, {'name': 'A', 'unit': 'Kilo!'})).statusCode,
      400,
    );

    await call(
      s.server,
      'PATCH',
      '${s.base}/api-keys/${key.id}',
      body: {'paused': true},
      token: s.owner,
    );
    final paused = await s.add(key.token, {'name': 'Brot'});
    expect(paused.statusCode, 403);
    expect((await json(paused))['code'], ApiProtocol.codePaused);
    await call(
      s.server,
      'PATCH',
      '${s.base}/api-keys/${key.id}',
      body: {'paused': false},
      token: s.owner,
    );

    expect((await s.add(key.token, {'name': 'Brot'})).statusCode, 201);
    expect((await s.add(key.token, {'name': 'Butter'})).statusCode, 201);
    final limited = await s.add(key.token, {'name': 'Käse'});
    expect(limited.statusCode, 429);
    expect((await json(limited))['code'], ApiProtocol.codeDailyLimit);

    // Ablaufdatum muss in der Zukunft liegen.
    final past = await call(
      s.server,
      'POST',
      '${s.base}/api-keys',
      body: {
        'list_id': 'liste-1',
        'name': 'Alt',
        'expires_at': DateTime.now()
            .subtract(const Duration(days: 1))
            .toUtc()
            .toIso8601String(),
      },
      token: s.owner,
    );
    expect(past.statusCode, 400);
    final expiring = await s.createKey({
      'name': 'Kurz',
      'expires_at': DateTime.now()
          .add(const Duration(days: 1))
          .toUtc()
          .toIso8601String(),
    });
    s.db.execute('UPDATE api_keys SET expires_at = 1 WHERE id = ?', [
      expiring.id,
    ]);
    final expired = await s.add(expiring.token, {'name': 'Brot'});
    expect(expired.statusCode, 401);
    expect((await json(expired))['code'], ApiProtocol.codeInvalidKey);

    // Löschen entfernt Key, Artikel und Umschläge sofort.
    final deleted = await call(
      s.server,
      'DELETE',
      '${s.base}/api-keys/${key.id}',
      token: s.owner,
    );
    expect(deleted.statusCode, 204);
    expect((await s.add(key.token, {'name': 'Brot'})).statusCode, 401);
    expect(
      s.db.select('SELECT * FROM api_items WHERE key_id = ?', [key.id]),
      isEmpty,
    );
    expect(await s.inbox(s.owner), isEmpty);
  });

  test('ohne Geräteschlüssel kein Artikel; Aufbewahrungsfrist', () async {
    final s = await Setup.create();
    s.db.execute('UPDATE sessions SET public_key = NULL');
    final key = await s.createKey({});
    final none = await s.add(key.token, {'name': 'Brot'});
    expect(none.statusCode, 409);
    expect((await json(none))['code'], ApiProtocol.codeNoDevice);

    final s2 = await Setup.create();
    final key2 = await s2.createKey({});
    expect((await s2.add(key2.token, {'name': 'Brot'})).statusCode, 201);
    final old = DateTime.now()
        .subtract(ApiProtocol.retention + const Duration(days: 1))
        .millisecondsSinceEpoch;
    s2.db.execute('UPDATE api_items SET created_at = ?', [old]);
    expect(s2.server.accounts.purgeApiData(), 1);
    expect(s2.db.select('SELECT * FROM api_envelopes'), isEmpty);
  });

  test('Weboberfläche: Nutzung, Datenexport, Datenschutzhinweise', () async {
    final s = await Setup.create();
    final key = await s.createKey({'name': 'Fitness-App'});
    expect((await s.add(key.token, {'name': 'Quark'})).statusCode, 201);
    Future<Response> web(String path) =>
        call(s.server, 'GET', path, headers: {'cookie': 'session=${s.owner}'});

    final page = await (await web('/konto')).readAsString();
    expect(page, contains('Verbundene Apps'));
    expect(page, contains('Fitness-App'));
    expect(page, contains('1 · 0 · 0'));
    expect(page, isNot(contains(key.token)));

    final export = await web('/konto/export');
    expect(export.statusCode, 200);
    expect(export.headers['content-disposition'], contains('attachment'));
    final data = await json(export);
    expect((data['account'] as Map)['email'], 'oma@example.net');
    final keys = ((data['households'] as List).single as Map)['api_keys'];
    final exported = (keys as List).single as Map;
    expect(exported['name'], 'Fitness-App');
    expect(((exported['stats'] as List).single as Map)['added'], 1);
    expect(jsonEncode(data), isNot(contains(key.token)));
    expect(jsonEncode(data), isNot(contains('Quark')));

    // Ohne Anmeldung: Export nur nach Login, Datenschutz öffentlich.
    expect((await call(s.server, 'GET', '/konto/export')).statusCode, 303);
    final privacy = await call(s.server, 'GET', '/datenschutz');
    expect(privacy.statusCode, 200);
    expect(await privacy.readAsString(), contains('Speicherdauer'));
  });
}
