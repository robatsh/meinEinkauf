import 'package:mein_einkauf_server/accounts.dart';
import 'package:mein_einkauf_server/server.dart';
import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'helpers.dart';

/// Formular unter /admin, abgeschickt wie vom Browser.
Future<Response> admin(
  EinkaufServer s,
  String token,
  String path, [
  Map<String, String> form = const {},
]) => s.handle(
  Request(
    form.isEmpty ? 'GET' : 'POST',
    Uri.parse('http://127.0.0.1:8080/$path'),
    body: form.entries
        .map(
          (e) =>
              '${Uri.encodeQueryComponent(e.key)}='
              '${Uri.encodeQueryComponent(e.value)}',
        )
        .join('&'),
    headers: {
      'host': '127.0.0.1:8080',
      'origin': 'http://127.0.0.1:8080',
      'cookie': 'session=$token',
      'content-type': 'application/x-www-form-urlencoded',
    },
  ),
);

void main() {
  late Accounts accounts;
  late EinkaufServer s;

  setUp(() {
    accounts = Accounts(sqlite3.openInMemory());
    s = EinkaufServer(accounts, [
      Uri.parse('https://einkauf.example.net'),
    ], registrationOpen: true);
  });

  int daysAgo(int days) =>
      DateTime.now().subtract(Duration(days: days)).millisecondsSinceEpoch;

  void idle(String email, int days) => accounts.db.execute(
    'UPDATE accounts SET last_active_at = ? WHERE email = ?',
    [daysAgo(days), email],
  );

  /// Meldet alle Geräte eines Kontos ab.
  void dropDevices(String email) => accounts.db.execute(
    'DELETE FROM sessions WHERE account_id = '
    '(SELECT id FROM accounts WHERE email = ?)',
    [email],
  );

  test(
    'Haushalt ohne Gerät: erst nach der Frist automatisch gelöscht',
    () async {
      final anna = await deviceAccount(s, 'anna@example.net');
      final ben = await deviceAccount(s, 'ben@example.net');
      final verlassen = await createHousehold(s, anna);
      final aktiv = await createHousehold(s, ben);

      final all = accounts.adminHouseholds();
      expect(all, hasLength(2));
      expect(all.every((h) => h.members == 1 && h.devices == 1), isTrue);
      expect(accounts.orphanedHouseholds(), isEmpty);

      // Annas Gerät ist weg: verwaist, aber erst nach 90 Tagen ohne
      // Aktivität automatisch gelöscht (Vorgabe).
      dropDevices('anna@example.net');
      expect(accounts.orphanedHouseholds().single.id, verlassen);
      expect(accounts.orphanDays, 90);
      expect(accounts.purgeStale().households, 0);

      idle('anna@example.net', 91);
      idle('ben@example.net', 400); // Mit Gerät: bleibt trotz Inaktivität.
      final purged = accounts.purgeStale();
      expect(purged.households, 1);
      expect(accounts.adminHouseholds().single.id, aktiv);
      // Das Konto selbst bleibt; nur der unlesbare Haushalt ist weg.
      expect(accounts.accountByEmail('anna@example.net'), isNotNull);
    },
  );

  test('Frist „nie“: verwaiste Haushalte bleiben', () async {
    final anna = await deviceAccount(s, 'anna@example.net');
    await createHousehold(s, anna);
    dropDevices('anna@example.net');
    idle('anna@example.net', 1000);
    accounts.orphanDays = null;
    expect(accounts.purgeStale().households, 0);
    expect(accounts.orphanedHouseholds(), hasLength(1));
    accounts.orphanDays = 30;
    expect(accounts.purgeStale().households, 1);
  });

  test('Unbestätigte Konten verschwinden nach 7 Tagen', () async {
    for (final email in ['alt@example.net', 'neu@example.net']) {
      expect(
        await accounts.register(
          email,
          Secret.password(password),
          verified: false,
        ),
        isTrue,
      );
    }
    expect(
      await accounts.register('ok@example.net', Secret.password(password)),
      isTrue,
    );
    accounts.db.execute('UPDATE accounts SET created_at = ? WHERE email != ?', [
      daysAgo(8),
      'neu@example.net',
    ]);
    expect(accounts.purgeStale().accounts, 1);
    expect(accounts.accountByEmail('alt@example.net'), isNull);
    expect(accounts.accountByEmail('neu@example.net'), isNotNull);
    expect(accounts.accountByEmail('ok@example.net'), isNotNull);
    // Adresse wieder frei.
    expect(
      await accounts.register(
        'alt@example.net',
        Secret.password(password),
        verified: false,
      ),
      isTrue,
    );
  });

  test('Verwaltung: Haushalte anzeigen, Frist speichern, löschen', () async {
    await deviceAccount(s, 'chef@example.org');
    accounts.grantAdmin('chef@example.org');
    final web = (await accounts.login(
      'chef@example.org',
      Secret.password(password),
    )).token!;
    final anna = await deviceAccount(s, 'anna@example.net');
    final id = await createHousehold(s, anna);
    dropDevices('anna@example.net');

    final page = await (await admin(s, web, 'admin/haushalte')).readAsString();
    expect(page, contains('Alle Haushalte'));
    expect(page, contains('Zuhause'));
    expect(page, contains('Diesen Haushalt jetzt löschen'));
    expect(
      await (await admin(s, web, 'admin')).readAsString(),
      contains('1 Haushalt ohne angemeldetes Gerät'),
    );

    final saved = await admin(s, web, 'admin/haushalte', {'tage': 'aus'});
    expect(saved.statusCode, 303);
    expect(accounts.orphanDays, isNull);
    final invalid = await admin(s, web, 'admin/haushalte', {'tage': '7'});
    expect(await invalid.readAsString(), contains('Ungültige Eingabe'));

    final deleted = await admin(s, web, 'admin/haushalte-loeschen', {
      'ids': id,
    });
    expect(await deleted.readAsString(), contains('1 Haushalt gelöscht'));
    expect(accounts.adminHouseholds(), isEmpty);
    expect(
      accounts.securityEvents().map((e) => e.detail).join('\n'),
      contains('1 Haushalt gelöscht'),
    );
  });
}
