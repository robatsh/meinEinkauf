import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart' show TableUpdateQuery, UpdateKind;
import 'package:flutter/foundation.dart';
import 'package:mein_einkauf_shared/mein_einkauf_shared.dart';

import '../data/database.dart';
import 'server_api.dart';
import 'sync_store.dart';

/// Verbindung dieses Geräts mit einem Haushalt auf einem Server.
@immutable
class SyncConfig {
  const SyncConfig({
    required this.server,
    required this.token,
    required this.email,
    required this.householdId,
    required this.householdName,
    required this.ring,
    this.cursor = 0,
  });

  final Uri server;
  final String token;
  final String email;
  final String householdId;
  final String householdName;

  /// Alle bekannten Haushaltsschlüssel (nach Epoche).
  final KeyRing ring;

  /// Höchste vom Server empfangene Änderungsnummer.
  final int cursor;

  /// Je Haushalt ein Eintrag `sync.h.<id>` (JSON) plus Zusatzschlüssel.
  static const _prefix = 'sync.h.';

  /// Geräteschlüssel (X25519): einer für alle Verbindungen dieses Geräts.
  static const deviceKeyKey = 'sync.device_key';

  String get _key => '$_prefix$householdId';
  String get cursorKey => '$_key.cursor';
  String get deviceKeyRegisteredKey => '$_key.device_key_registered';
  String get lastPurgeKey => '$_key.last_purge';

  // Auf Android verschlüsselt AppDatabase die Sync-Geheimnisse.
  static Future<List<SyncConfig>> loadAll(AppDatabase db) async {
    await db.transaction(() => _migrateLegacy(db));
    final configs = <SyncConfig>[];
    for (final row in await db.settingsWithPrefix(_prefix)) {
      final id = row.key.substring(_prefix.length);
      if (id.contains('.')) continue; // Zusatzschlüssel
      try {
        final json = jsonDecode(row.value) as Map<String, Object?>;
        configs.add(
          SyncConfig(
            server: Uri.parse(json['server']! as String),
            token: json['token']! as String,
            email: json['email']! as String,
            householdId: id,
            householdName: json['name']! as String,
            ring: KeyRing.fromJson(json['ring']),
            cursor:
                int.tryParse(await db.setting('$_prefix$id.cursor') ?? '') ?? 0,
          ),
        );
      } on Object {
        // Beschädigter Eintrag: überspringen statt die App zu blockieren.
      }
    }
    configs.sort(
      (a, b) => a.householdName.toLowerCase().compareTo(
        b.householdName.toLowerCase(),
      ),
    );
    return configs;
  }

  /// Stand vor mehreren Haushalten: eine Verbindung unter `sync.*`.
  static Future<void> _migrateLegacy(AppDatabase db) async {
    const keys = [
      'sync.server',
      'sync.token',
      'sync.email',
      'sync.household',
      'sync.household_name',
    ];
    const extra = [
      'sync.keyring',
      'sync.key',
      'sync.cursor',
      'sync.device_key_registered',
      'sync.last_purge',
    ];
    final values = [for (final key in keys) await db.setting(key)];
    if (values.every((v) => v == null)) return;
    if (values.every((v) => v != null)) {
      final ringJson = await db.setting('sync.keyring');
      final legacyKey = await db.setting('sync.key');
      KeyRing? ring;
      try {
        if (ringJson != null) {
          ring = KeyRing.fromJson(jsonDecode(ringJson));
        } else if (legacyKey != null) {
          // Stand vor dem Schlüsselwechsel: ein Schlüssel = Epoche 1.
          ring = KeyRing.single(HouseholdKey.decode(legacyKey));
        }
      } on FormatException {
        ring = null;
      }
      if (ring != null) {
        final config = SyncConfig(
          server: Uri.parse(values[0]!),
          token: values[1]!,
          email: values[2]!,
          householdId: values[3]!,
          householdName: values[4]!,
          ring: ring,
          cursor: int.tryParse(await db.setting('sync.cursor') ?? '') ?? 0,
        );
        await config.save(db);
        await db.setSetting(
          config.deviceKeyRegisteredKey,
          await db.setting('sync.device_key_registered'),
        );
        await db.setSetting(
          config.lastPurgeKey,
          await db.setting('sync.last_purge'),
        );
      }
    }
    for (final key in [...keys, ...extra]) {
      await db.setSetting(key, null);
    }
  }

  Future<void> save(AppDatabase db) => db.transaction(() async {
    await db.setSetting(
      _key,
      jsonEncode({
        'server': server.toString(),
        'token': token,
        'email': email,
        'name': householdName,
        'ring': ring.toJson(),
      }),
    );
    await db.setSetting(cursorKey, '$cursor');
  });

  /// Entfernt alle Einträge dieser Verbindung.
  Future<void> remove(AppDatabase db) => db.transaction(() async {
    for (final key in [_key, cursorKey, deviceKeyRegisteredKey, lastPurgeKey]) {
      await db.setSetting(key, null);
    }
  });

  SyncConfig copyWith({
    int? cursor,
    String? householdName,
    KeyRing? ring,
    String? token,
  }) => SyncConfig(
    server: server,
    token: token ?? this.token,
    email: email,
    householdId: householdId,
    householdName: householdName ?? this.householdName,
    ring: ring ?? this.ring,
    cursor: cursor ?? this.cursor,
  );
}

enum SyncPhase { off, syncing, synced, offline, error }

@immutable
class SyncStatus {
  const SyncStatus(
    this.phase, {
    this.message,
    this.lastSync,
    this.gone = false,
  });

  final SyncPhase phase;
  final String? message;
  final DateTime? lastSync;

  /// Der Server kennt den Haushalt nicht mehr oder das Konto ist kein
  /// Mitglied mehr (404/403). Weiterprobieren hilft nicht; die App bietet
  /// an, die Verbindung zu entfernen.
  final bool gone;
}

/// Meldung, wenn es den Haushalt für dieses Konto nicht mehr gibt.
const householdGoneMessage =
    'Diesen Haushalt gibt es auf dem Server nicht mehr, oder du gehörst '
    'nicht mehr dazu. Deine Listen bleiben auf diesem Gerät.';

/// Name, unter dem dieses Gerät in der Geräteliste des Kontos erscheint.
String deviceName() {
  if (kIsWeb) return 'Browser';
  return switch (defaultTargetPlatform) {
    TargetPlatform.android => 'Android-Gerät',
    TargetPlatform.iOS => 'iPhone/iPad',
    TargetPlatform.windows => 'Windows-PC',
    TargetPlatform.linux => 'Linux-PC',
    TargetPlatform.macOS => 'Mac',
    TargetPlatform.fuchsia => 'Gerät',
  };
}

/// Der Schlüssel für neue Einträge fehlt (Gerät wurde vermutlich aus dem
/// Haushalt entfernt). Kein automatischer Neuversuch.
class _KeyMissing implements Exception {
  const _KeyMissing();
}

/// Alle Haushalte, mit denen dieses Gerät verbunden ist – auf demselben
/// oder auf verschiedenen Servern. Jeder Haushalt hat seine eigene
/// Verbindung ([HouseholdSync]) mit eigenem Schlüssel, Stand und Token.
class SyncService {
  SyncService(this.db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase db;
  final DateTime Function() _clock;

  /// Verbundene Haushalte, nach Namen sortiert.
  final households = ValueNotifier<List<HouseholdSync>>(const []);

  /// Gesamtzustand (der schlechteste aller Haushalte) für die App-Leiste.
  final status = ValueNotifier(const SyncStatus(SyncPhase.off));

  DeviceKeyPair? _deviceKey;

  /// Einstellung für den Entwicklungsmodus „HTTP im Heimnetz“.
  static const lanHttpKey = 'dev.lan_http';

  /// Entwickleroptionen freigeschaltet (siebenmal auf die Version tippen).
  static const developerKey = 'dev.enabled';
  static final developerMode = ValueNotifier(false);

  HouseholdSync? household(String householdId) {
    for (final h in households.value) {
      if (h.id == householdId) return h;
    }
    return null;
  }

  Future<void> start() async {
    TransportPolicy.lanHttp.value = await db.setting(lanHttpKey) == '1';
    developerMode.value = await db.setting(developerKey) == '1';
    // Alte Löschmarkierungen lokaler Listen entfernen (ohne Server).
    final refs = await db.expiredTombstones(
      _cutoff,
      household: null,
      limit: 100000,
    );
    if (refs.isNotEmpty) await db.deleteRecords(refs);
    for (final config in await SyncConfig.loadAll(db)) {
      _add(HouseholdSync._(this, config))._run();
    }
  }

  /// Verbindet das Gerät mit einem (weiteren) Haushalt. Legt man den
  /// ersten Haushalt selbst an, werden die lokalen Listen übernommen; beim
  /// Beitritt ([joined]) bleiben sie lokal und lassen sich einzeln
  /// verschieben.
  Future<HouseholdSync> connect(
    SyncConfig config, {
    bool joined = false,
  }) async {
    final existing = household(config.householdId);
    if (existing != null) {
      existing._stop();
      _remove(existing);
    }
    await config.remove(db); // u. a. Geräteschlüssel neu hinterlegen
    await config.save(db);
    if (households.value.isEmpty && !joined) {
      await db.adoptLocalLists(config.householdId);
    } else {
      await db.enqueueAll(config.householdId);
    }
    return _add(HouseholdSync._(this, config)).._run();
  }

  /// Entwickleroptionen ein- oder ausblenden; aus schaltet auch „HTTP im
  /// Heimnetz“ ab.
  Future<void> setDeveloperMode(bool enabled) async {
    developerMode.value = enabled;
    await db.setSetting(developerKey, enabled ? '1' : null);
    if (!enabled && TransportPolicy.lanHttp.value) await setLanHttp(false);
  }

  /// Schaltet „HTTP im Heimnetz“ um und gleicht danach neu ab.
  Future<void> setLanHttp(bool enabled) async {
    TransportPolicy.lanHttp.value = enabled;
    await db.setSetting(lanHttpKey, enabled ? '1' : null);
    for (final h in households.value) {
      h._run();
    }
  }

  /// App kommt in den Vordergrund: sofort abgleichen.
  void resume() {
    for (final h in households.value) {
      h.resume();
    }
  }

  void dispose() {
    for (final h in households.value) {
      h._stop();
    }
  }

  HouseholdSync _add(HouseholdSync household) {
    household.status.addListener(_updateStatus);
    households.value = [...households.value, household]
      ..sort(
        (a, b) => a.config.value.householdName.toLowerCase().compareTo(
          b.config.value.householdName.toLowerCase(),
        ),
      );
    _updateStatus();
    return household;
  }

  void _remove(HouseholdSync household) {
    household.status.removeListener(_updateStatus);
    households.value = [
      for (final h in households.value)
        if (h != household) h,
    ];
    _updateStatus();
  }

  static const _severity = {
    SyncPhase.synced: 0,
    SyncPhase.off: 1,
    SyncPhase.syncing: 1,
    SyncPhase.offline: 2,
    SyncPhase.error: 3,
  };

  void _updateStatus() {
    var worst = const SyncStatus(SyncPhase.off);
    var first = true;
    for (final h in households.value) {
      final s = h.status.value;
      if (first || _severity[s.phase]! > _severity[worst.phase]!) worst = s;
      first = false;
    }
    status.value = worst;
  }

  DateTime get _cutoff =>
      _clock().toUtc().subtract(SyncProtocol.tombstoneRetention);

  Future<DeviceKeyPair> _ensureDeviceKey() => db.transaction(() async {
    if (_deviceKey != null) return _deviceKey!;
    final seed = await db.setting(SyncConfig.deviceKeyKey);
    if (seed != null) return _deviceKey = await DeviceKeyPair.decode(seed);
    final pair = await DeviceKeyPair.generate();
    await db.setSetting(SyncConfig.deviceKeyKey, pair.encodedSeed);
    return _deviceKey = pair;
  });
}

/// Hält die Listen eines Haushalts mit dem Server abgeglichen.
///
/// Lokale Änderungen werden kurz gesammelt und dann gesendet. Änderungen
/// anderer Geräte kommen über Long-Polling (nahezu Echtzeit). Ohne
/// Verbindung läuft alles lokal weiter; der Abgleich holt nach, sobald der
/// Server wieder erreichbar ist.
///
/// Außerdem: Geräteschlüssel hinterlegen, neue Haushaltsschlüssel abholen,
/// bei Bedarf selbst einen Schlüsselwechsel durchführen und alte
/// Löschmarkierungen aufräumen.
class HouseholdSync {
  HouseholdSync._(this._service, SyncConfig config)
    : config = ValueNotifier(config);

  final SyncService _service;
  final ValueNotifier<SyncConfig> config;
  final status = ValueNotifier(const SyncStatus(SyncPhase.off));

  ServerApi? _api;
  StreamSubscription<void>? _outbox;
  Timer? _debounce;
  int _generation = 0;
  Future<void>? _running;
  bool _again = false;
  bool _removed = false;

  /// Schlüsselbund für den Wiederherstellungsschlüssel geprüft (je Start).
  bool _recoveryChecked = false;

  AppDatabase get db => _service.db;
  String get id => config.value.householdId;

  /// Status-Meldung, wenn der Server das Gerät abgemeldet hat (401).
  static const signedOutMessage =
      'Dieses Gerät wurde abgemeldet. Im Profil kannst du dich erneut '
      'anmelden.';

  /// API-Zugang mit dem Gerätetoken (für Einladungen, Mitglieder, Geräte).
  ServerApi? get api => _api;

  /// Trennt die Verbindung. Die Listen bleiben lokal erhalten.
  Future<void> disconnect() async {
    final current = config.value;
    _removed = true;
    _stop(); // schließt den Client der Sync-Schleife
    // Eigener Client: Das Gerät muss sich beim Server wirklich abmelden,
    // sonst bleibt sein Token dort gültig.
    final api = ServerApi(current.server, token: current.token);
    try {
      await api.logout();
    } on ApiException {
      // Offline: Gerät lässt sich im Webkonto abmelden.
    } finally {
      api.close();
    }
    await current.remove(db);
    await db.releaseHousehold(current.householdId);
    _service._remove(this);
    status.value = const SyncStatus(SyncPhase.off);
  }

  /// Neue Anmeldung desselben Kontos (nach Passwortänderung oder
  /// erneutem Anmelden): Token tauschen, Geräteschlüssel für die neue
  /// Sitzung neu hinterlegen und weiter abgleichen.
  Future<void> updateToken(String token) async {
    if (_removed) return;
    _stop();
    final updated = config.value.copyWith(token: token);
    await updated.save(db);
    await db.setSetting(updated.deviceKeyRegisteredKey, null);
    config.value = updated;
    status.value = const SyncStatus(SyncPhase.syncing);
    _run();
  }

  /// Verlässt den Haushalt (Mitgliedschaft auf dem Server beenden) und
  /// trennt die Verbindung. Die Listen bleiben lokal erhalten.
  Future<void> leaveHousehold(String ownAccountId) async {
    final api = _api;
    if (api == null) return;
    await api.removeMember(id, ownAccountId);
    await disconnect();
  }

  /// Einladungslink erzeugen: Der Schlüsselbund wird mit einem zufälligen
  /// Geheimnis verschlüsselt beim Server hinterlegt; das Geheimnis steht
  /// nur im Link.
  ///
  /// Der Link trägt die Adresse der App aus der Serververwaltung, nicht die,
  /// über die dieses Gerät gerade verbunden ist (oft eine IP im Heimnetz).
  Future<InviteLink> createInvite() async {
    final current = config.value;
    final api = _api!;
    final secret = HouseholdKey.generate();
    final token = await api.createInvitation(
      current.householdId,
      await KeySeal.withSecret(current.ring, secret),
      epoch: current.ring.currentEpoch,
    );
    Uri? public;
    try {
      public = (await api.serverInfo()).publicUrl;
    } on ApiException {
      public = null; // Dann eben die eigene Adresse.
    }
    // Mit Pfad (Server unter einem Unterverzeichnis) bleibt die eigene
    // Adresse maßgeblich; die Einstellung kennt nur den Ursprung.
    final server = public != null && ['', '/'].contains(current.server.path)
        ? public
        : current.server;
    return InviteLink(server: server, token: token, key: secret);
  }

  void resume() {
    if (!_removed) _trigger();
  }

  void _run() {
    _stop();
    if (_removed) return;
    final current = config.value;
    _api = ServerApi(current.server, token: current.token);
    _outbox = db
        .tableUpdates(
          TableUpdateQuery.onTable(
            db.syncOutbox,
            limitUpdateKind: UpdateKind.insert,
          ),
        )
        .listen((_) {
          _debounce?.cancel();
          _debounce = Timer(const Duration(milliseconds: 300), () async {
            // Nur abgleichen, wenn die Änderung diesen Haushalt betrifft.
            final pending = await db.pendingChanges(id, 1);
            if (pending.isNotEmpty) _trigger();
          });
        });
    _loop(++_generation);
  }

  void _stop() {
    _generation++;
    _debounce?.cancel();
    _outbox?.cancel();
    _outbox = null;
    _api?.close();
    _api = null;
  }

  void _trigger() => syncNow().catchError((Object _) {});

  Future<void> _loop(int generation) async {
    var backoff = 2;
    var needSync = true;
    while (generation == _generation) {
      try {
        if (needSync) await syncNow();
        if (generation != _generation) return;
        final current = config.value;
        final waited = await _api!.wait(current.householdId, current.cursor);
        // Neue Artikel im Briefkasten holt der nächste Abgleich ab.
        needSync = waited.cursor != config.value.cursor || waited.inbox > 0;
        backoff = 2;
      } on ApiException catch (error) {
        if (generation != _generation) return;
        if (error.code == TransportPolicy.blockedCode &&
            !TransportPolicy.isPrivateIpv4(config.value.server.host)) {
          return; // Status zeigt die Erklärung; Umschalten startet neu.
        }
        // Heimnetz-Adresse gesperrt: Sobald der VPN-Tunnel wieder steht,
        // geht es weiter – deshalb wie offline erneut versuchen.
        if (!error.offline && const {401, 403, 404}.contains(error.status)) {
          status.value = error.status == 401
              ? const SyncStatus(SyncPhase.error, message: signedOutMessage)
              : const SyncStatus(
                  SyncPhase.error,
                  message: householdGoneMessage,
                  gone: true,
                );
          return;
        }
        needSync = true;
        await Future<void>.delayed(Duration(seconds: backoff));
        backoff = min(backoff * 2, 60);
      } on RecordDecryptionException {
        return; // Falscher Schlüssel: Status zeigt den Fehler.
      } on _KeyMissing {
        return;
      } on Object {
        // Unerwartet (z. B. Datenbank geschlossen): nicht endlos kreisen.
        if (generation != _generation) return;
        needSync = true;
        await Future<void>.delayed(Duration(seconds: backoff));
        backoff = min(backoff * 2, 60);
      }
    }
  }

  /// Sendet ausstehende Änderungen und holt neue. Läuft nie parallel;
  /// Aufrufe während eines Abgleichs lösen einen weiteren Durchgang aus.
  Future<void> syncNow() {
    if (_running != null) {
      _again = true;
      return _running!;
    }
    final run = _syncRepeated().whenComplete(() => _running = null);
    _running = run;
    return run;
  }

  Future<void> _syncRepeated() async {
    do {
      _again = false;
      await _syncOnce();
    } while (_again);
  }

  // ------------------------------------------------------------ Schlüssel

  Future<DeviceKeyPair> _ensureDeviceKey() => _service._ensureDeviceKey();

  /// Öffentlichen Geräteschlüssel einmalig beim Server hinterlegen.
  Future<void> _registerDeviceKey(ServerApi api) async {
    final pair = await _ensureDeviceKey();
    final key = config.value.deviceKeyRegisteredKey;
    if (await db.setting(key) == pair.publicKey) return;
    await api.setDeviceKey(pair.publicKey);
    await db.setSetting(key, pair.publicKey);
  }

  /// Legt beim Wiederherstellungsschlüssel des Kontos den ganzen
  /// Schlüsselbund dieses Haushalts ab, wenn er dort noch fehlt. Spätere
  /// Schlüssel bekommt er beim Schlüsselwechsel wie jedes Gerät.
  ///
  /// Ebenso beim Kontoschlüssel: So öffnet die Anmeldung mit dem Passwort
  /// auf einem neuen Gerät den Haushalt. Ihn prüft das Gerät alle paar
  /// Minuten, denn er ändert sich mit dem Passwort (auch auf einem anderen
  /// Gerät oder per „Passwort vergessen“).
  Future<void> _ensureRecovery(ServerApi api, {bool force = false}) async {
    if (force || !_recoveryChecked) {
      if (await _storeRing(api, KeyHolder.recovery, force: force)) {
        _recoveryChecked = true;
      }
    }
    final last = _accountKeyChecked;
    if (force ||
        last == null ||
        DateTime.now().difference(last) > _accountKeyInterval) {
      if (await _storeRing(api, KeyHolder.account)) {
        _accountKeyChecked = DateTime.now();
      }
    }
  }

  DateTime? _accountKeyChecked;
  static const _accountKeyInterval = Duration(minutes: 5);

  /// `false`, wenn es später noch einmal versucht werden soll.
  Future<bool> _storeRing(
    ServerApi api,
    KeyHolder holder, {
    bool force = false,
  }) async {
    final RecoveryInfo info;
    try {
      info = await api.recoveryInfo(holder);
    } on ApiException catch (error) {
      // Server ohne diesen Schlüssel (ältere Version).
      if (error.status == 404) return true;
      rethrow;
    }
    final key = info.publicKey;
    if (key == null || (info.households.contains(id) && !force)) return true;
    final ring = config.value.ring;
    try {
      await api.putHouseholdRecovery(
        id,
        ring.currentEpoch,
        await KeySeal.forDevice(ring, key),
        holder,
      );
    } on ApiException catch (error) {
      // Schlüssel gerade gewechselt: beim nächsten Abgleich erneut.
      if (error.code == SyncProtocol.codeEpochConflict) return false;
      rethrow;
    }
    return true;
  }

  /// Nach dem Anlegen eines Wiederherstellungsschlüssels: Schlüsselbund
  /// dieses Haushalts sofort ablegen.
  Future<void> storeRecoveryRing() async {
    final api = _api;
    _recoveryChecked = false;
    if (api != null) await _ensureRecovery(api, force: true);
  }

  void _updateConfig(SyncConfig updated) {
    if (!_removed) config.value = updated;
  }

  /// Neue Haushaltsschlüssel beim Server abholen und entschlüsseln.
  Future<SyncConfig> _fetchKeys(ServerApi api, SyncConfig current) async {
    final device = await _ensureDeviceKey();
    var ring = current.ring;
    for (final envelope in await api.fetchKeys(
      current.householdId,
      ring.currentEpoch,
    )) {
      try {
        ring = ring.merge(await KeySeal.openForDevice(envelope.data, device));
      } on RecordDecryptionException {
        // Umschlag für einen früheren Geräteschlüssel: überspringen.
      }
    }
    if (ring.currentEpoch == current.ring.currentEpoch) return current;
    final updated = current.copyWith(ring: ring);
    if (_removed) return updated;
    await updated.save(db);
    _updateConfig(updated);
    return updated;
  }

  /// Schlüsselwechsel: neuen Schlüssel erzeugen und für jedes Gerät des
  /// Haushalts einzeln verschlüsselt hinterlegen. Entfernte Mitglieder und
  /// abgemeldete Geräte bekommen ihn nicht.
  Future<SyncConfig> _rotate(
    ServerApi api,
    SyncConfig current,
    int serverEpoch,
  ) async {
    if (current.ring.currentEpoch < serverEpoch) {
      current = await _fetchKeys(api, current);
      if (current.ring.currentEpoch < serverEpoch) throw const _KeyMissing();
    }
    final epoch = serverEpoch + 1;
    final fresh = KeyRing({epoch: HouseholdKey.generate()});
    final envelopes = <String, String>{};
    for (final device in await api.householdDevices(current.householdId)) {
      final key = device.publicKey;
      if (key != null && DeviceKeyPair.isValidPublicKey(key)) {
        envelopes[device.deviceId] = await KeySeal.forDevice(fresh, key);
      }
    }
    try {
      await api.postKeys(current.householdId, epoch, envelopes);
    } on ApiException catch (error) {
      // Ein anderes Gerät war schneller: dessen Schlüssel abholen.
      if (error.code == SyncProtocol.codeEpochConflict) {
        return _fetchKeys(api, current);
      }
      rethrow;
    }
    final updated = current.copyWith(ring: current.ring.merge(fresh));
    if (_removed) return updated;
    await updated.save(db);
    _updateConfig(updated);
    return updated;
  }

  Future<Map<String, Object?>> _decrypt(
    SyncChange change,
    ServerApi api,
    SyncConfig Function() current,
    void Function(SyncConfig) update,
  ) async {
    try {
      return await RecordCipher(current().ring).decrypt(change);
    } on MissingKeyException {
      update(await _fetchKeys(api, current()));
      try {
        return await RecordCipher(current().ring).decrypt(change);
      } on MissingKeyException {
        throw const _KeyMissing();
      }
    }
  }

  // --------------------------------------------------------- Externe Apps

  /// Setzt Artikel fremder Apps aus dem Briefkasten auf ihre Listen. Erst
  /// eintragen, dann quittieren: Geht die Quittung verloren, erkennt die
  /// nächste Abholung den Artikel an seiner ID.
  Future<void> _pullInbox(ServerApi api) async {
    final List<InboxEnvelope> envelopes;
    try {
      envelopes = await api.apiInbox(id);
    } on ApiException catch (error) {
      // Server ohne API-Keys (ältere Version): einfach weiter abgleichen.
      // Fehlt der Zugriff wirklich, meldet das der Abgleich selbst.
      if (error.status == 404) return;
      rethrow;
    }
    if (envelopes.isEmpty) return;
    final device = await _ensureDeviceKey();
    final placed = <String>[];
    final gone = <({String id, String status, DateTime at})>[];
    for (final envelope in envelopes) {
      final ApiItem item;
      try {
        item = await ItemSeal.openForDevice(envelope.data, device);
      } on RecordDecryptionException {
        continue; // Für einen älteren Geräteschlüssel; andere Geräte holen ab.
      }
      if (item.id != envelope.id) continue;
      if (await db.insertApiItem(item, id)) {
        placed.add(item.id);
      } else {
        // Liste gibt es nicht mehr: der fremden App „gelöscht“ melden.
        gone.add((
          id: item.id,
          status: ApiProtocol.statusDeleted,
          at: DateTime.now(),
        ));
      }
    }
    if (placed.isNotEmpty) await api.ackApiItems(id, placed);
    if (gone.isNotEmpty) await api.reportApiStatus(id, gone);
  }

  /// Meldet geänderte Status von API-Artikeln (offen, gekauft, gelöscht).
  Future<void> _reportApiStatus(ServerApi api) async {
    final due = await db.dueApiReports(id);
    if (due.isEmpty) return;
    for (var i = 0; i < due.length; i += 500) {
      final chunk = due.sublist(i, min(i + 500, due.length));
      await api.reportApiStatus(id, [
        for (final report in chunk)
          (
            id: report.itemId,
            status: report.status,
            at: DateTime.fromMillisecondsSinceEpoch(report.at, isUtc: true),
          ),
      ]);
      await db.markApiReported(chunk);
    }
  }

  // ------------------------------------------------------------ Aufräumen

  /// Höchstens einmal am Tag alte Löschmarkierungen beim Server entfernen.
  /// `null`, wenn heute schon aufgeräumt wurde.
  Future<List<SyncRecordRef>?> _duePurge() async {
    final last = int.tryParse(
      await db.setting(config.value.lastPurgeKey) ?? '',
    );
    final now = _service._clock().millisecondsSinceEpoch;
    if (last != null && now - last < const Duration(days: 1).inMilliseconds) {
      return null;
    }
    return db.expiredTombstones(_service._cutoff, household: id);
  }

  // ------------------------------------------------------------- Abgleich

  Future<void> _syncOnce() async {
    final api = _api;
    SyncConfig? current = config.value;
    if (api == null || _removed) return;
    final last = status.value.lastSync;
    status.value = SyncStatus(SyncPhase.syncing, lastSync: last);
    var skipped = 0;
    try {
      await _registerDeviceKey(api);
      await _pullInbox(api);
      var since = current.cursor;
      // Aufräumen erst, wenn alles Eigene gesendet ist (Einträge im
      // Ausgang werden nie entfernt).
      List<SyncRecordRef>? due;
      var purgeChecked = false;
      var purge = const <SyncRecordRef>[];
      // Vollständiger Neuabgleich: alle gesehenen Datensätze merken.
      Set<String>? seen;
      var rotated = false;
      while (true) {
        final pending = await db.pendingChanges(id, SyncProtocol.maxChanges);
        final cipher = RecordCipher(current!.ring);
        final outgoing = <SyncChange>[];
        for (final entry in pending) {
          final record = await db.outgoing(entry);
          if (record == null) {
            await db.dropPending(entry);
            continue;
          }
          outgoing.add(
            await cipher.encrypt(
              entity: entry.entity,
              id: entry.recordId,
              field: entry.field,
              hlc: record.hlc,
              content: record.content,
            ),
          );
        }

        final SyncResponse response;
        try {
          response = await api.sync(
            current!.householdId,
            SyncRequest(since: since, changes: outgoing, purge: purge),
          );
        } on ApiException catch (error) {
          if (error.code == SyncProtocol.codeClockAhead &&
              await db.repairRejectedTimestamps(outgoing)) {
            continue;
          }
          if (error.code == SyncProtocol.codeCursorAhead) {
            // Server hat seinen Stand verloren (z. B. Neuaufsetzen):
            // alles erneut senden und von vorn abholen.
            since = 0;
            await db.enqueueAll(id);
            continue;
          }
          if (error.code == SyncProtocol.codeResyncRequired && seen == null) {
            // Auf dem Server wurde aufgeräumt: vollen Stand neu abholen.
            since = 0;
            seen = {};
            continue;
          }
          rethrow;
        }
        if (purge.isNotEmpty) {
          await db.deleteRecords(purge);
          purge = const [];
        }

        final incoming = <IncomingRecord>[];
        for (final change in response.changes) {
          seen?.add('${change.entity}/${change.id}');
          try {
            incoming.add((
              change: change,
              content: await _decrypt(
                change,
                api,
                () => current!,
                (c) => current = c,
              ),
            ));
          } on RecordDecryptionException {
            skipped++;
          }
        }
        if (skipped > 0 && incoming.isEmpty && response.changes.isNotEmpty) {
          throw const RecordDecryptionException();
        }
        await db.applySync(
          household: id,
          incoming: incoming,
          sent: outgoing,
          cursor: response.cursor,
          cursorKey: current!.cursorKey,
        );
        since = response.cursor;
        current = current!.copyWith(cursor: since);
        _updateConfig(current!);

        if (response.keyEpoch > current!.ring.currentEpoch) {
          current = await _fetchKeys(api, current!);
        }
        if (response.rotate && !rotated) {
          rotated = true;
          current = await _rotate(api, current!, response.keyEpoch);
        }
        if (!response.more && pending.length < SyncProtocol.maxChanges) {
          if (!purgeChecked) {
            purgeChecked = true;
            due = await _duePurge();
            purge = due ?? const [];
            if (purge.isNotEmpty) continue;
          }
          break;
        }
      }
      if (seen != null) await db.pruneUnseen(id, seen);
      await _reportApiStatus(api);
      try {
        await _ensureRecovery(api);
      } on ApiException {
        // Nicht wichtig genug, um den Abgleich scheitern zu lassen.
      }
      if (due != null) {
        await db.setSetting(
          config.value.lastPurgeKey,
          '${_service._clock().millisecondsSinceEpoch}',
        );
      }
      status.value = SyncStatus(
        SyncPhase.synced,
        lastSync: DateTime.now(),
        message: skipped > 0
            ? '$skipped Einträge ließen sich nicht entschlüsseln.'
            : null,
      );
    } on ApiException catch (error) {
      final gone = !error.offline && const {403, 404}.contains(error.status);
      status.value = SyncStatus(
        error.offline ? SyncPhase.offline : SyncPhase.error,
        // Abgemeldet: überall dieselbe Meldung, das Profil bietet dann
        // „Erneut anmelden“ an.
        message: error.status == 401
            ? signedOutMessage
            : gone
            ? householdGoneMessage
            : error.message,
        lastSync: last,
        gone: gone,
      );
      rethrow;
    } on RecordDecryptionException catch (error) {
      status.value = SyncStatus(
        SyncPhase.error,
        message: '$error',
        lastSync: last,
      );
      rethrow;
    } on _KeyMissing {
      status.value = SyncStatus(
        SyncPhase.error,
        message:
            'Für neue Einträge fehlt der Haushaltsschlüssel. Dieses Gerät '
            'wurde vermutlich aus dem Haushalt entfernt – bitte neu einladen '
            'lassen.',
        lastSync: last,
      );
      rethrow;
    }
  }
}
