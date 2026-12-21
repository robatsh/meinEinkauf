# Flutter-App

Die App für die Einkaufslisten: Android und Web (Browser). Funktioniert
rein lokal; optional gemeinsame Listen über den eigenen Server.

## Funktionen

Die [Funktionsübersicht](../docs/funktionsuebersicht.md#app-für-android-und-browser)
beschreibt die Bedienung und die Voraussetzungen für gemeinsame Listen.

- Mehrere Listen anlegen, umbenennen, löschen.
- Eingabe mit eigenen Feldern für Artikel, Menge und Einheit (Einheit aus
  festem Katalog). Wer „2 kg Mehl“ ins Artikelfeld tippt, bekommt es
  trotzdem in die Felder zerlegt.
- Antippen hakt ab, der Stift (oder lange drücken) bearbeitet, wischen löscht
  (mit „Rückgängig“). Ein Hinweis beim ersten Öffnen erklärt das.
- Abgehakte Artikel gesammelt entfernen.
- Einkaufsmodus mit großen Feldern; der Bildschirm bleibt dabei an.
- **Konto:** Registrierung mit Registrierungscode, wenn der Server das
  verlangt; E-Mail-Bestätigung per Code; „Passwort vergessen?“ bei der
  Anmeldung und im Profil (Code aus der E-Mail; in der Webversion auch
  über den Link).
- **Profil** (rundes Symbol oben rechts auf jeder Hauptseite, ein Punkt
  zeigt Verbindungsprobleme): Konto (Geräte, Passwort ändern, Meine Daten,
  Abmelden, Konto löschen, nach Abmeldung „Erneut anmelden“), Haushalte und
  App-Einstellungen an einem Ort – in der App und der Webversion gleich.
- **Gemeinsam einkaufen** (Profil → „Einrichten oder Einladung annehmen“): Konto auf dem eigenen
  Server, Haushalt anlegen oder einer Einladung folgen (QR-Code in der App
  scannen oder Link einfügen). Verbundene Geräte gleichen Änderungen
  automatisch ab und holen Offline-Änderungen später nach. Inhalte werden
  auf dem Gerät verschlüsselt. Eine
  geteilte Liste zeigt unter dem Namen ihren Haushalt; antippen öffnet ihn
  (Mitglieder, Einladen, Verbundene Apps).
- **Listen verschieben:** Über die Listenoptionen zwischen lokalem
  Speicher und verbundenen Haushalten wechseln.
- **Verbundene Apps** (Haushalt → „Verbundene Apps“): Verwalter erstellen
  pro Liste einen API-Key. Andere Apps setzen damit Artikel auf die Liste
  und erfahren auf Wunsch, ob sie gekauft wurden. Die App holt diese
  Artikel aus dem verschlüsselten Briefkasten des Servers ab
  ([Server-README](../server/README.md#api-für-externe-apps)).
- Gleiche Artikel stehen in einer Zeile, Mengen werden addiert, darunter
  steht, wer was wünscht: „Schokolade 2 – Arthur 1 · Oma 1“.

## Design

Folgt dem System: Material 3, Farben aus dem Android-Farbschema
(Material You, ab Android 12), heller/dunkler Modus wie im System.

## Unabhängigkeit

- Keine Google-Dienste, kein Tracking. Konten nur auf dem eigenen Server
  und nur, wenn man gemeinsam einkaufen will.
- Die App nutzt die Netzwerkverbindung für den eigenen Server. Neben
  HTTPS sind lokale Entwicklungsverbindungen möglich. Android erlaubt
  HTTP zu privaten IPv4-Adressen im Entwicklungsmodus oder wenn die
  Route zur konkreten Adresse über das aktive VPN führt. Die Webversion
  kann ihre eigene Herkunftsadresse verwenden.
- Android verschlüsselt Gerätetoken, Haushaltsschlüssel und privaten
  Geräteschlüssel in SQLite mit AES-GCM. Der Android-Keystore schützt den
  dafür verwendeten Schlüssel über `flutter_secure_storage`. Bestehende
  Installationen migrieren ihre Einstellungen beim Öffnen der Datenbank.
- Android-Cloud-Backup ist abgeschaltet (`allowBackup="false"`).
- Wenige Abhängigkeiten: `drift`/`drift_flutter` (SQLite), `material_ui`,
  `http`, `flutter_zxing` (QR-Scanner mit zxing-cpp, ohne Google ML Kit
  und Play-Dienste; Lizenztexte von zxing-cpp, zint und stb liegen unter
  `assets/licenses/`, Mikrofon- und Speicherrechte der Kamera-Pakete
  nimmt das Manifest wieder heraus) und das eigene Paket `../shared`
  (Protokoll, Verschlüsselung). Systemfarben, das Anlassen des Bildschirms
  und das Öffnen von Links sind ohne Plugin direkt in `MainActivity.kt`
  umgesetzt (Gegenstück: `lib/platform/system.dart`).

## Aufbau

- `lib/data/database.dart` – Drift-Datenbank: UUIDs, HLC-Zeitstempel je
  Feldgruppe (Inhalt, Abhaken, Löschen), Löschen nur als Markierung,
  Ausgangswarteschlange `sync_outbox`. Details in
  [Architektur](../docs/architektur.md#synchronisierung).
- `lib/sync/` – Serverzugang (`server_api.dart`), Abgleich
  (`sync_service.dart`: Senden, Abholen, Long-Polling, Wiederholen) und
  Datenbankseite (`sync_store.dart`: Konfliktregel pro Feldgruppe).
- `lib/data/units.dart` – Einheiten-Katalog mit festen Codes und Umrechnung.
- `lib/data/item_input.dart` – Zerlegen der Schnelleingabe, Mengenformat.
- `drift_schemas/`, `test/drift/` – gespeicherte Schema-Stände und
  generierte Migrationstests.
- `lib/ui/` – Startseite, Listenansicht, Einkaufsmodus, Dialoge,
  `sync_screen.dart` (Gemeinsam einkaufen).
- `web/` – Hülle der Webversion; `sqlite3.wasm` und `drift_worker.js`
  gehören zu sqlite3 3.9.2 bzw. drift 2.35.4 und müssen bei
  Paket-Updates mit erneuert werden (GitHub-Releases der Pakete).

## Entwickeln

Die folgenden Befehle im Verzeichnis `app/` ausführen. Der Stand wurde
mit Flutter 3.50.1 und Dart 3.14.0 geprüft. Für den Android-Build wird
zusätzlich ein eingerichtetes Android-SDK benötigt.

Das aktuelle Datenbankschema ist Version 5. Beim Schritt auf Schema 2 bleiben
Listen und Artikel erhalten. Die Migration ordnet bekannte bisherige
Einheiten dem Katalog zu. Freitext
ohne passende Katalogeinheit entfällt, die zugehörige Menge bleibt erhalten.

Datenbank-Änderungen: Tabellen anpassen, `schemaVersion` erhöhen,
`dart run drift_dev make-migrations` ausführen, Migrationsschritt in
`database.dart` schreiben und den generierten Test in `test/drift/` mit
Beispieldaten füllen.

```sh
flutter pub get
dart run build_runner build   # nach Änderungen an database.dart
flutter analyze
flutter test                  # Sync-Ende-zu-Ende-Test läuft nur mit Server auf :8099
flutter run                   # Emulator oder per USB angeschlossenes Handy
flutter build apk --release   # installierbare APK
flutter build web --release --base-href /app/ --no-web-resources-cdn
```

Signieren: Liegt `android/key.properties` vor (nicht im Repo, siehe
`android/.gitignore`), signiert der Release-Build mit diesem Schlüssel,
sonst mit dem Debug-Schlüssel. Inhalt: `storeFile`, `storePassword`,
`keyAlias`, `keyPassword`. Updates lassen sich nur mit demselben Schlüssel
installieren – Schlüsseldatei und Passwort sicher aufbewahren.

Webversion: Der Server liefert `build/web` unter `/app/` aus
(`EINKAUF_WEB`, siehe [Server-README](../server/README.md)).
`--no-web-resources-cdn` bündelt CanvasKit, damit der Browser nichts von
Google-Servern lädt.

Sync lokal testen: Server mit `EINKAUF_PORT=8099` starten. Im Emulator
heißt der Rechner `10.0.2.2:8099`, im Browser `127.0.0.1:8099`.

Die APK liegt unter `build/app/outputs/flutter-apk/app-release.apk`.

### Test-App „meinEinkauf Dev“

Mit `MEINEINKAUF_DEV=1` entsteht statt der echten App die Test-App
**meinEinkauf Dev** (App-ID `de.meineinkauf.mein_einkauf.dev`). Sie läuft
neben der echten App, hat eigene Daten und wird mit dem nicht geheimen
Test-Schlüssel aus `android/test-signing/` signiert:

```sh
MEINEINKAUF_DEV=1 flutter build apk --release
```

Im Dev-Repo baut der Workflow „Test-APK“ sie automatisch: bei Pull
Requests als Download am Lauf, nach jedem Push auf `main` als
Vorabversion **dev** unter „Releases“ (`meinEinkauf-Dev.apk`). Neue
Test-APKs lassen sich als Update über die alte installieren.
