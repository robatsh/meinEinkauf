import 'hlc.dart';

/// Sync-Protokoll, Version 1.
///
/// Der Server speichert pro Haushalt eine Zeile je (Datensatztyp, ID,
/// Feldgruppe) mit HLC-Zeitstempel und verschlüsseltem Inhalt. Er sieht
/// nie Listen- oder Artikelinhalte. Eine eingehende Änderung ersetzt die
/// gespeicherte nur, wenn ihr HLC größer ist („last write wins“ pro
/// Feldgruppe). Jede übernommene Änderung bekommt eine fortlaufende
/// Nummer (`seq`) pro Haushalt. Geräte merken sich die höchste gesehene
/// Nummer und fragen „alles danach“ ab – unabhängig von Geräteuhren.
///
/// Ablauf (ein Endpunkt für Senden und Abholen):
///
///     POST /api/v1/households/{id}/sync   SyncRequest  -> SyncResponse
///     GET  /api/v1/households/{id}/wait?since=N        -> {"cursor": M,
///                                                         "inbox": K}
///
/// `wait` hält die Anfrage bis zu [waitSeconds] offen und antwortet, sobald
/// es im Haushalt Änderungen nach `since` gibt (Long-Polling, nahezu
/// Echtzeit ohne WebSocket und ohne Push-Dienste).
///
/// Aufräumen: Gelöschte Datensätze (Tombstones) bleiben
/// [tombstoneRetention] erhalten. Danach meldet ein Gerät sie in
/// `SyncRequest.purge`; der Server entfernt alle Feldgruppen dieser
/// Datensätze und merkt sich die Nummer (`purge_seq`). Geräte, deren
/// `since` zwischen 0 und `purge_seq` liegt, bekommen 409 mit
/// `code: resync_required` und holen den vollen Stand ab `since = 0`; danach
/// entfernen sie lokale Datensätze, die der Server nicht mehr hat (außer
/// solchen mit noch nicht gesendeten Änderungen).
///
/// Schlüsselwechsel: `SyncResponse.keyEpoch` ist die aktuelle
/// Schlüsselepoche des Haushalts; kennt ein Gerät sie nicht, holt es
/// `GET …/keys?after=<eigene Epoche>`. `SyncResponse.rotate` fordert ein
/// Gerät auf, einen neuen Schlüssel zu erzeugen (Mitglied entfernt, Gerät
/// abgemeldet) und mit `POST …/keys` für alle Geräte zu hinterlegen.
abstract final class SyncProtocol {
  static const version = 1;

  /// Höchstzahl Änderungen pro Anfrage und pro Antwort.
  static const maxChanges = 500;

  /// Höchstlänge des verschlüsselten Inhalts (Base64url-Text).
  static const maxDataLength = 8192;

  /// Höchstgröße eines Sync-Anfragekörpers in Bytes.
  static const maxBodyBytes = 5 * 1024 * 1024;

  static const waitSeconds = 25;

  /// So lange bleiben gelöschte Datensätze erhalten, bevor sie entfernt
  /// werden dürfen.
  static const tombstoneRetention = Duration(days: 30);

  /// Fehlercodes (Feld `code` in Fehlerantworten).
  static const codeClockAhead = 'clock_ahead';
  static const codeCursorAhead = 'cursor_ahead';
  static const codeResyncRequired = 'resync_required';
  static const codeEpochConflict = 'epoch_conflict';
  static const codeLastOwner = 'last_owner';

  static final _id = RegExp(r'^[A-Za-z0-9_-]{1,64}$');
  static final _data = RegExp(r'^[A-Za-z0-9_-]*$');

  static bool isValidId(String id) => _id.hasMatch(id);
}

/// Datensatztypen. Neue Typen dürfen ergänzt, bestehende nie umbenannt
/// werden. Der Server nimmt nur bekannte Typen an.
abstract final class SyncEntity {
  static const list = 'list';
  static const item = 'item';
  static const all = {list, item};
}

/// Feldgruppen (siehe docs/architektur.md, Synchronisierung).
abstract final class SyncField {
  /// Liste: Name. Artikel: Liste, Name, Menge, Einheit.
  static const content = 'content';

  /// Artikel: abgehakt ja/nein.
  static const checked = 'checked';

  /// Liste und Artikel: gelöscht ja/nein (Tombstone).
  static const deleted = 'deleted';

  static const forEntity = {
    SyncEntity.list: {content, deleted},
    SyncEntity.item: {content, checked, deleted},
  };

  static bool isValid(String entity, String field) =>
      forEntity[entity]?.contains(field) ?? false;
}

/// Eine Änderung einer Feldgruppe. `data` ist der mit dem Haushalts-
/// schlüssel verschlüsselte JSON-Inhalt (siehe [RecordCipher]).
class SyncChange {
  const SyncChange({
    required this.entity,
    required this.id,
    required this.field,
    required this.hlc,
    required this.data,
    this.seq,
  });

  final String entity;
  final String id;
  final String field;
  final String hlc;
  final String data;

  /// Vom Server vergebene laufende Nummer (nur in Antworten).
  final int? seq;

  /// Schlüssel für Zuordnung und Konfliktauflösung.
  String get key => '$entity/$id/$field';

  /// Prüft Form und Grenzen. Wirft [FormatException] bei Fehlern.
  static SyncChange fromJson(Object? json) {
    if (json is! Map) throw const FormatException('Änderung erwartet');
    final entity = json['entity'];
    final id = json['id'];
    final field = json['field'];
    final hlc = json['hlc'];
    final data = json['data'];
    final seq = json['seq'];
    if (entity is! String ||
        id is! String ||
        field is! String ||
        hlc is! String ||
        data is! String ||
        (seq != null && seq is! int)) {
      throw const FormatException('Änderung unvollständig');
    }
    if (!SyncField.isValid(entity, field) ||
        !SyncProtocol.isValidId(id) ||
        !Hlc.isValid(hlc) ||
        data.isEmpty ||
        data.length > SyncProtocol.maxDataLength ||
        !SyncProtocol._data.hasMatch(data)) {
      throw const FormatException('Änderung ungültig');
    }
    return SyncChange(
      entity: entity,
      id: id,
      field: field,
      hlc: hlc,
      data: data,
      seq: seq as int?,
    );
  }

  Map<String, Object?> toJson() => {
    if (seq != null) 'seq': seq,
    'entity': entity,
    'id': id,
    'field': field,
    'hlc': hlc,
    'data': data,
  };

  @override
  String toString() => 'SyncChange($key @ $hlc)';
}

/// Verweis auf einen ganzen Datensatz (alle Feldgruppen).
class SyncRecordRef {
  const SyncRecordRef(this.entity, this.id);

  final String entity;
  final String id;

  static SyncRecordRef fromJson(Object? json) {
    if (json is! Map) throw const FormatException('Verweis erwartet');
    final entity = json['entity'];
    final id = json['id'];
    if (entity is! String ||
        id is! String ||
        !SyncEntity.all.contains(entity) ||
        !SyncProtocol.isValidId(id)) {
      throw const FormatException('Verweis ungültig');
    }
    return SyncRecordRef(entity, id);
  }

  Map<String, Object?> toJson() => {'entity': entity, 'id': id};
}

/// Anfrage: eigene Änderungen senden und alles nach `since` abholen.
class SyncRequest {
  const SyncRequest({
    required this.since,
    this.changes = const [],
    this.purge = const [],
  });

  /// Höchste bereits empfangene `seq` (0 beim ersten Abgleich).
  final int since;
  final List<SyncChange> changes;

  /// Seit [SyncProtocol.tombstoneRetention] gelöschte Datensätze, die der
  /// Server entfernen soll.
  final List<SyncRecordRef> purge;

  static SyncRequest fromJson(Object? json) {
    if (json is! Map) throw const FormatException('Objekt erwartet');
    final since = json['since'];
    final changes = json['changes'] ?? const [];
    final purge = json['purge'] ?? const [];
    if (since is! int || since < 0 || changes is! List || purge is! List) {
      throw const FormatException('since/changes/purge ungültig');
    }
    if (changes.length > SyncProtocol.maxChanges ||
        purge.length > SyncProtocol.maxChanges) {
      throw const FormatException('Zu viele Einträge');
    }
    return SyncRequest(
      since: since,
      changes: [for (final c in changes) SyncChange.fromJson(c)],
      purge: [for (final r in purge) SyncRecordRef.fromJson(r)],
    );
  }

  Map<String, Object?> toJson() => {
    'since': since,
    'changes': [for (final c in changes) c.toJson()],
    if (purge.isNotEmpty) 'purge': [for (final r in purge) r.toJson()],
  };
}

/// Antwort: Änderungen anderer Geräte (und eigene, falls sie vom Server
/// neu nummeriert wurden), aufsteigend nach `seq`.
class SyncResponse {
  const SyncResponse({
    required this.changes,
    required this.cursor,
    required this.more,
    this.keyEpoch = 1,
    this.rotate = false,
  });

  /// Bei [more] die höchste `seq` in [changes]; sonst die aktuelle
  /// Änderungsnummer des Haushalts (das Gerät ist auf dem neuesten Stand).
  final int cursor;

  /// Aktuelle Schlüsselepoche des Haushalts.
  final int keyEpoch;

  /// Ein Schlüsselwechsel steht an (siehe [SyncProtocol]).
  final bool rotate;

  /// Es gibt noch weitere Änderungen; sofort erneut mit `since = cursor`
  /// abfragen.
  final bool more;
  final List<SyncChange> changes;

  static SyncResponse fromJson(Object? json) {
    if (json is! Map) throw const FormatException('Objekt erwartet');
    final cursor = json['cursor'];
    final more = json['more'];
    final changes = json['changes'];
    final keyEpoch = json['key_epoch'] ?? 1;
    final rotate = json['rotate'] ?? false;
    if (cursor is! int ||
        more is! bool ||
        changes is! List ||
        keyEpoch is! int ||
        rotate is! bool) {
      throw const FormatException('Antwort ungültig');
    }
    return SyncResponse(
      cursor: cursor,
      more: more,
      keyEpoch: keyEpoch,
      rotate: rotate,
      changes: [for (final c in changes) SyncChange.fromJson(c)],
    );
  }

  Map<String, Object?> toJson() => {
    'cursor': cursor,
    'more': more,
    'key_epoch': keyEpoch,
    'rotate': rotate,
    'changes': [for (final c in changes) c.toJson()],
  };
}
