import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mein_einkauf_shared/mein_einkauf_shared.dart';
import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';

import 'accounts.dart';
import 'backup.dart';
import 'firewall.dart';
import 'limits.dart';
import 'markdown_lite.dart';
import 'mail.dart';
import 'setup_code.dart';

part 'account_routes.dart';
part 'admin_web.dart';
part 'api_routes.dart';
part 'legal.dart';
part 'web.dart';

/// Wann der Server `X-Forwarded-For` und `X-Forwarded-Host` glaubt.
enum ProxyTrust {
  /// Nie (Server direkt erreichbar).
  never,

  /// Immer (nur, wenn ausschließlich der eigene Proxy den Server erreicht).
  always,

  /// Nur, wenn die Anfrage direkt von diesem Rechner (localhost) oder aus
  /// einem Docker-Netz (172.16.0.0/12) kommt – dort sitzt der eigene
  /// Proxy. Clients im Heimnetz (192.168.x, 10.x) können die Kopfzeilen
  /// so nicht fälschen.
  auto;

  static ProxyTrust parse(String? value) => switch (value?.trim()) {
    '1' || 'true' || 'always' => always,
    '0' || 'false' || 'never' => never,
    _ => auto,
  };
}

class EinkaufServer {
  EinkaufServer(
    this.accounts,
    this.origins, {
    required this.registrationOpen,
    this.trustProxy = ProxyTrust.never,
    this.webRoot,
    this.waitTimeout = const Duration(seconds: SyncProtocol.waitSeconds),
    this.syncPageSize = SyncProtocol.maxChanges,
    int authAttemptsPerMinute = 20,
    this.mailer = const SmtpMailer(),
    this.backups,
    Firewall? firewall,
  }) : firewall = firewall ?? Firewall(),
       _limiter = RateLimiter(authAttemptsPerMinute);

  final Accounts accounts;

  /// Zusätzlich erlaubte Browser-Adressen (`EINKAUF_ORIGIN`). Die Adresse,
  /// unter der eine Anfrage ankommt, ist immer erlaubt (siehe [_sameOrigin]).
  final List<Uri> origins;

  /// Standard für die Registrierung, solange unter `/admin` nichts
  /// eingestellt ist (`EINKAUF_REGISTRATION`).
  final bool registrationOpen;

  /// Versand von E-Mails (Bestätigung, Passwort vergessen, Hinweise).
  final Mailer mailer;

  /// Sicherungen der Datenbank (Anzeige unter `/admin`).
  final Backups? backups;

  /// Sperrt Scanner (siehe [Firewall]); abschaltbar unter `/admin`.
  final Firewall firewall;

  /// Code für die Ersteinrichtung, solange es keinen Serveradmin gibt.
  final SetupCode setupCode = SetupCode();

  /// Gibt es keinen aktiven Serveradmin, läuft die Ersteinrichtung: Der
  /// Server erzeugt einen Setup-Code und schreibt ihn ins Log ([log],
  /// Standard: stdout). Beim Start und bei jedem Aufruf von `/admin`
  /// ohne Admin. Gibt es wieder einen Admin, verfällt der Code.
  void announceSetup({void Function(String line)? log}) {
    if (accounts.activeAdminCount > 0) {
      setupCode.clear();
      return;
    }
    final code = setupCode.ensure();
    if (code == null) return;
    (log ?? stdout.writeln)(
      '\nErsteinrichtung: Es gibt noch keinen Serveradmin.\n'
      '  Setup-Code: $code\n'
      '  Konto registrieren (App oder /app/), dann /admin öffnen, anmelden\n'
      '  und den Code eingeben. Der Code gilt bis zum nächsten Neustart.\n',
    );
  }

  /// Client-IP aus dem letzten Eintrag von `X-Forwarded-For` lesen und
  /// `X-Forwarded-Host` als Adresse der Anfrage nehmen – siehe [ProxyTrust].
  final ProxyTrust trustProxy;

  /// Kommt [request] über einen Proxy, dessen Kopfzeilen gelten?
  bool _viaTrustedProxy(Request request) => switch (trustProxy) {
    ProxyTrust.never => false,
    ProxyTrust.always => true,
    ProxyTrust.auto => _isProxyPeer(request),
  };

  static bool _isProxyPeer(Request request) {
    final info = request.context['shelf.io.connection_info'];
    if (info is! HttpConnectionInfo) return false;
    var address = info.remoteAddress;
    if (address.type == InternetAddressType.IPv6 &&
        address.address.toLowerCase().startsWith('::ffff:')) {
      address = InternetAddress(address.address.substring(7));
    }
    if (address.isLoopback) return true;
    final bytes = address.rawAddress;
    return address.type == InternetAddressType.IPv4 &&
        bytes[0] == 172 &&
        bytes[1] >= 16 &&
        bytes[1] <= 31;
  }

  /// Verzeichnis der Webversion (Flutter-Web-Build) oder `null`.
  final Directory? webRoot;
  final Duration waitTimeout;
  final int syncPageSize;

  final RateLimiter _limiter;
  final _confirmations = RateLimiter(5);
  final _creations = RateLimiter(30);
  final _externalFailures = RateLimiter(60);
  final _externalRequests = RateLimiter(120);
  final _hashing = Semaphore(2, const Duration(seconds: 10));
  final _waiters = <String, Set<Completer<void>>>{};
  final _waitingByAccount = <String, int>{};
  late final String? _webRootPath = webRoot?.resolveSymbolicLinksSync();

  /// Für jede Antwort, sofern sie nichts Eigenes setzt.
  static const _securityHeaders = {
    'x-content-type-options': 'nosniff',
    // Nicht `no-referrer`: Dann schicken Browser bei Formularen
    // `Origin: null`, und der CSRF-Schutz ([_sameOrigin]) lehnt die
    // eigene Anmeldung ab. `same-origin` gibt an fremde Seiten nichts weiter.
    'referrer-policy': 'same-origin',
    'cross-origin-opener-policy': 'same-origin',
    'cross-origin-resource-policy': 'same-origin',
    'permissions-policy':
        'camera=(), microphone=(), geolocation=(), payment=(), usb=()',
  };

  Future<Response> handle(Request request) async {
    final ip = _clientIp(request);
    final guard = !accounts.flag('firewall_off');
    final banned = guard && firewall.isBanned(ip);
    final response = banned
        ? _error(
            403,
            'Diese Adresse ist vorübergehend gesperrt. Bitte später erneut '
            'versuchen.',
          )
        : await _handle(request);
    if (guard && !banned) {
      final ban = firewall.observe(ip, request.url.path, response.statusCode);
      if (ban != null) {
        accounts.logSecurityEvent(
          'firewall',
          '$ip für ${firewall.banDuration.inMinutes} Minuten gesperrt: '
              '${ban.reason.label}',
        );
      }
    }
    return response.change(
      headers: {
        for (final entry in _securityHeaders.entries)
          if (!response.headers.containsKey(entry.key)) entry.key: entry.value,
      },
    );
  }

  Future<Response> _handle(Request request) async {
    try {
      final path = request.url.path;
      if (request.method == 'GET' && path == 'health') {
        return _json(200, {'status': 'ok'});
      }
      if (path.startsWith('api/ext/')) return await _ext(request);
      return path.startsWith('api/')
          ? await _api(request)
          : await _web(request, path);
    } on SessionExpired {
      return _error(401, 'Anmeldung abgelaufen.');
    } on TimeoutException {
      return _error(408, 'Zeitlimit für Anfrage überschritten.');
    } on _PayloadTooLarge {
      return _error(413, 'Anfrage zu groß.');
    } on FormatException {
      return _error(400, 'Ungültige Eingabe.');
    }
  }

  // REST-API

  Future<Response> _api(Request request) async {
    final segments = request.url.pathSegments;
    if (segments.length < 3 || segments[1] != 'v1') {
      return _error(404, 'Unbekannter Endpunkt.');
    }
    final route = segments.sublist(2);
    final method = request.method;
    if (method == 'POST' &&
        route.length == 1 &&
        (route.first == 'login' || route.first == 'register')) {
      return _apiAuthenticate(request, route.first == 'register');
    }
    if (const {'server-info', 'email', 'password'}.contains(route.first)) {
      return _accountRoute(request, route);
    }
    final auth = request.headers['authorization'];
    final token = auth != null && auth.startsWith('Bearer ')
        ? auth.substring(7)
        : null;
    final account = await accounts.account(token);
    if (account == null) return _error(401, 'Anmeldung erforderlich.');
    final me = account['id'] as String;
    final session = account['session_id'] as String;
    if (method == 'POST' &&
        (switch (route) {
          ['devices', 'current', 'session'] ||
          ['households'] ||
          ['households', _, 'invitations' || 'api-keys'] => true,
          _ => false,
        }) &&
        !_creations.allow(me))
      return _tooMany();
    switch ((method, route)) {
      case ('POST', ['logout']):
        await accounts.logout(token!);
        return Response(204);
      case ('GET', ['me']):
        return _json(200, {
          'id': me,
          'email': account['email'],
          'created_at': _iso(account['created_at']),
        });
      case ('GET', ['account', 'export']):
        // Auskunft (Art. 15, 20 DSGVO) für die App.
        return _json(200, _exportData(account));
      case ('GET', ['devices']):
        return _json(200, {
          'devices': [
            for (final device in accounts.devices(me))
              {
                'id': device['id'],
                'name': device['device_name'],
                'created_at': _iso(device['created_at']),
                'last_seen_at': _iso(device['last_seen_at']),
                'current': device['id'] == account['session_id'],
                'recovery': device['recovery'] == recoveryKind,
              },
          ],
        });
      case ('PUT', ['devices', 'current', 'key']):
        if (account['device_name'] == null) {
          return _error(400, 'Nur Geräte können einen Schlüssel hinterlegen.');
        }
        final key = (await _jsonInput(request))['public_key'];
        if (key is! String ||
            key.length > 64 ||
            !DeviceKeyPair.isValidPublicKey(key)) {
          return _error(400, 'Ungültiger öffentlicher Schlüssel.');
        }
        final stored = accounts.inSession(
          session,
          () => accounts.setPublicKey(session, key),
        );
        return stored
            ? Response(204)
            : _error(409, 'Geräteschlüssel geändert. Bitte neu anmelden.');
      case ('GET', ['recovery']):
        final key = accounts.recoveryKey(me);
        return _json(200, {
          'device_id': key?['id'],
          'public_key': key?['public_key'],
          'created_at': key == null ? null : _iso(key['created_at']),
          'households': key == null
              ? const []
              : accounts.recoveryHouseholds(me),
        });
      case ('PUT', ['recovery']):
        if (account['device_name'] == null) {
          return _error(
            400,
            'Nur Geräte können einen Wiederherstellungsschlüssel anlegen.',
          );
        }
        final key = (await _jsonInput(request))['public_key'];
        if (key is! String ||
            key.length > 64 ||
            !DeviceKeyPair.isValidPublicKey(key)) {
          return _error(400, 'Ungültiger öffentlicher Schlüssel.');
        }
        final id = accounts.inSession(
          session,
          () => accounts.setRecoveryKey(me, key),
        );
        return _json(200, {'device_id': id});
      case ('DELETE', ['recovery']):
        return accounts.inSession(session, () => accounts.deleteRecoveryKey(me))
            ? Response(204)
            : _error(404, 'Kein Wiederherstellungsschlüssel angelegt.');
      case ('DELETE', ['devices', final id]):
        return accounts.revokeDevice(me, id)
            ? Response(204)
            : _error(404, 'Gerät nicht gefunden.');
      case ('POST', ['devices', 'current', 'session']):
        // Zweiter Haushalt auf diesem Gerät, ohne erneut das Passwort.
        final cloned = accounts.inSession(
          session,
          () => accounts.cloneSession(session),
        );
        if (cloned == null) {
          return _error(400, 'Nur Geräte können eine Sitzung hinzufügen.');
        }
        return _json(200, {'token': cloned});
      case ('GET', ['account', 'two-factor']):
        return _json(200, {
          'method': accounts.twoFactor(me)?.name,
          'backup_codes': accounts.backupCodesLeft(me),
          'email_available': smtpSettings != null,
        });
      case ('POST', ['account', 'two-factor', final action]):
        final input = await _jsonInput(request);
        if (action == 'confirm') {
          if (!_confirmations.allow(me)) return _tooMany();
          final code = input[AccountProtocol.fieldOtp];
          final codes = code is String && code.length <= 32
              ? accounts.inSession(
                  session,
                  () => accounts.confirmTotp(me, session, code.trim()),
                )
              : null;
          if (codes == null) {
            return _error(
              400,
              'Der Code stimmt nicht. Prüfe die Uhrzeit des Handys und '
              'versuche es mit dem nächsten Code.',
              code: AccountProtocol.codeSecondFactorInvalid,
            );
          }
          _twoFactorNotice(account['email'] as String, 'eingeschaltet');
          return _json(200, {'backup_codes': codes});
        }
        if (!const {'totp', 'email', 'backup-codes'}.contains(action)) {
          return _error(404, 'Unbekannter Endpunkt.');
        }
        final proof = _secret(input);
        if (proof == null) return _error(400, 'Passwort fehlt.');
        final check = await _guarded(
          request,
          () => accounts.verifySecret(me, proof),
        );
        switch (check) {
          case null:
            return _tooMany();
          case SecretCheck.upgrade:
            return _upgrade();
          case SecretCheck.invalid:
            return _error(403, 'Das Passwort ist falsch.');
          case SecretCheck.ok:
        }
        switch (action) {
          case 'totp':
            final secret = accounts.inSession(
              session,
              () => accounts.startTotp(me, session),
            );
            final issuer = publicUrl?.host ?? 'meinEinkauf';
            return _json(200, {
              'secret': secret,
              'uri':
                  '${TwoFactor.otpauthUri(secret, account['email'] as String, 'meinEinkauf ($issuer)')}',
            });
          case 'email':
            if (smtpSettings == null) return _AccountRoutes._mailUnavailable();
            final codes = accounts.inSession(
              session,
              () => accounts.enableEmailTwoFactor(me),
            );
            _twoFactorNotice(account['email'] as String, 'eingeschaltet');
            return _json(200, {'backup_codes': codes});
          default:
            final codes = accounts.inSession(
              session,
              () => accounts.renewBackupCodes(me),
            );
            if (codes == null) {
              return _error(404, 'Die Zwei-Faktor-Anmeldung ist aus.');
            }
            return _json(200, {'backup_codes': codes});
        }
      case ('DELETE', ['account', 'two-factor']):
        final proof = _secret(await _jsonInput(request));
        if (proof == null) return _error(400, 'Passwort fehlt.');
        final check = await _guarded(
          request,
          () => accounts.verifySecret(me, proof),
        );
        switch (check) {
          case null:
            return _tooMany();
          case SecretCheck.upgrade:
            return _upgrade();
          case SecretCheck.invalid:
            return _error(403, 'Das Passwort ist falsch.');
          case SecretCheck.ok:
        }
        accounts.inSession(session, () => accounts.disableTwoFactor(me));
        _twoFactorNotice(account['email'] as String, 'ausgeschaltet');
        return Response(204);
      case ('GET', ['account-key']):
        final key = accounts.recoveryKey(me, accountKeyKind);
        return _json(200, {
          'public_key': key?['public_key'],
          'households': key == null
              ? const []
              : accounts.recoveryHouseholds(me, accountKeyKind),
        });
      case ('POST', ['account', 'password']):
        final input = await _jsonInput(request);
        final current = _secret(
          input,
          password: 'current',
          auth: 'current_auth',
        );
        final next = _secret(
          input,
          password: 'new',
          auth: 'new_auth',
          register: true,
        );
        if (current == null) return _error(400, 'Aktuelles Passwort fehlt.');
        if (next == null) {
          return _error(
            400,
            'Das neue Passwort muss 12 bis 128 Zeichen lang sein.',
          );
        }
        final changed = await _guarded(
          request,
          () => accounts.changePassword(
            me,
            account['session_id'] as String,
            current,
            next,
          ),
        );
        return switch (changed) {
          null => _tooMany(),
          SecretCheck.ok => Response(204),
          SecretCheck.upgrade => _upgrade(),
          SecretCheck.invalid => _error(
            403,
            'Das aktuelle Passwort ist falsch.',
          ),
        };
      case ('DELETE', ['account']):
        final secret = _secret(await _jsonInput(request));
        if (secret == null) return _error(400, 'Passwort fehlt.');
        final valid = await _guarded(
          request,
          () => accounts.deleteWithPassword(me, session, secret),
        );
        return switch (valid) {
          null => _tooMany(),
          SecretCheck.ok => Response(204),
          SecretCheck.upgrade => _upgrade(),
          SecretCheck.invalid => _error(403, 'Das Passwort ist falsch.'),
        };
      case ('GET', ['households']):
        return _json(200, {
          'households': [
            for (final row in accounts.households(me)) Map.of(row),
          ],
        });
      case ('POST', ['households']):
        final name = _householdName((await _jsonInput(request))['name']);
        if (name == null) return _nameError();
        return _json(
          201,
          accounts.inSession(session, () => accounts.createHousehold(me, name)),
        );
      case ('POST', ['invitations', 'accept']):
        final token = (await _jsonInput(request))['token'];
        final household = token is String
            ? accounts.inSession(
                session,
                () => accounts.acceptInvitation(token, me),
              )
            : null;
        return household == null
            ? _error(404, 'Einladung ungültig oder abgelaufen.')
            : _json(200, household);
      case (_, ['households', final id, ...final rest]):
        return _household(request, account, id, rest);
      default:
        return _error(404, 'Unbekannter Endpunkt.');
    }
  }

  Future<Response> _household(
    Request request,
    Row account,
    String id,
    List<String> route,
  ) async {
    final me = account['id'] as String;
    final session = account['session_id'] as String;
    if (accounts.role(id, me) == null)
      return _error(404, 'Haushalt nicht gefunden.');
    if (request.method == 'GET' && route.length == 1 && route.first == 'wait') {
      final since = int.tryParse(request.url.queryParameters['since'] ?? '');
      if (since == null || since < 0) {
        return _error(400, 'Parameter since fehlt oder ist ungültig.');
      }
      if ((_waitingByAccount[me] ?? 0) >= 32) return _tooMany();
      final cursor = await _wait(id, since, session, me);
      return accounts.inSession(
        session,
        () => cursor == null || accounts.role(id, me) == null
            ? _error(404, 'Haushalt nicht gefunden.')
            : _json(200, {
                'cursor': cursor,
                'inbox': accounts.apiInboxCount(id, session),
              }),
      );
    }
    final limit = switch ((request.method, route)) {
      ('POST', ['keys']) => 1024 * 1024,
      ('POST', ['invitations']) ||
      ('PUT', ['recovery']) ||
      ('PUT', ['account-key']) => 32768,
      ('POST', ['sync']) => SyncProtocol.maxBodyBytes,
      ('POST', ['api-keys']) ||
      ('PATCH', ['api-keys', _]) ||
      ('POST', ['api-inbox', 'ack']) ||
      ('POST', ['api-status']) => 65536,
      ('PATCH', []) || ('PATCH', ['members', _]) => 8192,
      _ => null,
    };
    final body = limit == null
        ? const <String, Object?>{}
        : await _jsonInput(request, limit: limit);
    return accounts.inSession(
      session,
      () => _dispatchHousehold(request, account, id, route, body),
    );
  }

  /// Synchron innerhalb der autorisierten Datenbanktransaktion ausführen.
  Response _dispatchHousehold(
    Request request,
    Row account,
    String id,
    List<String> route,
    Map<String, Object?> body,
  ) {
    final me = account['id'] as String;
    final role = accounts.role(id, me);
    if (role == null) return _error(404, 'Haushalt nicht gefunden.');
    switch ((request.method, route)) {
      case (_, [final first, ...]) when first.startsWith('api-'):
        return _apiHousehold(request, account, id, role, route, body);
      case ('PATCH', []):
        if (role != 'owner') {
          return _error(403, 'Nur Verwalter können den Haushalt umbenennen.');
        }
        final name = _householdName(body['name']);
        if (name == null) return _nameError();
        accounts.renameHousehold(id, name);
        return _json(200, {'id': id, 'name': name, 'role': role});
      case ('GET', ['members']):
        return _json(200, {
          'members': [
            for (final member in accounts.members(id))
              {
                'account_id': member['account_id'],
                'email': member['email'],
                'role': member['role'],
                'me': member['account_id'] == me,
              },
          ],
        });
      case ('PATCH', ['members', final target]):
        if (role != 'owner') {
          return _error(403, 'Nur Verwalter können Rollen ändern.');
        }
        final next = body['role'];
        if (next != 'owner' && next != 'member') {
          return _error(400, 'Rolle muss owner oder member sein.');
        }
        return switch (accounts.setRole(id, target, next as String)) {
          RoleStatus.notMember => _error(404, 'Mitglied nicht gefunden.'),
          RoleStatus.lastOwner => _lastOwner(leaving: false),
          RoleStatus.changed => _json(200, {
            'account_id': target,
            'email': accounts
                .members(id)
                .firstWhere((m) => m['account_id'] == target)['email'],
            'role': next,
            'me': target == me,
          }),
        };
      case ('DELETE', ['members', final target]):
        if (target != me && role != 'owner') {
          return _error(403, 'Nur Verwalter können Mitglieder entfernen.');
        }
        return switch (accounts.removeMember(id, target)) {
          RemoveStatus.notMember => _error(404, 'Mitglied nicht gefunden.'),
          RemoveStatus.lastOwner => _lastOwner(),
          _ => Response(204),
        };
      case ('GET', ['devices']):
        return _json(200, {
          'devices': [
            for (final device in accounts.householdDevices(id))
              {
                ...Map.of(device),
                'recovery': device['recovery'] == recoveryKind,
                'account_key': device['recovery'] == accountKeyKind,
              },
          ],
        });
      case ('POST', ['keys']):
        final input = body;
        final epoch = input['epoch'];
        final list = input['envelopes'];
        if (epoch is! int ||
            list is! List ||
            list.isEmpty ||
            list.length > 200) {
          return _error(400, 'epoch und 1 bis 200 Umschläge erforderlich.');
        }
        final envelopes = <String, String>{};
        for (final entry in list) {
          final device = entry is Map ? entry['device_id'] : null;
          final data = entry is Map ? entry['data'] : null;
          if (device is! String ||
              !_isBase64Url(data, 4096) ||
              envelopes.containsKey(device)) {
            return _error(400, 'Ungültiger Umschlag.');
          }
          envelopes[device] = data as String;
        }
        return switch (accounts.storeKeys(id, epoch, envelopes)) {
          KeyStatus.epochConflict => _json(409, {
            'error': 'Die Schlüsselepoche passt nicht zum aktuellen Stand.',
            'code': SyncProtocol.codeEpochConflict,
          }),
          KeyStatus.missingDevice => _error(
            409,
            'Geräteliste geändert. Bitte erneut synchronisieren.',
          ),
          KeyStatus.unknownDevice => _error(
            400,
            'Unbekanntes Gerät in den Umschlägen.',
          ),
          KeyStatus.stored => Response(204),
        };
      case ('GET', ['keys']):
        final after = int.tryParse(request.url.queryParameters['after'] ?? '0');
        if (after == null || after < 0) {
          return _error(400, 'Parameter after ist ungültig.');
        }
        return _json(200, {
          'envelopes': [
            for (final row in accounts.keyEnvelopes(
              id,
              account['session_id'] as String,
              after,
            ))
              Map.of(row),
          ],
        });
      case ('GET', [final path && ('recovery' || 'account-key')]):
        final found = accounts.recoveryEnvelopes(
          id,
          account['id'] as String,
          path == 'recovery' ? recoveryKind : accountKeyKind,
        );
        if (found == null) {
          return _error(
            404,
            path == 'recovery'
                ? 'Kein Wiederherstellungsschlüssel angelegt.'
                : 'Kein Kontoschlüssel angelegt.',
          );
        }
        return _json(200, {
          'ring': found.ring == null ? null : Map.of(found.ring!),
          'envelopes': [for (final row in found.envelopes) Map.of(row)],
        });
      case ('PUT', [final path && ('recovery' || 'account-key')]):
        final epoch = body['epoch'];
        final data = body['data'];
        if (epoch is! int || !_isBase64Url(data, 16384)) {
          return _error(400, 'epoch und data erforderlich.');
        }
        return switch (accounts.storeRecoveryRing(
          id,
          account['id'] as String,
          epoch,
          data as String,
          path == 'recovery' ? recoveryKind : accountKeyKind,
        )) {
          RecoveryStatus.noKey => _error(
            404,
            path == 'recovery'
                ? 'Kein Wiederherstellungsschlüssel angelegt.'
                : 'Kein Kontoschlüssel angelegt.',
          ),
          RecoveryStatus.epochConflict => _json(409, {
            'error': 'Die Schlüsselepoche passt nicht zum aktuellen Stand.',
            'code': SyncProtocol.codeEpochConflict,
          }),
          RecoveryStatus.stored => Response(204),
        };
      case ('POST', ['invitations']):
        final keyring = body['keyring'];
        final epoch = body['epoch'];
        if (epoch != null && epoch is! int)
          return _error(400, 'Ungültige Schlüsselepoche.');
        if (!_isBase64Url(keyring, 16384)) {
          return _error(400, 'Schlüsselbund fehlt oder ist ungültig.');
        }
        final invitation = accounts.createInvitation(
          id,
          me,
          keyring as String,
          epoch as int?,
        );
        if (invitation == null)
          return _error(
            409,
            'Bitte erst den Schlüsselwechsel synchronisieren.',
          );
        return _json(201, {
          'token': invitation.token,
          'expires_at': invitation.expiresAt.toIso8601String(),
        });
      case ('POST', ['sync']):
        final input = SyncRequest.fromJson(body);
        final result = accounts.sync(id, input, pageSize: syncPageSize);
        switch (result.status) {
          case SyncStatus.futureTimestamp:
            return _json(422, {
              'error':
                  'Änderungszeit liegt zu weit in der Zukunft. Bitte die Geräteuhr prüfen.',
              'code': SyncProtocol.codeClockAhead,
            });
          case SyncStatus.cursorAhead:
            return _json(409, {
              'error':
                  'Der Server kennt diesen Stand nicht. Bitte neu synchronisieren.',
              'code': SyncProtocol.codeCursorAhead,
            });
          case SyncStatus.resyncRequired:
            return _json(409, {
              'error':
                  'Der Haushalt wurde aufgeräumt. Bitte vollständig neu '
                  'synchronisieren.',
              'code': SyncProtocol.codeResyncRequired,
            });
          case SyncStatus.ok:
            if (result.changed) _notify(id);
            return _json(200, result.response!.toJson());
        }
      default:
        return _error(404, 'Unbekannter Endpunkt.');
    }
  }

  /// Long-Polling: antwortet sofort, wenn sich die seq von [since]
  /// unterscheidet, sonst nach einer Änderung oder [waitTimeout].
  Future<int?> _wait(
    String householdId,
    int since,
    String session,
    String accountId,
  ) async {
    final seq = accounts.householdSeq(householdId);
    if (seq == null ||
        seq != since ||
        accounts.apiInboxCount(householdId, session) > 0) {
      return seq;
    }
    final waiting = _waiters.putIfAbsent(householdId, () => {});
    final signal = Completer<void>();
    waiting.add(signal);
    _waitingByAccount.update(accountId, (n) => n + 1, ifAbsent: () => 1);
    try {
      await signal.future.timeout(waitTimeout);
    } on TimeoutException {
      // Keine Änderung: aktuelle seq melden.
    } finally {
      if (_waitingByAccount.update(accountId, (n) => n - 1) == 0) {
        _waitingByAccount.remove(accountId);
      }
      waiting.remove(signal);
      if (waiting.isEmpty && identical(_waiters[householdId], waiting)) {
        _waiters.remove(householdId);
      }
    }
    return accounts.householdSeq(householdId);
  }

  void _notify(String householdId) {
    final waiting = _waiters.remove(householdId);
    if (waiting == null) return;
    for (final signal in waiting) {
      signal.complete();
    }
  }

  Future<Response> _apiAuthenticate(Request request, bool register) async {
    final input = await _jsonInput(request);
    final device = input['device'];
    String? deviceName;
    if (!register && device != null) {
      deviceName = device is String ? device.trim() : '';
      if (deviceName.isEmpty ||
          deviceName.length > 80 ||
          !AccountProtocol.isSingleLine(deviceName)) {
        return _error(400, 'Der Gerätename muss 1 bis 80 Zeichen lang sein.');
      }
    }
    final result = await _authenticate(
      request,
      input,
      register,
      device: deviceName,
    );
    if (result.status != 200) {
      return _error(result.status, result.message, code: result.code);
    }
    if (register) {
      return _json(201, {'registered': true, 'verify': result.verify});
    }
    return _json(200, {
      'token': result.token,
      if (deviceName != null) 'device_id': result.sessionId,
      'expires_in': deviceName == null
          ? Accounts.sessionLifetime.inSeconds
          : null,
    });
  }

  static _AuthResult _fail(int status, String message, [String? code]) => (
    status: status,
    message: message,
    code: code,
    token: null,
    sessionId: null,
    verify: false,
  );

  Future<_AuthResult> _authenticate(
    Request request,
    Map<String, Object?> input,
    bool register, {
    String? device,
  }) async {
    final address = input['email'];
    final secret = _secret(input, register: register);
    final email = address is String ? Accounts.normalizeEmail(address) : '';
    // Auch ungültige Anmeldedaten und Registrierungsversuche zählen.
    // Pro Anfrage nur einmal abbuchen, auch bei Einladung oder Code.
    final ip = _clientIp(request);
    if (!_limiter.allow(ip)) return _limitResult;
    final gate = register ? _registrationGate(input) : null;
    if (gate?.error case final error?) return error;
    if (!AccountProtocol.isEmail(email) || secret == null) {
      return _fail(
        400,
        'Gib eine gültige E-Mail-Adresse und ein Passwort mit 12 bis 128 '
        'Zeichen ein.',
      );
    }
    if (register) {
      // Bestätigung nur, wenn auch Mails rausgehen können.
      final verify = accounts.flag('verify_email') && smtpSettings != null;
      final bool? created;
      try {
        created = await _withHashing(
          () => accounts.register(
            email,
            secret,
            verified: !verify,
            invitation: gate?.invitation,
          ),
        );
      } on InvitationExpired {
        return _fail(
          403,
          'Einladung ungültig oder abgelaufen.',
          AccountProtocol.codeRegistrationRestricted,
        );
      }
      if (created == null) return _limitResult;
      if (!created) {
        return _fail(
          409,
          'Für diese E-Mail-Adresse existiert bereits ein Konto.',
        );
      }
      _afterRegistration(email, verify);
      return (
        status: 200,
        message: '',
        code: null,
        token: null,
        sessionId: null,
        verify: verify,
      );
    }
    // Anmeldesperre vor dem teuren Passwort-Hash prüfen.
    final locked = accounts.loginLockedUntil(email, ip);
    if (locked != null) return _lockedResult(locked);
    final otp = input[AccountProtocol.fieldOtp];
    if (otp != null && (otp is! String || otp.length > 32)) {
      return _fail(400, 'Ungültiges Codeformat.');
    }
    // Eine Sperre kann auch während des Wartens auf Argon2 beginnen.
    if (!await _hashing.acquire()) return _limitResult;
    final LoginResult login;
    try {
      final pendingLock = accounts.loginLockedUntil(email, ip);
      if (pendingLock != null) return _lockedResult(pendingLock);
      login = await accounts.login(
        email,
        secret,
        device: device,
        otp: otp as String?,
      );
    } finally {
      _hashing.release();
    }
    switch (login.status) {
      case LoginStatus.invalid || LoginStatus.secondFactorInvalid:
        // Auch für unbekannte Adressen: Die Antwort verrät nicht, ob es
        // das Konto gibt. Falsche Codes zählen wie falsche Passwörter.
        if (accounts.recordLoginFailure(email, ip)) _lockNotice(email);
      case LoginStatus.secondFactor:
        final code = login.mailCode;
        if (code != null) _sendLoginCode(email, code);
      case LoginStatus.ok:
        accounts.clearLoginFailures(email, ip: ip);
        _newDeviceNotice(email, device ?? 'Browser');
      default:
    }
    return switch (login.status) {
      LoginStatus.ok => (
        status: 200,
        message: '',
        code: null,
        token: login.token,
        sessionId: login.sessionId,
        verify: false,
      ),
      LoginStatus.disabled => _fail(403, 'Dieses Konto ist gesperrt.'),
      LoginStatus.upgrade => _fail(409, _upgradeMessage, _upgradeCode),
      LoginStatus.unverified => _fail(
        403,
        'Bitte bestätige zuerst deine E-Mail-Adresse mit dem Code aus der '
        'E-Mail.',
        AccountProtocol.codeEmailUnverified,
      ),
      LoginStatus.invalid => _fail(
        401,
        'E-Mail-Adresse oder Passwort ist falsch.',
      ),
      LoginStatus.secondFactor =>
        login.method == TwoFactorMethod.email
            ? _fail(
                401,
                'Wir haben dir einen Code per E-Mail geschickt. Gib ihn ein, '
                'um die Anmeldung abzuschließen.',
                AccountProtocol.codeSecondFactorEmail,
              )
            : _fail(
                401,
                'Gib den Code aus deiner Authenticator-App ein.',
                AccountProtocol.codeSecondFactorTotp,
              ),
      LoginStatus.secondFactorInvalid => _fail(
        401,
        'Der Code stimmt nicht.',
        AccountProtocol.codeSecondFactorInvalid,
      ),
    };
  }

  static const _limitMessage =
      'Zu viele Anfragen. Bitte versuche es später erneut.';
  static const _AuthResult _limitResult = (
    status: 429,
    message: _limitMessage,
    code: null,
    token: null,
    sessionId: null,
    verify: false,
  );

  static Response _tooMany() =>
      _error(429, _limitMessage).change(headers: {'retry-after': '60'});

  static _AuthResult _lockedResult(DateTime until) {
    final minutes = (until.difference(DateTime.now()).inSeconds / 60)
        .ceil()
        .clamp(1, 24 * 60);
    return _fail(
      429,
      'Zu viele falsche Passwörter. Die Anmeldung ist für '
      '${minutes == 1 ? 'eine Minute' : '$minutes Minuten'} gesperrt. Mit '
      '„Passwort vergessen“ geht es sofort weiter.',
      AccountProtocol.codeLoginLocked,
    );
  }

  /// Limit pro Client-IP und höchstens zwei parallele Argon2-Berechnungen;
  /// `null` bedeutet 429.
  Future<T?> _guarded<T extends Object>(
    Request request,
    Future<T> Function() task,
  ) async {
    if (!_limiter.allow(_clientIp(request))) return null;
    return _withHashing(task);
  }

  Future<T?> _withHashing<T extends Object>(Future<T> Function() task) async {
    if (!await _hashing.acquire()) return null;
    try {
      return await task();
    } finally {
      _hashing.release();
    }
  }

  String _clientIp(Request request) {
    if (_viaTrustedProxy(request)) {
      final forwarded = request.headers['x-forwarded-for']?.split(',').last;
      final value = forwarded?.trim();
      if (value != null && value.length <= 45 && !value.contains('%')) {
        final parsed = InternetAddress.tryParse(value);
        if (parsed != null) return _canonicalIp(parsed);
      }
    }
    final info = request.context['shelf.io.connection_info'];
    return info is HttpConnectionInfo
        ? _canonicalIp(info.remoteAddress)
        : 'lokal';
  }

  // IPv4 und IPv4-mapped IPv6 sowie gleichwertige IPv6-Schreibweisen
  // müssen für Sperren und Limits denselben Schlüssel ergeben.
  static String _canonicalIp(InternetAddress address) {
    final bytes = address.rawAddress;
    if (bytes.length == 16 &&
        bytes.take(10).every((b) => b == 0) &&
        bytes[10] == 255 &&
        bytes[11] == 255) {
      return InternetAddress.fromRawAddress(bytes.sublist(12)).address;
    }
    return InternetAddress.fromRawAddress(bytes).address;
  }

  static const _upgradeMessage =
      'Bitte einmal mit dem Passwort anmelden, um das Konto umzustellen.';
  static const _upgradeCode = AccountProtocol.codePasswordUpgrade;

  static Response _upgrade() =>
      _error(409, _upgradeMessage, code: _upgradeCode);

  /// Passwortnachweis aus der Anfrage: der Anmeldenachweis der App
  /// (Feld [auth], dazu `account_key`) oder das Passwort selbst (Feld
  /// [password]; mit [register] mindestens 12 Zeichen). `null`, wenn
  /// keins von beiden passt.
  static Secret? _secret(
    Map<String, Object?> input, {
    String password = 'password',
    String auth = AccountProtocol.fieldAuth,
    bool register = false,
  }) {
    final proof = input[auth];
    if (proof != null) {
      final key = input[AccountProtocol.fieldAccountKey];
      if (!AccountSecret.isValidAuth(proof) ||
          (key != null &&
              (key is! String ||
                  key.length > 64 ||
                  !DeviceKeyPair.isValidPublicKey(key)))) {
        return null;
      }
      return Secret.auth(proof as String, accountKey: key as String?);
    }
    final plain = input[password];
    if (plain is! String || plain.isEmpty || plain.length > 128) return null;
    if (register && !_validPassword(plain)) return null;
    return Secret.password(plain);
  }

  static bool _validPassword(Object? password) =>
      password is String &&
      password.length <= 128 &&
      password.runes.length >= 12;

  static String? _householdName(Object? name) {
    if (name is! String) return null;
    final trimmed = name.trim();
    return trimmed.isEmpty ||
            trimmed.length > 120 ||
            !AccountProtocol.isSingleLine(trimmed)
        ? null
        : trimmed;
  }

  static Response _lastOwner({bool leaving = true}) => _json(409, {
    'error': leaving
        ? 'Der Haushalt braucht mindestens einen Verwalter. Als einziger '
              'Verwalter kannst du ihn erst verlassen, wenn keine anderen '
              'Mitglieder mehr dabei sind.'
        : 'Der Haushalt braucht mindestens einen Verwalter.',
    'code': SyncProtocol.codeLastOwner,
  });

  static final _base64Url = RegExp(r'^[A-Za-z0-9_-]+$');

  static bool _isBase64Url(Object? value, int maxLength) =>
      value is String &&
      value.isNotEmpty &&
      value.length <= maxLength &&
      _base64Url.hasMatch(value);

  static Response _nameError() =>
      _error(400, 'Haushaltsname muss 1 bis 120 Zeichen lang sein.');

  static String? _iso(Object? millis) => millis is int
      ? DateTime.fromMillisecondsSinceEpoch(
          millis,
          isUtc: true,
        ).toIso8601String()
      : null;

  // Hilfsfunktionen

  static Future<Map<String, Object?>> _jsonInput(
    Request request, {
    int limit = 8192,
  }) async {
    if (_mediaType(request) != 'application/json') {
      throw const FormatException();
    }
    final value = jsonDecode(await _body(request, limit: limit));
    if (value is! Map<String, Object?>) throw const FormatException();
    return value;
  }

  static String? _mediaType(Request request) =>
      request.headers['content-type']?.split(';').first.trim().toLowerCase();

  static Future<String> _body(Request request, {int limit = 8192}) async {
    if ((request.contentLength ?? 0) > limit) throw const _PayloadTooLarge();
    final bytes = BytesBuilder(copy: false);
    final timeout = Duration(seconds: limit > 8192 ? 60 : 10);
    // Gesamtfrist statt eines bei jedem Datenpaket neu startenden Timers.
    final clock = Stopwatch()..start();
    final stream = StreamIterator(request.read());
    try {
      while (await stream.moveNext().timeout(timeout - clock.elapsed)) {
        if (clock.elapsed >= timeout) throw TimeoutException('Anfrage');
        final chunk = stream.current;
        if (bytes.length + chunk.length > limit) throw const _PayloadTooLarge();
        bytes.add(chunk);
      }
    } finally {
      await stream.cancel();
    }
    return utf8.decode(bytes.takeBytes());
  }

  static Response _json(int status, Object body) => Response(
    status,
    body: jsonEncode(body),
    headers: {'content-type': 'application/json', 'cache-control': 'no-store'},
  );

  static Response _error(int status, String message, {String? code}) =>
      _json(status, {'error': message, 'code': ?code});
}

/// Ergebnis von Anmeldung oder Registrierung.
typedef _AuthResult = ({
  int status,
  String message,
  String? code,
  String? token,
  String? sessionId,
  bool verify,
});

class _PayloadTooLarge implements Exception {
  const _PayloadTooLarge();
}
