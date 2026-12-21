import 'package:drift/drift.dart' show DatabaseConnection, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:mein_einkauf/data/database.dart';
import 'package:mein_einkauf/sync/server_api.dart';
import 'package:mein_einkauf/sync/sync_service.dart';
import 'package:mein_einkauf/ui/sync_screen.dart';
import 'package:mein_einkauf_shared/mein_einkauf_shared.dart';

/// Geführte Einrichtung mit simuliertem Server (ohne Netz).
void main() {
  // Argon2 rechnet in Isolates mit Zeitüberwachung, die in der Testzeit
  // nicht funktioniert: vorab echt ableiten, in den Tests nachschlagen.
  final secrets = <String, AccountSecret>{};
  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    for (final (email, password) in const [
      ('oma@example.net', 'mein langes Passwort'),
      ('oma@example.net', 'ein ganz neues Passwort'),
    ]) {
      secrets['$email $password'] = await AccountSecret.derive(email, password);
    }
    ServerApi.deriveSecret = (email, password) async =>
        secrets['$email $password'] ??
        (throw StateError('Nicht vorab abgeleitet: $email'));
  });
  tearDownAll(() => ServerApi.deriveSecret = AccountSecret.derive);

  late List<String> requests;
  late http.Response Function(http.Request) respond;

  setUp(() {
    requests = [];
    respond = (_) => http.Response('{"status":"ok"}', 200);
    ServerApi.newClient = () => MockClient((request) async {
      requests.add('${request.method} ${request.url.path}');
      return respond(request);
    });
  });
  tearDown(() => ServerApi.newClient = http.Client.new);

  Future<AppDatabase> open(WidgetTester tester) async {
    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(home: SyncScreen(sync: SyncService(db))),
    );
    await tester.pumpAndSettle();
    return db;
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    // Bei gleichem Text (Überschrift und Knopf) den Knopf: er steht unten.
    final target = find.text(text).last;
    await tester.ensureVisible(target);
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets('Neu einrichten: Server wird vor den Anmeldedaten geprüft', (
    tester,
  ) async {
    final db = await open(tester);
    await tapText(tester, 'Ich richte es neu ein');
    expect(find.text('Schritt 1 von 4'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'einkauf.example.net');
    await tapText(tester, 'Weiter');
    expect(requests, ['GET /health', 'GET /api/v1/server-info']);
    expect(find.text('Server gefunden: einkauf.example.net'), findsOneWidget);
    expect(find.text('Schritt 2 von 4'), findsOneWidget);

    await tapText(tester, 'Nein, ich bin neu');
    await tester.enterText(
      find.widgetWithText(TextField, 'E-Mail-Adresse'),
      'oma@example.net',
    );
    await tester.enterText(find.widgetWithText(TextField, 'Passwort'), 'kurz');
    await tapText(tester, 'Konto erstellen');
    expect(find.textContaining('mindestens 12 Zeichen'), findsWidgets);

    await tester.enterText(
      find.widgetWithText(TextField, 'Passwort'),
      'mein langes Passwort',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Passwort wiederholen'),
      'mein langes Passwurt',
    );
    await tapText(tester, 'Konto erstellen');
    expect(find.text('Die beiden Passwörter sind nicht gleich.'), findsOne);
    // Nichts davon ging an den Server.
    expect(requests, ['GET /health', 'GET /api/v1/server-info']);

    // Zurück geht einen Schritt zurück, nicht aus dem Bildschirm.
    await tester.tap(find.byTooltip('Zurück'));
    await tester.pumpAndSettle();
    expect(find.text('Hast du schon ein Konto auf diesem Server?'), findsOne);

    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  /// Server mit Registrierung nur per Code, E-Mail-Bestätigung und
  /// Passwort-Reset; merkt sich die JSON-Körper.
  late Map<String, Map<String, Object?>> bodies;
  void restrictedServer() {
    bodies = {};
    respond = (request) {
      final path = request.url.path;
      if (request.body.isNotEmpty) {
        bodies[path] = jsonDecode(request.body) as Map<String, Object?>;
      }
      return switch (path) {
        '/api/v1/server-info' => http.Response(
          '{"registration":"restricted","password_reset":true,'
          '"email_verification":true}',
          200,
        ),
        '/api/v1/register' => http.Response(
          '{"registered":true,"verify":true}',
          201,
        ),
        '/api/v1/email/verify' ||
        '/api/v1/password/forgot' ||
        '/api/v1/password/reset' => http.Response('', 204),
        '/api/v1/login' => http.Response(
          '{"error":"Stopp für den Test."}',
          503,
        ),
        _ => http.Response('{"status":"ok"}', 200),
      };
    };
  }

  Future<void> toCredentials(
    WidgetTester tester, {
    required bool newAccount,
  }) async {
    await tapText(tester, 'Ich richte es neu ein');
    await tester.enterText(find.byType(TextField), 'einkauf.example.net');
    await tapText(tester, 'Weiter');
    await tapText(
      tester,
      newAccount ? 'Nein, ich bin neu' : 'Ja, ich habe schon ein Konto',
    );
  }

  testWidgets('Registrierung mit Code, dann E-Mail bestätigen', (tester) async {
    restrictedServer();
    final db = await open(tester);
    await toCredentials(tester, newAccount: true);
    await tester.enterText(
      find.widgetWithText(TextField, 'E-Mail-Adresse'),
      'oma@example.net',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Passwort'),
      'mein langes Passwort',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Passwort wiederholen'),
      'mein langes Passwort',
    );
    await tapText(tester, 'Konto erstellen');
    expect(find.text('Bitte den Registrierungscode eingeben.'), findsOne);

    await tester.enterText(
      find.widgetWithText(TextField, 'Registrierungscode'),
      ' Sommerwiese-42 ',
    );
    await tapText(tester, 'Konto erstellen');
    expect(bodies['/api/v1/register']!['code'], 'Sommerwiese-42');
    // Nur der abgeleitete Nachweis geht an den Server, nie das Passwort.
    expect(bodies['/api/v1/register']!, isNot(contains('password')));
    expect(
      AccountSecret.isValidAuth(bodies['/api/v1/register']!['auth']),
      isTrue,
    );
    expect(find.text('E-Mail-Adresse bestätigen'), findsOne);

    await tester.enterText(
      find.widgetWithText(TextField, 'Code aus der E-Mail'),
      '123456',
    );
    await tapText(tester, 'Bestätigen');
    expect(bodies['/api/v1/email/verify'], {
      'email': 'oma@example.net',
      'code': '123456',
    });
    // Danach meldet sich die App an (hier vom Testserver gestoppt).
    expect(requests.last, 'POST /api/v1/login');

    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('Passwort vergessen: Code anfordern, neues Passwort', (
    tester,
  ) async {
    restrictedServer();
    final db = await open(tester);
    await toCredentials(tester, newAccount: false);
    await tester.enterText(
      find.widgetWithText(TextField, 'E-Mail-Adresse'),
      'oma@example.net',
    );
    await tapText(tester, 'Passwort vergessen?');
    await tapText(tester, 'Code schicken');
    expect(bodies['/api/v1/password/forgot'], {'email': 'oma@example.net'});

    await tester.enterText(
      find.widgetWithText(TextField, 'Code aus der E-Mail'),
      '654321',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Neues Passwort'),
      'ein ganz neues Passwort',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Neues Passwort wiederholen'),
      'ein ganz neues Passwort',
    );
    await tapText(tester, 'Passwort ändern');
    final expected = secrets['oma@example.net ein ganz neues Passwort'];
    expect(bodies['/api/v1/password/reset'], {
      'email': 'oma@example.net',
      'code': '654321',
      'auth': expected!.auth,
      'account_key': expected.keyPair.publicKey,
    });
    // Zurück in der Anmeldung, das neue Passwort ist eingetragen.
    expect(find.text('Anmelden'), findsWidgets);
    expect(
      find.text('Passwort geändert. Du kannst dich jetzt anmelden.'),
      findsOne,
    );

    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('Schon ein Konto: Server, dann gleich anmelden', (tester) async {
    final db = await open(tester);
    await tapText(tester, 'Ich habe schon ein Konto');
    expect(find.text('Schritt 1 von 2'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'einkauf.example.net');
    await tapText(tester, 'Weiter');
    // Keine Frage „Hast du schon ein Konto?“ mehr.
    expect(find.text('Schritt 2 von 2'), findsOneWidget);
    expect(
      find.text('Hast du schon ein Konto auf diesem Server?'),
      findsNothing,
    );
    expect(find.text('Anmelden'), findsWidgets);

    // Zwei-Faktor-Anmeldung: Der Server fragt nach dem Code.
    final otps = <Object?>[];
    respond = (request) {
      if (request.url.path != '/api/v1/login') {
        return http.Response('{"status":"ok"}', 200);
      }
      final otp = (jsonDecode(request.body) as Map)['otp'];
      otps.add(otp);
      return http.Response(
        jsonEncode({
          'error': otp == null
              ? 'Gib den Code aus deiner Authenticator-App ein.'
              : 'Der Code stimmt nicht.',
          'code': otp == null
              ? AccountProtocol.codeSecondFactorTotp
              : AccountProtocol.codeSecondFactorInvalid,
        }),
        401,
      );
    };
    await tester.enterText(
      find.widgetWithText(TextField, 'E-Mail-Adresse'),
      'oma@example.net',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Passwort'),
      'mein langes Passwort',
    );
    await tester.tap(find.text('Anmelden').last);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Zwei-Faktor-Anmeldung'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Code'), '123456');
    await tester.tap(find.text('Bestätigen').last);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(otps, [null, '123456']);
    expect(find.text('Der Code stimmt nicht.'), findsOneWidget);
    await tester.tap(find.text('Abbrechen').last);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Zwei-Faktor-Anmeldung'), findsNothing);
    expect(otps, hasLength(2));

    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('Falsche Adresse: verständlicher Fehler, kein Weiterkommen', (
    tester,
  ) async {
    respond = (_) => http.Response('<html>Router</html>', 200);
    final db = await open(tester);
    await tapText(tester, 'Ich richte es neu ein');
    await tester.enterText(find.byType(TextField), 'fritz.box');
    await tapText(tester, 'Weiter');
    expect(find.textContaining('kein meinEinkauf-Server'), findsOneWidget);
    expect(find.text('Schritt 1 von 4'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('Einladung: unvollständiger Link wird erklärt', (tester) async {
    final db = await open(tester);
    await tapText(tester, 'Ich habe eine Einladung bekommen');
    expect(find.text('Schritt 1 von 3'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Einladungslink'),
      'https://einkauf.example.net/join#t=abc',
    );
    await tapText(tester, 'Weiter');
    expect(find.textContaining('kein vollständiger Einladungslink'), findsOne);
    expect(requests, isEmpty);

    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('Einladung: schon angemeldet, annehmen ohne Passwort', (
    tester,
  ) async {
    final server = Uri.parse('https://einkauf.example.net');
    final invite = InviteLink(
      server: server,
      token: 'einladungstoken-1234567890',
      key: HouseholdKey.generate(),
    );
    final sealed = (await tester.runAsync(
      () => KeySeal.withSecret(
        KeyRing.single(HouseholdKey.generate()),
        invite.key,
      ),
    ))!;
    final auth = <String, String?>{};
    respond = (request) {
      final path = request.url.path;
      auth[path] = request.headers['authorization'];
      return switch (path) {
        '/health' ||
        '/api/v1/server-info' => http.Response('{"status":"ok"}', 200),
        '/api/v1/devices/current/session' => http.Response(
          '{"token":"zweitetoken"}',
          200,
        ),
        '/api/v1/invitations/accept' => http.Response(
          jsonEncode({
            'id': 'h2',
            'name': 'Oma und Opa',
            'role': 'member',
            'keyring': sealed,
          }),
          200,
        ),
        _ => http.Response('{}', 503), // Abgleich darf scheitern
      };
    };
    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    final sync = SyncService(db);
    await tester.runAsync(
      () => sync.connect(
        SyncConfig(
          server: Uri.parse('https://EINKAUF.example.net/'),
          token: 'ersttoken',
          email: 'oma@example.net',
          householdId: 'h1',
          householdName: 'Familie',
          ring: KeyRing.single(HouseholdKey.generate()),
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: SyncScreen(sync: sync, invite: invite),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('schon als oma@example.net'), findsOneWidget);
    expect(find.text('E-Mail-Adresse'), findsNothing);

    await tester.tap(find.text('Einladung annehmen').last);
    // Schlüsselbund entschlüsseln und Haushalt speichern brauchen echte
    // Zeit, nicht nur Testzeit.
    for (var i = 0; i < 50 && find.text('Geschafft!').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Geschafft!'), findsOneWidget);
    expect(requests, isNot(contains('POST /api/v1/login')));
    expect(auth['/api/v1/devices/current/session'], 'Bearer ersttoken');
    expect(auth['/api/v1/invitations/accept'], 'Bearer zweitetoken');
    expect(
      sync.household('h2')?.config.value.token,
      'zweitetoken',
      reason: 'eigene Sitzung je Haushalt',
    );

    await tester.pumpWidget(const SizedBox());
    sync.dispose();
    // Wartezeiten des Abgleichs (Wiederholung nach Fehler) ablaufen lassen.
    await tester.pump(const Duration(minutes: 10));
    await db.close();
  });

  testWidgets('Einladung: anderes Konto führt zur normalen Anmeldung', (
    tester,
  ) async {
    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    respond = (request) => switch (request.url.path) {
      '/health' ||
      '/api/v1/server-info' => http.Response('{"status":"ok"}', 200),
      _ => http.Response('{}', 503),
    };
    final sync = SyncService(db);
    await tester.runAsync(
      () => sync.connect(
        SyncConfig(
          server: Uri.parse('https://einkauf.example.net'),
          token: 'ersttoken',
          email: 'oma@example.net',
          householdId: 'h1',
          householdName: 'Familie',
          ring: KeyRing.single(HouseholdKey.generate()),
        ),
      ),
    );
    final invite = InviteLink(
      server: Uri.parse('https://einkauf.example.net'),
      token: 'einladungstoken-1234567890',
      key: HouseholdKey.generate(),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: SyncScreen(sync: sync, invite: invite),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tap(find.text('Mit einem anderen Konto annehmen'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Hast du schon ein Konto auf diesem Server?'), findsOne);
    await tester.tap(find.byTooltip('Zurück'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Mit einem anderen Konto annehmen'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    sync.dispose();
    await db.close();
  });
}
