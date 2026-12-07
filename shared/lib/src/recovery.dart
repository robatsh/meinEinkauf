import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

import 'keys.dart';

/// Wiederherstellungsschlüssel: 120 Bit Zufall, angezeigt als 24 Zeichen
/// Crockford-Base32 in Vierergruppen (`K7QM-2XRT-…`).
///
/// Daraus entsteht per HKDF ein Geräteschlüsselpaar ([keyPair]); der
/// öffentliche Teil liegt beim Server, der Code nur beim Nutzer. Mit ihm
/// lassen sich die Umschläge öffnen, die der Server für diesen
/// „Gerät auf Papier“ aufbewahrt ([KeySeal.openForDevice]).
class RecoveryCode {
  RecoveryCode._(List<int> bytes) : bytes = List.unmodifiable(bytes);

  static const byteLength = 15;
  static const _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
  static const _info = 'meinEinkauf/recovery-key/v1';

  final List<int> bytes;

  factory RecoveryCode.generate() {
    final random = Random.secure();
    return RecoveryCode._(
      List.generate(byteLength, (_) => random.nextInt(256)),
    );
  }

  /// Liest einen eingetippten Code: Groß-/Kleinschreibung, Leerzeichen und
  /// Bindestriche egal, O wie 0, I und L wie 1. `null` bei falscher Länge
  /// oder unbekannten Zeichen.
  static RecoveryCode? parse(String text) {
    final clean = text
        .toUpperCase()
        .replaceAll(RegExp(r'[\s-]'), '')
        .replaceAll('O', '0')
        .replaceAll(RegExp('[IL]'), '1');
    if (clean.length != byteLength * 8 ~/ 5) return null;
    var buffer = 0;
    var bits = 0;
    final bytes = <int>[];
    for (final char in clean.split('')) {
      final value = _alphabet.indexOf(char);
      if (value < 0) return null;
      buffer = (buffer << 5) | value;
      bits += 5;
      if (bits >= 8) {
        bits -= 8;
        bytes.add((buffer >> bits) & 0xff);
      }
    }
    return RecoveryCode._(bytes);
  }

  /// Anzeigeform in Vierergruppen.
  String format() {
    final chars = StringBuffer();
    var buffer = 0;
    var bits = 0;
    for (final byte in bytes) {
      buffer = (buffer << 8) | byte;
      bits += 8;
      while (bits >= 5) {
        bits -= 5;
        chars.write(_alphabet[(buffer >> bits) & 31]);
      }
    }
    final text = chars.toString();
    return [
      for (var i = 0; i < text.length; i += 4) text.substring(i, i + 4),
    ].join('-');
  }

  /// Das zugehörige Schlüsselpaar (immer dasselbe für denselben Code).
  Future<DeviceKeyPair> keyPair() async {
    final seed = await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
      secretKey: SecretKey(bytes),
      nonce: const [],
      info: utf8.encode(_info),
    );
    return DeviceKeyPair.fromSeed(await seed.extractBytes());
  }

  @override
  String toString() => 'RecoveryCode(…)';
}
