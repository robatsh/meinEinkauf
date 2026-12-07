# Serverbetrieb

[Zurück zum Server-Einstieg](README.md)

## Update und Datensicherung

Führe Docker-Befehle im selben Projektordner wie beim Schnellstart aus.
Die Beispiele verwenden `compose.image.yaml` und funktionieren im
Linux-Terminal sowie in PowerShell. Beim eigenen Build lass
`-f compose.image.yaml` weg. Bei einer zusätzlichen Proxy-Datei
gib beim erneuten Start dieselben Compose-Dateien an wie bei der Einrichtung.

Alle Daten liegen in der SQLite-Datei `/data/einkauf.sqlite3` im Docker-Volume
`einkauf-data`. Beim Aktualisieren bindet Compose dasselbe Volume ein.

Für das fertige Image:

```sh
docker compose -f compose.image.yaml pull
docker compose -f compose.image.yaml up -d
docker compose -f compose.image.yaml logs --tail 40 einkauf
```

Beim eigenen Build im geklonten Repo verwendest du `git pull` und
`docker compose up --build -d`. Steht eine Schema-Migration an, meldet
das Log „Vor dem Update gesichert: …“.

**Sicherungen** schreibt der Server selbst nach `/data/backups`
(`EINKAUF_BACKUP_DIR`), jeweils als vollständige Kopie per `VACUUM INTO`,
auch im laufenden Betrieb:

| Anlass | Wann | Aufbewahrt |
| --- | --- | --- |
| `vor-update` | vor jeder Schema-Migration | 10 |
| `taeglich` | beim Start und danach alle 24 Stunden | 7 |
| `manuell` | `docker compose -f compose.image.yaml exec einkauf einkauf-server backup` | 10 |
| `vor-wiederherstellung` | vor jedem `restore` | 5 |

Compose bindet den Host-Ordner `backups` neben der Compose-Datei ein.
Einen anderen Ordner kannst du mit `EINKAUF_BACKUP_HOST_DIR` in der
`.env` neben der Compose-Datei einstellen. Unter Linux braucht der
Ordner Schreibzugriff für den Container-Benutzer 10001:

```sh
mkdir -p backups
sudo chown 10001:10001 backups
```

Unter Windows legst du den Ordner wie im Schnellstart per PowerShell
an. Kontrolle auf beiden Systemen:

```sh
docker compose -f compose.image.yaml exec einkauf einkauf-server backup
```

Prüfe, ob die neue SQLite-Kopie im Host-Ordner `backups` ankommt.
Bei fehlenden Schreibrechten erscheint eine Warnung im Log und unter
`/admin`. Der Server weicht dann auf `/data/backups-intern` im
Datenvolume aus. Solange du die Schreibrechte behebst, kannst du die
internen Kopien in den aktuellen Projektordner exportieren:

```sh
docker compose -f compose.image.yaml cp einkauf:/data/backups-intern ./backups-export
```

Kopiere deine Sicherungen auch auf einen zweiten Rechner oder ein NAS.
So kannst du sie auch bei einem Defekt des Serverlaufwerks verwenden.

Die Kopien enthalten Konten (E-Mail, Passwort-Hashes), das SMTP-Passwort
und die verschlüsselten Listen – also geschützt ablegen.

**Was Daten wirklich löscht** – bei Updates vermeiden:

- `docker compose down -v` oder „Stack mit Volumes entfernen“ (Portainer,
  Dockge): löscht das Volume. Die Sicherungen im Host-Ordner bleiben.
  `docker compose down` ohne `-v` ist harmlos.
- Projekt- oder Stack-Namen ändern bzw. das Compose-Verzeichnis
  umbenennen: Docker legt dann ein neues, leeres Volume
  `<projekt>_einkauf-data` an, der Server startet mit leerer Datenbank. Das
  alte Volume ist noch da (`docker volume ls`); Name zurückändern genügt.
- `docker volume prune` bei gestopptem Container.

**Wiederherstellen** (Server dabei gestoppt):

```sh
docker compose -f compose.image.yaml stop einkauf
docker compose -f compose.image.yaml run --rm einkauf restore /data/backups/einkauf-…-vor-update.sqlite3
docker compose -f compose.image.yaml up -d
```

`restore` prüft die Datei (Integrität, meinEinkauf-Datenbank, nicht von
einer neueren Version), sichert vorher den aktuellen Stand als
`vor-wiederherstellung` und weigert sich, solange die Datenbank noch
geöffnet ist. Nach einem Absturz lässt sich das mit `--force` übergehen.
Eine Sicherung von außerhalb einfach in den Host-Ordner `backups` legen
(Besitzer 10001).

## Befehle im Container

Adminrolle vergeben oder entziehen (den letzten aktiven Admin entzieht
der Befehl nicht):

```sh
docker compose -f compose.image.yaml exec einkauf einkauf-server grant-admin du@example.net
docker compose -f compose.image.yaml exec einkauf einkauf-server revoke-admin ex@example.net
```

Testkonten einer Domain aufräumen (ohne `--yes` nur auflisten):

```sh
docker compose -f compose.image.yaml exec einkauf einkauf-server delete-accounts @example.net
docker compose -f compose.image.yaml exec einkauf einkauf-server delete-accounts @example.net --yes
```

Der Befehl öffnet dieselbe Datenbank wie der laufende Server; SQLite
regelt den gleichzeitigen Zugriff. Haushalte, in denen danach niemand mehr
Mitglied ist, werden mit gelöscht.

## Ports, Variablen und Browser-Adressen

Compose veröffentlicht den internen HTTP-Port `8080` des Containers auf
`127.0.0.1:18080` und speichert SQLite im Volume `einkauf-data`. Lokal ist
die Weboberfläche unter `http://127.0.0.1:18080/` erreichbar. Für externen
Betrieb leitet ein HTTPS-Reverse-Proxy auf dem Host an `127.0.0.1:18080`
weiter. Für die benötigten Freigaben siehe [HTTPS und DynDNS](zugang.md#öffentlicher-zugang-mit-dyndns). Für den privaten Betrieb die Registrierung unter
`/admin` auf „Nur mit Einladung oder Code“ oder „Geschlossen“ stellen.

| Variable | Standard beim direkten Dart-Start | Bedeutung |
| --- | --- | --- |
| `EINKAUF_BIND` | `127.0.0.1` | Bind-Adresse |
| `EINKAUF_PORT` | `8080` | HTTP-Port |
| `EINKAUF_ORIGIN` | leer | Weitere erlaubte Browser-Adressen, durch Komma oder Leerzeichen getrennt (siehe unten) |
| `EINKAUF_DEV_ALLOW_LAN_HTTP` | `0` | Mit `1` sind private IPv4-Adressen als HTTP-Origin für LAN-Tests erlaubt |
| `EINKAUF_DB` | `data/einkauf.sqlite3` | SQLite-Datei |
| `EINKAUF_BACKUP_DIR` | `backups` neben der Datenbank | Ordner für Sicherungen (siehe [Update und Datensicherung](#update-und-datensicherung)) |
| `EINKAUF_REGISTRATION` | `open` | Standard, solange unter `/admin` nichts eingestellt ist; `closed` sperrt die Registrierung. Danach gilt die Einstellung im Adminbereich |
| `EINKAUF_TRUST_PROXY` | `auto` | Ob der letzte Eintrag von `X-Forwarded-For` als Client-IP und `X-Forwarded-Host` als Adresse der Anfrage gilt. `auto`: nur bei Anfragen von localhost oder aus einem Docker-Netz (172.16.0.0/12), wo der eigene Proxy sitzt; Clients im Heimnetz können die Kopfzeilen nicht fälschen. `1`: immer (nur, wenn ausschließlich der Proxy den Server erreicht). `0`: nie |
| `EINKAUF_AUTH_PER_MINUTE` | `20` | Anmeldeversuche pro Minute und Client-IP; nur für Testserver erhöhen |
| `EINKAUF_WEB` | `web` (im Image `/web`) | Verzeichnis des Flutter-Web-Builds; fehlt es, gibt es keine `/app/` |

**Browser-Adressen:** Formulare der Weboberfläche nimmt der Server nur
von seinen eigenen Seiten an (Prüfung des `Origin`-Headers gegen
Cross-Site-Request-Forgery). Erlaubt ist immer die Adresse, unter der eine
Anfrage ankommt: per HTTPS jeder Name, den der `Host`-Header nennt, per HTTP
nur `localhost`. Der Server ist so ohne Einstellung unter mehreren Namen
erreichbar, etwa über die Domain hinter dem Proxy und eine zweite Domain.
Der Proxy muss dafür den `Host`-Header unverändert weitergeben, sonst gilt `X-Forwarded-Host` (siehe
`EINKAUF_TRUST_PROXY`), oder die Adressen in `EINKAUF_ORIGIN` eintragen.
HTTP-Adressen im Heimnetz müssen immer in `EINKAUF_ORIGIN` stehen und
brauchen `EINKAUF_DEV_ALLOW_LAN_HTTP=1`.

## Mit einem Handy im LAN testen

Lege neben der Compose-Datei eine `compose.lan.yaml` an. Sie ersetzt die
Loopback-Portbindung durch die private IP des Docker-Hosts. Im Beispiel
ist das `192.168.1.20`. Für `!override` brauchst du [Compose ab 2.24.4](https://docs.docker.com/reference/compose-file/merge/#replace-value).

```yaml
services:
  einkauf:
    ports: !override
      - "192.168.1.20:18080:8080"
    environment:
      EINKAUF_ORIGIN: "http://192.168.1.20:18080"
      EINKAUF_DEV_ALLOW_LAN_HTTP: "1"
```

Führe `docker compose -f compose.image.yaml -f compose.lan.yaml up -d` aus
(beim eigenen Build `docker compose -f compose.yaml -f compose.lan.yaml up --build -d`).
Öffne danach auf dem Handy im LAN
`http://192.168.1.20:18080/` öffnen. HTTP überträgt Anmeldedaten und
Sitzungscookies unverschlüsselt. Diesen Modus im vertrauenswürdigen LAN
mit Testkonten verwenden. Danach stellt
`docker compose -f compose.image.yaml up -d` die lokale Bindung wieder her.
Für den regulären Betrieb [HTTPS einrichten](zugang.md).

In der Android-App ist „HTTP im Heimnetz“ eine Entwickleroption: Profil →
„Über meinEinkauf“ → siebenmal auf die Version tippen. Danach steht der
Schalter dort, im Profil und bei der Einrichtung. Ausschalten der
Entwickleroptionen schaltet auch „HTTP im Heimnetz“ ab.

Bei HTTPS setzt der Server Secure-Cookies. Login, Registrierung,
Passwortänderung und Kontolöschung sind auf 20 Versuche pro Minute und
Client-IP begrenzt; höchstens zwei Passwort-Hashes laufen gleichzeitig,
weitere Anfragen warten bis zu 10 Sekunden. Das Docker-Image baut die
Webversion mit und stellt sie unter `/app/` bereit. Ein eigener Web-Build
kann bei Bedarf als Volume nach `/web` eingehängt werden. Details zum
Verschlüsselungsmodell und zur Artikel-API stehen unter
[Architektur und Sicherheit](../docs/architektur.md).
