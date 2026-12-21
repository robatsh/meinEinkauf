# Mitmachen bei meinEinkauf

Danke für dein Interesse! Ideen und Fehler bitte als
[Issue](https://github.com/robatsh/meinEinkauf/issues) melden, Änderungen
als Pull Request.

## Grundregeln

- Sprache im Projekt ist Deutsch: Oberfläche, Doku, Kommentare und
  Commit-Nachrichten.
- Vor einem Pull Request müssen die Tests grün sein (siehe
  [Server](server/README.md#tests), [App](app/README.md#entwickeln) und
  [Shared](shared/README.md)). GitHub Actions prüft das bei jedem Push.
- Doku gehört ins Repository (`docs/`, die READMEs), nicht ins Wiki. Wer
  eine Funktion ändert, passt im selben Commit die Doku an.
- Datensatztypen, Feldgruppen, Einheitencodes und Datenbank-Migrationen
  werden nie umbenannt oder entfernt, nur ergänzt (siehe
  [Architektur](docs/architektur.md)).

## Versionen

Versionsnummern folgen dem Schema **Version.Feature.Fix**
([Semantic Versioning](https://semver.org/lang/de/)):

| Stelle | Wann erhöhen | Beispiel |
| --- | --- | --- |
| **Version** (1.x.x → 2.0.0) | Inkompatible Änderungen, z. B. am Sync-Protokoll, an der API für andere Apps oder wenn ältere Apps nicht mehr mit dem Server zusammenarbeiten | neues Verschlüsselungsformat |
| **Feature** (1.0.x → 1.1.0) | Neue Funktionen, abwärtskompatibel | MCP-Server, Alexa-Skill |
| **Fix** (1.0.0 → 1.0.1) | Fehlerbehebungen ohne neue Funktion | falsche Mengenumrechnung |

Beim Erhöhen einer Stelle fallen die Stellen rechts davon auf 0 zurück.
Im Zweifel die größere Stufe wählen. Ein veröffentlichter Tag wird nie
verschoben oder umbenannt, die nächste Version macht es richtig.

### Was die Nummer bedeutet

- **Der Tag `vX.Y.Z` gilt für das ganze Projekt.** Aus ihm baut GitHub
  Actions das Server-Image `ghcr.io/robatsh/meineinkauf` mit den Tags
  `:X.Y.Z`, `:X.Y` und `:latest` (Vorabversionen wie `v1.2.0-beta.1` ohne
  `:latest`). Der Stand von `main` erscheint laufend als `:edge`.
- **Die App-Version** (`version:` in `app/pubspec.yaml`, z. B.
  `1.0.0+16`) ändert sich nur, wenn sich die App ändert. Dann bekommt sie
  die Versionsnummer des Releases. Ein reines Server-Release lässt sie
  stehen und hängt den bisherigen APK erneut an, wie bei 1.0.1.
- **Die Build-Nummer** hinter dem `+` steigt mit jedem ausgelieferten APK
  um 1, auch wenn die Versionsnummer gleich bleibt. Android installiert
  ein Update nur mit höherer Build-Nummer (`versionCode`).

## Ein Release veröffentlichen

1. Auf `main` sind alle Änderungen committet und die Tests in GitHub
   Actions grün.
2. Nummer nach der Tabelle oben wählen. Ändert sich die App: `version:` in
   `app/pubspec.yaml` anpassen (Build-Nummer +1) und committen.
3. Ändert sich die App: APK bauen und **mit dem Release-Schlüssel**
   signieren (`android/key.properties`, siehe
   [App-README](app/README.md#entwickeln)). Ein anders signierter APK
   lässt sich nicht als Update installieren.
4. Tag setzen und pushen:

   ```sh
   git tag -a v1.1.0 -m "Version 1.1.0"
   git push origin v1.1.0
   ```

5. Warten, bis der Workflow „Docker-Image“ für den Tag grün ist.
6. GitHub-Release zum Tag anlegen, Notizen auf Englisch und Deutsch: was
   neu ist, wie man aktualisiert, und den APK `meinEinkauf-<Version>.apk`
   anhängen.
