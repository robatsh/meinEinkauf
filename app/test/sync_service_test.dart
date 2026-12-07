import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show DatabaseConnection, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:mein_einkauf/platform/android_settings_cipher.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mein_einkauf/data/database.dart';
import 'package:mein_einkauf/sync/server_api.dart';
import 'package:mein_einkauf/sync/sync_service.dart';
import 'package:mein_einkauf_shared/mein_einkauf_shared.dart';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  tearDown(() {
    ServerApi.newClient = http.Client.new;
    ServerApi.timeoutFactor = 1;
  });

  test('Verbindung trennen meldet das Gerät beim Server ab', () async {
    final requests = <String>[];
    ServerApi.newClient = () => MockClient((request) async {
      requests.add(
        '${request.method} ${request.url.path} '
        '${request.headers['authorization']}',
      );
      return http.Response('{}', 503); // Sync darf scheitern
    });
    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    final sync = SyncService(db);
    final household = await sync.connect(
      SyncConfig(
        server: Uri.parse('https://einkauf.example.net'),
        token: 'geraetetoken',
        email: 'oma@example.net',
        householdId: 'h1',
        householdName: 'Familie',
        ring: KeyRing.single(HouseholdKey.generate()),
      ),
    );
    await household.disconnect();

    expect(requests, contains('POST /api/v1/logout Bearer geraetetoken'));
    expect(sync.households.value, isEmpty);
    expect(await SyncConfig.loadAll(db), isEmpty);
    sync.dispose();
    await db.close();
  });

  test(
    'Android migriert bestehende Geheimnisse und öffnet sie nach Neustart',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final dir = await Directory.systemTemp.createTemp(
        'mein_einkauf_storage_',
      );
      final file = File.fromUri(dir.uri.resolve('test.db'));
      addTearDown(() => dir.delete(recursive: true));
      final legacy = AppDatabase(NativeDatabase(file));
      final pair = await DeviceKeyPair.generate();
      final config = SyncConfig(
        server: Uri.parse('https://localhost'),
        token: 'test-token',
        email: 'test@example.net',
        householdId: 'familie',
        householdName: 'Familie',
        ring: KeyRing.single(HouseholdKey.generate()),
        cursor: 9,
      );
      await legacy.setSetting(SyncConfig.deviceKeyKey, pair.encodedSeed);
      await config.save(legacy);
      await legacy.close();

      for (var open = 0; open < 2; open++) {
        final db = AppDatabase(NativeDatabase(file), AndroidSettingsCipher());
        final restored = (await SyncConfig.loadAll(db)).single;
        expect(restored.token, config.token);
        expect(restored.ring.current, config.ring.current);
        expect(restored.cursor, config.cursor);
        expect(await db.setting(SyncConfig.deviceKeyKey), pair.encodedSeed);
        final raw = (await db.select(db.settings).get())
            .map((row) => row.value)
            .join();
        expect(raw, isNot(contains(config.token)));
        expect(raw, isNot(contains(config.ring.current.encoded)));
        expect(raw, isNot(contains(pair.encodedSeed)));
        if (open == 1) {
          await restored.remove(db);
          expect(await SyncConfig.loadAll(db), isEmpty);
        }
        await db.close();
        final bytes = latin1.decode(await file.readAsBytes());
        expect(bytes, isNot(contains(config.token)));
        expect(bytes, isNot(contains(pair.encodedSeed)));
      }
    },
  );

  test('Alte Einzelverbindung wird übernommen', () async {
    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    final ring = KeyRing.single(HouseholdKey.generate());
    for (final (key, value) in [
      ('sync.server', 'https://einkauf.example.net'),
      ('sync.token', 't'),
      ('sync.email', 'oma@example.net'),
      ('sync.household', 'h1'),
      ('sync.household_name', 'Familie'),
      ('sync.keyring', jsonEncode(ring.toJson())),
      ('sync.cursor', '42'),
      ('sync.device_key', 'seed'),
    ]) {
      await db.setSetting(key, value);
    }
    final configs = await SyncConfig.loadAll(db);
    expect(configs, hasLength(1));
    expect(configs.single.householdName, 'Familie');
    expect(configs.single.cursor, 42);
    expect(configs.single.ring.currentEpoch, 1);
    expect(await db.setting('sync.server'), isNull);
    expect(await db.setting('sync.device_key'), 'seed');
    // Zweites Laden: nichts doppelt.
    expect(await SyncConfig.loadAll(db), hasLength(1));
    await db.close();
  });

  test(
    'Server ohne API-Keys (ältere Version): Abgleich läuft weiter',
    () async {
      final paths = <String>[];
      ServerApi.newClient = () => MockClient((request) async {
        final path = request.url.path;
        paths.add('${request.method} $path');
        if (path.endsWith('/devices/current/key')) {
          return http.Response('', 204);
        }
        if (path.endsWith('/sync')) {
          return http.Response(
            jsonEncode({'cursor': 0, 'more': false, 'changes': []}),
            200,
          );
        }
        if (path.endsWith('/wait')) {
          await Future<void>.delayed(const Duration(seconds: 5));
          return http.Response(jsonEncode({'cursor': 0}), 200);
        }
        return http.Response(
          jsonEncode({'error': 'Unbekannter Endpunkt.'}),
          404,
        );
      });
      final db = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      final sync = SyncService(db);
      final household = await sync.connect(
        SyncConfig(
          server: Uri.parse('https://einkauf.example.net'),
          token: 't',
          email: 'oma@example.net',
          householdId: 'h1',
          householdName: 'Familie',
          ring: KeyRing.single(HouseholdKey.generate()),
        ),
      );
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (household.status.value.phase != SyncPhase.synced &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(household.status.value.phase, SyncPhase.synced);
      expect(paths, contains('GET /api/v1/households/h1/api-inbox'));
      sync.dispose();
      await db.close();
    },
  );

  test(
    'nach einem Verbindungsabbruch gleicht der Sync selbst wieder ab',
    () async {
      var down = true;
      var syncs = 0;
      ServerApi.newClient = () => MockClient((request) async {
        final path = request.url.path;
        if (down) throw const SocketException('Verbindung abgelehnt');
        if (path.endsWith('/devices/current/key')) {
          return http.Response('', 204);
        }
        if (path.endsWith('/api-inbox')) {
          return http.Response(jsonEncode({'items': []}), 200);
        }
        if (path.endsWith('/sync')) {
          syncs++;
          return http.Response(
            jsonEncode({'cursor': 0, 'more': false, 'changes': []}),
            200,
          );
        }
        if (path.endsWith('/wait')) {
          await Future<void>.delayed(const Duration(seconds: 2));
          if (down) throw const SocketException('Verbindung zurückgesetzt');
          return http.Response(jsonEncode({'cursor': 0, 'inbox': 0}), 200);
        }
        return http.Response('{}', 404);
      });
      final db = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      final sync = SyncService(db);
      final household = await sync.connect(
        SyncConfig(
          server: Uri.parse('https://einkauf.example.net'),
          token: 't',
          email: 'oma@example.net',
          householdId: 'h1',
          householdName: 'Familie',
          ring: KeyRing.single(HouseholdKey.generate()),
        ),
      );
      await Future<void>.delayed(const Duration(seconds: 3));
      expect(household.status.value.phase, isNot(SyncPhase.synced));
      down = false;
      // Abgleich läuft, dann bricht die Verbindung mitten im Warten weg …
      var deadline = DateTime.now().add(const Duration(seconds: 15));
      while (household.status.value.phase != SyncPhase.synced &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(household.status.value.phase, SyncPhase.synced);
      down = true;
      deadline = DateTime.now().add(const Duration(seconds: 15));
      while (household.status.value.phase == SyncPhase.synced &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(household.status.value.phase, isNot(SyncPhase.synced));
      await Future<void>.delayed(const Duration(seconds: 3));
      // … und kommt wieder.
      syncs = 0;
      down = false;
      deadline = DateTime.now().add(const Duration(seconds: 70));
      while (household.status.value.phase != SyncPhase.synced &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(household.status.value.phase, SyncPhase.synced);
      expect(syncs, greaterThan(0));
      sync.dispose();
      await db.close();
    },
    timeout: const Timeout(Duration(seconds: 120)),
  );

  test(
    'halb offene Verbindung: neuer Client statt endlosem Hängen',
    () async {
      // Der erste Client hängt wie eine Verbindung, die adb oder ein
      // Netzwechsel halb offen zurückgelassen hat; jeder neue Client geht.
      ServerApi.timeoutFactor = 0.02; // 20 s → 0,4 s, 60 s → 1,2 s
      var clients = 0;
      ServerApi.newClient = () {
        final dead = clients++ == 0;
        return MockClient((request) async {
          if (dead) return Completer<http.Response>().future;
          final path = request.url.path;
          if (path.endsWith('/sync')) {
            return http.Response(
              jsonEncode({'cursor': 0, 'more': false, 'changes': []}),
              200,
            );
          }
          if (path.endsWith('/api-inbox')) {
            return http.Response(jsonEncode({'items': []}), 200);
          }
          if (path.endsWith('/wait')) {
            await Future<void>.delayed(const Duration(milliseconds: 200));
            return http.Response(jsonEncode({'cursor': 0, 'inbox': 0}), 200);
          }
          return http.Response('', 204);
        });
      };
      final db = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      final sync = SyncService(db);
      final household = await sync.connect(
        SyncConfig(
          server: Uri.parse('https://einkauf.example.net'),
          token: 't',
          email: 'oma@example.net',
          householdId: 'h1',
          householdName: 'Familie',
          ring: KeyRing.single(HouseholdKey.generate()),
        ),
      );
      final deadline = DateTime.now().add(const Duration(seconds: 15));
      while (household.status.value.phase != SyncPhase.synced &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(household.status.value.phase, SyncPhase.synced);
      expect(clients, greaterThan(1));
      sync.dispose();
      await db.close();
    },
  );

  for (final joined in [false, true]) {
    test(
      joined
          ? 'Beitritt lässt lokale Listen lokal'
          : 'Eigener Haushalt übernimmt lokale Listen',
      () async {
        ServerApi.newClient = () =>
            MockClient((_) async => http.Response('{}', 503));
        final db = AppDatabase(
          DatabaseConnection(
            NativeDatabase.memory(),
            closeStreamsSynchronously: true,
          ),
        );
        final id = await db.createList('Privat');
        final sync = SyncService(db);
        await sync.connect(
          SyncConfig(
            server: Uri.parse('https://einkauf.example.net'),
            token: 't',
            email: 'oma@example.net',
            householdId: 'h1',
            householdName: 'Familie',
            ring: KeyRing.single(HouseholdKey.generate()),
          ),
          joined: joined,
        );
        final list = await (db.select(
          db.shoppingLists,
        )..where((l) => l.id.equals(id))).getSingle();
        expect(list.household, joined ? isNull : 'h1');
        sync.dispose();
        await db.close();
      },
    );
  }
}
