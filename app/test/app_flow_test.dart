import 'package:drift/drift.dart' show DatabaseConnection, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mein_einkauf/data/database.dart';
import 'package:mein_einkauf/main.dart';
import 'package:mein_einkauf/ui/dialogs.dart';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  testWidgets('Neue Liste kann lokal oder im Haushalt angelegt werden', (
    tester,
  ) async {
    ({String name, String? household})? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showCreateListDialog(context, {
                  'familie': 'Familie',
                });
              },
              child: const Text('Dialog öffnen'),
            ),
          ),
        ),
      ),
    );

    for (final household in <String?>[null, 'familie']) {
      await tester.tap(find.text('Dialog öffnen'));
      await tester.pumpAndSettle();
      expect(find.text('Nur auf diesem Gerät'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Wocheneinkauf');
      if (household != null) {
        await tester.tap(find.text('Nur auf diesem Gerät'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Haushalt: Familie').last);
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.check_circle), findsOneWidget);
      }
      await tester.tap(find.text('Anlegen'));
      await tester.pumpAndSettle();
      expect(result, (name: 'Wocheneinkauf', household: household));
    }
  });

  testWidgets('Neue Liste: zuletzt gewählter Speicherort ist vorgeschlagen', (
    tester,
  ) async {
    ({String name, String? household})? result;
    String? suggested;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showCreateListDialog(context, {
                  'familie': 'Familie',
                  'wg': 'WG',
                }, suggested: suggested);
              },
              child: const Text('Dialog öffnen'),
            ),
          ),
        ),
      ),
    );

    // Vorschlag „WG“; ein nicht mehr verbundener Haushalt fällt auf
    // „Nur auf diesem Gerät“ zurück.
    for (final (given, expected) in <(String?, String?)>[
      ('wg', 'wg'),
      ('weg', null),
    ]) {
      suggested = given;
      await tester.tap(find.text('Dialog öffnen'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Getränke');
      await tester.tap(find.text('Anlegen'));
      await tester.pumpAndSettle();
      expect(result, (name: 'Getränke', household: expected));
    }
  });

  testWidgets('Liste anlegen, Artikel eintippen, abhaken, entfernen', (
    tester,
  ) async {
    // closeStreamsSynchronously: sonst wartet close() in der simulierten
    // Testzeit ewig auf das Aufräumen der Abfrage-Streams.
    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    await tester.pumpWidget(EinkaufApp(db: db));
    await tester.pumpAndSettle();

    // Leere Startseite → Liste anlegen
    await tester.tap(find.text('Liste anlegen'));
    await tester.pumpAndSettle();
    expect(find.text('Speicherort: Nur auf diesem Gerät'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Wocheneinkauf');
    await tester.tap(find.text('Anlegen'));
    await tester.pumpAndSettle();
    expect(find.text('Wocheneinkauf'), findsOneWidget);
    expect(find.text('Nur auf diesem Gerät'), findsOneWidget);

    final nameField = find.widgetWithText(TextField, 'Artikel');
    final quantityField = find.widgetWithText(TextField, 'Menge');

    // Getrennte Felder: Artikel, Menge, Einheit aus dem Menü
    await tester.enterText(nameField, 'Wasser');
    await tester.enterText(quantityField, '6');
    await tester.tap(find.text('Einh.'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fl').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Hinzufügen'));
    await tester.pumpAndSettle();
    expect(find.text('Wasser'), findsOneWidget);
    expect(find.text('6 Fl'), findsOneWidget);
    expect(find.text('Einh.'), findsOneWidget, reason: 'Felder zurückgesetzt');

    // Nur Artikelfeld + Enter; „2 kg Mehl“ wird trotzdem zerlegt
    for (final input in ['2 kg Mehl', 'Milch']) {
      await tester.enterText(nameField, input);
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pumpAndSettle();
    }
    expect(find.text('Mehl'), findsOneWidget);
    expect(find.text('2 kg'), findsOneWidget);

    // Abhaken (Hilfe und „Einkaufen“ kosten Platz: erst hinscrollen)
    await tester.scrollUntilVisible(
      find.text('Milch'),
      100,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Milch'), findsOneWidget);
    // Ohne Menge steht es ausdrücklich unter dem Namen.
    expect(find.text('keine Menge'), findsOneWidget);
    await tester.tap(find.text('Milch'));
    await tester.pumpAndSettle();
    expect(find.text('Erledigt (1)'), findsOneWidget);

    // Erledigte entfernen
    await tester.tap(find.text('Entfernen'));
    await tester.pumpAndSettle();
    expect(find.text('Milch'), findsNothing);
    expect(find.text('1 Artikel entfernt'), findsOneWidget);

    // Der Hinweis verschwindet von selbst …
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('1 Artikel entfernt'), findsNothing);

    // … und spätestens beim Verlassen der Liste.
    await tester.tap(find.text('Mehl'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Entfernen'));
    await tester.pumpAndSettle();
    expect(find.text('1 Artikel entfernt'), findsOneWidget);
    // (pageBack() kennt den BackButton aus material_ui noch nicht)
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(
      find.text('Nur auf diesem Gerät · 1 offen · 1 gesamt'),
      findsOneWidget,
    );
    expect(find.text('1 Artikel entfernt'), findsNothing);
    expect(find.text('Rückgängig'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('Bedienhilfe und Stift: bearbeiten und löschen sichtbar', (
    tester,
  ) async {
    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    await tester.pumpWidget(EinkaufApp(db: db));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Liste anlegen'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Wocheneinkauf');
    await tester.tap(find.text('Anlegen'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Artikel'), 'Milch');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();

    // Hilfe erklärt die Bedienung, bis man sie wegtippt.
    expect(find.text('So geht’s'), findsOneWidget);
    await tester.tap(find.text('Verstanden'));
    await tester.pumpAndSettle();
    expect(find.text('So geht’s'), findsNothing);
    expect(await db.setting('ui.list_hint_seen'), '1');

    // Stift öffnet den Dialog, dort steht „Löschen“ beschriftet.
    await tester.tap(find.byTooltip('„Milch“ bearbeiten'));
    await tester.pumpAndSettle();
    expect(find.text('Artikel bearbeiten'), findsOneWidget);
    await tester.tap(find.text('Löschen'));
    await tester.pumpAndSettle();
    expect(find.text('Milch'), findsNothing);
    expect(find.text('„Milch“ gelöscht'), findsOneWidget);
    await tester.tap(find.text('Rückgängig'));
    await tester.pumpAndSettle();
    expect(find.text('Milch'), findsOneWidget);

    // „Einkaufen“ steht beschriftet unten und öffnet den Einkaufsmodus.
    await tester.tap(find.widgetWithText(FilledButton, 'Einkaufen'));
    await tester.pumpAndSettle();
    expect(find.text('0 / 1'), findsOneWidget);
    // Auch im Einkaufsmodus: Menge (hier keine) unter dem Artikel.
    expect(find.text('keine Menge'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    await tester.pumpWidget(const SizedBox());
    await db.close();
  });
}
