// Rechtstexte: sichere Formatierung, Entwurf/Veröffentlichen, Seiten.
import 'package:mein_einkauf_server/accounts.dart';
import 'package:mein_einkauf_server/markdown_lite.dart';
import 'package:mein_einkauf_server/server.dart';
import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('Formatierung', () {
    test('Überschriften, Absätze mit Zeilenumbruch, Listen, fett, Links', () {
      final html = renderMarkdown(
        '# Kontakt\nAnna Muster\nHauptstr. 1\n\n'
        '- **fett** und [Mail](mailto:a@example.org)\n'
        '- [Web](https://example.org/a?b=1&c=2)\n',
      );
      expect(html, contains('<h2>Kontakt</h2>'));
      expect(html, contains('<p>Anna Muster<br>Hauptstr. 1</p>'));
      expect(html, contains('<li><strong>fett</strong> und '));
      expect(html, contains('<a href="mailto:a@example.org"'));
      expect(html, contains('href="https://example.org/a?b=1&amp;c=2"'));
    });

    test('HTML und gefährliche Links erscheinen nur als Text', () {
      final html = renderMarkdown(
        '<script>alert(1)</script>\n'
        '[x](javascript:alert(1))\n'
        '[y](https://example.org/"onmouseover="alert(1))',
      );
      expect(html, isNot(contains('<script')));
      expect(html, contains('&lt;script&gt;'));
      expect(html, isNot(contains('href="javascript')));
      expect(html, isNot(contains('" onmouseover')));
      expect(html, isNot(contains('"onmouseover="')));
    });
  });

  group('Seiten und Verwaltung', () {
    late Accounts accounts;
    late EinkaufServer server;
    late String admin;

    setUp(() async {
      accounts = Accounts(sqlite3.openInMemory());
      server = EinkaufServer(accounts, const [], registrationOpen: true);
      admin = await deviceAccount(server, 'chef@example.org');
      accounts.grantAdmin('chef@example.org');
    });

    Future<Response> save(Map<String, String> form) => server.handle(
      Request(
        'POST',
        Uri.parse('http://127.0.0.1:8080/admin/rechtliches'),
        body: form.entries
            .map((e) => '${e.key}=${Uri.encodeQueryComponent(e.value)}')
            .join('&'),
        headers: {
          'host': '127.0.0.1:8080',
          'origin': 'http://127.0.0.1:8080',
          'cookie': 'session=$admin',
          'content-type': 'application/x-www-form-urlencoded',
        },
      ),
    );

    Future<(int, String)> page(String path) async {
      final response = await call(server, 'GET', path);
      return (response.statusCode, await response.readAsString());
    }

    test('Entwurf bleibt privat, Veröffentlichen macht ihn sichtbar', () async {
      // Ohne Veröffentlichung: kein Impressum, Datenschutz als Vorlage.
      expect((await page('/impressum')).$1, 404);
      final (_, privacy) = await page('/datenschutz');
      expect(privacy, contains('Vorlage für den Betreiber'));
      expect(privacy, isNot(contains('href="/impressum"')));

      expect(
        (await save({
          'doc': 'impressum',
          'text': '# Angaben\r\nAnna Muster\r\nHauptstr. 1',
        })).statusCode,
        303,
      );
      expect((await page('/impressum')).$1, 404); // nur Entwurf

      await save({
        'doc': 'impressum',
        'text': '# Angaben\nAnna Muster\nHauptstr. 1',
        'veroeffentlichen': '1',
      });
      final (status, html) = await page('/impressum');
      expect(status, 200);
      expect(html, contains('Anna Muster<br>Hauptstr. 1'));
      expect(html, contains('Stand:'));
      // Fußzeile und Übersicht verlinken veröffentlichte Texte.
      expect((await page('/datenschutz')).$2, contains('href="/impressum"'));
      expect((await page('/rechtliches')).$2, contains('Impressum'));
      expect(accounts.securityEvents().first.detail, contains('Impressum'));

      // Eigene Datenschutzerklärung ersetzt die Vorlage.
      await save({
        'doc': 'datenschutz',
        'text': '# Verantwortlich\nAnna Muster',
        'veroeffentlichen': '1',
      });
      final (_, own) = await page('/datenschutz');
      expect(own, contains('Anna Muster'));
      expect(own, isNot(contains('Vorlage für den Betreiber')));

      // Zurücksetzen: wieder Vorlage, nicht veröffentlicht.
      await save({'doc': 'impressum', 'vorlage': '1'});
      expect((await page('/impressum')).$1, 404);
    });

    test('Leer veröffentlichen und zu lange Texte werden abgelehnt', () async {
      final empty = await save({
        'doc': 'impressum',
        'text': '  ',
        'veroeffentlichen': '1',
      });
      expect(await empty.readAsString(), contains('leerer Text'));
      final long = await save({'doc': 'impressum', 'text': 'x' * 50001});
      expect(await long.readAsString(), contains('höchstens'));
      expect(accounts.flag('legal_impressum_published'), isFalse);
      // Lange Texte mit Umlauten (URL-kodiert ein Vielfaches) gehen durch.
      final umlauts = await save({
        'doc': 'datenschutz',
        'text': 'Ä' * 50000,
        'veroeffentlichen': '1',
      });
      expect(umlauts.statusCode, 303);
    });

    test('Verwaltungsseite zeigt Vorlagen und Formatierungshilfe', () async {
      final response = await server.handle(
        Request(
          'GET',
          Uri.parse('http://127.0.0.1:8080/admin/rechtliches'),
          headers: {'cookie': 'session=$admin'},
        ),
      );
      final html = await response.readAsString();
      expect(response.statusCode, 200);
      expect(html, contains('Erlaubte Formatierung'));
      expect(html, contains('Angaben gemäß § 5 DDG'));
      expect(html, contains('Nutzungsbedingungen'));
    });
  });
}
