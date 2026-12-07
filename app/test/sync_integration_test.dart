// Ende-zu-Ende-Test gegen einen laufenden Entwicklungsserver.
// Wird übersprungen, wenn unter EINKAUF_TEST_SERVER (Standard
// http://127.0.0.1:8099) kein Server erreichbar ist.
//
//   cd server
//   EINKAUF_PORT=8099 EINKAUF_AUTH_PER_MINUTE=200 dart run bin/server.dart
// (Die Tests melden sich öfter an, als der Standard von 20 pro Minute
// erlaubt.)
//   cd app && flutter test test/sync_integration_test.dart
//
// Gegen einen anderen Server, z. B. Docker im Heimnetz:
//   EINKAUF_TEST_SERVER=http://192.168.1.20:18080 flutter test …
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart' show Hmac, SecretKey;
import 'package:drift/drift.dart' show DatabaseConnection, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mein_einkauf/data/database.dart';
import 'package:mein_einkauf/data/units.dart';
import 'package:mein_einkauf/sync/server_api.dart';
import 'package:mein_einkauf/sync/sync_service.dart';
import 'package:mein_einkauf/sync/sync_store.dart';
import 'package:mein_einkauf_shared/mein_einkauf_shared.dart';

final server = Uri.parse(
  Platform.environment['EINKAUF_TEST_SERVER'] ?? 'http://127.0.0.1:8099',
);
const password = 'geheimgeheim12';

Future<bool> _reachable() async {
  try {
    final client = HttpClient();
    final response = await (await client.getUrl(server.resolve('/health')))
        .close()
        .timeout(const Duration(seconds: 2));
    client.close();
    return response.statusCode == 200;
  } on Object {
    return false;
  }
}

Future<AppDatabase> _db() async {
  final db = AppDatabase(
    DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ),
  );
  // Wie ein Gerät mit eingeschaltetem „HTTP im Heimnetz“ (nötig für einen
  // Testserver im LAN; SyncService.start liest die Einstellung).
  await db.setSetting(SyncService.lanHttpKey, '1');
  return db;
}

var _step = 0;

Future<void> _until(Future<bool> Function() condition) async {
  _step++;
  final deadline = DateTime.now().add(const Duration(seconds: 20));
  while (!await condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Zeitüberschreitung bei Warteschritt $_step');
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}

/// Ein Gerät: Datenbank, Sync-Dienst, Verbindung zum Haushalt, API.
class _Device {
  _Device(this.db, this.service, this.sync, this.api);

  final AppDatabase db;
  final SyncService service;
  final HouseholdSync sync;
  final ServerApi api;

  Future<void> close() async {
    service.dispose();
    api.close();
    await db.close();
  }
}

/// Angelegte Testkonten (E-Mail → Passwort); am Ende wieder gelöscht,
/// damit auf echten Servern keine Testkonten liegen bleiben.
final _created = <String, String>{};

Future<ServerApi> _login(String email, {bool register = false}) async {
  final api = ServerApi(server);
  if (register) {
    await api.register(email, password);
    _created[email] = password;
  }
  await api.login(email, password, 'Test');
  return api;
}

Future<_Device> _connect(
  ServerApi api,
  Household household,
  KeyRing ring, {
  AppDatabase? db,
  SyncService? service,
}) async {
  final database = db ?? service?.db ?? await _db();
  service ??= SyncService(database);
  final sync = await service.connect(
    SyncConfig(
      server: server,
      token: api.token!,
      email: 'test',
      householdId: household.id,
      householdName: household.name,
      ring: ring,
    ),
  );
  return _Device(database, service, sync, api);
}

/// Tritt per Einladungslink bei, wie die App es tut.
Future<_Device> _join(
  ServerApi api,
  InviteLink invite, {
  SyncService? service,
}) async {
  final accepted = await api.acceptInvitation(invite.token);
  final ring = await KeySeal.openWithSecret(accepted.keyring!, invite.key);
  return _connect(api, accepted.household, ring, service: service);
}

/// TOTP-Code wie in einer Authenticator-App (RFC 6238, HMAC-SHA1).
Future<String> _totp(String secret, int step) async {
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  final key = <int>[];
  var buffer = 0;
  var bits = 0;
  for (final char in secret.split('')) {
    buffer = (buffer << 5) | alphabet.indexOf(char);
    bits += 5;
    if (bits >= 8) {
      bits -= 8;
      key.add((buffer >> bits) & 0xff);
    }
  }
  final counter = List.generate(8, (i) => (step >> (56 - 8 * i)) & 0xff);
  final mac = await Hmac.sha1().calculateMac(
    counter,
    secretKey: SecretKey(key),
  );
  final hash = mac.bytes;
  final offset = hash.last & 0x0f;
  final value =
      ((hash[offset] & 0x7f) << 24) |
      (hash[offset + 1] << 16) |
      (hash[offset + 2] << 8) |
      hash[offset + 3];
  return (value % 1000000).toString().padLeft(6, '0');
}

void main() {
  tearDownAll(() async {
    for (final MapEntry(key: email, value: secret) in _created.entries) {
      final api = ServerApi(server);
      try {
        await api.login(email, secret, 'Aufräumen');
        await api.deleteAccount(email, secret);
      } on ApiException {
        // Schon weg oder Server nicht erreichbar: nichts zu tun.
      } finally {
        api.close();
      }
    }
  });

  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    TransportPolicy.lanHttp.value = true;
  });

  test(
    'Geräte gleichen ab, Schlüsselwechsel nach Entfernen, Aufräumen',
    () async {
      if (!await _reachable()) {
        markTestSkipped('Kein Testserver unter $server');
        return;
      }
      final stamp = DateTime.now().microsecondsSinceEpoch;

      // Gerät A (Konto a): Haushalt mit vorhandener lokaler Liste.
      final dbA = await _db();
      final listId = await dbA.createList('Wocheneinkauf');
      await dbA.addItem(listId, 'Mehl', quantity: 2, unit: Unit.kilogram);
      final apiA = await _login('a$stamp@example.net', register: true);
      final household = await apiA.createHousehold('Test');
      final a = await _connect(
        apiA,
        household,
        KeyRing.single(HouseholdKey.generate()),
        db: dbA,
      );
      await _until(() async => a.sync.status.value.phase == SyncPhase.synced);

      // Person B und ein zweites Gerät C von Konto a treten bei.
      final b = await _join(
        await _login('b$stamp@example.net', register: true),
        await a.sync.createInvite(),
      );
      final c = await _join(
        await _login('a$stamp@example.net'),
        await a.sync.createInvite(),
      );

      Future<List<Item>> itemsOf(_Device d) => d.db.watchItems(listId).first;
      for (final d in [b, c]) {
        await _until(() async => (await itemsOf(d)).length == 1);
      }
      final item = (await itemsOf(b)).single;
      expect(item.name, 'Mehl');
      expect(item.unit, Unit.kilogram);

      // Gleichzeitig: A ändert die Menge, B hakt ab → beides bleibt.
      await a.db.updateItem(
        item.id,
        name: 'Mehl',
        quantity: 3,
        unit: Unit.kilogram,
      );
      await b.db.setChecked(item.id, true);
      Future<bool> merged(_Device d) async {
        final items = await itemsOf(d);
        return items.length == 1 &&
            items.single.quantity == 3 &&
            items.single.checked;
      }

      for (final d in [a, b, c]) {
        await _until(() => merged(d));
      }

      // A entfernt B → Schlüsselwechsel auf Epoche 2. B verliert den
      // Zugriff, C bekommt den neuen Schlüssel und liest weiter mit.
      final members = await a.api.members(household.id);
      final memberB = members.firstWhere((m) => m.email.startsWith('b'));
      await a.api.removeMember(household.id, memberB.accountId);
      await a.sync.syncNow();
      await _until(() async => a.sync.config.value.ring.currentEpoch == 2);
      await a.db.addItem(listId, 'Kaffee');
      await _until(() async => (await itemsOf(c)).length == 2);
      expect(c.sync.config.value.ring.currentEpoch, 2);
      await _until(() async => b.sync.status.value.phase == SyncPhase.error);
      expect((await itemsOf(b)).length, 1, reason: 'B sieht nichts Neues');

      // Aufräumen: C ist offline. A löscht die Liste und entfernt 31 Tage
      // später die Löschmarkierungen beim Server. Wenn C wiederkommt, muss
      // es neu abgleichen und räumt dabei lokal auf.
      c.service.dispose();
      await a.db.deleteList(listId);
      a.service.dispose();
      final later = SyncService(
        a.db,
        clock: () => DateTime.now().add(const Duration(days: 31)),
      );
      await later.start();
      await _until(
        () async => (await a.db.select(a.db.shoppingLists).get()).isEmpty,
      );
      final cBack = SyncService(c.db);
      await cBack.start();
      await _until(
        () async => (await c.db.select(c.db.shoppingLists).get()).isEmpty,
      );
      expect(await c.db.select(c.db.items).get(), isEmpty);
      cBack.dispose();

      later.dispose();
      for (final d in [a, b, c]) {
        await d.close();
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'Wiederherstellungsschlüssel: einziges Gerät weg, Listen zurück',
    () async {
      if (!await _reachable()) {
        markTestSkipped('Kein Testserver unter $server');
        return;
      }
      final email = 'solo${DateTime.now().microsecondsSinceEpoch}@example.net';
      final dbA = await _db();
      final listId = await dbA.createList('Vorrat');
      await dbA.addItem(listId, 'Reis');
      final apiA = await _login(email, register: true);
      final household = await apiA.createHousehold('Allein');
      final a = await _connect(
        apiA,
        household,
        KeyRing.single(HouseholdKey.generate()),
        db: dbA,
      );
      await _until(() async => a.sync.status.value.phase == SyncPhase.synced);

      // Anlegen wie die Profilseite: Code bleibt hier, Server bekommt den
      // öffentlichen Teil und den verschlossenen Schlüsselbund.
      final code = RecoveryCode.generate();
      await apiA.setRecoveryKey((await code.keyPair()).publicKey);
      await a.sync.storeRecoveryRing();
      expect((await apiA.recoveryInfo()).households, {household.id});

      // Ein zweites Gerät wird abgemeldet → Schlüsselwechsel; der
      // Wiederherstellungsschlüssel bekommt den neuen Schlüssel mit.
      final other = await _login(email);
      final devices = await apiA.devices();
      expect(devices.where((d) => d.recovery), hasLength(1));
      await apiA.revokeDevice(
        devices.firstWhere((d) => !d.current && !d.recovery).id,
      );
      other.close();
      await a.sync.syncNow();
      await _until(() async => a.sync.config.value.ring.currentEpoch == 2);
      await a.db.addItem(listId, 'Bohnen');
      await _until(
        () async => (await a.db.pendingChanges(household.id, 100)).isEmpty,
      );

      // Das einzige Gerät ist weg.
      a.service.dispose();
      await apiA.logout();
      apiA.close();
      await dbA.close();

      // Neues Gerät: anmelden, Code eintippen, Listen wieder da.
      final api = await _login(email);
      final info = await api.recoveryInfo();
      final typed = RecoveryCode.parse(code.format().toLowerCase())!;
      final pair = await typed.keyPair();
      expect(pair.publicKey, info.publicKey);
      final stored = await api.householdRecovery(household.id);
      var ring = await KeySeal.openForDevice(stored.ring!.data, pair);
      for (final envelope in stored.envelopes) {
        ring = ring.merge(await KeySeal.openForDevice(envelope.data, pair));
      }
      expect(ring.keys.keys, containsAll([1, 2]));
      final restored = await _connect(api, household, ring);
      await _until(
        () async => (await restored.db.watchItems(listId).first).length == 2,
      );
      await restored.close();
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'Anmelden genügt: neues Gerät öffnet den Haushalt mit dem Passwort',
    () async {
      if (!await _reachable()) {
        markTestSkipped('Kein Testserver unter $server');
        return;
      }
      final email = 'neu${DateTime.now().microsecondsSinceEpoch}@example.net';
      final dbA = await _db();
      final listId = await dbA.createList('Wocheneinkauf');
      await dbA.addItem(listId, 'Äpfel');
      final apiA = await _login(email, register: true);
      final household = await apiA.createHousehold('Zuhause');
      final a = await _connect(
        apiA,
        household,
        KeyRing.single(HouseholdKey.generate()),
        db: dbA,
      );
      // Das Handy legt den Schlüsselbund von selbst für den Kontoschlüssel
      // ab (die Registrierung hat ihn angelegt).
      await _until(
        () async =>
            (await apiA.recoveryInfo(KeyHolder.account)).households
                .contains(household.id),
      );
      await _until(
        () async => (await a.db.pendingChanges(household.id, 100)).isEmpty,
      );

      // Browser: nur anmelden. Der Kontoschlüssel kommt aus dem Passwort.
      final secret = await AccountSecret.derive(email, password);
      final api = ServerApi(server);
      await api.login(email, password, 'Browser', secret: secret);
      final info = await api.recoveryInfo(KeyHolder.account);
      expect(info.publicKey, secret.keyPair.publicKey);
      final stored = await api.householdRecovery(
        household.id,
        KeyHolder.account,
      );
      final ring = await KeySeal.openForDevice(
        stored.ring!.data,
        secret.keyPair,
      );
      final browser = await _connect(api, household, ring);
      await _until(
        () async => (await browser.db.watchItems(listId).first).length == 1,
      );

      // Passwort ändern: neuer Kontoschlüssel, das Handy legt nach.
      await a.sync.api!.changePassword(email, password, 'neues-passwort-9');
      _created[email] = 'neues-passwort-9';
      final next = await AccountSecret.derive(email, 'neues-passwort-9');
      expect(
        (await a.sync.api!.recoveryInfo(KeyHolder.account)).publicKey,
        next.keyPair.publicKey,
      );
      await a.sync.storeRecoveryRing();
      expect((await a.sync.api!.recoveryInfo(KeyHolder.account)).households, {
        household.id,
      });
      await browser.close();
      await a.close();
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test('Zwei-Faktor-Anmeldung mit Authenticator-App', () async {
    if (!await _reachable()) {
      markTestSkipped('Kein Testserver unter $server');
      return;
    }
    final email = 'zwei${DateTime.now().microsecondsSinceEpoch}@example.net';
    final api = await _login(email, register: true);
    expect((await api.twoFactor()).method, isNull);
    final pending = await api.startTotp(email, password);
    expect(pending.uri, startsWith('otpauth://totp/'));
    final now = DateTime.now().millisecondsSinceEpoch ~/ 30000;
    final codes = await api.confirmTotp(await _totp(pending.secret, now));
    expect(codes, hasLength(10));
    expect((await api.twoFactor()).method, 'totp');

    final other = ServerApi(server);
    addTearDown(other.close);
    await expectLater(
      other.login(email, password, 'Browser'),
      throwsA(
        isA<ApiException>().having(
          ServerApi.needsSecondFactor,
          'zweiter Faktor',
          isTrue,
        ),
      ),
    );
    // Der nächste Code (der von eben ist verbraucht).
    final token = await other.login(
      email,
      password,
      'Browser',
      otp: await _totp(pending.secret, now + 1),
    );
    expect(token, isNotEmpty);
    expect((await other.renewBackupCodes(email, password)), hasLength(10));
    await other.disableTwoFactor(email, password);
    expect((await api.twoFactor()).method, isNull);
  });

  test('Haushalt auf dem Server gelöscht: entfernen, Listen bleiben', () async {
    if (!await _reachable()) {
      markTestSkipped('Kein Testserver unter $server');
      return;
    }
    final email = 'weg${DateTime.now().microsecondsSinceEpoch}@example.net';
    final db = await _db();
    final listId = await db.createList('Bleibt');
    await db.addItem(listId, 'Milch');
    final api = await _login(email, register: true);
    final household = await api.createHousehold('Verschwindet');
    final a = await _connect(
      api,
      household,
      KeyRing.single(HouseholdKey.generate()),
      db: db,
    );
    await _until(() async => a.sync.status.value.phase == SyncPhase.synced);

    // Von anderswo gelöscht (letztes Mitglied geht → Haushalt weg).
    final other = await _login(email);
    final me = (await other.members(household.id)).firstWhere((m) => m.me);
    await other.removeMember(household.id, me.accountId);
    other.close();

    await a.sync.syncNow().catchError((Object _) {});
    await _until(() async => a.sync.status.value.gone);
    expect(a.sync.status.value.message, householdGoneMessage);

    await a.sync.disconnect();
    expect(a.service.households.value, isEmpty);
    expect((await db.watchItems(listId).first).single.name, 'Milch');
    await a.close();
  });

  test('Ein Gerät in zwei Haushalten: Listen bleiben getrennt', () async {
    if (!await _reachable()) {
      markTestSkipped('Kein Testserver unter $server');
      return;
    }
    final stamp = DateTime.now().microsecondsSinceEpoch;
    Future<_Device> founder(String who, String name) async {
      final api = await _login('$who$stamp@example.net', register: true);
      final household = await api.createHousehold(name);
      return _connect(api, household, KeyRing.single(HouseholdKey.generate()));
    }

    final familie = await founder('f', 'Familie');
    final oma = await founder('o', 'Oma & Opa');

    // Gerät M mit einer lokalen Liste tritt beiden Haushalten bei.
    final dbM = await _db();
    final lokal = await dbM.createList('Nur hier');
    final service = SyncService(dbM);
    await service.start();
    final mFamilie = await _join(
      await _login('m$stamp@example.net', register: true),
      await familie.sync.createInvite(),
      service: service,
    );
    final mOma = await _join(
      await _login('m$stamp@example.net'),
      await oma.sync.createInvite(),
      service: service,
    );
    expect(service.households.value, hasLength(2));

    // Beim ersten Haushalt kam die lokale Liste mit, beim zweiten nicht.
    Future<List<String>> names(AppDatabase db) async => [
      for (final s in await db.watchListSummaries().first) s.list.name,
    ];
    await _until(() async => (await names(familie.db)).contains('Nur hier'));

    final l1 = await dbM.createList(
      'Wocheneinkauf',
      household: mFamilie.sync.id,
    );
    final l2 = await dbM.createList('Für Oma', household: mOma.sync.id);
    await dbM.addItem(l2, 'Kaffee');
    await _until(
      () async => (await names(familie.db)).contains('Wocheneinkauf'),
    );
    await _until(() async => (await names(oma.db)).contains('Für Oma'));
    await _until(() async => (await oma.db.watchItems(l2).first).length == 1);
    expect(await names(familie.db), isNot(contains('Für Oma')));
    expect(await names(oma.db), ['Für Oma']);

    // Verbindung zu Oma trennen: deren Liste bleibt lokal, Familie läuft
    // weiter.
    await mOma.sync.disconnect();
    expect(service.households.value.map((h) => h.id), [mFamilie.sync.id]);
    final omaList = await (dbM.select(
      dbM.shoppingLists,
    )..where((l) => l.id.equals(l2))).getSingle();
    expect(omaList.household, isNull);
    await familie.db.addItem(l1, 'Brot');
    await _until(() async => (await dbM.watchItems(l1).first).length == 1);
    expect(lokal, isNotEmpty);

    service.dispose();
    await dbM.close();
    mFamilie.api.close();
    mOma.api.close();
    for (final d in [familie, oma]) {
      await d.close();
    }
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('Passwort ändern: übrige Verbindungen melden sich neu an', () async {
    if (!await _reachable()) {
      markTestSkipped('Kein Testserver unter $server');
      return;
    }
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final email = 'pw$stamp@example.net';
    final apiA = await _login(email, register: true);
    final service = SyncService(await _db());
    final first = await _connect(
      apiA,
      await apiA.createHousehold('Eins'),
      KeyRing.single(HouseholdKey.generate()),
      service: service,
    );
    final apiB = await _login(email);
    final second = await _connect(
      apiB,
      await apiB.createHousehold('Zwei'),
      KeyRing.single(HouseholdKey.generate()),
      service: service,
    );
    await _until(
      () async => second.sync.status.value.phase == SyncPhase.synced,
    );

    // Passwort über die erste Verbindung ändern: Der Server meldet die
    // zweite ab, sie zeigt das beim nächsten Abgleich.
    await first.sync.api!.changePassword(email, password, 'neues-passwort-1');
    _created[email] = 'neues-passwort-1';
    second.sync.syncNow().catchError((Object _) {});
    await _until(
      () async =>
          second.sync.status.value.message == HouseholdSync.signedOutMessage,
    );

    // Neu anmelden wie im Profil: neues Token, gleicht wieder ab.
    final relogin = ServerApi(server);
    await second.sync.updateToken(
      await relogin.login(email, 'neues-passwort-1', 'Test'),
    );
    relogin.close();
    final list = await second.db.createList(
      'Nach dem Wechsel',
      household: second.sync.id,
    );
    await second.db.addItem(list, 'Milch');
    await _until(
      () async =>
          second.sync.status.value.phase == SyncPhase.synced &&
          (await second.db.pendingChanges(second.sync.id, 1)).isEmpty,
    );
    expect(first.sync.status.value.phase, isNot(SyncPhase.error));

    // Daten-Auskunft über die App-Schnittstelle.
    final export = await first.sync.api!.exportData();
    expect(export, contains(email));

    service.dispose();
    apiA.close();
    apiB.close();
    await first.db.close();
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('Fremde App: Wünsche per API-Key, Rückmeldung „gekauft“', () async {
    if (!await _reachable()) {
      markTestSkipped('Kein Testserver unter $server');
      return;
    }
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final apiA = await _login('api$stamp@example.net', register: true);
    final household = await apiA.createHousehold('API-Test');
    final a = await _connect(
      apiA,
      household,
      KeyRing.single(HouseholdKey.generate()),
    );
    final listId = await a.db.createList(
      'Wocheneinkauf',
      household: household.id,
    );
    await _until(() async => a.sync.status.value.phase == SyncPhase.synced);
    final b = await _join(
      await _login('api-b$stamp@example.net', register: true),
      await a.sync.createInvite(),
    );

    // Zwei Keys: Arthur und Oma (Rückmeldung erlaubt).
    Future<String> key(String name) async => (await apiA.createApiKey(
      household.id,
      listId: listId,
      name: name,
      expiresAt: null,
      feedback: true,
      dailyLimit: 10,
    )).token;
    final arthur = await key('Arthur');
    final oma = await key('Oma');

    // Die fremde App kennt nur Serveradresse und Key.
    Future<Map<String, Object?>> ext(
      String token,
      String method,
      String path, [
      Map<String, Object?>? body,
    ]) async {
      final uri = server.resolve('/api/ext/v1/$path');
      final headers = {
        'authorization': 'Bearer $token',
        'content-type': 'application/json',
      };
      final response = method == 'POST'
          ? await http.post(uri, headers: headers, body: jsonEncode(body))
          : await http.get(uri, headers: headers);
      expect(response.statusCode, lessThan(300), reason: response.body);
      return jsonDecode(response.body) as Map<String, Object?>;
    }

    final fromArthur = await ext(arthur, 'POST', 'items', {
      'name': 'Schokolade',
      'quantity': 1,
    });
    final fromOma = await ext(oma, 'POST', 'items', {
      'name': 'Schokolade',
      'quantity': 1,
      'idempotency_key': 'oma-1',
    });

    // Beide Wünsche landen bei A und per Abgleich auch bei B, mit Namen.
    for (final d in [a, b]) {
      await _until(
        () async => (await d.db.watchItems(listId).first).length == 2,
      );
      final items = await d.db.watchItems(listId).first;
      expect(items.map((i) => i.requestedBy).toSet(), {'Arthur', 'Oma'});
      expect(items.every((i) => i.apiKeyId != null), isTrue);
    }

    Future<String> status(String token, Map<String, Object?> item) async =>
        (await ext(token, 'GET', 'items/${item['id']}'))['status'] as String;
    await _until(
      () async => await status(arthur, fromArthur) == ApiProtocol.statusOpen,
    );

    // B hakt beide ab → beide fremden Apps erfahren „gekauft“.
    for (final item in await b.db.watchItems(listId).first) {
      await b.db.setChecked(item.id, true);
    }
    await _until(
      () async => await status(arthur, fromArthur) == ApiProtocol.statusBought,
    );
    await _until(
      () async => await status(oma, fromOma) == ApiProtocol.statusBought,
    );

    final stats = await apiA.apiStats(
      household.id,
      (await apiA.apiKeys(household.id)).first.id,
    );
    expect(stats.single.added, 1);
    expect(stats.single.bought, 1);

    for (final d in [a, b]) {
      await d.close();
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
}
