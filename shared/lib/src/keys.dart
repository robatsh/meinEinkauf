import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

import 'api.dart';
import 'crypto.dart';

/// Schlüsselpaar eines Geräts (X25519). Der öffentliche Teil liegt beim
/// Server, damit andere Geräte des Haushalts bei einem Schlüsselwechsel
/// den neuen Haushaltsschlüssel nur für dieses Gerät verschlüsseln können.
/// Der private Teil verlässt das Gerät nie.
class DeviceKeyPair {
  DeviceKeyPair._(this._seed, this.publicKey);

  final List<int> _seed;

  /// Öffentlicher Schlüssel als Base64url (32 Byte).
  final String publicKey;

  static final _x25519 = X25519();

  static Future<DeviceKeyPair> generate() {
    final random = Random.secure();
    return fromSeed(List.generate(32, (_) => random.nextInt(256)));
  }

  static Future<DeviceKeyPair> fromSeed(List<int> seed) async {
    final pair = await _x25519.newKeyPairFromSeed(seed);
    final public = await pair.extractPublicKey();
    return DeviceKeyPair._(List.unmodifiable(seed), _b64(public.bytes));
  }

  /// Privater Teil zum Speichern auf dem Gerät.
  String get encodedSeed => _b64(_seed);

  static Future<DeviceKeyPair> decode(String seed) =>
      fromSeed(base64Url.decode(pad64(seed)));

  Future<SimpleKeyPair> _pair() => _x25519.newKeyPairFromSeed(_seed);

  static bool isValidPublicKey(String key) {
    try {
      return base64Url.decode(pad64(key)).length == 32;
    } on FormatException {
      return false;
    }
  }
}

String _b64(List<int> bytes) => base64UrlEncode(bytes).replaceAll('=', '');

final _aes = AesGcm.with256bits();

/// Verschlüsselte Übergabe von Haushaltsschlüsseln.
///
/// * [forDevice]/[openForDevice]: Schlüsselwechsel. Für jedes Gerät des
///   Haushalts wird der neue Schlüssel mit dessen öffentlichem Schlüssel
///   verschlüsselt (X25519 mit Einmal-Schlüsselpaar, HKDF-SHA256,
///   AES-256-GCM).
///   Format: Base64url( 0x01 | Einmal-Public-Key (32) | Nonce (12) |
///   Chiffrat | Tag (16) ).
/// * [withSecret]/[openWithSecret]: Einladung. Der ganze Schlüsselbund
///   wird mit einem zufälligen Einladungsgeheimnis verschlüsselt und beim
///   Server hinterlegt; das Geheimnis steht nur im Einladungslink.
///   Format: Base64url( 0x01 | Nonce (12) | Chiffrat | Tag (16) ).
///
/// Inhalt ist jeweils der JSON-Schlüsselbund ([KeyRing.toJson]).
abstract final class KeySeal {
  static const _deviceInfo = 'meinEinkauf/key-envelope/v1';
  static const _inviteAad = 'meinEinkauf/invite-keyring/v1';

  static Future<String> forDevice(KeyRing ring, String devicePublicKey) =>
      _seal(
        utf8.encode(jsonEncode(ring.toJson())),
        devicePublicKey,
        _deviceInfo,
      );

  static Future<KeyRing> openForDevice(
    String data,
    DeviceKeyPair device,
  ) async {
    final plain = await _open(data, device, _deviceInfo);
    try {
      return KeyRing.fromJson(jsonDecode(utf8.decode(plain)));
    } on Object {
      throw const RecordDecryptionException();
    }
  }

  /// Verschlüsselt [plain] für ein Gerät; [info] trennt die Zwecke.
  static Future<String> _seal(
    List<int> plain,
    String devicePublicKey,
    String info,
  ) async {
    final ephemeral = await DeviceKeyPair._x25519.newKeyPair();
    final ephemeralPublic = await ephemeral.extractPublicKey();
    final recipient = base64Url.decode(pad64(devicePublicKey));
    final key = await _derive(
      ephemeral,
      recipient,
      ephemeralPublic.bytes,
      recipient,
      info,
    );
    final box = await _aes.encrypt(
      plain,
      secretKey: key,
      aad: utf8.encode(info),
    );
    return _b64([
      1,
      ...ephemeralPublic.bytes,
      ...box.nonce,
      ...box.cipherText,
      ...box.mac.bytes,
    ]);
  }

  static Future<List<int>> _open(
    String data,
    DeviceKeyPair device,
    String info,
  ) async {
    try {
      final raw = base64Url.decode(pad64(data));
      if (raw.length < 1 + 32 + 12 + 16 || raw[0] != 1) {
        throw const RecordDecryptionException();
      }
      final ephemeralPublic = raw.sublist(1, 33);
      final own = base64Url.decode(pad64(device.publicKey));
      final key = await _derive(
        await device._pair(),
        ephemeralPublic,
        ephemeralPublic,
        own,
        info,
      );
      return await _aes.decrypt(
        SecretBox(
          raw.sublist(45, raw.length - 16),
          nonce: raw.sublist(33, 45),
          mac: Mac(raw.sublist(raw.length - 16)),
        ),
        secretKey: key,
        aad: utf8.encode(info),
      );
    } on Object {
      throw const RecordDecryptionException();
    }
  }

  static Future<SecretKey> _derive(
    SimpleKeyPair own,
    List<int> remotePublic,
    List<int> ephemeralPublic,
    List<int> recipientPublic,
    String info,
  ) async {
    final shared = await DeviceKeyPair._x25519.sharedSecretKey(
      keyPair: own,
      remotePublicKey: SimplePublicKey(remotePublic, type: KeyPairType.x25519),
    );
    return Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
      secretKey: shared,
      nonce: [...ephemeralPublic, ...recipientPublic],
      info: utf8.encode(info),
    );
  }

  static Future<String> withSecret(KeyRing ring, HouseholdKey secret) async {
    final box = await _aes.encrypt(
      utf8.encode(jsonEncode(ring.toJson())),
      secretKey: SecretKey(secret.bytes),
      aad: utf8.encode(_inviteAad),
    );
    return _b64([1, ...box.nonce, ...box.cipherText, ...box.mac.bytes]);
  }

  static Future<KeyRing> openWithSecret(
    String data,
    HouseholdKey secret,
  ) async {
    try {
      final raw = base64Url.decode(pad64(data));
      if (raw.length < 1 + 12 + 16 || raw[0] != 1) {
        throw const RecordDecryptionException();
      }
      final plain = await _aes.decrypt(
        SecretBox(
          raw.sublist(13, raw.length - 16),
          nonce: raw.sublist(1, 13),
          mac: Mac(raw.sublist(raw.length - 16)),
        ),
        secretKey: SecretKey(secret.bytes),
        aad: utf8.encode(_inviteAad),
      );
      return KeyRing.fromJson(jsonDecode(utf8.decode(plain)));
    } on Object {
      throw const RecordDecryptionException();
    }
  }
}

/// Artikel aus dem Briefkasten (externe Apps, siehe [ApiProtocol]).
///
/// Der Server verschlüsselt jeden angenommenen Artikel sofort einzeln für
/// jedes Gerät des Haushalts – wie [KeySeal.forDevice], aber mit eigenem
/// Kontext, damit ein Artikel-Umschlag nie als Schlüsselbund gilt.
abstract final class ItemSeal {
  static const _info = 'meinEinkauf/api-item/v1';

  static Future<String> forDevice(ApiItem item, String devicePublicKey) =>
      KeySeal._seal(
        utf8.encode(jsonEncode(item.toJson())),
        devicePublicKey,
        _info,
      );

  static Future<ApiItem> openForDevice(
    String data,
    DeviceKeyPair device,
  ) async {
    final plain = await KeySeal._open(data, device, _info);
    try {
      return ApiItem.fromJson(jsonDecode(utf8.decode(plain)));
    } on Object {
      throw const RecordDecryptionException();
    }
  }
}
