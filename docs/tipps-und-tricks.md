# Tipps, Tricks und Praxiswissen

Was im Alltag hilft, aber leicht übersehen wird: versteckte Funktionen,
genaue Regeln hinter der Oberfläche und typische Stolperfallen. Den
Funktionsumfang beschreibt die [Funktionsübersicht](funktionsuebersicht.md),
Betrieb und Schnittstellen das [Server-README](../server/README.md).

## Artikel eingeben

### Schnelleingabe im Artikelfeld

Menge und Einheit dürfen direkt im Artikelfeld stehen. Die App zerlegt die
Eingabe beim Hinzufügen in die drei Felder (`lib/data/item_input.dart`):

| Eingabe | Artikel | Menge | Einheit |
| --- | --- | --- | --- |
| `2 kg Mehl` | Mehl | 2 | kg |
| `500g Hack` | Hack | 500 | g |
| `3x Milch` oder `3× Milch` | Milch | 3 | – |
| `3 Eier` | Eier | 3 | – |
| `Mehl 2 kg` | Mehl | 2 | kg |
| `Milch 3x` | Milch | 3 | – |
| `1,5 l Saft` oder `1.5 l Saft` | Saft | 1,5 | l |
| `Mehl Type 405` | Mehl Type 405 | – | – |

Regeln:

- Zerlegt wird nur, wenn die Felder **Menge und Einheit leer** sind. Wer
  sie ausfüllt, bekommt den Namen unverändert.
- Nach dem Hinzufügen bleibt der Cursor im Artikelfeld: Enter, nächsten
  Artikel tippen, Enter …
- Steht die Zahl **vorn**, wird sie immer als Menge gelesen.
- Steht sie **hinten**, nur mit Einheit oder `x` dahinter. So bleibt
  „Mehl Type 405“ ein Name.
- Komma und Punkt sind als Dezimalzeichen gleichwertig. Null oder
  negative Mengen gelten als „keine Menge“.
- Groß- und Kleinschreibung der Einheit ist egal (`KG`, `Flaschen`).

### Einheiten und ihre Kurzformen

Die Einheiten sind ein fester Katalog (`lib/data/units.dart`). Diese
Schreibweisen erkennt die Schnelleingabe:

| Einheit | Anzeige | Erkannte Schreibweisen |
| --- | --- | --- |
| Stück | Stk | `stk`, `stk.`, `stück` |
| Gramm | g | `g`, `gramm` |
| Kilogramm | kg | `kg`, `kilo` |
| Milliliter | ml | `ml` |
| Liter | l | `l`, `liter` |
| Packung | Packung | `pck`, `pck.`, `packung`, `packungen`, `pkg` |
| Dose | Dose | `dose`, `dosen` |
| Flasche | Fl | `fl`, `fl.`, `flasche`, `flaschen` |
| Glas | Glas | `glas`, `gläser` |
| Becher | Becher | `becher` |
| Bund | Bund | `bund` |
| Beutel | Beutel | `beutel`, `tüte`, `tüten` |
| Netz | Netz | `netz` |
| Kiste | Kiste | `kiste`, `kisten` |
| Tafel | Tafel | `tafel`, `tafeln` |
| Rolle | Rolle | `rolle`, `rollen` |

Gespeichert und abgeglichen wird nur ein sprachneutraler Code (`pc`, `g`,
`kg` …). Unbekannte Codes einer neueren App-Version bleiben beim Abgleich
erhalten.

## Bedienung der Listen

| Geste | Wirkung |
| --- | --- |
| Antippen | Abhaken bzw. wieder öffnen |
| Stift ✏️ (oder lange drücken) | Artikel bearbeiten (Name, Menge, Einheit; dort auch **Löschen**) |
| Wischen | Löschen, mit „Rückgängig“ in der Meldung unten |
| „Erledigt (n)“ → **Entfernen** | Alle abgehakten Artikel der Liste entfernen |

Beim ersten Öffnen einer Liste erklärt ein Kasten „So geht’s“ diese Bedienung; „Verstanden“ blendet ihn dauerhaft aus.

Ist das Gerät schon bei dem Server angemeldet, von dem eine Einladung kommt, genügt ein Tipp auf **Einladung annehmen** – ohne E-Mail und Passwort. Die App holt sich dafür eine weitere Sitzung des Geräts (`POST /devices/current/session`). Über „Mit einem anderen Konto annehmen“ geht es wie gewohnt mit der Anmeldung weiter.

**Listenoptionen** (⋮ in der Liste oder in der Übersicht):

- **Umbenennen** und **Liste löschen**
- **Verschieben …** zwischen „Nur auf diesem Gerät“ und verbundenen
  Haushalten. Erscheint nur, wenn mindestens ein Haushalt verbunden ist.
- **Namen an Artikeln zeigen/ausblenden**, nur bei Haushaltslisten. Die
  Einstellung gilt für dieses Gerät.

### Einkaufsmodus

- Der Knopf **„Einkaufen“** steht unten in der Liste über dem
  Eingabefeld. Er erscheint, sobald die Liste offene Artikel hat, und ist
  ausgeblendet, solange die Tastatur offen ist.
- Große Kacheln, oben ein Fortschrittsbalken mit „erledigt / gesamt“.
- Unter jedem Artikel steht die Menge mit Einheit, z. B. „1 kg“ oder
  „2 Packung“. Fehlt sie, steht dort „keine Menge“. So weiß man im
  Laden, ob ein Glas, ein Kilo oder drei Stück gemeint sind.
- Bei Haushaltslisten steht darunter klein, wer den Artikel eingetragen
  und wer ihn abgehakt hat. Das folgt dem Schalter „Namen an Artikeln
  zeigen/ausblenden“ der Liste.
- Antippen hakt ab oder öffnet wieder. Gleiche Artikel sind eine Kachel
  und werden gemeinsam abgehakt.
- Auf Android bleibt der Bildschirm an, solange der Modus offen ist.
- Ist alles abgehakt, erscheint **„Einkauf fertig – Erledigtes
  entfernen“**. Das räumt die Liste auf und schließt den Modus.

## Gleiche Artikel in einer Zeile

Artikel mit gleichem Namen erscheinen in einer Zeile
(`lib/data/item_groups.dart`). Jeder Eintrag bleibt intern einzeln
erhalten, mit eigenem Abgleich und eigener Rückmeldung an verbundene Apps.
Zusammengefasst wird nur in der Anzeige.

- **Gleicher Name** heißt: gleich ohne Rücksicht auf Groß- und
  Kleinschreibung und Leerzeichen am Rand. „milch“ und „Milch “ gehören
  zusammen, „Vollmilch“ nicht.
- **Mengen werden addiert:** Gewichte über Gramm, Volumen über Milliliter,
  ab 1000 in kg bzw. l. Beispiel: 500 g + 1 kg = 1,5 kg. Nicht
  umrechenbare Einheiten stehen nebeneinander: „1 Tafel + 100 g“.
- **Wer was wünscht** steht darunter, etwa „Arthur 1 · Oma 1“. Mehrere
  Wünsche derselben Person werden addiert („Arthur 2×“). Bei mehr als
  vier Personen folgt „+ n weitere“.

### „von Anna · abgehakt von dir“

In Haushaltslisten steht unter dem Artikel, wer ihn eingetragen und wer
ihn abgehakt hat. Der Name ist der erste Teil der E-Mail-Adresse bis zum
ersten Punkt, Unterstrich, Plus oder Bindestrich, mit großem
Anfangsbuchstaben: `anna.mueller@…` → „Anna“. Das eigene Konto heißt
„dir“. Gespeichert ist nur der aktuelle Stand, keine Historie,
verschlüsselt wie der Artikel.

> Tipp: Wer im Haushalt mit einer Adresse wie `info@…` angemeldet ist,
> erscheint als „Info“.

## Rückblick

Das Kurvensymbol auf der Startseite öffnet den Rückblick je Monat. Er wird
nur auf dem Gerät berechnet, ohne Personen, aus dem, was auf diesem Gerät
abgehakt wurde oder beim Abgleich ankam. Er reicht höchstens gut ein Jahr
zurück (`lib/data/review.dart`).

| Kennzahl | Regel |
| --- | --- |
| Einkäufe | Erst bei **mehr als 2 Stunden** Abstand zwischen zwei Häkchen beginnt ein neuer Einkauf |
| Vergleich | Vorheriger Kalendermonat, jeweils mit Anzahl der Einkäufe und Artikel |
| Am häufigsten | Die 5 Artikel, die mehr als einmal gekauft wurden |
| Doppelt gekauft | Derselbe Artikel bei zwei verschiedenen Einkäufen innerhalb von **3 Tagen**, typisch, wenn zwei Personen getrennt einkaufen |
| Lange offen | Seit über **zwei Wochen** auf der Liste: „Noch gebraucht?“ |

## Profil-Symbol

Rund oben rechts auf allen Hauptseiten:

- Ohne Haushalt: Personensymbol. Mit Haushalt: Anfangsbuchstabe der
  E-Mail-Adresse.
- **Roter Punkt:** Problem beim Abgleichen. **Grauer Punkt:** offline.
  Kein Punkt: alles abgeglichen oder gerade beim Abgleich.
- Langes Drücken zeigt den Zustand als Text, z. B. „Profil – offline“.

## Entwickleroptionen (Easter Egg)

Wie bei Android selbst:

1. **Profil → Über meinEinkauf** öffnen. Die Seite ist auch unten auf
   „Gemeinsam einkaufen“ verlinkt.
2. **Siebenmal auf „Version“ tippen.**
3. Ab dem dritten Tippen zählt die App mit: „Noch 4 Schritte, dann bist
   du Entwickler.“ … bis „Du bist jetzt Entwickler.“

Danach gibt es den Bereich **Entwickleroptionen**, auf „Über
meinEinkauf“, im Profil und bei der Einrichtung:

| Option | Wirkung |
| --- | --- |
| Entwickleroptionen | Ausschalten blendet den Bereich aus und schaltet „HTTP im Heimnetz“ mit ab |
| Entwicklung: HTTP im Heimnetz *(nur Android)* | Erlaubt Server unter privaten Adressen wie `http://192.168.x.x` ohne HTTPS; solange er an ist, zeigt die App einen Warnhinweis |

Normalerweise verlangt die App HTTPS. Ausnahmen sind nur `localhost` und
private Adressen, deren Route gerade durch ein aktives VPN führt; dann
zeigt die App „Verbunden über VPN“. Öffentliches HTTP ist nie erlaubt.

> ⚠️ Nur für Testkonten im eigenen WLAN: Ohne HTTPS laufen Anmeldung und
> Abgleich unverschlüsselt durchs Netz.

Gibt man bei der Einrichtung eine Heimnetz-IP ohne `https://` ein, weist
die App darauf hin: mit HTTPS-Server `https://` davor schreiben, sonst den
Entwicklungsmodus einschalten.

Auf dem Server gehört dazu `EINKAUF_DEV_ALLOW_LAN_HTTP=1` und die
Adresse in `EINKAUF_ORIGIN`, siehe
[Mit einem Handy im LAN testen](../server/README.md#mit-einem-handy-im-lan-testen).

## Links, die die App versteht

| Link | Wirkung |
| --- | --- |
| `https://server/join#t=…&k=…` | Einladung. Das Geheimnis `k` steht im Fragment und erreicht den Server nie. Auf Android öffnet ein angetippter Link zuerst den Browser; die Webversion bietet „In der App öffnen“ an |
| `https://server/app/#reset=…` | „Passwort vergessen“ aus der E-Mail, gilt 30 Minuten und einmal |
| `https://server/app/#forgot` | Startet „Passwort vergessen“ in der Webversion (von der Anmeldung der Serververwaltung) |

## Server-Spickzettel

Befehle im Container (Compose), Details im
[Server-README](../server/README.md#befehle-im-container):

| Befehl | Zweck |
| --- | --- |
| `einkauf-server grant-admin <E-Mail>` | Konto zum Server-Admin machen |
| `einkauf-server revoke-admin <E-Mail>` | Adminrolle entziehen (nie dem letzten aktiven Admin) |
| `einkauf-server backup` | Sicherung „manuell“ anlegen |
| `einkauf-server restore <Datei> [--force]` | Sicherung zurückspielen (Server vorher stoppen) |
| `einkauf-server delete-accounts @domain [--yes]` | Konten einer Domain auflisten bzw. löschen |

Aufruf jeweils mit `docker compose exec einkauf …`, für `restore` mit
`docker compose run --rm einkauf restore …`.

Ohne Kommandozeile geht beides auch im Browser: Den **ersten Admin**
richtet der Setup-Code aus dem Server-Log ein (`docker compose logs
einkauf | grep Setup-Code` oder die Log-Ansicht von Portainer/Dockge,
dann `/admin` öffnen). Weitere Admins ernennt oder entzieht man unter
**/admin → Konten**.

## Stolperfallen

| Symptom | Ursache und Lösung |
| --- | --- |
| Nach Update leere Datenbank | Compose-Projekt umbenannt oder `down -v`. Altes Volume mit `docker volume ls` suchen; siehe [Update und Datensicherung](../server/README.md#update-und-datensicherung) |
| Abgleich bricht regelmäßig ab | Lese-Timeout des Reverse-Proxys unter 60 s. Die App wartet bis zu 25 s auf Neues (Long-Polling) |
| Anmeldung zur Verwaltung scheitert hinter dem Proxy | `Host`-Header wird nicht unverändert weitergegeben; sonst `EINKAUF_TRUST_PROXY` oder `EINKAUF_ORIGIN` |
| Anmeldesperre und Web-Firewall greifen kaum | Server sieht nicht die echte Client-IP, `EINKAUF_TRUST_PROXY` prüfen |
| Abgleich meldet `clock_ahead` | Geräteuhr geht mehr als 5 Minuten vor; Uhrzeit automatisch stellen lassen |
| Fremde App bekommt `no_device` | Im Haushalt ist noch kein Gerät eingerichtet; die App einmal öffnen |
| Nach „Passwort vergessen“ sind die Listen weg | Ein Reset stellt keine Haushaltsschlüssel wieder her. Ein noch angemeldetes Gerät legt sie neu ab, sonst hilft nur der **Wiederherstellungsschlüssel**. Deshalb anlegen, wer allein nutzt |
| Haushalt „ohne Gerät“ im Adminbereich | Niemand kann seine Listen mehr lesen; der Server löscht ihn nach der eingestellten Frist (Standard 90 Tage ohne Aktivität) |
| Keine Mails für „Passwort vergessen“ | SMTP unter `/admin` einrichten und Test-E-Mail senden; ohne Mailversand gibt es weder Reset noch E-Mail-Bestätigung |
| Einladungslink zeigt eine IP | „Adresse der App“ unter `/admin` auf die öffentliche HTTPS-Adresse setzen |
