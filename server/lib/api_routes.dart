part of 'server.dart';

/// Endpunkte für externe Apps (`/api/ext/v1`) und die Verwaltung von
/// API-Keys, Briefkasten und Rückmeldungen im Haushalt (siehe [ApiProtocol]).
extension _ApiRoutes on EinkaufServer {
  static final _listId = RegExp(r'^[A-Za-z0-9_-]{1,64}$');
  static final _unit = RegExp(r'^[a-z_]{1,16}$');
  static final _idempotency = RegExp(r'^[\x21-\x7e]{1,128}$');
  static final _control = RegExp(r'[\x00-\x1f\x7f]');

  Future<Response> _ext(Request request) async {
    final segments = request.url.pathSegments;
    if (segments.length < 4 || segments[2] != 'v1') {
      return EinkaufServer._error(404, 'Unbekannter Endpunkt.');
    }
    final route = segments.sublist(3);
    final auth = request.headers['authorization'];
    final key = accounts.apiKeyByToken(
      auth != null && auth.startsWith('Bearer ') ? auth.substring(7) : null,
    );
    if (key == null) {
      if (!_externalFailures.allow(_clientIp(request)))
        return EinkaufServer._tooMany();
      return EinkaufServer._json(401, {
        'error': 'API-Key ungültig oder abgelaufen.',
        'code': ApiProtocol.codeInvalidKey,
      });
    }
    if (!_externalRequests.allow(key['id'] as String))
      return EinkaufServer._tooMany();
    switch ((request.method, route)) {
      case ('GET', ['key']):
        return EinkaufServer._json(200, {
          'name': key['name'],
          'expires_at': EinkaufServer._iso(key['expires_at']),
          'paused': key['paused'] == 1,
          'feedback': key['feedback'] == 1,
          'daily_limit': key['daily_limit'],
          'used_today': accounts.apiUsedToday(key['id'] as String),
        });
      case ('POST', ['items']):
        return _extAdd(request, key);
      case ('GET', ['items', final id]):
        final item = accounts.apiItem(key['id'] as String, id: id);
        return item == null
            ? EinkaufServer._error(404, 'Artikel nicht gefunden.')
            : EinkaufServer._json(200, _extItem(item, key));
      default:
        return EinkaufServer._error(404, 'Unbekannter Endpunkt.');
    }
  }

  static Map<String, Object?> _extItem(Row item, Row key) {
    final feedback = key['feedback'] == 1;
    return {
      'id': item['id'],
      'status': feedback ? item['status'] : ApiProtocol.statusAccepted,
      'created_at': EinkaufServer._iso(item['created_at']),
      if (feedback && item['status_at'] != null)
        'status_at': EinkaufServer._iso(item['status_at']),
    };
  }

  Future<Response> _extAdd(Request request, Row key) async {
    final body = await EinkaufServer._jsonInput(request);
    final name = _text(body['name'], ApiProtocol.maxName);
    if (name == null) {
      return EinkaufServer._error(
        400,
        'name muss 1 bis ${ApiProtocol.maxName} Zeichen lang sein.',
      );
    }
    final quantity = body['quantity'];
    if (quantity != null &&
        (quantity is! num ||
            !quantity.isFinite ||
            quantity <= 0 ||
            quantity > ApiProtocol.maxQuantity)) {
      return EinkaufServer._error(
        400,
        'quantity muss eine positive Zahl sein.',
      );
    }
    final unit = body['unit'];
    if (unit != null && (unit is! String || !_unit.hasMatch(unit))) {
      return EinkaufServer._error(400, 'unit ist kein gültiger Einheitencode.');
    }
    final fromInput = body['from'];
    final from = fromInput == null
        ? key['name'] as String
        : _text(fromInput, ApiProtocol.maxFrom);
    if (from == null) {
      return EinkaufServer._error(
        400,
        'from muss 1 bis ${ApiProtocol.maxFrom} Zeichen lang sein.',
      );
    }
    final idempotency =
        body['idempotency_key'] ?? request.headers['idempotency-key'];
    if (idempotency != null &&
        (idempotency is! String || !_idempotency.hasMatch(idempotency))) {
      return EinkaufServer._error(400, 'idempotency_key ist ungültig.');
    }
    final keyId = key['id'] as String;
    final householdId = key['household_id'] as String;

    Response existing() => EinkaufServer._json(
      200,
      _extItem(
        accounts.apiItem(keyId, idempotencyKey: idempotency as String)!,
        key,
      ),
    );

    if (key['paused'] == 1) return _paused();
    if (idempotency != null &&
        accounts.apiItem(keyId, idempotencyKey: idempotency as String) !=
            null) {
      return existing();
    }
    if (accounts.apiUsedToday(keyId) >= (key['daily_limit'] as int)) {
      return _dailyLimit();
    }
    final recipients = accounts.apiRecipients(householdId);
    if (recipients.isEmpty) {
      return EinkaufServer._json(409, {
        'error': 'Im Haushalt ist noch kein Gerät für den Abgleich angemeldet.',
        'code': ApiProtocol.codeNoDevice,
      });
    }
    final createdAt = DateTime.now().toUtc();
    final item = ApiItem(
      id: ApiStore.uuid(),
      keyId: keyId,
      listId: key['list_id'] as String,
      name: name,
      quantity: (quantity as num?)?.toDouble(),
      unit: unit as String?,
      from: from,
      createdAt: createdAt,
    );
    // Klartext nur hier im Arbeitsspeicher; gespeichert werden Umschläge.
    final envelopes = <String, String>{
      for (final device in recipients)
        device['device_id'] as String: await ItemSeal.forDevice(
          item,
          device['public_key'] as String,
        ),
    };
    switch (accounts.storeApiItem(
      keyId: keyId,
      itemId: item.id,
      idempotencyKey: idempotency as String?,
      createdAt: createdAt.millisecondsSinceEpoch,
      envelopes: envelopes,
    )) {
      case ApiStoreStatus.stored:
        _notify(householdId);
        return EinkaufServer._json(
          201,
          _extItem(accounts.apiItem(keyId, id: item.id)!, key),
        );
      case ApiStoreStatus.duplicate:
        return existing();
      case ApiStoreStatus.invalidKey:
        return EinkaufServer._json(401, {
          'error': 'API-Key ungültig oder abgelaufen.',
          'code': ApiProtocol.codeInvalidKey,
        });
      case ApiStoreStatus.paused:
        return _paused();
      case ApiStoreStatus.dailyLimit:
        return _dailyLimit();
    }
  }

  static Response _paused() => EinkaufServer._json(403, {
    'error': 'Dieser API-Key ist pausiert.',
    'code': ApiProtocol.codePaused,
  });

  static Response _dailyLimit() => EinkaufServer._json(429, {
    'error': 'Tageslimit dieses API-Keys erreicht.',
    'code': ApiProtocol.codeDailyLimit,
  });

  /// Getrimmter Text ohne Steuerzeichen mit 1 bis [max] Zeichen.
  static String? _text(Object? value, int max) {
    if (value is! String) return null;
    final text = value.replaceAll(_control, ' ').trim();
    final length = text.runes.length;
    return length == 0 || length > max ? null : text;
  }

  // Haushalt (Geräte und Webversion), innerhalb der Sitzungstransaktion.

  Response _apiHousehold(
    Request request,
    Row account,
    String householdId,
    String role,
    List<String> route,
    Map<String, Object?> body,
  ) {
    final session = account['session_id'] as String;
    Response? ownerOnly() => role == 'owner'
        ? null
        : EinkaufServer._error(403, 'Nur Verwalter können API-Keys verwalten.');

    switch ((request.method, route)) {
      case ('GET', ['api-keys']):
        return EinkaufServer._json(200, {
          'keys': [for (final key in accounts.apiKeys(householdId)) _key(key)],
        });
      case ('POST', ['api-keys']):
        if (ownerOnly() case final denied?) return denied;
        final listId = body['list_id'];
        if (listId is! String || !_listId.hasMatch(listId)) {
          return EinkaufServer._error(400, 'list_id fehlt oder ist ungültig.');
        }
        final name = _text(body['name'], ApiProtocol.maxKeyName);
        if (name == null) return _keyNameError();
        final expires = _expires(body['expires_at']);
        if (expires == null) return _expiresError();
        final feedback = body['feedback'] ?? false;
        if (feedback is! bool) {
          return EinkaufServer._error(
            400,
            'feedback muss true oder false sein.',
          );
        }
        final limit = body['daily_limit'] ?? ApiProtocol.defaultDailyLimit;
        if (!_validLimit(limit)) return _limitError();
        final created = accounts.createApiKey(
          householdId: householdId,
          accountId: account['id'] as String,
          listId: listId,
          name: name,
          expiresAt: expires.$1,
          feedback: feedback,
          dailyLimit: limit as int,
        );
        final key = accounts
            .apiKeys(householdId)
            .firstWhere((k) => k['id'] == created.id);
        return EinkaufServer._json(201, {
          'key': _key(key),
          'token': created.token,
        });
      case ('PATCH', ['api-keys', final keyId]):
        if (ownerOnly() case final denied?) return denied;
        String? name;
        if (body.containsKey('name')) {
          name = _text(body['name'], ApiProtocol.maxKeyName);
          if (name == null) return _keyNameError();
        }
        (int?,)? expires;
        if (body.containsKey('expires_at')) {
          expires = _expires(body['expires_at']);
          if (expires == null) return _expiresError();
        }
        final paused = body['paused'];
        final feedback = body['feedback'];
        if ((paused != null && paused is! bool) ||
            (feedback != null && feedback is! bool)) {
          return EinkaufServer._error(
            400,
            'paused und feedback müssen true oder false sein.',
          );
        }
        final limit = body['daily_limit'];
        if (limit != null && !_validLimit(limit)) return _limitError();
        final updated = accounts.updateApiKey(
          householdId,
          keyId,
          name: name,
          paused: paused as bool?,
          feedback: feedback as bool?,
          dailyLimit: limit as int?,
          expiresAt: expires,
        );
        if (!updated) return _keyNotFound();
        return EinkaufServer._json(200, {
          'key': _key(
            accounts.apiKeys(householdId).firstWhere((k) => k['id'] == keyId),
          ),
        });
      case ('DELETE', ['api-keys', final keyId]):
        if (ownerOnly() case final denied?) return denied;
        return accounts.deleteApiKey(householdId, keyId)
            ? Response(204)
            : _keyNotFound();
      case ('GET', ['api-keys', final keyId, 'stats']):
        if (accounts.apiKey(householdId, keyId) == null) return _keyNotFound();
        return EinkaufServer._json(200, {'days': accounts.apiStats(keyId)});
      case ('GET', ['api-inbox']):
        return EinkaufServer._json(200, {
          'items': [
            for (final row in accounts.apiInbox(householdId, session))
              {
                'id': row['id'],
                'key_id': row['key_id'],
                'data': row['data'],
                'created_at': EinkaufServer._iso(row['created_at']),
              },
          ],
        });
      case ('POST', ['api-inbox', 'ack']):
        final ids = body['ids'];
        if (ids is! List ||
            ids.length > 200 ||
            ids.any((id) => id is! String || id.length > 64)) {
          return EinkaufServer._error(
            400,
            'ids muss bis zu 200 IDs enthalten.',
          );
        }
        accounts.ackApiItems(householdId, ids.cast<String>());
        return Response(204);
      case ('POST', ['api-status']):
        final items = body['items'];
        if (items is! List || items.length > 500) {
          return EinkaufServer._error(
            400,
            'items muss bis zu 500 Meldungen enthalten.',
          );
        }
        final reports = <({String id, String status, int at})>[];
        for (final item in items) {
          final id = item is Map ? item['id'] : null;
          final status = item is Map ? item['status'] : null;
          final at = item is Map && item['at'] is String
              ? DateTime.tryParse(item['at'] as String)
              : null;
          if (id is! String ||
              id.length > 64 ||
              !ApiProtocol.reportable.contains(status) ||
              at == null ||
              at.toUtc().year < 1970 ||
              at.toUtc().year > 9999) {
            return EinkaufServer._error(400, 'Ungültige Statusmeldung.');
          }
          reports.add((
            id: id,
            status: status as String,
            at: at.millisecondsSinceEpoch,
          ));
        }
        accounts.reportApiStatus(householdId, reports);
        return Response(204);
      default:
        return EinkaufServer._error(404, 'Unbekannter Endpunkt.');
    }
  }

  static Map<String, Object?> _key(Row key) {
    final expires = key['expires_at'] as int?;
    return {
      'id': key['id'],
      'list_id': key['list_id'],
      'name': key['name'],
      'hint': '…${key['token_hint']}',
      'created_at': EinkaufServer._iso(key['created_at']),
      'expires_at': EinkaufServer._iso(expires),
      'expired':
          expires != null && expires <= DateTime.now().millisecondsSinceEpoch,
      'paused': key['paused'] == 1,
      'feedback': key['feedback'] == 1,
      'daily_limit': key['daily_limit'],
      'used_today': key['used_today'],
      'last_used_at': EinkaufServer._iso(key['last_used_at']),
    };
  }

  /// `(null,)` für unbegrenzt, `(ms,)` für ein Datum in der Zukunft,
  /// `null` bei ungültiger Eingabe.
  static (int?,)? _expires(Object? value) {
    if (value == null) return (null,);
    if (value is! String) return null;
    final date = DateTime.tryParse(value);
    if (date == null || !date.isAfter(DateTime.now())) return null;
    return (date.millisecondsSinceEpoch,);
  }

  static bool _validLimit(Object? limit) =>
      limit is int && limit >= 1 && limit <= ApiProtocol.maxDailyLimit;

  static Response _keyNameError() => EinkaufServer._error(
    400,
    'Name muss 1 bis ${ApiProtocol.maxKeyName} Zeichen lang sein.',
  );

  static Response _expiresError() => EinkaufServer._error(
    400,
    'expires_at muss leer (unbegrenzt) oder ein Zeitpunkt in der Zukunft sein.',
  );

  static Response _limitError() => EinkaufServer._error(
    400,
    'daily_limit muss zwischen 1 und ${ApiProtocol.maxDailyLimit} liegen.',
  );

  static Response _keyNotFound() =>
      EinkaufServer._error(404, 'API-Key nicht gefunden.');
}
