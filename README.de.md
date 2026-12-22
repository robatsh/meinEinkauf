<p align="center">
  <img src="img/logo.svg" alt="meinEinkauf" width="420">
</p>

<p align="center">
  <b>Die Einkaufsliste für deinen Haushalt – privat, Ende-zu-Ende-verschlüsselt und selbst gehostet.</b><br>
  Android · Browser · eigener Server
</p>

<p align="center">
  <a href="README.md">🇬🇧 English</a> ·
  <a href="https://github.com/robatsh/meinEinkauf/releases/latest/download/meinEinkauf.apk"><b>Android-APK direkt laden</b></a> ·
  <a href="https://raw.githubusercontent.com/robatsh/meinEinkauf/main/server/compose.image.yaml">Docker Compose</a> ·
  <a href="https://github.com/robatsh/meinEinkauf/releases/latest">Release</a> ·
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

Mein Sohn wollte von zu Hause noch etwas auf den Einkaufszettel schreiben,
während ich schon im Laden bin. Heute läuft die gemeinsame Liste auf unserem
eigenen Server. Zwischen den Regalen kann ich auch ohne Empfang abhaken.
Was zu Hause noch dazukommt, sehe ich, sobald die Verbindung wieder steht.

**Ein Docker-Container für viele Familien.** Wenn dein Server schon läuft, können auch Freunde und Nachbarn dort eigene Haushalte anlegen. Jeder Haushalt hat eigene Mitglieder, Listen und Schlüssel. Nur der Betreiber kümmert sich um Updates und Sicherungen.

## Funktionen

| Was du vorhast | So geht’s |
| --- | --- |
| Allein einkaufen | Lokale Listen bleiben auf dem Android-Gerät oder im jeweiligen Browser. Du brauchst kein Konto. |
| Am Rechner planen | Öffne die Web-App unter `/app/` auf eurem Server. Unter Windows, macOS und Linux reicht der Browser. Für dieselben Listen auf dem Handy meldest du dich dort am selben Server an und nutzt einen gemeinsamen Haushalt. |
| Jemanden einladen | Jedes Haushaltsmitglied kann „Jemanden einladen“ wählen. Persönlichen Link verschicken oder den QR-Code in der Android-App scannen lassen. Eine Einladung gilt sieben Tage, einmalig und für alle Listen dieses Haushalts. |
| Für mehrere Haushalte einkaufen | Die WG auf deinem Server und die Familie auf dem Server deiner Eltern passen in dieselbe App. Jeder Haushalt hat einen eigenen Schlüssel und gleicht Änderungen getrennt ab. Listen lassen sich zwischen Haushalten und lokalem Speicher verschieben. |
| Im Laden abhaken | „2 kg Mehl“ eintippen, gleiche Artikel zusammenfassen und sehen, wer etwas eingetragen oder abgehakt hat. Unter jedem Artikel steht, wie viel mit soll („1 kg“, „3 Stk“ oder „keine Menge“). Im Einkaufsmodus bleiben die Schaltflächen groß und auf Android das Display an. |
| Im Funkloch weiterarbeiten | Bereits geladene Listen bleiben bearbeitbar. Beim nächsten Abgleich führt die App Häkchen und Änderungen am Inhalt getrennt zusammen. |
| Zurückblicken | Der Monatsrückblick zeigt häufige und doppelte Käufe sowie lange offene Artikel. Die Auswertung läuft lokal ohne Personenbezug. |

### Details, die beim Einkaufen helfen

- Auf der Tastatur geht es nach „Milch 2x“ mit Enter gleich zum nächsten Artikel. Auch „1,5 l Milch“ und „500g Mehl“ funktionieren.
- Zwei Wünsche ergeben eine Zeile. Über den Stift kannst du einen davon ändern. Die Namen an den Artikeln lassen sich je Gerät ausblenden.
- Erledigte Einträge kannst du entfernen, ohne den Monatsrückblick zu verlieren. Nimmst du einen Haken innerhalb von 24 Stunden zurück, korrigiert sich auch die Statistik.

[Praxisfälle, Grenzen und zugehörige Tests](docs/funktionsuebersicht.md#praxisfragen)

## Loslegen

Aktuelles Docker-Image abrufen und danach mit der [Compose-Datei](https://raw.githubusercontent.com/robatsh/meinEinkauf/main/server/compose.image.yaml) einrichten.

```sh
docker pull ghcr.io/robatsh/meineinkauf:latest
```

1. **Server starten.** Das [Docker-Compose-Beispiel](server/README.md#schnellstart-mit-fertigem-image)
   bringt Server, SQLite und Web-App für Linux auf x86-64 mit. Teste auf
   demselben Rechner unter `http://127.0.0.1:18080/app/`.
2. **Zugang einrichten.** [Konto und Verwaltung einrichten](server/README.md#server-einrichten-schritt-für-schritt),
   Registrierung beschränken und [HTTPS für weitere Geräte](server/zugang.md) konfigurieren.
   Unter `/admin` verwaltest du auch SMTP, Anmeldesperren, Sicherungen und Rechtstexte.
3. **Gemeinsam testen.** [Android-APK herunterladen](https://github.com/robatsh/meinEinkauf/releases/latest/download/meinEinkauf.apk)
   oder die Web-App öffnen. Haushalt anlegen, jemanden einladen und einen
   Artikel am Rechner eintragen. Hake ihn am Handy ab und prüfe den Abgleich.

**Was passiert mit meinen bisherigen Listen?** Wenn noch kein Haushalt verbunden
ist und du selbst einen anlegst, übernimmt er alle lokalen Listen dieses Geräts.
Prüfe sie vor dem Einladen. Trittst du per Einladung bei, bleiben deine Listen
lokal. Über „Verschieben …“ kannst du einzelne Listen teilen.

## Andere Apps verbinden

Unter **Haushalt → Verbundene Apps → API-Key erstellen** gibst du als
Verwalter genau eine Liste frei. Eine Rezept-App darf Zutaten hinzufügen,
aber keine Liste auslesen. Detaillierte Rückmeldungen zu ihren eigenen
Artikeln sind standardmäßig aus. Pro Schlüssel lassen sich Tageslimit und
Ablaufdatum festlegen. Du kannst den Zugang pausieren oder löschen.
Die Nutzungsübersicht zeigt für jeden Schlüssel über 90 Tage, wie viele
Artikel eingetragen, gekauft oder gelöscht wurden.
[API-Beispiele und Statusabfragen](docs/api-fuer-apps.md)

## Sicherheit und Wiederherstellung

- Beim normalen Abgleich verschlüsselt die App Listen und Artikel Ende zu Ende.
  Der Server verarbeitet Kontodaten, Haushaltsnamen, Mitgliedschaften und technische
  Metadaten. Die Betreiberrolle allein gewährt keine Haushaltsmitgliedschaft.
- **Sonderfall API:** Eingereichte Artikel liegen kurz im Arbeitsspeicher des
  Servers im Klartext vor. Er verschlüsselt sie vor dem Speichern für die
  Haushaltsgeräte. Ein Gerät übernimmt sie beim nächsten Abgleich.
- Die optionale Zwei-Faktor-Anmeldung nutzt eine Authenticator-App oder E-Mail.
  Die zehn Einmalcodes ersetzen den zweiten Faktor. Der **Wiederherstellungsschlüssel**
  im Profil hilft nach einem Passwort-Reset, wenn kein Gerät mehr angemeldet ist.
  Bewahre ihn getrennt auf. Eine Datenbanksicherung allein entschlüsselt keine Listen.
- Unter „Meine Geräte“ kannst du verlorene Geräte abmelden. Der Schlüsselwechsel
  beim Abgleich schützt künftige Änderungen. Bereits übertragene Daten können
  auf dem alten Gerät bleiben.

Keine Werbung, kein Tracking, keine Google-Play-Dienste. Der QR-Scanner nutzt zxing-cpp.

## Ausblick

Für die nächste Diskussion gibt es zwei öffentliche Vorschläge,
[eine MCP-Anbindung](https://github.com/robatsh/meinEinkauf/issues/1) und
[einen Alexa-Skill](https://github.com/robatsh/meinEinkauf/issues/2).
Beides sind Ideen ohne zugesagten Termin. Wer heute eine eigene Anwendung
anbinden möchte, kann die Listen-API nutzen.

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
