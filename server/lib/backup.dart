import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

import 'schema.dart';

/// Eine Sicherung der Datenbank im Sicherungsordner.
typedef BackupFile = ({File file, DateTime createdAt, String reason, int size});

/// Sicherungen der SQLite-Datenbank (`VACUUM INTO`): vor jeder
/// Schema-Migration, täglich und auf Befehl.
///
/// `VACUUM INTO` schreibt eine vollständige, in sich stimmige Kopie, auch
/// während der Server läuft (anders als das Kopieren der Datei, bei dem
/// Änderungen aus dem WAL fehlen können). Die Kopie entsteht unter einem
/// temporären Namen und wird erst fertig umbenannt – eine halb
/// geschriebene Datei sieht nie wie eine Sicherung aus.
class Backups {
  Backups(this.directory, {this.warning});

  /// Nimmt [preferred], wenn der Server dort schreiben darf, sonst
  /// [fallback] mit einer Warnung. Typisch: [preferred] ist ein Ordner des
  /// Hosts (Bind-Mount), den Docker als root angelegt hat.
  factory Backups.choose(Directory preferred, Directory fallback) {
    try {
      preferred.createSync(recursive: true);
      final probe = File('${preferred.path}${Platform.pathSeparator}.probe');
      probe.writeAsStringSync('ok');
      probe.deleteSync();
      return Backups(preferred);
    } on FileSystemException catch (error) {
      return Backups(
        fallback,
        warning:
            'In ${preferred.path} darf der Server nicht schreiben '
            '(${error.osError?.message ?? error.message}). Sicherungen '
            'liegen deshalb in ${fallback.path}, also im selben Volume wie '
            'die Datenbank. Abhilfe auf dem Host: '
            'sudo chown 10001:10001 <Ordner>',
      );
    }
  }

  final Directory directory;

  /// Gesetzt, wenn der gewünschte Ordner nicht beschreibbar war.
  final String? warning;

  /// So viele Sicherungen je Anlass bleiben liegen.
  static const keep = {
    'taeglich': 7,
    'vor-update': 10,
    'manuell': 10,
    'vor-wiederherstellung': 5,
  };

  static final _name = RegExp(r'^einkauf-(\d{8})-(\d{6})-([a-z-]+)\.sqlite3$');

  /// Neue Sicherung aus [db]; räumt danach alte desselben Anlasses auf.
  File create(Database db, String reason) {
    directory.createSync(recursive: true);
    final now = DateTime.now().toUtc();
    String two(int n) => n.toString().padLeft(2, '0');
    final stamp =
        '${now.year}${two(now.month)}${two(now.day)}-'
        '${two(now.hour)}${two(now.minute)}${two(now.second)}';
    final target = File(
      '${directory.path}${Platform.pathSeparator}einkauf-$stamp-$reason.sqlite3',
    );
    final temp = File('${target.path}.tmp');
    if (temp.existsSync()) temp.deleteSync();
    db.execute('VACUUM INTO ?', [temp.path]);
    temp.renameSync(target.path);
    _prune(reason);
    return target;
  }

  /// Alle Sicherungen, neueste zuerst.
  List<BackupFile> list() {
    if (!directory.existsSync()) return const [];
    final result = <BackupFile>[];
    for (final entity in directory.listSync()) {
      if (entity is! File) continue;
      final match = _name.firstMatch(entity.uri.pathSegments.last);
      if (match == null) continue;
      final d = match.group(1)!;
      final t = match.group(2)!;
      final createdAt = DateTime.utc(
        int.parse(d.substring(0, 4)),
        int.parse(d.substring(4, 6)),
        int.parse(d.substring(6, 8)),
        int.parse(t.substring(0, 2)),
        int.parse(t.substring(2, 4)),
        int.parse(t.substring(4, 6)),
      );
      result.add((
        file: entity,
        createdAt: createdAt,
        reason: match.group(3)!,
        size: entity.lengthSync(),
      ));
    }
    result.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return result;
  }

  /// Letzte tägliche Sicherung älter als einen Tag (oder keine)?
  bool dailyDue() {
    final last = list().where((b) => b.reason == 'taeglich').firstOrNull;
    return last == null ||
        DateTime.now().toUtc().difference(last.createdAt) >=
            const Duration(hours: 23);
  }

  void _prune(String reason) {
    final limit = keep[reason];
    if (limit == null) return;
    final old = list().where((b) => b.reason == reason).skip(limit);
    for (final backup in old) {
      try {
        backup.file.deleteSync();
      } on FileSystemException {
        // Beim nächsten Mal wieder versuchen.
      }
    }
  }

  /// Muss die Datenbank migriert werden? Dann vorher sichern. Eine leere,
  /// neue Datenbank braucht keine Sicherung.
  static bool migrationPending(Database db) {
    final hasTables = db
        .select(
          "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'accounts'",
        )
        .isNotEmpty;
    return hasTables && userVersion(db) < schemaVersion;
  }

  /// Prüft eine Sicherung, bevor sie zurückgespielt wird. Liefert eine
  /// Fehlermeldung oder `null`.
  static String? check(File file) {
    if (!file.existsSync()) return 'Datei nicht gefunden: ${file.path}';
    final Database db;
    try {
      db = sqlite3.open(file.path, mode: OpenMode.readOnly);
    } on SqliteException catch (error) {
      return 'Keine SQLite-Datenbank: ${error.message}';
    }
    try {
      db.execute('PRAGMA trusted_schema = OFF');
      final ok = db.select('PRAGMA integrity_check').first.values.first;
      if (ok != 'ok') return 'Datei ist beschädigt: $ok';
      if (db
          .select(
            "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'accounts'",
          )
          .isEmpty) {
        return 'Das ist keine meinEinkauf-Datenbank.';
      }
      final version = userVersion(db);
      if (version > schemaVersion) {
        return 'Die Sicherung stammt von einer neueren Serverversion '
            '(Schema $version, dieser Server kennt $schemaVersion).';
      }
      return null;
    } on SqliteException catch (error) {
      return 'Datei ist beschädigt: ${error.message}';
    } finally {
      db.dispose();
    }
  }
}
