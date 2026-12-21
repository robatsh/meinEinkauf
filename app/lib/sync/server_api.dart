import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show ValueNotifier, kIsWeb;
import 'package:http/http.dart' as http;
import 'package:mein_einkauf_shared/mein_einkauf_shared.dart';

import '../platform/system.dart';

/// Fehler vom Server oder keine Verbindung ([status] 0).
class ApiException implements Exception {
  const ApiException(this.status, this.message, {this.code});

  final int status;
  final String message;
  final String? code;

  bool get offline => status == 0;

  @override
  String toString() => message;
}

/// Was ein Server bei Konten anbietet (`GET /server-info`).
typedef ServerInfo = ({
  /// [AccountProtocol.registrationOpen], `…Restricted` oder `…Closed`.
  String registration,

  /// „Passwort vergessen“ möglich (Server verschickt E-Mails).
  bool passwordReset,

  /// Neue Konten müssen ihre E-Mail-Adresse bestätigen.
  bool emailVerification,

  /// Adresse der App aus der Serververwaltung (für Einladungslinks);
  /// `null`, wenn keine eingestellt ist.
  Uri? publicUrl,
});

/// Haushalt, wie der Server ihn kennt.
typedef Household = ({String id, String name, String role});

/// Mitglied eines Haushalts.
typedef Member = ({String accountId, String email, String role, bool me});

/// Angemeldetes Gerät des eigenen Kontos.
typedef Device = ({
  String id,
  String name,
  DateTime? createdAt,
  DateTime? lastSeenAt,
  bool current,

  /// Wiederherstellungsschlüssel statt echtem Gerät.
  bool recovery,
});

/// Wiederherstellungsschlüssel des Kontos: öffentlicher Teil (`null`, wenn
/// keiner angelegt ist) und Haushalte, für die der Schlüsselbund liegt.
typedef RecoveryInfo = ({
  String? publicKey,
  DateTime? createdAt,
  Set<String> households,
});

/// Gerät eines Haushaltsmitglieds (für den Schlüsselwechsel).
typedef HouseholdDevice = ({String deviceId, String? publicKey});

/// Wer beim Server Schlüsselbunde für das Konto aufbewahrt: der
/// Wiederherstellungsschlüssel (Code auf Papier) oder der Kontoschlüssel
/// (aus dem Passwort, siehe [AccountSecret]).
enum KeyHolder {
  recovery('recovery'),
  account('account-key');

  const KeyHolder(this.path);

  final String path;
}

/// Verschlüsselter Haushaltsschlüssel für dieses Gerät.
typedef KeyEnvelope = ({int epoch, String data});

/// Umschlag aus dem Briefkasten (Artikel einer fremden App).
typedef InboxEnvelope = ({String id, String data});

/// API-Key einer Liste, ohne den Key selbst (der wird nur einmal gezeigt).
class ApiKeyInfo {
  const ApiKeyInfo({
    required this.id,
    required this.listId,
    required this.name,
    required this.hint,
    required this.createdAt,
    required this.expiresAt,
    required this.expired,
    required this.paused,
    required this.feedback,
    required this.dailyLimit,
    required this.usedToday,
    required this.lastUsedAt,
  });

  factory ApiKeyInfo.fromJson(Map<String, Object?> json) => ApiKeyInfo(
    id: json['id']! as String,
    listId: json['list_id']! as String,
    name: json['name']! as String,
    hint: json['hint']! as String,
    createdAt: DateTime.parse(json['created_at']! as String),
    expiresAt: _date(json['expires_at']),
    expired: json['expired'] == true,
    paused: json['paused'] == true,
    feedback: json['feedback'] == true,
    dailyLimit: json['daily_limit']! as int,
    usedToday: (json['used_today'] as int?) ?? 0,
    lastUsedAt: _date(json['last_used_at']),
  );

  static DateTime? _date(Object? value) =>
      value is String ? DateTime.parse(value) : null;

  final String id;
  final String listId;
  final String name;
  final String hint;
  final DateTime createdAt;
  final DateTime? expiresAt;
  final bool expired;
  final bool paused;
  final bool feedback;
  final int dailyLimit;
  final int usedToday;
  final DateTime? lastUsedAt;
}

/// Nutzung eines API-Keys an einem Tag (UTC).
typedef ApiDayStats = ({String day, int added, int bought, int deleted});

/// Welche Serveradressen ohne HTTPS erlaubt sind. Wird vor jeder Anfrage
/// geprüft – also bevor Anmeldedaten oder Token das Gerät verlassen.
///
/// * Immer: lokale Entwicklung (localhost, 127.x, ::1, Emulator 10.0.2.2).
/// * Nur mit [lanHttp]: private IPv4-Adressen im Heimnetz (10.x,
///   172.16–31.x, 192.168.x). Standardmäßig aus; zum Testen mit einem
///   Server im eigenen WLAN.
abstract final class TransportPolicy {
  /// Entwicklungsmodus „HTTP im Heimnetz“.
  static final lanHttp = ValueNotifier<bool>(false);

  /// Private Adressen, zu denen der Verkehr gerade durch einen VPN-Tunnel
  /// läuft: dorthin ist HTTP ohne Entwicklungsmodus erlaubt, weil der
  /// Tunnel die Strecke über fremde Netze verschlüsselt.
  static final vpnHosts = ValueNotifier<Set<String>>(const {});

  /// Fragt das System, ob [host] durch den VPN-Tunnel erreicht wird.
  /// Nur für private IPv4-Adressen; ändert [vpnHosts] bei Bedarf.
  static Future<bool> refreshVpn(String host) async {
    if (!isPrivateIpv4(host)) return false;
    final via = await SystemBridge.routesViaVpn(host);
    final hosts = vpnHosts.value;
    if (via != hosts.contains(host)) {
      vpnHosts.value = via
          ? {...hosts, host}
          : hosts.where((h) => h != host).toSet();
    }
    return via;
  }

  /// HTTP zu [host] nur, weil der VPN-Tunnel ihn schützt.
  static bool viaVpn(String host) =>
      !lanHttp.value && vpnHosts.value.contains(host);

  static const blockedCode = 'http_blocked';

  static bool isLocal(String host) =>
      host == 'localhost' ||
      host == '10.0.2.2' ||
      host == '::1' ||
      host == '[::1]' ||
      RegExp(r'^127\.\d+\.\d+\.\d+$').hasMatch(host);

  static bool isPrivateIpv4(String host) {
    final match = RegExp(r'^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$')
        .firstMatch(host);
    if (match == null) return false;
    final o = [for (var i = 1; i <= 4; i++) int.parse(match[i]!)];
    if (o.any((v) => v > 255)) return false;
    return o[0] == 10 ||
        (o[0] == 172 && o[1] >= 16 && o[1] <= 31) ||
        (o[0] == 192 && o[1] == 168);
  }

  /// Webversion: Adresse, von der die Seite geladen wurde. Dorthin ist
  /// jede Verbindung erlaubt – die Seite kam schon über denselben Weg, eine
  /// Sperre schützt nichts (und die CSP erlaubt nur diese Adresse).
  static Uri? pageOrigin = kIsWeb ? Uri.base : null;

  /// `null`, wenn [server] erlaubt ist; sonst eine Erklärung.
  static String? check(Uri server) {
    if (server.scheme == 'https' || isLocal(server.host)) return null;
    final page = pageOrigin;
    if (page != null && page.hasAuthority && server.origin == page.origin) {
      return null;
    }
    if (isPrivateIpv4(server.host)) {
      return lanHttp.value || vpnHosts.value.contains(server.host)
          ? null
          : 'Unverschlüsseltes HTTP ins Heimnetz ist nur über einen '
                'VPN-Tunnel oder im Entwicklungsmodus „HTTP im Heimnetz“ '
                'erlaubt.';
    }
    return 'Der Server muss per HTTPS erreichbar sein.';
  }
}

/// Normalisiert eine eingetippte Serveradresse. Ohne Schema wird HTTPS
/// angenommen, außer für lokale Entwicklungsadressen (und private
/// Heimnetz-Adressen im Entwicklungsmodus).
Uri? parseServerAddress(String text) {
  var input = text.trim().replaceAll(RegExp(r'/+$'), '');
  if (input.isEmpty) return null;
  if (!input.contains('://')) {
    final host = input.split(':').first.split('/').first;
    final plain =
        TransportPolicy.isLocal(host) ||
        (TransportPolicy.isPrivateIpv4(host) &&
            (TransportPolicy.lanHttp.value ||
                TransportPolicy.vpnHosts.value.contains(host)));
    input = '${plain ? 'http' : 'https'}://$input';
  }
  final uri = Uri.tryParse(input);
  if (uri == null ||
      !uri.hasAuthority ||
      uri.host.isEmpty ||
      !['http', 'https'].contains(uri.scheme)) {
    return null;
  }
  return Uri(
    scheme: uri.scheme,
    host: uri.host,
    port: uri.hasPort ? uri.port : null,
    path: uri.path,
  );
}

/// Dieselbe Serveradresse? Groß-/Kleinschreibung des Hosts, Standardport
/// und Schrägstriche am Ende spielen keine Rolle.
bool sameServer(Uri a, Uri b) {
  String path(Uri u) => u.path.replaceAll(RegExp(r'/+$'), '');
  return a.scheme.toLowerCase() == b.scheme.toLowerCase() &&
      a.host.toLowerCase() == b.host.toLowerCase() &&
      a.port == b.port &&
      path(a) == path(b);
}

/// REST-Client für den meinEinkauf-Server (`/api/v1`).
class ServerApi {
  ServerApi(this.server, {this.token, http.Client? client})
    : _client = client ?? newClient(),
      _ownsClient = client == null;

  /// Erzeugt den HTTP-Client (in Tests austauschbar).
  static http.Client Function() newClient = http.Client.new;

  /// Verkürzt alle Zeitlimits (nur für Tests).
  static double timeoutFactor = 1;

  final Uri server;
  String? token;
  http.Client _client;
  final bool _ownsClient;
  var _closed = false;

  static const _timeout = Duration(seconds: 20);

  void close() {
    _closed = true;
    _client.close();
  }

  /// Nach Netzfehler oder Zeitüberschreitung: alle Verbindungen verwerfen.
  /// Eine halb offene Verbindung (Netzwechsel, getrennte Weiterleitung)
  /// bliebe sonst im Pool, und jede weitere Anfrage hinge bis zum
  /// Zeitlimit.
  void _resetConnections() {
    if (!_ownsClient || _closed) return;
    final old = _client;
    _client = newClient();
    old.close();
  }

  Uri _uri(String path, [Map<String, String>? query]) => server.replace(
    path: '${server.path}/api/v1/$path',
    queryParameters: query,
  );

  Future<Map<String, Object?>> _send(
    String method,
    String path, {
    Object? body,
    Map<String, String>? query,
    Duration timeout = _timeout,
  }) async {
    if (server.scheme == 'http' && !TransportPolicy.lanHttp.value) {
      // Netzwechsel: VPN kann seit der letzten Anfrage weggefallen sein.
      await TransportPolicy.refreshVpn(server.host);
    }
    final blocked = TransportPolicy.check(server);
    if (blocked != null) {
      throw ApiException(426, blocked, code: TransportPolicy.blockedCode);
    }
    final request = http.Request(method, _uri(path, query));
    if (token != null) request.headers['authorization'] = 'Bearer $token';
    if (body != null) {
      request.headers['content-type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    http.Response response;
    final client = _client;
    final limit = timeout * timeoutFactor;
    try {
      response = await http.Response.fromStream(
        await client.send(request).timeout(limit),
      ).timeout(limit);
    } on TimeoutException {
      if (identical(client, _client)) _resetConnections();
      throw const ApiException(0, 'Der Server antwortet nicht.');
    } on http.ClientException {
      if (identical(client, _client)) _resetConnections();
      throw const ApiException(0, 'Server nicht erreichbar.');
    }
    Object? json;
    if (response.body.isNotEmpty) {
      try {
        json = jsonDecode(utf8.decode(response.bodyBytes));
      } on FormatException {
        json = null;
      }
    }
    final map = json is Map<String, Object?> ? json : const <String, Object?>{};
    if (response.statusCode >= 400) {
      throw ApiException(
        response.statusCode,
        map['error'] as String? ??
            (json == null
                ? 'Unter dieser Adresse läuft kein meinEinkauf-Server.'
                : 'Serverfehler ${response.statusCode}.'),
        code: map['code'] as String?,
      );
    }
    if (response.statusCode != 204 && json is! Map) {
      throw const ApiException(
        0,
        'Unter dieser Adresse läuft kein meinEinkauf-Server.',
      );
    }
    return map;
  }

  /// Prüft, ob unter [server] ein meinEinkauf-Server antwortet – bevor
  /// jemand E-Mail und Passwort eintippt. Wirft [ApiException] mit einer
  /// verständlichen Erklärung.
  Future<void> checkServer() async {
    if (server.scheme == 'http' && !TransportPolicy.lanHttp.value) {
      // Netzwechsel: VPN kann seit der letzten Anfrage weggefallen sein.
      await TransportPolicy.refreshVpn(server.host);
    }
    final blocked = TransportPolicy.check(server);
    if (blocked != null) {
      throw ApiException(426, blocked, code: TransportPolicy.blockedCode);
    }
    const notFound = ApiException(
      0,
      'Der Server antwortet nicht. Bitte prüfe die Adresse und ob das '
      'Gerät mit dem Internet oder dem WLAN verbunden ist.',
    );
    const wrongServer = ApiException(
      404,
      'Unter dieser Adresse läuft kein meinEinkauf-Server. Bitte prüfe die '
      'Adresse.',
    );
    http.Response response;
    try {
      response = await _client
          .get(server.replace(path: '${server.path}/health'))
          .timeout(const Duration(seconds: 8));
    } on TimeoutException {
      throw notFound;
    } on Object {
      // Kein Netz, falscher Name, HTTPS gegen einen HTTP-Server …
      throw notFound;
    }
    try {
      final json = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode == 200 && json is Map && json['status'] == 'ok') {
        return;
      }
    } on FormatException {
      // fällt durch
    }
    throw wrongServer;
  }

  /// Leitet Anmeldenachweis und Kontoschlüssel aus E-Mail und Passwort ab
  /// (in Tests austauschbar: Argon2 rechnet in eigenen Isolates).
  static Future<AccountSecret> Function(String email, String password)
  deriveSecret = AccountSecret.derive;

  /// Legt ein Konto an. [code] ist der Registrierungscode des Betreibers,
  /// [invite] das Token einer Haushalts-Einladung (beides nur nötig, wenn
  /// der Server nicht offen registriert). Liefert `true`, wenn die E-Mail
  /// erst bestätigt werden muss.
  ///
  /// Das Passwort selbst geht nicht an den Server, nur der daraus
  /// abgeleitete Nachweis ([AccountSecret]; [secret], wenn schon
  /// abgeleitet).
  Future<bool> register(
    String email,
    String password, {
    String? code,
    String? invite,
    AccountSecret? secret,
  }) async {
    final proof = secret ?? await ServerApi.deriveSecret(email, password);
    Future<Map<String, Object?>> send(Map<String, Object?> credentials) =>
        _send(
          'POST',
          'register',
          body: {
            'email': email,
            ...credentials,
            if (code != null && code.isNotEmpty) 'code': code,
            'invite': ?invite,
          },
        );
    final result = await _orPassword(
      () => send(_proof(proof)),
      () => send({'password': password}),
    );
    return result['verify'] == true;
  }

  static Map<String, Object?> _proof(
    AccountSecret secret, [
    String field = AccountProtocol.fieldAuth,
  ]) => {
    field: secret.auth,
    AccountProtocol.fieldAccountKey: secret.keyPair.publicKey,
  };

  /// Erst mit dem Nachweis; das Passwort selbst nur, wenn der Server es
  /// verlangt: ein älteres, noch nicht umgestelltes Konto (einmalig) oder
  /// ein Server vor der Umstellung, der den Nachweis nicht kennt.
  static Future<T> _orPassword<T>(
    Future<T> Function() derived,
    Future<T> Function() password,
  ) async {
    try {
      return await derived();
    } on ApiException catch (error) {
      if (error.code == AccountProtocol.codePasswordUpgrade ||
          (error.status == 400 && error.code == null)) {
        return password();
      }
      rethrow;
    }
  }

  static Uri? _publicUrl(Object? value) {
    if (value is! String) return null;
    final uri = Uri.tryParse(value);
    if (uri == null ||
        !uri.hasAuthority ||
        !['http', 'https'].contains(uri.scheme)) {
      return null;
    }
    return Uri.parse(uri.origin);
  }

  /// Ältere Server kennen den Endpunkt nicht: dann offen, ohne Mails.
  Future<ServerInfo> serverInfo() async {
    try {
      final result = await _send('GET', 'server-info');
      return (
        registration:
            result['registration'] as String? ??
            AccountProtocol.registrationOpen,
        passwordReset: result['password_reset'] == true,
        emailVerification: result['email_verification'] == true,
        publicUrl: _publicUrl(result['public_url']),
      );
    } on ApiException catch (error) {
      if (error.status != 404) rethrow;
      return (
        registration: AccountProtocol.registrationOpen,
        passwordReset: false,
        emailVerification: false,
        publicUrl: null,
      );
    }
  }

  /// Bestätigt die E-Mail-Adresse mit dem Code aus der E-Mail.
  Future<void> verifyEmail(String email, String code) =>
      _send('POST', 'email/verify', body: {'email': email, 'code': code});

  /// Schickt den Bestätigungscode noch einmal.
  Future<void> resendVerification(String email) =>
      _send('POST', 'email/resend', body: {'email': email});

  /// Schickt einen Code (und Link) zum Zurücksetzen des Passworts.
  Future<void> forgotPassword(String email) =>
      _send('POST', 'password/forgot', body: {'email': email});

  /// Neues Passwort mit Code (und [email]) oder mit dem [token] des Links.
  /// Ohne [email] fragt die App sie zum Link beim Server ab: Der Nachweis
  /// hängt an der Adresse.
  Future<void> resetPassword({
    String? email,
    String? code,
    String? token,
    required String password,
    String? otp,
  }) async {
    Future<void> send(Map<String, Object?> credentials, String? address) =>
        _send(
          'POST',
          'password/reset',
          body: {
            'email': ?address,
            'code': ?code,
            'token': ?token,
            AccountProtocol.fieldOtp: ?otp,
            ...credentials,
          },
        );
    String? address = email;
    if (address == null && token != null) {
      try {
        address =
            (await _send(
                  'POST',
                  'password/reset/email',
                  body: {'token': token},
                ))['email']
                as String?;
      } on ApiException catch (error) {
        // Server vor der Umstellung: weiter mit dem Passwort selbst.
        if (error.status != 404) rethrow;
      }
    }
    if (address == null) return send({'password': password}, null);
    final proof = await ServerApi.deriveSecret(address, password);
    await _orPassword(
      () => send(_proof(proof), address),
      () => send({'password': password}, email),
    );
  }

  /// Meldet dieses Gerät an; das Token läuft nicht ab, bis es widerrufen
  /// wird. Statt des Passworts geht nur der Nachweis an den Server
  /// ([secret], wenn schon abgeleitet).
  Future<String> login(
    String email,
    String password,
    String device, {
    AccountSecret? secret,
    String? otp,
  }) async {
    final proof = secret ?? await ServerApi.deriveSecret(email, password);
    Future<Map<String, Object?>> send(Map<String, Object?> credentials) =>
        _send(
          'POST',
          'login',
          body: {
            'email': email,
            ...credentials,
            'device': device,
            AccountProtocol.fieldOtp: ?otp,
          },
        );
    final result = await _orPassword(
      () => send(_proof(proof)),
      () => send({'password': password}),
    );
    return token = result['token']! as String;
  }

  /// Der Server will (noch) einen zweiten Faktor.
  static bool needsSecondFactor(ApiException error) => const {
    AccountProtocol.codeSecondFactorTotp,
    AccountProtocol.codeSecondFactorEmail,
    AccountProtocol.codeSecondFactorInvalid,
  }.contains(error.code);

  /// Zwei-Faktor-Anmeldung: `method` (`totp`, `email` oder `null`), übrige
  /// Wiederherstellungscodes und ob der Server Mails verschickt.
  Future<({String? method, int backupCodes, bool emailAvailable})>
  twoFactor() async {
    final result = await _send('GET', 'account/two-factor');
    return (
      method: result['method'] as String?,
      backupCodes: result['backup_codes'] as int? ?? 0,
      emailAvailable: result['email_available'] == true,
    );
  }

  /// Bereitet die Authenticator-App vor: Geheimnis und `otpauth://`-Link.
  Future<({String secret, String uri})> startTotp(
    String email,
    String password,
  ) async {
    final result = await _withPassword(
      'POST',
      'account/two-factor/totp',
      email,
      password,
    );
    return (secret: result['secret']! as String, uri: result['uri']! as String);
  }

  /// Schaltet die App mit ihrem ersten Code ein; liefert die
  /// Wiederherstellungscodes.
  Future<List<String>> confirmTotp(String code) async => _codes(
    await _send(
      'POST',
      'account/two-factor/confirm',
      body: {AccountProtocol.fieldOtp: code},
    ),
  );

  Future<List<String>> enableEmailTwoFactor(
    String email,
    String password,
  ) async => _codes(
    await _withPassword('POST', 'account/two-factor/email', email, password),
  );

  Future<List<String>> renewBackupCodes(String email, String password) async =>
      _codes(
        await _withPassword(
          'POST',
          'account/two-factor/backup-codes',
          email,
          password,
        ),
      );

  Future<void> disableTwoFactor(String email, String password) =>
      _withPassword('DELETE', 'account/two-factor', email, password);

  static List<String> _codes(Map<String, Object?> result) =>
      (result['backup_codes']! as List).cast<String>();

  /// Anfrage mit Passwort-Nachweis (bei älteren Servern dem Passwort).
  Future<Map<String, Object?>> _withPassword(
    String method,
    String path,
    String email,
    String password,
  ) async {
    final proof = await ServerApi.deriveSecret(email, password);
    return _orPassword(
      () => _send(method, path, body: {AccountProtocol.fieldAuth: proof.auth}),
      () => _send(method, path, body: {'password': password}),
    );
  }

  /// Weitere Sitzung dieses Geräts, etwa für einen zweiten Haushalt, ohne
  /// erneut das Passwort zu prüfen.
  Future<String> cloneSession() async =>
      (await _send('POST', 'devices/current/session'))['token']! as String;

  Future<void> logout() => _send('POST', 'logout');

  /// Passwort ändern. Der Server meldet dabei alle anderen Sitzungen des
  /// Kontos ab, auch die übrigen Verbindungen dieses Geräts.
  /// Der Kontoschlüssel folgt dem neuen Passwort.
  Future<void> changePassword(String email, String current, String next) async {
    final (old, neu) = (
      await ServerApi.deriveSecret(email, current),
      await ServerApi.deriveSecret(email, next),
    );
    await _orPassword(
      () => _send(
        'POST',
        'account/password',
        body: {'current_auth': old.auth, ..._proof(neu, 'new_auth')},
      ),
      () => _send(
        'POST',
        'account/password',
        body: {'current': current, 'new': next},
      ),
    );
  }

  /// Konto endgültig löschen.
  Future<void> deleteAccount(String email, String password) async {
    final proof = await ServerApi.deriveSecret(email, password);
    await _orPassword(
      () => _send(
        'DELETE',
        'account',
        body: {AccountProtocol.fieldAuth: proof.auth},
      ),
      () => _send('DELETE', 'account', body: {'password': password}),
    );
  }

  /// Alles, was der Server über das Konto speichert (Art. 15, 20 DSGVO),
  /// als lesbares JSON.
  Future<String> exportData() async =>
      const JsonEncoder.withIndent('  ')
          .convert(await _send('GET', 'account/export'));

  Future<List<Household>> households() async {
    final result = await _send('GET', 'households');
    return [
      for (final h in result['households']! as List)
        _household(h as Map<String, Object?>),
    ];
  }

  Future<Household> createHousehold(String name) async =>
      _household(await _send('POST', 'households', body: {'name': name}));

  /// Löst eine Einladung ein. `keyring` ist der mit dem
  /// Einladungsgeheimnis verschlüsselte Schlüsselbund (bei alten
  /// Einladungen `null`).
  Future<({Household household, String? keyring})> acceptInvitation(
    String token,
  ) async {
    final result = await _send(
      'POST',
      'invitations/accept',
      body: {'token': token},
    );
    return (
      household: _household(result),
      keyring: result['keyring'] as String?,
    );
  }

  /// Erstellt eine einmalige Einladung mit hinterlegtem, verschlüsseltem
  /// Schlüsselbund; liefert das Token.
  Future<String> createInvitation(
    String householdId,
    String keyring, {
    int? epoch,
  }) async {
    final result = await _send(
      'POST',
      'households/$householdId/invitations',
      body: {'keyring': keyring, 'epoch': ?epoch},
    );
    return result['token']! as String;
  }

  Future<void> setRole(String householdId, String accountId, String role) =>
      _send(
        'PATCH',
        'households/$householdId/members/$accountId',
        body: {'role': role},
      );

  /// Öffentlichen Geräteschlüssel dieses Geräts hinterlegen.
  Future<void> setDeviceKey(String publicKey) =>
      _send('PUT', 'devices/current/key', body: {'public_key': publicKey});

  Future<List<Device>> devices() async {
    final result = await _send('GET', 'devices');
    return [
      for (final d in result['devices']! as List)
        (
          id: (d as Map)['id'] as String,
          name: d['name'] as String? ?? 'Gerät',
          createdAt: DateTime.tryParse('${d['created_at']}'),
          lastSeenAt: DateTime.tryParse('${d['last_seen_at']}'),
          current: d['current'] == true,
          recovery: d['recovery'] == true,
        ),
    ];
  }

  Future<RecoveryInfo> recoveryInfo([
    KeyHolder holder = KeyHolder.recovery,
  ]) async {
    final result = await _send('GET', holder.path);
    return (
      publicKey: result['public_key'] as String?,
      createdAt: DateTime.tryParse('${result['created_at']}'),
      households: {
        for (final id in result['households'] as List? ?? const []) '$id',
      },
    );
  }

  /// Legt einen Wiederherstellungsschlüssel an; ein alter wird ungültig.
  Future<void> setRecoveryKey(String publicKey) =>
      _send('PUT', 'recovery', body: {'public_key': publicKey});

  Future<void> deleteRecoveryKey() => _send('DELETE', 'recovery');

  /// Ganzer Schlüsselbund und spätere Umschläge für den
  /// Wiederherstellungsschlüssel.
  Future<({KeyEnvelope? ring, List<KeyEnvelope> envelopes})> householdRecovery(
    String householdId, [
    KeyHolder holder = KeyHolder.recovery,
  ]) async {
    final result = await _send('GET', 'households/$householdId/${holder.path}');
    final ring = result['ring'];
    return (
      ring: ring is Map
          ? (epoch: ring['epoch'] as int, data: ring['data'] as String)
          : null,
      envelopes: [
        for (final e in result['envelopes']! as List)
          (epoch: (e as Map)['epoch'] as int, data: e['data'] as String),
      ],
    );
  }

  Future<void> putHouseholdRecovery(
    String householdId,
    int epoch,
    String data, [
    KeyHolder holder = KeyHolder.recovery,
  ]) => _send(
    'PUT',
    'households/$householdId/${holder.path}',
    body: {'epoch': epoch, 'data': data},
  );

  Future<void> revokeDevice(String id) => _send('DELETE', 'devices/$id');

  Future<List<HouseholdDevice>> householdDevices(String householdId) async {
    final result = await _send('GET', 'households/$householdId/devices');
    return [
      for (final d in result['devices']! as List)
        (
          deviceId: (d as Map)['device_id'] as String,
          publicKey: d['public_key'] as String?,
        ),
    ];
  }

  /// Neuen Haushaltsschlüssel (Epoche) für alle Geräte hinterlegen.
  Future<void> postKeys(
    String householdId,
    int epoch,
    Map<String, String> envelopes,
  ) => _send(
    'POST',
    'households/$householdId/keys',
    body: {
      'epoch': epoch,
      'envelopes': [
        for (final e in envelopes.entries)
          {'device_id': e.key, 'data': e.value},
      ],
    },
  );

  Future<List<KeyEnvelope>> fetchKeys(String householdId, int after) async {
    final result = await _send(
      'GET',
      'households/$householdId/keys',
      query: {'after': '$after'},
    );
    return [
      for (final e in result['envelopes']! as List)
        (epoch: (e as Map)['epoch'] as int, data: e['data'] as String),
    ];
  }

  Future<List<Member>> members(String householdId) async {
    final result = await _send('GET', 'households/$householdId/members');
    return [
      for (final m in result['members']! as List)
        (
          accountId: (m as Map)['account_id'] as String,
          email: m['email'] as String,
          role: m['role'] as String,
          me: m['me'] == true,
        ),
    ];
  }

  Future<void> removeMember(String householdId, String accountId) =>
      _send('DELETE', 'households/$householdId/members/$accountId');

  Future<SyncResponse> sync(String householdId, SyncRequest request) async =>
      SyncResponse.fromJson(
        await _send(
          'POST',
          'households/$householdId/sync',
          body: request.toJson(),
          timeout: const Duration(seconds: 60),
        ),
      );

  /// Wartet auf Änderungen nach [since] (Long-Polling); liefert den
  /// aktuellen Stand des Servers und die Zahl wartender Umschläge.
  Future<({int cursor, int inbox})> wait(String householdId, int since) async {
    final result = await _send(
      'GET',
      'households/$householdId/wait',
      query: {'since': '$since'},
      timeout: const Duration(seconds: SyncProtocol.waitSeconds + 15),
    );
    return (
      cursor: result['cursor']! as int,
      inbox: (result['inbox'] as int?) ?? 0,
    );
  }

  // Externe Apps (API-Keys, Briefkasten)

  Future<List<InboxEnvelope>> apiInbox(String householdId) async {
    final result = await _send('GET', 'households/$householdId/api-inbox');
    return [
      for (final item in result['items']! as List)
        (id: (item as Map)['id']! as String, data: item['data']! as String),
    ];
  }

  Future<void> ackApiItems(String householdId, List<String> ids) => _send(
    'POST',
    'households/$householdId/api-inbox/ack',
    body: {'ids': ids},
  );

  Future<void> reportApiStatus(
    String householdId,
    List<({String id, String status, DateTime at})> reports,
  ) => _send(
    'POST',
    'households/$householdId/api-status',
    body: {
      'items': [
        for (final r in reports)
          {
            'id': r.id,
            'status': r.status,
            'at': r.at.toUtc().toIso8601String(),
          },
      ],
    },
  );

  Future<List<ApiKeyInfo>> apiKeys(String householdId) async {
    final result = await _send('GET', 'households/$householdId/api-keys');
    return [
      for (final key in result['keys']! as List)
        ApiKeyInfo.fromJson((key as Map).cast<String, Object?>()),
    ];
  }

  /// Legt einen Key an; der Key selbst steht nur in dieser Antwort.
  Future<({ApiKeyInfo key, String token})> createApiKey(
    String householdId, {
    required String listId,
    required String name,
    required DateTime? expiresAt,
    required bool feedback,
    required int dailyLimit,
  }) async {
    final result = await _send(
      'POST',
      'households/$householdId/api-keys',
      body: {
        'list_id': listId,
        'name': name,
        'expires_at': expiresAt?.toUtc().toIso8601String(),
        'feedback': feedback,
        'daily_limit': dailyLimit,
      },
    );
    return (
      key: ApiKeyInfo.fromJson((result['key']! as Map).cast<String, Object?>()),
      token: result['token']! as String,
    );
  }

  Future<ApiKeyInfo> updateApiKey(
    String householdId,
    String keyId,
    Map<String, Object?> changes,
  ) async {
    final result = await _send(
      'PATCH',
      'households/$householdId/api-keys/$keyId',
      body: changes,
    );
    return ApiKeyInfo.fromJson((result['key']! as Map).cast<String, Object?>());
  }

  Future<void> deleteApiKey(String householdId, String keyId) =>
      _send('DELETE', 'households/$householdId/api-keys/$keyId');

  Future<List<ApiDayStats>> apiStats(String householdId, String keyId) async {
    final result = await _send(
      'GET',
      'households/$householdId/api-keys/$keyId/stats',
    );
    return [
      for (final day in result['days']! as List)
        (
          day: (day as Map)['day']! as String,
          added: day['added']! as int,
          bought: day['bought']! as int,
          deleted: day['deleted']! as int,
        ),
    ];
  }

  static Household _household(Map<String, Object?> json) => (
    id: json['id']! as String,
    name: json['name']! as String,
    role: json['role']! as String,
  );
}
