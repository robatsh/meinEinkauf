# Mitmachen bei meinEinkauf

Schön, dass du da bist! Wir freuen uns über jede Rückmeldung, und dafür
musst du nicht programmieren können:

- **Fehler** und alles, was **nicht gut funktioniert** oder umständlich
  ist: [Fehler melden](https://github.com/robatsh/meinEinkauf/issues/new?template=fehler.yml)
- **Wünsche und Ideen**, auch unfertige:
  [Wunsch oder Idee](https://github.com/robatsh/meinEinkauf/issues/new?template=wunsch.yml)
- **Änderungen** am Code oder an der Doku: als Pull Request, Regeln unten.
- **Sicherheitslücken** bitte vertraulich, siehe [SECURITY.md](SECURITY.md).

Issues dürfen gern auch auf Englisch sein.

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

## Releases

Releases erstellt der Maintainer. Für Beitragende heißt das:

- Pull Requests gehen an `main` dieses Repos. Die Version in
  `app/pubspec.yaml` bitte nicht anheben, das passiert beim Release.
- Angenommene Änderungen erscheinen mit dem nächsten Release. Der Pull
  Request wird dann mit Hinweis auf die Version geschlossen. Er erscheint
  als „geschlossen“, nicht als „gemergt“, der Commit behält aber den
  Autor.
- Jedes Release bekommt Notizen auf Englisch und Deutsch, ein mit dem
  Release-Schlüssel signiertes APK `meinEinkauf-<Version>.apk` und die
  Server-Images (siehe oben).
