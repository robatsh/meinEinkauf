// Einkaufsmodus: Menge und „von wem“ unter dem Artikel.
import 'dart:convert';

import 'package:drift/drift.dart' show DatabaseConnection, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mein_einkauf/data/database.dart';
import 'package:mein_einkauf/data/units.dart';
import 'package:mein_einkauf/ui/shopping_mode_screen.dart';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  Future<(AppDatabase, String)> householdList() async {
    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    await db.setSetting(
      'sync.h.h1',
      jsonEncode({'email': 'anna.mueller@example.org'}),
    );
    final listId = await db.createList('Familie', household: 'h1');
    await db.addItem(listId, 'Tomaten', quantity: 1, unit: Unit.kilogram);
    await db.addItem(listId, 'Brot');
    return (db, listId);
  }

  Future<void> show(
    WidgetTester tester,
    AppDatabase db,
    String listId, {
    required bool showAuthors,
    String? me,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ShoppingModeScreen(
          db: db,
          listId: listId,
          title: 'Familie',
          showAuthors: showAuthors,
          me: me,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('zeigt Menge und wer eingetragen hat', (tester) async {
    final (db, listId) = await householdList();
    await show(tester, db, listId, showAuthors: true, me: 'ben@example.org');

    expect(find.text('Tomaten'), findsOneWidget);
    expect(find.text('1 kg'), findsOneWidget);
    expect(find.text('keine Menge'), findsOneWidget);
    expect(find.text('von Anna'), findsNWidgets(2));

    // Abhaken zeigt auch, wer abgehakt hat; das eigene Konto heißt „dir“.
    await show(
      tester,
      db,
      listId,
      showAuthors: true,
      me: 'anna.mueller@example.org',
    );
    await tester.tap(find.text('Brot'));
    await tester.pumpAndSettle();
    expect(find.text('von dir · abgehakt von dir'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('Schalter aus: keine Namen, Menge bleibt', (tester) async {
    final (db, listId) = await householdList();
    await show(tester, db, listId, showAuthors: false);

    expect(find.text('1 kg'), findsOneWidget);
    expect(find.textContaining('von '), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await db.close();
  });
}
