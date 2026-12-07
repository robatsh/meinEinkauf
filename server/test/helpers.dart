/// Gemeinsame Hilfsfunktionen der Servertests.
library;

import 'dart:convert';
import 'dart:io';

import 'package:mein_einkauf_server/accounts.dart';
import 'package:mein_einkauf_server/server.dart';
import 'package:mein_einkauf_shared/mein_einkauf_shared.dart';
import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

const password = 'geheimes-passwort';
final origin = Uri.parse('http://127.0.0.1:8080');

EinkaufServer newServer({
  Directory? web,
  int pageSize = SyncProtocol.maxChanges,
}) => EinkaufServer(
  Accounts(sqlite3.openInMemory()),
  const [],
  registrationOpen: true,
  webRoot: web,
  syncPageSize: pageSize,
  waitTimeout: const Duration(seconds: 2),
);

Future<Response> call(
  EinkaufServer server,
  String method,
  String path, {
  Object? body,
  String? token,
  Map<String, String> headers = const {},
}) => server.handle(
  Request(
    method,
    origin.resolve(path),
    body: body == null ? null : jsonEncode(body),
    headers: {
      if (body != null) 'content-type': 'application/json',
      if (token != null) 'authorization': 'Bearer $token',
      ...headers,
    },
  ),
);

Future<Map<String, Object?>> json(Response response) async =>
    jsonDecode(await response.readAsString()) as Map<String, Object?>;

/// Registriert ein Konto und meldet es als Gerät an; liefert das Token.
Future<String> deviceAccount(EinkaufServer server, String email) async {
  final registered = await call(
    server,
    'POST',
    '/api/v1/register',
    body: {'email': email, 'password': password},
  );
  expect(registered.statusCode, 201);
  final login = await call(
    server,
    'POST',
    '/api/v1/login',
    body: {'email': email, 'password': password, 'device': 'Testgerät'},
  );
  expect(login.statusCode, 200);
  return (await json(login))['token'] as String;
}

Future<String> createHousehold(EinkaufServer s, String token) async =>
    (await json(
          await call(
            s,
            'POST',
            '/api/v1/households',
            body: {'name': 'Zuhause'},
            token: token,
          ),
        ))['id']
        as String;

Future<Map<String, Object?>> invite(
  EinkaufServer s,
  String id,
  String owner,
) async => json(
  await call(
    s,
    'POST',
    '/api/v1/households/$id/invitations',
    body: {'keyring': 'schluesselbund'},
    token: owner,
  ),
);

Future<void> join(EinkaufServer s, String id, String owner, String who) async {
  final invite = await json(
    await call(
      s,
      'POST',
      '/api/v1/households/$id/invitations',
      body: {'keyring': 'schluesselbund'},
      token: owner,
    ),
  );
  final accepted = await call(
    s,
    'POST',
    '/api/v1/invitations/accept',
    body: {'token': invite['token']},
    token: who,
  );
  expect(accepted.statusCode, 200);
}

Map<String, Object?> change(String id, String hlc, String data) => {
  'entity': 'item',
  'id': id,
  'field': 'content',
  'hlc': hlc,
  'data': data,
};

String hlc(int millis) => Hlc(millis, 0, 'geraet').toString();

Future<String> accountId(EinkaufServer s, String token) async =>
    (await json(await call(s, 'GET', '/api/v1/me', token: token)))['id']
        as String;

Future<String> deviceId(EinkaufServer s, String token) async {
  final devices =
      (await json(
            await call(s, 'GET', '/api/v1/devices', token: token),
          ))['devices']
          as List;
  return (devices.firstWhere((d) => (d as Map)['current'] == true) as Map)['id']
      as String;
}

/// Umschläge für die Kontoschlüssel der Mitglieder (Empfänger wie Geräte).
Future<List<Map<String, String>>> accountKeyEnvelopes(
  EinkaufServer s,
  String household,
  String token,
) async {
  final devices =
      (await json(
            await call(
              s,
              'GET',
              '/api/v1/households/$household/devices',
              token: token,
            ),
          ))['devices']
          as List;
  return [
    for (final d in devices.cast<Map>())
      if (d['account_key'] == true)
        {'device_id': d['device_id'] as String, 'data': 'ak'},
  ];
}

Future<Map<String, Object?>> sync(
  EinkaufServer s,
  String id,
  String token,
  Map<String, Object?> body, {
  int status = 200,
}) async {
  final response = await call(
    s,
    'POST',
    '/api/v1/households/$id/sync',
    token: token,
    body: body,
  );
  expect(response.statusCode, status);
  return json(response);
}
