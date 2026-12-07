# Installationswege für den meinEinkauf-Server

[Zurück zum Server-Einstieg](README.md)

## VirtualBox unter Windows

VirtualBox startet einen zweiten Rechner als Fenster auf deinem Windows-PC.
Dieser virtuelle Rechner (die VM) braucht eine eigene Linux-Installation.
Windows muss eingeschaltet bleiben und die VM muss laufen, solange du den
Server erreichen willst.

1. Installiere [Oracle VirtualBox](https://www.virtualbox.org/wiki/Downloads).
   Lade bei [DietPi](https://dietpi.com/#download) unter „PC/VM“ das
   VirtualBox-Abbild für einen x86-64-PC herunter. Entpacke und importiere
   es nach der [DietPi-Anleitung](https://dietpi.com/docs/install/).
2. In VirtualBox unter **Netzwerk → Adapter 1** kannst du „Netzwerkbrücke“
   wählen und deinen aktiven Ethernet- oder WLAN-Adapter angeben. Die VM
   bekommt dann eine eigene Adresse vom Router. Prüfe sie nach dem Booten
   in der VM mit `ip -4 -br addr`. Für Dauerbetrieb kannst du diese Adresse
   per DHCP-Reservierung im Router fest zuweisen.
3. Schließe die DietPi-Ersteinrichtung ab und ändere die Standardpasswörter.
   Installiere Docker Engine und das Compose-Plugin mit der
   [Docker-Anleitung für Debian](https://docs.docker.com/engine/install/debian/).
4. Führe den [Linux-Schnellstart](README.md#linux-terminal) **in der VM** aus.
   Öffne danach vom Windows-PC aus einen [SSH-Tunnel](#lokal-vom-eigenen-pc-zugreifen).

Falls die Netzwerkbrücke im WLAN keine Verbindung bekommt, kannst du den
NAT-Modus verwenden. Lege in VirtualBox eine TCP-Portweiterleitung von
Host-IP `127.0.0.1`, Host-Port `2222` auf Gast-Port `22` an. Sobald
SSH im Gast läuft, verwende den NAT-Befehl unten.

## Mini-PC mit DietPi

Ein vorhandener x86-64-Mini-PC oder Thin Client mit SSD eignet sich für
den Dauerbetrieb. Prüfe vor dem Kauf eines Geräts den Stromverbrauch und
ob ein vorhandener Rechner ausreicht.

1. Wähle bei [DietPi](https://dietpi.com/#download) das Abbild „Native PC“
   passend zur Hardware und folge der [Installationsanleitung](https://dietpi.com/docs/install/).
   Beim Schreiben des Abbilds werden Daten auf dem gewählten Zielmedium
   überschrieben. Debian und Ubuntu Server sind ebenfalls möglich.
2. Schließe die Ersteinrichtung ab und ändere die Standardpasswörter.
   Mit einem Netzwerkkabel und einer DHCP-Reservierung im Router bleibt
   der Server im Heimnetz unter derselben Adresse erreichbar.
3. Installiere [Docker Engine und Compose für Debian/DietPi](https://docs.docker.com/engine/install/debian/)
   oder [für Ubuntu](https://docs.docker.com/engine/install/ubuntu/).
   Führe den [Linux-Schnellstart](README.md#linux-terminal) auf dem Mini-PC aus.
4. Greife zunächst per [SSH-Tunnel](#lokal-vom-eigenen-pc-zugreifen) zu und
   entscheide dann, [wie weitere Geräte zugreifen](zugang.md).

## Raspberry Pi

Das veröffentlichte Docker-Image und der Docker-Build dieses Repos sind
auf x86-64 ausgelegt. Auf einem Raspberry Pi mit ARM64 kannst du den
Server direkt mit Dart betreiben. Der folgende Einstieg richtet den
Server für die installierte App und die Serververwaltung ein. Für die
Webversion im Browser brauchst du zusätzlich einen Flutter-Web-Build
mit Basis-Pfad `/app/` und `EINKAUF_WEB` mit dem Pfad zu dessen Dateien
(siehe [Entwicklung](entwicklung.md) und [App-README](../app/README.md)).

1. Installiere [DietPi](https://dietpi.com/docs/install/) oder
   [Raspberry Pi OS Lite (64 Bit)](https://www.raspberrypi.com/software/)
   für dein Pi-Modell. `uname -m` sollte `aarch64` melden.
2. Installiere das [Dart-SDK für Linux ARM64](https://dart.dev/get-dart/archive).
   Stelle sicher, dass `dart --version` mindestens 3.10 liefert (Dart 3).
3. Führe als normaler Benutzer aus (`sudo` bei Root-Anmeldung weglassen):

   ```sh
   sudo apt update
   sudo apt install git curl libsqlite3-0
   git clone https://github.com/robatsh/meinEinkauf.git
   cd meinEinkauf/server
   dart pub get
   dart run bin/server.dart
   ```

Der Server lauscht auf `127.0.0.1:8080`. Stelle den [SSH-Tunnel](#lokal-vom-eigenen-pc-zugreifen)
auf Port 8080 um und öffne `http://127.0.0.1:18080/register` auf deinem PC.
Der Setup-Code steht im Terminal des Pi. Richte das Konto unter
`http://127.0.0.1:18080/admin` ein. Bei der [HTTPS-Anleitung](zugang.md)
verwendest du auf dem Pi `127.0.0.1:8080` als Ziel.

### Automatisch mit dem Pi starten

Für Dauerbetrieb kannst du das Serverprogramm kompilieren und als
systemd-Dienst starten. Führe im Repo-Ordner `server` aus:

```sh
dart compile exe bin/server.dart -o einkauf-server
pwd
id -un
```

Beende den laufenden Dart-Server mit **Strg+C**. Lege mit
`sudoedit /etc/systemd/system/meineinkauf.service` diese Datei an.
Ersetze `DEINNAME` und beide Pfade durch den Benutzernamen und den
absoluten Pfad aus den Befehlen oben. Derselbe Arbeitsordner sorgt
dafür, dass der Dienst dieselbe SQLite-Datei verwendet.

```ini
[Unit]
Description=meinEinkauf-Server

[Service]
User=DEINNAME
WorkingDirectory=/home/DEINNAME/meinEinkauf/server
ExecStart=/home/DEINNAME/meinEinkauf/server/einkauf-server
Restart=on-failure

[Install]
WantedBy=multi-user.target
```

```sh
sudo systemctl daemon-reload
sudo systemctl enable --now meineinkauf
sudo journalctl -u meineinkauf -n 40
curl -fsS http://127.0.0.1:8080/health
```

Für ein Update sichere zuerst `server/data/backups` auf einem anderen
Gerät. Hole den gewünschten Git-Stand, führe `dart pub get` aus, baue
zunächst mit `dart compile exe bin/server.dart -o einkauf-server.neu` und
tausche bei erfolgreichem Build die Datei via
`mv einkauf-server.neu einkauf-server` aus. Starte den Dienst mit
`sudo systemctl restart meineinkauf` neu und prüfe Log und `/health`.

## VPS mieten

Ein VPS ist eine gemietete virtuelle Maschine. Suche einen kleinen
x86-64-Tarif mit Debian oder Ubuntu aus, etwa bei [Hetzner Cloud](https://www.hetzner.com/cloud/).
Vergleiche den Gesamtpreis inklusive öffentlicher IPv4 und optionaler
Snapshots. Im Unterschied zum Heimanschluss richtest du die Freigaben
in der Anbieter-Firewall und auf dem Server ein. Melde dich über SSH an,
folge dem [Linux-Schnellstart](README.md#linux-terminal) und nutze einen
[SSH-Tunnel](#lokal-vom-eigenen-pc-zugreifen) für die Ersteinrichtung.
Für eine öffentliche Adresse kannst du einen DNS-Eintrag für die feste
IP des VPS einrichten und [Caddy](zugang.md#caddy) davor setzen.

## Lokal vom eigenen PC zugreifen

Wenn der Server in einer VM, auf einem Mini-PC oder VPS läuft, öffne auf
deinem PC PowerShell oder ein Terminal. Ersetze `DEINNAME` und die
Beispiel-IP durch deinen SSH-Benutzer und die Server-IP. SSH muss auf
dem Server eingerichtet sein.

```sh
ssh -N -L 127.0.0.1:18080:127.0.0.1:18080 DEINNAME@192.168.1.20
```

Für VirtualBox mit der oben beschriebenen NAT-Weiterleitung:

```sh
ssh -p 2222 -N -L 127.0.0.1:18080:127.0.0.1:18080 DEINNAME@127.0.0.1
```

Bei direktem Dart-Betrieb (wie auf dem Pi) ersetze den **letzten** Port in
`-L` durch `8080`. Lass das Terminal offen. Die Weboberfläche erreichst
du jetzt am eigenen PC unter `http://127.0.0.1:18080`. Wenn der lokale
Port bereits belegt ist, ändere den ersten Port in `-L` und passe die
Adresse im Browser an.

## Docker-Image selbst bauen

Auf einem x86-64-System mit Docker und Git:

```sh
git clone https://github.com/robatsh/meinEinkauf.git
cd meinEinkauf/server
mkdir -p backups
sudo chown 10001:10001 backups
docker compose up --build -d
curl -fsS http://127.0.0.1:18080/health
```

Der erste Build lädt Flutter und baut die Webversion. Compose verwendet
das Repo-Hauptverzeichnis als Build-Kontext, damit der Build auf
`shared/` zugreifen kann. Verwende für eigene Builds im weiteren Betrieb
`docker compose` ohne `-f compose.image.yaml`.
