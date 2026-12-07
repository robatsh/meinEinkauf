import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';

import 'keys.dart';

/// E-Mail-Adresse in der Form, die Server und App gleich behandeln.
String normalizeEmail(String email) => email.trim().toLowerCase();

/// Was aus E-Mail und Passwort auf dem Gerät entsteht (wie bei Bitwarden):
///
/// * [auth]: Anmeldenachweis. Nur er geht an den Server, der davon
///   wiederum nur einen Hash speichert. Aus ihm lässt sich weder das
///   Passwort noch der Kontoschlüssel errechnen.
/// * [keyPair]: Kontoschlüssel. Ein „Gerät“, dessen privater Teil nie
///   gespeichert wird: Wer sich mit dem Passwort anmeldet, kann ihn jedes
///   Mal neu ableiten und damit die Schlüsselbunde seiner Haushalte öffnen,
///   die seine Geräte für ihn beim Server hinterlegt haben.
///
/// Argon2id (19 MiB, 2 Durchläufe, wie für Passwörter empfohlen) über das
/// Passwort mit einem Salz aus der E-Mail-Adresse, danach HKDF-SHA256 für
/// die beiden Teile.
class AccountSecret {
  AccountSecret._(this.auth, this.keyPair);

  /// Version des Verfahrens (Spalte `kdf` beim Server).
  static const version = 1;

  final String auth;
  final DeviceKeyPair keyPair;

  static final _argon2 = DartArgon2id(
    parallelism: 1,
    memory: 19456,
    iterations: 2,
    hashLength: 32,
  );

  static Future<AccountSecret> derive(String email, String password) async {
    final salt = await Sha256().hash(
      utf8.encode('meinEinkauf/account/v1:${normalizeEmail(email)}'),
    );
    final master = await _argon2.deriveKeyFromPassword(
      password: password,
      nonce: salt.bytes,
    );
    Future<List<int>> part(String info) async {
      final key = await Hkdf(
        hmac: Hmac.sha256(),
        outputLength: 32,
      ).deriveKey(secretKey: master, nonce: const [], info: utf8.encode(info));
      return key.extractBytes();
    }

    return AccountSecret._(
      base64UrlEncode(
        await part('meinEinkauf/account-auth/v1'),
      ).replaceAll('=', ''),
      await DeviceKeyPair.fromSeed(await part('meinEinkauf/account-key/v1')),
    );
  }

  /// Form eines Anmeldenachweises (32 Byte Base64url ohne Auffüllung).
  static bool isValidAuth(Object? value) =>
      value is String && RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(value);

  @override
  String toString() => 'AccountSecret(…)';
}
