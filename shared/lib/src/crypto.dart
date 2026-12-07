import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

import 'protocol.dart';

/// Haushaltsschlüssel (AES-256) einer Epoche. Er wird auf einem Gerät
/// erzeugt und nur verschlüsselt weitergegeben (Einladung, Schlüsselwechsel)
/// – der Server sieht ihn nie im Klartext.
class HouseholdKey {
  HouseholdKey(List<int> bytes) : bytes = List.unmodifiable(bytes) {
    if (bytes.length != 32) throw ArgumentError('Schlüssel muss 32 Byte haben');
  }

  factory HouseholdKey.generate() {
    final random = Random.secure();
    return HouseholdKey(List.generate(32, (_) => random.nextInt(256)));
  }

  /// Aus der Textform (Base64url ohne Auffüllzeichen).
  factory HouseholdKey.decode(String text) {
    try {
      return HouseholdKey(base64Url.decode(pad64(text)));
    } on Object {
      throw const FormatException('Ungültiger Haushaltsschlüssel');
    }
  }

  final List<int> bytes;

  String get encoded => base64UrlEncode(bytes).replaceAll('=', '');

  @override
  bool operator ==(Object other) =>
      other is HouseholdKey && other.encoded == encoded;

  @override
  int get hashCode => encoded.hashCode;
}

String pad64(String text) => text.padRight((text.length + 3) ~/ 4 * 4, '=');

/// Alle Haushaltsschlüssel, die ein Gerät kennt, nach Epoche.
///
/// Epoche 1 ist der Schlüssel, mit dem der Haushalt angelegt wurde. Nach
/// einem Schlüsselwechsel (Mitglied entfernt, Gerät abgemeldet) wird mit
/// der neuen Epoche verschlüsselt; ältere Epochen bleiben zum Lesen
/// bestehender Einträge erhalten.
class KeyRing {
  KeyRing(Map<int, HouseholdKey> keys) : keys = Map.unmodifiable(keys) {
    if (keys.isEmpty || keys.keys.any((e) => e < 1)) {
      throw ArgumentError('Schlüsselbund leer oder ungültig');
    }
  }

  factory KeyRing.single(HouseholdKey key, [int epoch = 1]) =>
      KeyRing({epoch: key});

  final Map<int, HouseholdKey> keys;

  int get currentEpoch => keys.keys.reduce(max);

  HouseholdKey get current => keys[currentEpoch]!;

  KeyRing merge(KeyRing other) => KeyRing({...keys, ...other.keys});

  Map<String, String> toJson() => {
    for (final e in keys.entries) '${e.key}': e.value.encoded,
  };

  static KeyRing fromJson(Object? json) {
    if (json is! Map) throw const FormatException('Schlüsselbund ungültig');
    final keys = <int, HouseholdKey>{};
    for (final e in json.entries) {
      final epoch = int.tryParse('${e.key}');
      final value = e.value;
      if (epoch == null || epoch < 1 || value is! String) {
        throw const FormatException('Schlüsselbund ungültig');
      }
      keys[epoch] = HouseholdKey.decode(value);
    }
    if (keys.isEmpty) throw const FormatException('Schlüsselbund leer');
    return KeyRing(keys);
  }
}

/// Ver- und Entschlüsselung von Feldgruppen-Inhalten.
///
/// Inhalt: JSON-Objekt der Feldgruppe, z. B.
///
///     list/content    {"name": "Wocheneinkauf", "created": <ms UTC>}
///     list/deleted    {"deleted": true}
///     item/content    {"list": "<listen-id>", "name": "Mehl",
///                      "quantity": 2, "unit": "kg", "created": <ms UTC>,
///                      "by": "<e-mail>"}
///     item/checked    {"list": "<listen-id>", "checked": true,
///                      "by": "<e-mail>"}
///     item/deleted    {"list": "<listen-id>", "deleted": false}
///
/// Artikel tragen die Listen-ID in jeder Feldgruppe, damit ein Gerät
/// einen Artikel auch dann zuordnen kann, wenn eine Gruppe vor dem
/// Inhalt ankommt. Unbekannte Schlüssel werden beim Lesen ignoriert.
/// `by` (wer eingetragen bzw. abgehakt hat) ist optional; ältere Versionen
/// lassen es weg.
///
/// Format von `data` (Base64url):
///
///     v2: 0x02 | Epoche (uint32, big endian) | Nonce (12) | Chiffrat | Tag (16)
///     v1: 0x01 | Nonce (12) | Chiffrat | Tag (16)      (nur lesen, Epoche 1)
///
/// Typ, ID, Feldgruppe, HLC (und Epoche) sind als zusätzliche
/// authentifizierte Daten gebunden: Der Server kann Inhalte weder zwischen
/// Datensätzen vertauschen noch alte Inhalte mit neuem Zeitstempel
/// einspielen.
class RecordCipher {
  RecordCipher(this.ring);

  final KeyRing ring;

  static final _aes = AesGcm.with256bits();

  static List<int> _aad(
    int version,
    int epoch,
    String entity,
    String id,
    String field,
    String hlc,
  ) => utf8.encode(
    version == 1
        ? 'meinEinkauf/v1/$entity/$id/$field/$hlc'
        : 'meinEinkauf/v2/$epoch/$entity/$id/$field/$hlc',
  );

  Future<SyncChange> encrypt({
    required String entity,
    required String id,
    required String field,
    required String hlc,
    required Map<String, Object?> content,
  }) async {
    final epoch = ring.currentEpoch;
    final box = await _aes.encrypt(
      utf8.encode(jsonEncode(content)),
      secretKey: SecretKey(ring.current.bytes),
      aad: _aad(2, epoch, entity, id, field, hlc),
    );
    final data = base64UrlEncode([
      2,
      (epoch >> 24) & 0xff,
      (epoch >> 16) & 0xff,
      (epoch >> 8) & 0xff,
      epoch & 0xff,
      ...box.nonce,
      ...box.cipherText,
      ...box.mac.bytes,
    ]).replaceAll('=', '');
    if (data.length > SyncProtocol.maxDataLength) {
      throw ArgumentError('Inhalt zu groß');
    }
    return SyncChange(
      entity: entity,
      id: id,
      field: field,
      hlc: hlc,
      data: data,
    );
  }

  /// Epoche, mit der ein Eintrag verschlüsselt ist (ohne zu entschlüsseln).
  static int? epochOf(SyncChange change) {
    try {
      final raw = base64Url.decode(pad64(change.data));
      if (raw.isEmpty) return null;
      if (raw[0] == 1) return 1;
      if (raw[0] != 2 || raw.length < 5) return null;
      return (raw[1] << 24) | (raw[2] << 16) | (raw[3] << 8) | raw[4];
    } on FormatException {
      return null;
    }
  }

  /// Entschlüsselt eine Änderung. Wirft [MissingKeyException], wenn die
  /// Epoche unbekannt ist, und [RecordDecryptionException], wenn der
  /// Schlüssel nicht passt oder der Inhalt verändert wurde.
  Future<Map<String, Object?>> decrypt(SyncChange change) async {
    final List<int> raw;
    try {
      raw = base64Url.decode(pad64(change.data));
    } on FormatException {
      throw const RecordDecryptionException();
    }
    if (raw.isEmpty || (raw[0] != 1 && raw[0] != 2)) {
      throw const RecordDecryptionException();
    }
    final version = raw[0];
    final header = version == 1 ? 1 : 5;
    if (raw.length < header + 12 + 16) throw const RecordDecryptionException();
    final epoch = epochOf(change)!;
    final key = ring.keys[epoch];
    if (key == null) throw MissingKeyException(epoch);
    try {
      final box = SecretBox(
        raw.sublist(header + 12, raw.length - 16),
        nonce: raw.sublist(header, header + 12),
        mac: Mac(raw.sublist(raw.length - 16)),
      );
      final plain = await _aes.decrypt(
        box,
        secretKey: SecretKey(key.bytes),
        aad: _aad(
          version,
          epoch,
          change.entity,
          change.id,
          change.field,
          change.hlc,
        ),
      );
      final value = jsonDecode(utf8.decode(plain));
      if (value is! Map<String, Object?>) {
        throw const RecordDecryptionException();
      }
      return value;
    } on RecordDecryptionException {
      rethrow;
    } on Object {
      throw const RecordDecryptionException();
    }
  }
}

class RecordDecryptionException implements Exception {
  const RecordDecryptionException();

  @override
  String toString() =>
      'Inhalt konnte nicht entschlüsselt werden (falscher Haushaltsschlüssel?)';
}

/// Eintrag ist mit einer Schlüsselepoche verschlüsselt, die das Gerät
/// (noch) nicht kennt – Schlüssel beim Server abholen.
class MissingKeyException implements Exception {
  const MissingKeyException(this.epoch);

  final int epoch;

  @override
  String toString() => 'Haushaltsschlüssel der Epoche $epoch fehlt';
}
