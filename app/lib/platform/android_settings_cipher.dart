import 'dart:convert';
import 'dart:io' show Platform;

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Der Android-Keystore schützt den Schlüssel für sensible SQLite-Einstellungen.
class AndroidSettingsCipher {
  static AndroidSettingsCipher? forPlatform() =>
      !kIsWeb && Platform.isAndroid ? AndroidSettingsCipher() : null;

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
  );
  static const _keyName = 'meinEinkauf.settings.aes.v1';
  static const prefix = 'aes-gcm-v1:';
  static final _aes = AesGcm.with256bits();
  SecretKey? _cachedKey;

  bool protects(String name) =>
      const {
        'sync.token',
        'sync.keyring',
        'sync.key',
        'sync.device_key',
      }.contains(name) ||
      name.startsWith('sync.h.');

  // Der Aufrufer hält beim Erzeugen die SQLite-Schreibtransaktion.
  Future<SecretKey> _key({required bool create}) async {
    if (_cachedKey != null) return _cachedKey!;
    final saved = await _storage.read(key: _keyName);
    if (saved != null) return _cachedKey = SecretKey(base64Decode(saved));
    if (!create) {
      throw StateError('Schlüssel für die Sync-Einstellungen fehlt.');
    }
    final key = await _aes.newSecretKey();
    await _storage.write(
      key: _keyName,
      value: base64Encode(await key.extractBytes()),
    );
    return _cachedKey = key;
  }

  Future<String> encrypt(String name, String value) async {
    final box = await _aes.encrypt(
      utf8.encode(value),
      secretKey: await _key(create: true),
      aad: utf8.encode(name),
    );
    return prefix + base64Encode(box.concatenation());
  }

  Future<String> decrypt(String name, String value) async {
    if (!value.startsWith(prefix)) {
      throw const FormatException('Ungeschützte Sync-Einstellung');
    }
    final box = SecretBox.fromConcatenation(
      base64Decode(value.substring(prefix.length)),
      nonceLength: _aes.nonceLength,
      macLength: _aes.macAlgorithm.macLength,
    );
    return utf8.decode(
      await _aes.decrypt(
        box,
        secretKey: await _key(create: false),
        aad: utf8.encode(name),
      ),
    );
  }
}
