import 'package:drift/drift.dart' show DatabaseConnection, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mein_einkauf/data/database.dart';
import 'package:mein_einkauf/sync/server_api.dart' show TransportPolicy;
import 'package:mein_einkauf/sync/sync_service.dart';
import 'package:mein_einkauf/ui/sync_screen.dart';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late AppDatabase db;
  late SyncService sync;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    sync = SyncService(db);
    SyncService.developerMode.value = false;
    TransportPolicy.lanHttp.value = false;
  });

  tearDown(() => db.close());

  testWidgets('Siebenmal auf die Version: Entwickleroptionen', (tester) async {
    await tester.pumpWidget(MaterialApp(home: AboutScreen(sync: sync)));
    expect(find.text('Entwickleroptionen'), findsNothing);
    expect(find.text('Entwicklung: HTTP im Heimnetz'), findsNothing);

    for (var i = 0; i < AboutScreen.taps - 1; i++) {
      await tester.tap(find.text('Version'));
      await tester.pump();
    }
    expect(
      find.text('Noch 1 Schritt, dann bist du Entwickler.'),
      findsOneWidget,
    );
    expect(SyncService.developerMode.value, isFalse);

    await tester.tap(find.text('Version'));
    await tester.pumpAndSettle();
    expect(SyncService.developerMode.value, isTrue);
    expect(await db.setting(SyncService.developerKey), '1');
    expect(find.text('Entwicklung: HTTP im Heimnetz'), findsOneWidget);

    // HTTP im Heimnetz an, dann Entwickleroptionen aus: beides aus.
    await tester.tap(find.text('Entwicklung: HTTP im Heimnetz'));
    await tester.pumpAndSettle();
    expect(TransportPolicy.lanHttp.value, isTrue);
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(SyncService.developerMode.value, isFalse);
    expect(TransportPolicy.lanHttp.value, isFalse);
    expect(find.text('Entwicklung: HTTP im Heimnetz'), findsNothing);
  });

  testWidgets('Eigene Lizenz und Lizenzen der verwendeten Software', (
    tester,
  ) async {
    await tester.pumpWidget(MaterialApp(home: AboutScreen(sync: sync)));
    await tester.tap(find.text('Lizenz'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Copyright (c) 2026 LWL3BN'), findsOneWidget);
    await tester.tap(find.text('Schließen'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Lizenzen der verwendeten Software'));
    await tester.pumpAndSettle();
    expect(find.byType(LicensePage), findsOneWidget);
  });

  test('Lizenztexte des QR-Lesers liegen der App bei', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final (file, text) in const [
      ('zxing-cpp', 'Apache License'),
      ('zint', 'Robin Stuart'),
      ('stb', 'Sean Barrett'),
    ]) {
      expect(
        await rootBundle.loadString('assets/licenses/$file.txt'),
        contains(text),
      );
    }
  });
}
