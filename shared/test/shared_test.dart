import 'package:mein_einkauf_shared/mein_einkauf_shared.dart';
import 'package:test/test.dart';

void main() {
  group('Hlc', () {
    test('Textform sortiert wie die Zeit', () {
      final a = Hlc(1000, 5, 'b');
      final b = Hlc(1001, 0, 'a');
      final c = Hlc(1001, 1, 'a');
      expect(a < b && b < c, isTrue);
      expect(Hlc.parse(c.toString()), c);
      expect(Hlc.zero < a, isTrue);
    });

    test('Uhr bleibt monoton, auch wenn die Wanduhr zurückspringt', () {
      var wall = DateTime.utc(2026, 12, 3, 12);
      final clock = HlcClock('dev', wallClock: () => wall);
      final first = clock.now();
      wall = wall.subtract(const Duration(hours: 1));
      final second = clock.now();
      expect(second > first, isTrue);
      expect(second.counter, 1);
    });

    test(
      'fremde Zeitstempel ziehen die Uhr mit, außer weit in der Zukunft',
      () {
        final wall = DateTime.utc(2026, 12, 3, 12);
        final clock = HlcClock('dev', wallClock: () => wall);
        final remote = Hlc(wall.millisecondsSinceEpoch + 1000, 3, 'x');
        clock.receive(remote);
        expect(clock.now() > remote, isTrue);
        final broken = Hlc(wall.millisecondsSinceEpoch + 86400000, 0, 'y');
        clock.receive(broken);
        expect(clock.now() < broken, isTrue);
      },
    );
  });

  group('RecordCipher', () {
    final key = HouseholdKey.generate();
    final cipher = RecordCipher(KeyRing.single(key));
    final hlc = Hlc(1733250000000, 0, 'dev').toString();

    test('Rundreise', () async {
      final change = await cipher.encrypt(
        entity: SyncEntity.item,
        id: 'abc',
        field: SyncField.content,
        hlc: hlc,
        content: {'list': 'l1', 'name': 'Mehl', 'quantity': 2, 'unit': 'kg'},
      );
      expect(change.data, isNot(contains('Mehl')));
      final parsed = SyncChange.fromJson(change.toJson());
      expect(await cipher.decrypt(parsed), {
        'list': 'l1',
        'name': 'Mehl',
        'quantity': 2,
        'unit': 'kg',
      });
    });

    test(
      'vertauschte Metadaten oder falscher Schlüssel werden erkannt',
      () async {
        final change = await cipher.encrypt(
          entity: SyncEntity.item,
          id: 'abc',
          field: SyncField.checked,
          hlc: hlc,
          content: {'list': 'l1', 'checked': true},
        );
        final moved = SyncChange(
          entity: change.entity,
          id: 'other',
          field: change.field,
          hlc: change.hlc,
          data: change.data,
        );
        expect(
          cipher.decrypt(moved),
          throwsA(isA<RecordDecryptionException>()),
        );
        expect(
          RecordCipher(KeyRing.single(HouseholdKey.generate())).decrypt(change),
          throwsA(isA<RecordDecryptionException>()),
        );
      },
    );
  });

  group('Protokoll', () {
    test('lehnt ungültige Änderungen ab', () {
      final valid = {
        'entity': 'item',
        'id': 'abc',
        'field': 'checked',
        'hlc': Hlc(1, 0, 'd').toString(),
        'data': 'AQID',
      };
      expect(SyncChange.fromJson(valid).key, 'item/abc/checked');
      for (final broken in [
        {...valid, 'entity': 'user'},
        {...valid, 'field': 'checked', 'entity': 'list'},
        {...valid, 'hlc': 'gestern'},
        {...valid, 'id': 'a/b'},
        {...valid, 'data': ''},
      ]) {
        expect(() => SyncChange.fromJson(broken), throwsFormatException);
      }
      expect(() => SyncRequest.fromJson({'since': -1}), throwsFormatException);
    });
  });

  group('InviteLink', () {
    test(
      'Einladungen mit mehrdeutigem Server oder eingebetteten Feldern ablehnen',
      () {
        final token = 'A' * 43;
        final key = HouseholdKey.generate().encoded;
        for (final base in [
          'https://name@example.net',
          'https://:443',
          'https://example.net:99999',
        ]) {
          expect(InviteLink.tryParse('$base/join#t=$token&k=$key'), isNull);
        }
        final app = Uri(
          scheme: 'meineinkauf',
          host: 'join',
          queryParameters: {
            's': 'https://example.net',
            't': 'x&t=$token',
            'k': key,
          },
        );
        expect(InviteLink.tryParse('$app'), isNull);
      },
    );

    test('Rundreise und Schlüssel nur im Fragment', () {
      final link = InviteLink(
        server: Uri.parse('https://einkauf.example.net'),
        token: 'A' * 43,
        key: HouseholdKey.generate(),
      );
      final text = link.toString();
      expect(Uri.parse(text).path, '/join');
      expect(Uri.parse(text).fragment, contains('k='));
      final parsed = InviteLink.parse(text);
      expect(parsed.server.toString(), 'https://einkauf.example.net');
      expect(parsed.token, link.token);
      expect(parsed.key, link.key);
      expect(
        InviteLink.parse(
          'http://127.0.0.1:8080/join#t=${'b' * 43}&k=${link.key.encoded}',
        ).server.toString(),
        'http://127.0.0.1:8080',
      );
      expect(InviteLink.tryParse('hallo'), isNull);
    });

    test('Adresse für die App: Rundreise, auch mit Pfad und Port', () {
      final link = InviteLink(
        server: Uri.parse('http://192.168.1.5:8080/einkauf'),
        token: 'A' * 43,
        key: HouseholdKey.generate(),
      );
      final app = link.toAppUri();
      expect(app.scheme, 'meineinkauf');
      expect(app.hasFragment, isFalse);
      final parsed = InviteLink.parse('$app');
      expect('$parsed', '$link');
      final intent = link.toAndroidIntent(
        package: 'de.meineinkauf.mein_einkauf',
        fallback: Uri.parse('https://x.example/app/'),
      );
      expect(intent, startsWith('intent://join?s='));
      expect(intent, contains(';scheme=meineinkauf;'));
      expect(intent, endsWith(';end'));
      expect(
        InviteLink.tryParse('meineinkauf://join?s=ftp://x&t=a&k=b'),
        isNull,
      );
      expect(InviteLink.tryParse('meineinkauf://other?s=https://x'), isNull);
    });
  });

  group('Schlüsselwechsel', () {
    test('neue Epoche verschlüsselt, alte bleiben lesbar', () async {
      final k1 = HouseholdKey.generate();
      final k2 = HouseholdKey.generate();
      final hlc = Hlc(1, 0, 'd').toString();
      final old = await RecordCipher(KeyRing.single(k1)).encrypt(
        entity: 'list',
        id: 'a',
        field: 'content',
        hlc: hlc,
        content: {'name': 'Alt'},
      );
      final both = RecordCipher(KeyRing({1: k1, 2: k2}));
      final fresh = await both.encrypt(
        entity: 'list',
        id: 'b',
        field: 'content',
        hlc: hlc,
        content: {'name': 'Neu'},
      );
      expect(RecordCipher.epochOf(old), 1);
      expect(RecordCipher.epochOf(fresh), 2);
      expect((await both.decrypt(old))['name'], 'Alt');
      expect((await both.decrypt(fresh))['name'], 'Neu');
      expect(
        RecordCipher(KeyRing.single(k1)).decrypt(fresh),
        throwsA(isA<MissingKeyException>()),
      );
    });

    test('Übergabe an ein Gerät und per Einladungsgeheimnis', () async {
      final ring = KeyRing({
        1: HouseholdKey.generate(),
        2: HouseholdKey.generate(),
      });
      final device = await DeviceKeyPair.generate();
      final restored = await DeviceKeyPair.decode(device.encodedSeed);
      expect(restored.publicKey, device.publicKey);
      expect(DeviceKeyPair.isValidPublicKey(device.publicKey), isTrue);

      final envelope = await KeySeal.forDevice(ring, device.publicKey);
      expect(
        (await KeySeal.openForDevice(envelope, restored)).toJson(),
        ring.toJson(),
      );
      final other = await DeviceKeyPair.generate();
      expect(
        KeySeal.openForDevice(envelope, other),
        throwsA(isA<RecordDecryptionException>()),
      );

      final secret = HouseholdKey.generate();
      final sealed = await KeySeal.withSecret(ring, secret);
      expect((await KeySeal.openWithSecret(sealed, secret)).currentEpoch, 2);
      expect(
        KeySeal.openWithSecret(sealed, HouseholdKey.generate()),
        throwsA(isA<RecordDecryptionException>()),
      );
    });

    test('Protokoll: purge und Antwortfelder', () {
      final request = SyncRequest.fromJson({
        'since': 3,
        'purge': [
          {'entity': 'item', 'id': 'x'},
        ],
      });
      expect(request.purge.single.id, 'x');
      final response = SyncResponse.fromJson({
        'cursor': 1,
        'more': false,
        'changes': [],
        'key_epoch': 3,
        'rotate': true,
      });
      expect(response.keyEpoch, 3);
      expect(response.rotate, isTrue);
      expect(
        SyncResponse.fromJson({
          'cursor': 1,
          'more': false,
          'changes': [],
        }).keyEpoch,
        1,
      );
    });
  });

  group('Briefkasten', () {
    test(
      'Artikel nur für das Zielgerät lesbar, nicht als Schlüsselbund',
      () async {
        final device = await DeviceKeyPair.generate();
        final other = await DeviceKeyPair.generate();
        final item = ApiItem(
          id: 'i1',
          keyId: 'k1',
          listId: 'l1',
          name: 'Schokolade',
          quantity: 1,
          from: 'Arthur',
          createdAt: DateTime.utc(2026, 12, 4, 12),
        );
        final sealed = await ItemSeal.forDevice(item, device.publicKey);
        final opened = await ItemSeal.openForDevice(sealed, device);
        expect(opened.toJson(), item.toJson());
        expect(
          ItemSeal.openForDevice(sealed, other),
          throwsA(isA<RecordDecryptionException>()),
        );
        expect(
          KeySeal.openForDevice(sealed, device),
          throwsA(isA<RecordDecryptionException>()),
        );
      },
    );

    test('Key-Format', () {
      expect(ApiProtocol.isToken('mek_${'a' * 43}'), isTrue);
      expect(ApiProtocol.isToken('mek_${'a' * 42}'), isFalse);
      expect(ApiProtocol.isToken('abc_${'a' * 43}'), isFalse);
    });
  });

  group('RecoveryCode', () {
    test('Anzeige, Eingabe und Schlüsselpaar passen zusammen', () async {
      final code = RecoveryCode.generate();
      final text = code.format();
      expect(text, matches(RegExp(r'^[0-9A-Z]{4}(-[0-9A-Z]{4}){5}$')));
      // Kleinschreibung, Leerzeichen, O statt 0 und l statt 1 gehen auch.
      final typed = text
          .toLowerCase()
          .replaceAll('-', ' ')
          .replaceAll('0', 'o')
          .replaceAll('1', 'l');
      final parsed = RecoveryCode.parse(typed)!;
      expect(parsed.bytes, code.bytes);
      expect(
        (await parsed.keyPair()).publicKey,
        (await code.keyPair()).publicKey,
      );
      expect(
        (await RecoveryCode.generate().keyPair()).publicKey,
        isNot((await code.keyPair()).publicKey),
      );
    });

    test('falsche Länge oder Zeichen werden abgelehnt', () {
      expect(RecoveryCode.parse('ABCD-EFGH'), isNull);
      expect(RecoveryCode.parse('U' * 24), isNull);
      expect(RecoveryCode.parse('0' * 24), isNotNull);
    });

    test('öffnet Umschläge wie ein Gerät', () async {
      final code = RecoveryCode.generate();
      final ring = KeyRing.single(HouseholdKey.generate(), 3);
      final pair = await code.keyPair();
      final sealed = await KeySeal.forDevice(ring, pair.publicKey);
      final again = await RecoveryCode.parse(code.format())!.keyPair();
      final opened = await KeySeal.openForDevice(sealed, again);
      expect(opened.currentEpoch, 3);
    });
  });

  group('AccountSecret', () {
    test('gleiche Eingabe, gleiches Ergebnis; E-Mail normalisiert', () async {
      final a = await AccountSecret.derive(
        'Anna@Example.net ',
        'pw-1234567890',
      );
      final b = await AccountSecret.derive('anna@example.net', 'pw-1234567890');
      expect(a.auth, b.auth);
      expect(a.keyPair.publicKey, b.keyPair.publicKey);
      expect(AccountSecret.isValidAuth(a.auth), isTrue);
      // Nachweis und Kontoschlüssel sind verschieden.
      expect(a.auth, isNot(a.keyPair.publicKey));
    });

    test('anderes Passwort oder andere E-Mail, anderes Ergebnis', () async {
      final a = await AccountSecret.derive('a@example.net', 'pw-1234567890');
      final b = await AccountSecret.derive('a@example.net', 'pw-1234567891');
      final c = await AccountSecret.derive('b@example.net', 'pw-1234567890');
      expect({a.auth, b.auth, c.auth}, hasLength(3));
    });

    test('Kontoschlüssel öffnet Umschläge wie ein Gerät', () async {
      final ring = KeyRing.single(HouseholdKey.generate());
      final secret = await AccountSecret.derive(
        'a@example.net',
        'geheim-12345',
      );
      final sealed = await KeySeal.forDevice(ring, secret.keyPair.publicKey);
      final again = await AccountSecret.derive('a@example.net', 'geheim-12345');
      final opened = await KeySeal.openForDevice(sealed, again.keyPair);
      expect(opened.currentEpoch, ring.currentEpoch);
    });
  });
}
