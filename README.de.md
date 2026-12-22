<p align="center">
  <img src="img/logo.svg" alt="meinEinkauf" width="420">
</p>

<p align="center">
  <b>Die Einkaufsliste für deinen Haushalt – privat, Ende-zu-Ende-verschlüsselt und selbst gehostet.</b><br>
  Android · Browser · eigener Server
</p>

<p align="center">
  <a href="README.md">🇬🇧 English</a> ·
  <a href="https://github.com/robatsh/meinEinkauf/releases">Download</a> ·
  <a href="server/README.md">Server betreiben</a> ·
  <a href="LICENSE">MIT-Lizenz</a>
</p>

<p align="center">
  <a href="https://github.com/robatsh/meinEinkauf/actions/workflows/tests.yml"><img src="https://github.com/robatsh/meinEinkauf/actions/workflows/tests.yml/badge.svg" alt="Tests"></a>
  <a href="https://github.com/robatsh/meinEinkauf/releases/latest"><img src="https://img.shields.io/github/v/release/robatsh/meinEinkauf" alt="Release"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="MIT"></a>
</p>

---

## Warum meinEinkauf?

Die meisten Einkaufslisten-Apps wollen ein Konto in einer fremden Cloud,
zeigen Werbung oder sammeln Daten. meinEinkauf macht es andersherum:

- **Ohne Konto nutzbar.** Lokale Listen liegen auf dem Handy oder im
  Browser – offline, ohne Anmeldung.
- **Mit dem Haushalt teilen, über den eigenen Server.** Ein kleiner
  Docker-Container mit SQLite, mehr nicht.
- **Der Server kann deine Listen nicht lesen.** Listen und Artikel werden
  auf dem Gerät verschlüsselt (AES-256-GCM). Der Server speichert nur
  Verschlüsseltes.
- **Anmelden, und alles ist da.** Wie bei einem Passwortmanager: Auf einem
  neuen Handy oder im Browser anmelden, und alle Haushalte erscheinen –
  die App sendet einen Anmeldenachweis. Nur bei der Umstellung eines alten
  Kontos fragt sie, ob sie das Passwort über HTTPS senden darf.
- **Kein Google, kein Tracking, keine Werbung.** Keine Play-Dienste, keine
  Push-Dienste, keine Analyse. Der QR-Scanner basiert auf zxing-cpp.

## Funktionen

- 📝 Mehrere Listen, Artikel mit Menge und Einheit – „2 kg Mehl“ eintippen, die App zerlegt es
- 🛒 Einkaufsmodus mit großen Bedienflächen; der Bildschirm bleibt an
- 👨‍👩‍👧 Haushalte mit Mitgliedern, Rollen und Einladungen per Link oder QR-Code
- 🔄 Abgleich nahezu in Echtzeit, offline weiterarbeiten, Zusammenführen pro Feld ohne Konflikte
- 🔐 Ende-zu-Ende-Verschlüsselung, optionale Zwei-Faktor-Anmeldung (Authenticator-App oder E-Mail), Wiederherstellungsschlüssel
- 🔗 API-Keys: Andere Apps (etwa eine Rezept-App) setzen Artikel auf eine Liste – weiterhin Ende-zu-Ende-verschlüsselt
- 📊 Monatsrückblick: was am häufigsten, was doppelt gekauft wurde
- 🎨 Material You, folgt hellem/dunklem Modus und den Systemfarben
- 🛠️ Verwaltung für Betreiber: Registrierung, SMTP, Aufräumen, Schutz vor Angriffen, Sicherungen, Rechtstexte

## Loslegen

**Nur die App:** APK unter [Releases](https://github.com/robatsh/meinEinkauf/releases) herunterladen und
mit lokalen Listen starten. Kein Server nötig.

**Gemeinsame Listen:** eigenen Server mit Docker Compose betreiben. Ein
fertiges Image gibt es als `ghcr.io/robatsh/meineinkauf` – siehe
[Schnellstart](server/README.md#schnellstart-mit-fertigem-image) oder die
[Schritt-für-Schritt-Anleitung](server/README.md#server-einrichten-schritt-für-schritt).
Der Server liefert auch die Webversion unter `/app/` aus.

## Dokumentation

| | |
| --- | --- |
| [Funktionsübersicht](docs/funktionsuebersicht.md) | Was App und Server können |
| [Architektur und Sicherheit](docs/architektur.md) | Verschlüsselung, Anmeldung, Sync-Protokoll, API-Keys |
| [Server](server/README.md) | Einrichtung, Verwaltung, REST-API, Updates und Sicherungen |
| [Tipps und Tricks](docs/tipps-und-tricks.md) | Schnelleingabe, Einheiten, Rückblick-Regeln, Entwickleroptionen, Stolperfallen |
| [App](app/README.md) | Aufbau, Builds für Android und Web |
| [API für andere Apps](docs/api-fuer-apps.md) | Artikel aus der eigenen App auf eine Liste setzen (curl, Kotlin, JavaScript) |
| [Gemeinsames Paket](shared/README.md) | Datenmodell, Sync-Protokoll und Verschlüsselung für App und Server |
| [Mitmachen](CONTRIBUTING.md) | Regeln, Versionsschema und Release-Ablauf |

## Mitmachen

Wir freuen uns über jede Rückmeldung: Fehler, Dinge, die nicht gut
funktionieren, Wünsche und Ideen – programmieren muss dafür niemand.
[Fehler melden](https://github.com/robatsh/meinEinkauf/issues/new?template=fehler.yml)
oder [Idee teilen](https://github.com/robatsh/meinEinkauf/issues/new?template=wunsch.yml).
Pull Requests sind ebenfalls willkommen, siehe [Mitmachen](CONTRIBUTING.md).
Sicherheitslücken bitte vertraulich melden, siehe [SECURITY.md](SECURITY.md).

## Lizenz

meinEinkauf steht unter der [MIT-Lizenz](LICENSE). Hinweise zu
Fremdkomponenten stehen in [NOTICE](NOTICE). Die Lizenztexte der
eingebundenen Software zeigt die App unter Profil → „Über meinEinkauf“.
