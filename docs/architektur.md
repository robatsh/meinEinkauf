# Architektur und Sicherheit

Wie meinEinkauf aufgebaut ist: Konten, Verschlüsselung, Synchronisierung,
Server und die Schnittstelle für andere Apps. Den Funktionsumfang in
Alltagssprache beschreibt die [Funktionsübersicht](funktionsuebersicht.md).

## Leitprinzipien

- **Offline zuerst:** Lokale Listen brauchen weder Konto noch Server.
- **Selbst betrieben:** Gemeinsame Listen laufen über einen eigenen Server.
- **Der Server sieht keine Inhalte:** Listen und Artikel werden auf den
  Geräten verschlüsselt.
- **Keine Abhängigkeiten von Dritten:** keine Google-Dienste, keine
  Push-Dienste, kein Tracking, keine Werbung.

## Projektstruktur

```
app/      Flutter-App (Android und Web)
server/   Dart-Server (shelf, SQLite)
shared/   gemeinsames Paket: Datenmodell, Sync-Protokoll, Verschlüsselung
docs/     Dokumentation
```

## Technologie

- **App:** Flutter / Dart, lokale Datenbank mit Drift (SQLite)
- **Server:** Dart mit `shelf`, SQLite mit versionierten Migrationen
- **Verschlüsselung:** AES-256-GCM, X25519, Argon2id und HKDF (Paket
  `cryptography`); Schlüssel auf Android geschützt über den Keystore
  (`flutter_secure_storage`)
- **Betrieb:** Docker / Docker Compose

## Konten, Haushalte und Geräte

- Der Server verwaltet persönliche Konten mit E-Mail-Adresse und Passwort.
  Sitzungen im Browser laufen ab, Gerätesitzungen gelten bis zum Widerruf.
- Ein Konto kann mehreren **Haushalten** angehören. Haushaltsverwalter
  laden Personen ein und verwalten Mitglieder; es bleibt immer mindestens
  ein Verwalter.
- **Einladungen** gelten sieben Tage und einmal. Der Link
  `https://server/join#t=<token>&k=<geheimnis>` trägt ein Geheimnis im
  URL-Fragment, das Browser nie an den Server senden. Damit entschlüsselt
  das neue Gerät den Schlüsselbund des Haushalts. Die App zeigt den Link
  auch als QR-Code und kann ihn scannen (zxing-cpp, ohne Google-Dienste).
- Auf Android öffnet ein angetippter Link zunächst den Browser. Die
  Webversion bietet dort „In der App öffnen“ an und übergibt die
  Einladung per `intent://` an die App.
- Der Server selbst zeigt nur die Anmeldung zur Verwaltung, den
  Adminbereich für Betreiber und die rechtlichen Texte. Die Betreiberrolle
  gewährt keinen Zugang zu Haushalten. Den ersten Admin bestimmt ein
  Setup-Code aus dem Server-Log, weitere ernennt ein Admin im Adminbereich
  (oder `grant-admin`/`revoke-admin` auf der Kommandozeile).

## Anmeldung und Kontoschlüssel

Das Verfahren folgt dem Vorbild von Passwortmanagern wie Bitwarden:

- Die App leitet aus E-Mail-Adresse und Passwort mit **Argon2id** ein
  Geheimnis ab und daraus per HKDF zwei Werte: einen **Anmeldenachweis**
  und einen **Kontoschlüssel** (X25519). Für normale Anmeldungen sendet die
  App nur den Nachweis und den öffentlichen Schlüssel. Nur bei der
  Umstellung eines alten Kontos kann sie nach ausdrücklicher Zustimmung
  das Passwort über HTTPS senden.
- Der Server speichert vom Anmeldenachweis nur einen weiteren
  Argon2id-Hash mit eigenem Salt, vom Kontoschlüssel nur den öffentlichen
  Teil.
- Verbundene Geräte legen jeden Haushaltsschlüssel zusätzlich für den
  Kontoschlüssel verschlüsselt ab. **Anmelden genügt:** Ein neues Gerät
  oder die Webversion öffnet damit nach der Anmeldung alle Haushalte.
- Nach „Passwort vergessen“ gibt es einen neuen Kontoschlüssel. Ein noch
  verbundenes Gerät legt die Schlüssel neu ab; ist keines mehr da, hilft
  der **Wiederherstellungsschlüssel**, den Nutzer im Profil anlegen und
  aufschreiben.

### Zwei-Faktor-Anmeldung

- Optional: Code aus einer Authenticator-App (TOTP nach RFC 6238) oder
  Code per E-Mail. Gefragt wird nur bei einer neuen Anmeldung.
- Zehn Wiederherstellungscodes, gespeichert nur als Hash, ersetzen je
  einmal den Code.
- Ein App-Code gilt nur einmal. Falsche Codes zählen für die
  Anmeldesperre wie falsche Passwörter.
- Mit Authenticator-App verlangt auch „Passwort vergessen“ deren Code, damit
  ein übernommenes Postfach allein nicht genügt.

## Verschlüsselung und Transport

- Listen- und Artikelinhalte werden auf den Geräten mit dem
  Haushaltsschlüssel per **AES-256-GCM** verschlüsselt.
- Wird ein Mitglied oder Gerät entfernt, wechselt ein Gerät des Haushalts
  beim nächsten Abgleich den Schlüssel. Bereits empfangene Inhalte kann
  das entfernte Gerät behalten; künftige Änderungen nicht mehr lesen.
- Der Server verarbeitet E-Mail-Adressen, Anmeldenachweise (gehasht),
  Sitzungen, Mitgliedschaften und Haushaltsnamen, beim Abgleich zusätzlich
  Geräte- und Datensatz-IDs sowie Zeitstempel.
- **Transport:** HTTPS und Loopback sind immer erlaubt. HTTP zu privaten
  Adressen im Heimnetz nur im Entwicklungsmodus (mit Warnhinweis) oder
  auf Android, wenn die Route zur Server-Adresse tatsächlich durch ein
  aktives VPN führt. Die Webversion darf die Adresse ansprechen, von der
  sie geladen wurde. Öffentliches HTTP ist nie erlaubt.
- Auf Android liegen Gerätetoken, Haushaltsschlüssel und privater
  Geräteschlüssel verschlüsselt in SQLite; den Schlüssel dafür schützt der
  Android-Keystore. Cloud-Backup ist abgeschaltet.

## Synchronisierung

- Jeder Datensatz (Liste, Artikel) hat eine UUID, Zeitstempel und ein
  Löschkennzeichen.
- **Feldgruppen** werden einzeln abgeglichen, jede mit eigenem Zeitstempel:
  - Liste: Inhalt (Name) · Löschen
  - Artikel: Inhalt (Name, Menge, Einheit) · Abhaken · Löschen

  So überschreibt eine Mengenänderung zuhause nicht das gleichzeitige
  Abhaken im Laden.
- **Hybride logische Uhr (HLC):** Zeitstempel in UTC, robust gegen falsch
  gehende Geräteuhren. Pro Feldgruppe gewinnt die zuletzt gespeicherte
  Änderung („last write wins“).
- Der Server speichert je (Typ, ID, Feldgruppe) nur HLC und
  verschlüsselten Inhalt und nummeriert übernommene Änderungen pro
  Haushalt fortlaufend. Geräte fragen „alles nach Nummer N“ ab.
- Senden und Abholen in einer Anfrage (`POST …/sync`). Neues kommt per
  **Long-Polling** (`GET …/wait`, bis 25 s) nahezu in Echtzeit an – ohne
  WebSocket und ohne Push-Dienste.
- Gelöschte Datensätze bleiben 30 Tage als gelöscht markiert, damit
  Geräte, die offline waren, die Löschung mitbekommen.
- **Einheiten** sind ein fester Katalog mit sprachneutralen Codes (`g`,
  `kg`, `ml`, `l`, `pc` …). Unbekannte Codes neuerer App-Versionen bleiben
  beim Abgleich erhalten.

## Server

- REST-API unter `/api/v1`: Konten, Geräte, Haushalte, Mitglieder,
  Einladungen und Abgleich. Details in der [Server-Dokumentation](../server/README.md).
- Der Server liefert die Webversion (Flutter-Web-Build) unter `/app/` aus.
  Sie nutzt dieselbe API und dasselbe Protokoll; die Schlüssel bleiben im
  Browser.
- Für den Zugriff von außen läuft davor ein HTTPS-Reverse-Proxy.

## Anbindung anderer Apps (API-Keys)

Andere Apps (etwa eine Rezept-App) setzen Artikel auf eine Liste und
erfahren auf Wunsch, ob sie gekauft wurden. Anleitung mit Beispielen:
[API für andere Apps](api-fuer-apps.md).

**Ablauf**
1. Ein Haushaltsverwalter erstellt in der App einen API-Key für genau eine
   Liste: Name, Ablaufdatum, Rückmeldung an oder aus.
2. Der Nutzer trägt Serveradresse und API-Key in der anderen App ein.
3. Die App schickt Artikel (`POST /api/ext/v1/items`) und fragt den Status
   ab (`GET /api/ext/v1/items/{id}`): offen, gekauft oder gelöscht; ohne
   erlaubte Rückmeldung nur „angenommen“.

**Briefkasten – die Ende-zu-Ende-Verschlüsselung bleibt erhalten**
- Der Server verschlüsselt einen eingereichten Artikel noch in der Anfrage
  für die öffentlichen Schlüssel der Geräte des Haushalts und speichert
  nur diesen Umschlag. Klartext liegt nur kurz im Arbeitsspeicher, nie auf
  der Platte und nie im Log.
- Ein Gerät des Haushalts holt den Umschlag ab, legt den Artikel als
  normalen, verschlüsselten Eintrag an und meldet den Status zurück. Der
  Server kennt so nur „Eintrag X von Key Y wurde gekauft“, nicht den
  Inhalt.
- Gleiche Wünsche aus mehreren Quellen zeigt die Liste in einer Zeile:
  „Schokolade 2 – Arthur 1 · Oma 1“.

**Sicherheit und Datenschutz**
- Keys sind zufällig (256 Bit), an eine Liste gebunden, widerrufbar und
  nur als Hash gespeichert. Pro Key gibt es ein Tageslimit.
- Die Rückmeldung „gekauft“ gibt Einkaufsverhalten an Dritte weiter. Sie
  ist pro Key ein eigener Schalter und standardmäßig aus.
- Keine IP-Adressen der anderen Apps gespeichert; Statistik nur als Zahlen
  pro Key und Tag. Umschläge werden nach Abholung gelöscht, Status und
  Statistik nach 90 Tagen.
