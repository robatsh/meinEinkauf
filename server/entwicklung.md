# Server entwickeln

[Zurück zum Server-Einstieg](README.md)

## Lokal entwickeln

Voraussetzungen unter Ubuntu sind Dart ab 3.10 (auch im Flutter-SDK
enthalten) und die SQLite-Laufzeitbibliothek `libsqlite3-0`.

```sh
cd server
dart pub get
dart run bin/server.dart
```

Der Server lauscht standardmäßig auf `127.0.0.1:8080`. Im Browser öffnet
`http://127.0.0.1:8080/register` das Registrierungsformular. Ein Konto
braucht ein Passwort mit mindestens 12 Zeichen. Solange es keinen
Serveradmin gibt, schreibt der Server beim Start einen **Setup-Code** ins
Terminal. Eigenes Konto registrieren, unter `/admin` anmelden und den
Code eingeben – dann ist das Konto Admin. Alternativ in einem zweiten
Terminal im gleichen Verzeichnis:

```sh
dart run bin/server.dart grant-admin admin@example.net
```

Das Konto muss dir gehören. Standardmäßig ist die E-Mail-Bestätigung
ausgeschaltet. Mit eingerichtetem Mailversand lässt sie sich unter
`/admin` aktivieren. Anmeldung unter
`http://127.0.0.1:8080/login`, Adminübersicht unter `/admin`.
Die Datenbank liegt standardmäßig unter `server/data/einkauf.sqlite3`.

Mit `adb reverse tcp:8080 tcp:8080` kann ein per USB verbundenes
Android-Gerät den Entwicklungsserver unter `127.0.0.1:8080` erreichen.

## Datenbank und Migrationen

Das Schema steht in `lib/schema.dart` als Liste von Migrationsschritten;
`PRAGMA user_version` hält den Stand. Beim Start werden fehlende Schritte
je in einer Transaktion ausgeführt. Datenbanken aus der Zeit vor den
Migrationen gelten als Version 1. Beim Schritt auf Version 2 werden
bestehende Sitzungen verworfen (einmal neu anmelden). Version 3 ergänzt
Geräteschlüssel, Schlüsselepochen, Umschläge und `purge_seq`; alte
Einladungen haben keinen Schlüsselbund. Version 4 entwertet offene Einladungen
bei ausstehender Schlüsselrotation. Version 5 ergänzt API-Keys und den
Briefkasten, Version 6 die Reihenfolge der Statusmeldungen, Version 7
Admin-Einstellungen und E-Mail-Kontofunktionen. Version 8
speichert die Schlüsselepoche einer Einladung, Version 9 Fehlversuche für
die Anmeldesperre und das Sicherheitsprotokoll. Neue Schritte nur
anhängen, bestehende nie ändern.

Vor jeder Migration sichert der Server die Datenbank (siehe
[Update und Datensicherung](betrieb.md#update-und-datensicherung)); misslingt die
Sicherung, startet er nicht und lässt die Datenbank unverändert. Eine
Datenbank von einer neueren Serverversion öffnet er gar nicht – ein
versehentliches Zurückgehen auf ein älteres Image zerstört also nichts.

## Tests

```sh
cd server
dart test
```

Die Tests rufen den Handler direkt mit einer SQLite-Datenbank im Speicher
auf und brauchen kein Netzwerk.
