import 'dart:io';

import 'package:mein_einkauf_server/accounts.dart';
import 'package:mein_einkauf_server/backup.dart';
import 'package:mein_einkauf_server/schema.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

void main() {
  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('einkauf-backup'));
  tearDown(() => temp.deleteSync(recursive: true));

  Database openDb() {
    final db = sqlite3.open('${temp.path}/einkauf.sqlite3');
    Accounts(db).setSetting('public_url', 'https://einkauf.example.net');
    return db;
  }

  test('Sicherung ist eine vollständige, prüfbare Kopie', () {
    final db = openDb();
    final backups = Backups(Directory('${temp.path}/backups'));
    final file = backups.create(db, 'manuell');
    db.dispose();
    expect(Backups.check(file), isNull);
    final copy = sqlite3.open(file.path);
    expect(
      copy.select("SELECT value FROM settings WHERE key = 'public_url'"),
      hasLength(1),
    );
    copy.dispose();
    final list = backups.list();
    expect(list.single.reason, 'manuell');
    expect(list.single.size, greaterThan(0));
    expect(backups.dailyDue(), isTrue);
    expect(
      Directory('${temp.path}/backups').listSync().map((e) => e.path),
      everyElement(isNot(endsWith('.tmp'))),
    );
  });

  test('Alte Sicherungen je Anlass werden aufgeräumt', () {
    final db = openDb();
    final dir = Directory('${temp.path}/backups')..createSync();
    for (var day = 1; day <= 9; day++) {
      File(
        '${dir.path}/einkauf-202601${day.toString().padLeft(2, '0')}'
        '-120000-taeglich.sqlite3',
      ).writeAsStringSync('x');
    }
    File(
      '${dir.path}/einkauf-20250101-120000-vor-update.sqlite3',
    ).writeAsStringSync('x');
    final backups = Backups(dir)..create(db, 'taeglich');
    db.dispose();
    final daily = backups.list().where((b) => b.reason == 'taeglich');
    expect(daily, hasLength(Backups.keep['taeglich']));
    expect(daily.first.createdAt.isAfter(DateTime.utc(2026, 1, 10)), isTrue);
    // Andere Anlässe bleiben unberührt.
    expect(backups.list().where((b) => b.reason == 'vor-update'), hasLength(1));
    expect(backups.dailyDue(), isFalse);
  });

  test('Migration steht an: nur bei bestehender, älterer Datenbank', () {
    final fresh = sqlite3.openInMemory();
    expect(Backups.migrationPending(fresh), isFalse);
    final db = openDb();
    expect(Backups.migrationPending(db), isFalse);
    db.execute('PRAGMA user_version = ${schemaVersion - 1}');
    expect(Backups.migrationPending(db), isTrue);
    db.dispose();
  });

  test('Nicht beschreibbarer Ordner: Ersatz im Volume mit Warnung', () {
    // Eine Datei, wo der Ordner sein sollte: dort kann nichts entstehen.
    final blocked = File('${temp.path}/host')..writeAsStringSync('x');
    final chosen = Backups.choose(
      Directory(blocked.path),
      Directory('${temp.path}/intern'),
    );
    expect(chosen.directory.path, endsWith('intern'));
    expect(chosen.warning, contains('chown 10001'));
    final ok = Backups.choose(
      Directory('${temp.path}/frei'),
      Directory('${temp.path}/intern'),
    );
    expect(ok.directory.path, endsWith('frei'));
    expect(ok.warning, isNull);
    expect(Directory('${temp.path}/frei').listSync(), isEmpty);
  });

  test('Prüfung lehnt fremde, kaputte und neuere Dateien ab', () {
    final junk = File('${temp.path}/junk.sqlite3')..writeAsStringSync('hallo');
    expect(Backups.check(junk), isNotNull);
    expect(Backups.check(File('${temp.path}/fehlt.sqlite3')), isNotNull);
    final other = sqlite3.open('${temp.path}/other.sqlite3')
      ..execute('CREATE TABLE t (x)');
    other.dispose();
    expect(
      Backups.check(File('${temp.path}/other.sqlite3')),
      contains('keine meinEinkauf-Datenbank'),
    );
    final db = openDb()..execute('PRAGMA user_version = ${schemaVersion + 1}');
    db.dispose();
    expect(
      Backups.check(File('${temp.path}/einkauf.sqlite3')),
      contains('neueren Serverversion'),
    );
  });
}
