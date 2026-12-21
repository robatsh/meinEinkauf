import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:mein_einkauf_server/accounts.dart';
import 'package:mein_einkauf_server/backup.dart';
import 'package:mein_einkauf_server/server.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:sqlite3/open.dart';
import 'package:sqlite3/sqlite3.dart';

Future<void> main(List<String> args) async {
  final env = Platform.environment;
  final host = env['EINKAUF_BIND'] ?? '127.0.0.1';
  final port = int.parse(env['EINKAUF_PORT'] ?? '8080');
  final allowLanHttp = env['EINKAUF_DEV_ALLOW_LAN_HTTP'] == '1';
  // Die Adresse, unter der eine Anfrage ankommt, erlaubt der Server immer.
  // EINKAUF_ORIGIN nennt weitere Adressen, durch Komma oder Leerzeichen
  // getrennt, z. B. wenn ein Proxy den Host-Header umschreibt.
  final origins = <Uri>[];
  for (final value in (env['EINKAUF_ORIGIN'] ?? '').split(RegExp(r'[,\s]+'))) {
    if (value.isEmpty) continue;
    final origin = Uri.tryParse(value);
    if (origin == null ||
        !origin.hasAuthority ||
        origin.host.isEmpty ||
        !['http', 'https'].contains(origin.scheme) ||
        !['', '/'].contains(origin.path) ||
        origin.hasQuery ||
        origin.hasFragment ||
        origin.userInfo.isNotEmpty ||
        (origin.scheme == 'http' &&
            !['127.0.0.1', 'localhost', '::1'].contains(origin.host) &&
            !(allowLanHttp && _isPrivateIpv4(origin.host)))) {
      stderr.writeln(
        'EINKAUF_ORIGIN: „$value“ ist keine gültige Adresse. Erlaubt sind '
        'HTTPS-Adressen und lokale HTTP-Adressen; privates LAN-HTTP erfordert '
        'EINKAUF_DEV_ALLOW_LAN_HTTP=1.',
      );
      exitCode = 64;
      return;
    }
    origins.add(origin);
  }
  final grant = args.length == 2 && args.first == 'grant-admin';
  final revoke = args.length == 2 && args.first == 'revoke-admin';
  final deleteTest =
      args.length >= 2 &&
      args.length <= 3 &&
      args.first == 'delete-accounts' &&
      RegExp(r'^@[^@\s]+\.[^@\s]+$').hasMatch(args[1]) &&
      (args.length == 2 || args[2] == '--yes');
  final backupNow = args.length == 1 && args.first == 'backup';
  final restore =
      (args.length == 2 || (args.length == 3 && args[2] == '--force')) &&
      args.first == 'restore';
  if (args.isNotEmpty &&
      !grant &&
      !revoke &&
      !deleteTest &&
      !backupNow &&
      !restore) {
    stderr.writeln(
      'Aufruf: einkauf-server [grant-admin E-MAIL | revoke-admin E-MAIL | '
      'delete-accounts @DOMAIN [--yes] | backup | restore DATEI [--force]]',
    );
    exitCode = 64;
    return;
  }
  final file = File(env['EINKAUF_DB'] ?? 'data/einkauf.sqlite3');
  await file.parent.create(recursive: true);
  if (Platform.isLinux) {
    open.overrideFor(
      OperatingSystem.linux,
      () => DynamicLibrary.open('libsqlite3.so.0'),
    );
  }
  final sep = Platform.pathSeparator;
  final backups = Backups.choose(
    Directory(env['EINKAUF_BACKUP_DIR'] ?? '${file.parent.path}${sep}backups'),
    Directory('${file.parent.path}${sep}backups-intern'),
  );
  if (backups.warning != null) stderr.writeln('Achtung: ${backups.warning}');
  if (restore) {
    exitCode = _restore(file, File(args[1]), backups, force: args.length == 3);
    return;
  }
  final db = sqlite3.open(file.path);
  try {
    db.execute('PRAGMA trusted_schema = OFF');
    if (backupNow) {
      stdout.writeln('Gesichert: ${backups.create(db, 'manuell').path}');
      return;
    }
    // Vor jedem Umbau der Datenbank sichern. Klappt das nicht (Platte
    // voll, keine Schreibrechte), startet der Server lieber nicht.
    if (Backups.migrationPending(db)) {
      try {
        final backup = backups.create(db, 'vor-update');
        stdout.writeln('Vor dem Update gesichert: ${backup.path}');
      } on Object catch (error) {
        stderr.writeln(
          'Sicherung vor dem Update fehlgeschlagen, Datenbank bleibt '
          'unverändert: $error',
        );
        exitCode = 1;
        return;
      }
    }
    final accounts = Accounts(db);
    if (deleteTest) {
      // Testkonten aufräumen: ohne --yes nur auflisten (Probelauf).
      final matches = accounts.accountsWithDomain(args[1]);
      for (final account in matches) {
        stdout.writeln('${account.email}  (${account.households} Haushalt(e))');
      }
      if (args.length == 2) {
        stdout.writeln(
          '${matches.length} Konto/Konten. Zum Löschen den Befehl mit '
          '--yes wiederholen.',
        );
        return;
      }
      var deleted = 0;
      for (final account in matches) {
        if (accounts.deleteAccount(account.id)) deleted++;
      }
      stdout.writeln('$deleted Konto/Konten gelöscht.');
      return;
    }
    if (grant) {
      final email = Accounts.normalizeEmail(args.last);
      final granted = accounts.grantAdmin(email);
      if (granted) {
        accounts.logSecurityEvent('admin', '$email (über die Kommandozeile)');
      }
      stdout.writeln(
        granted ? 'Adminrolle vergeben.' : 'Konto nicht gefunden.',
      );
      if (!granted) exitCode = 1;
      return;
    }
    if (revoke) {
      final email = Accounts.normalizeEmail(args.last);
      final account = accounts.accountByEmail(email);
      final result = account == null
          ? AdminChange.notFound
          : accounts.setAdmin(account['id'] as String, false);
      if (result == AdminChange.changed) {
        accounts.logSecurityEvent(
          'admin',
          '$email admin-entzogen (über die Kommandozeile)',
        );
      }
      stdout.writeln(switch (result) {
        AdminChange.changed => 'Adminrolle entzogen.',
        AdminChange.unchanged => 'Das Konto ist kein Serveradmin.',
        AdminChange.notFound => 'Konto nicht gefunden.',
        AdminChange.lastAdmin =>
          'Das ist der letzte aktive Serveradmin. Ernenne zuerst einen '
              'anderen (grant-admin), dann entziehe diesem die Rolle.',
      });
      if (result != AdminChange.changed) exitCode = 1;
      return;
    }
    final web = Directory(env['EINKAUF_WEB'] ?? 'web');
    final server = EinkaufServer(
      accounts,
      origins,
      registrationOpen: (env['EINKAUF_REGISTRATION'] ?? 'open') == 'open',
      trustProxy: ProxyTrust.parse(env['EINKAUF_TRUST_PROXY']),
      authAttemptsPerMinute:
          int.tryParse(env['EINKAUF_AUTH_PER_MINUTE'] ?? '') ?? 20,
      webRoot: web.existsSync() ? web.absolute : null,
      backups: backups,
    );
    void dailyBackup() {
      try {
        if (backups.dailyDue()) backups.create(db, 'taeglich');
      } on Object catch (error) {
        stderr.writeln('Tägliche Sicherung fehlgeschlagen: $error');
      }
    }

    dailyBackup();
    // Aufbewahrungsfrist für API-Artikel, Status und Statistik.
    accounts.purgeApiData();
    accounts.purgeEmailCodes();
    accounts.purgeSecurityData();
    void purgeStale() {
      try {
        final purged = accounts.purgeStale();
        if (purged.households > 0) {
          accounts.logSecurityEvent(
            'aufraeumen',
            '${purged.households} verwaiste Haushalte automatisch gelöscht',
          );
        }
        if (purged.accounts > 0) {
          accounts.logSecurityEvent(
            'aufraeumen',
            '${purged.accounts} unbestätigte Konten automatisch gelöscht',
          );
        }
      } on Object catch (error) {
        stderr.writeln('Aufräumen fehlgeschlagen: $error');
      }
    }

    purgeStale();
    final purge = Timer.periodic(const Duration(hours: 1), (timer) {
      accounts.purgeEmailCodes();
      accounts.purgeSecurityData();
      purgeStale();
      dailyBackup();
      if (timer.tick % 24 == 0) accounts.purgeApiData();
    });
    final http = await shelf_io.serve(server.handle, host, port);
    // Länger als die Long-Polling-Wartezeit (SyncProtocol.waitSeconds).
    http.idleTimeout = const Duration(seconds: 60);
    stdout.writeln(
      'meinEinkauf lauscht auf ${http.address.address}:${http.port}',
    );
    if (server.webRoot != null) {
      stdout.writeln('Webversion aus ${server.webRoot!.path} unter /app/');
    }
    server.announceSetup();
    final shutdown = Completer<void>();
    final signals = [
      // SIGTERM lässt sich unter Windows nicht beobachten.
      for (final signal in [
        ProcessSignal.sigint,
        if (!Platform.isWindows) ProcessSignal.sigterm,
      ])
        signal.watch().listen((_) {
          if (!shutdown.isCompleted) shutdown.complete();
        }),
    ];
    await shutdown.future;
    purge.cancel();
    await http.close(force: true);
    for (final subscription in signals) {
      await subscription.cancel();
    }
  } finally {
    db.dispose();
  }
  // Offene Long-Polls (`wait`, bis zu 25 s) hielten den Prozess sonst am
  // Leben; Docker beendet ihn nach 10 s hart (Exit 137).
  exit(exitCode);
}

/// Spielt eine Sicherung zurück. Nur bei gestopptem Server: Die aktuelle
/// Datenbank wird vorher selbst gesichert.
int _restore(File db, File source, Backups backups, {required bool force}) {
  final problem = Backups.check(source);
  if (problem != null) {
    stderr.writeln(problem);
    return 1;
  }
  final wal = File('${db.path}-wal');
  if (!force && wal.existsSync() && wal.lengthSync() > 0) {
    stderr.writeln(
      'Die Datenbank ist noch geöffnet (läuft der Server?). Erst den Server '
      'stoppen, z. B. „docker compose stop einkauf“. Nach einem Absturz '
      'mit --force erzwingen.',
    );
    return 1;
  }
  if (db.existsSync()) {
    final current = sqlite3.open(db.path);
    try {
      current.execute('PRAGMA trusted_schema = OFF');
      stdout.writeln(
        'Bisheriger Stand gesichert: '
        '${backups.create(current, 'vor-wiederherstellung').path}',
      );
    } finally {
      current.dispose();
    }
  }
  final temp = File('${db.path}.restore');
  source.copySync(temp.path);
  for (final suffix in ['-wal', '-shm']) {
    final extra = File('${db.path}$suffix');
    if (extra.existsSync()) extra.deleteSync();
  }
  temp.renameSync(db.path);
  stdout.writeln(
    'Wiederhergestellt aus ${source.path}. Beim nächsten Start hebt der '
    'Server die Datenbank bei Bedarf auf den aktuellen Stand.',
  );
  return 0;
}

bool _isPrivateIpv4(String host) {
  final address = InternetAddress.tryParse(host);
  if (address == null ||
      address.type != InternetAddressType.IPv4 ||
      address.address != host) {
    return false;
  }
  final octets = address.rawAddress;
  return octets[0] == 10 ||
      (octets[0] == 172 && octets[1] >= 16 && octets[1] <= 31) ||
      (octets[0] == 192 && octets[1] == 168);
}
