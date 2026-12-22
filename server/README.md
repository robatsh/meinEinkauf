# meinEinkauf-Server

Der optionale Server bietet Konten, Geräteanmeldungen, Haushalte mit
Einladungen, die verschlüsselte Synchronisierung der Listen, eine
Weboberfläche für Konto und Serververwaltung sowie die Auslieferung der
Webversion. Über API-Keys setzen andere Apps Artikel auf eine
Liste und erfahren bei aktivierter Rückmeldung, ob sie gekauft wurden.

Die [Funktionsübersicht](../docs/funktionsuebersicht.md#server-für-gemeinsame-nutzung)
beschreibt die Serverfunktionen für Haushalte und Betreiber.

## Was teilt ihr miteinander?

Ein Docker-Container kann viele Familien versorgen. Jede Familie legt auf
derselben Instanz ihren eigenen Haushalt an und verwaltet ihre Mitglieder
selbst. Listen und Schlüssel bleiben pro Haushalt getrennt. Updates und
Datenbanksicherungen betreffen die ganze Instanz. Die App verbindet auch Haushalte
verschiedener Server. Die [Serververwaltung](verwaltung.md) und die Verwaltung
eines Haushalts sind getrennte Rollen. Eine Einladung per Link oder QR-Code
gilt für den ganzen Haushalt. Für eine einzelne Liste kann ein Haushaltsverwalter
stattdessen einer Anwendung einen [API-Key](../docs/api-fuer-apps.md) zum
Einreichen von Artikeln geben.

Beim normalen Abgleich sind Listeninhalte Ende zu Ende verschlüsselt.
API-Eingaben verarbeitet der Server kurz im Klartext und verschlüsselt sie
vor dem Speichern. Hinweise zu Metadaten, Sicherungen und persönlichen
Wiederherstellungsschlüsseln stehen unter [Datenschutz im Detail](../docs/funktionsuebersicht.md#datenschutz-im-detail).

## Welches Gerät passt zu dir?

| Was du vorhast | So kannst du starten |
| --- | --- |
| Am Windows-PC ausprobieren | [Docker Desktop mit WSL 2](#windows-powershell). Die Webversion öffnet sich direkt im Browser. |
| Linux auf einem Windows-PC ausprobieren | [Oracle VirtualBox mit DietPi](installation.md#virtualbox-unter-windows). Windows bleibt dein Host, der Server läuft in einer Linux-VM. |
| Zu Hause dauerhaft betreiben | [x86-64-Mini-PC oder Thin Client mit DietPi, Debian oder Ubuntu](installation.md#mini-pc-mit-dietpi). |
| Vorhandenen Raspberry Pi nutzen | [Raspberry Pi mit 64-Bit-Linux und Dart](installation.md#raspberry-pi). Dieser Weg braucht mehr Handarbeit. |
| Online sein, auch wenn zu Hause alles aus ist | [Kleiner x86-64-VPS](installation.md#vps-mieten). Monatliche Mietkosten, dafür läuft der Server unabhängig vom Heimanschluss. |

## Schnellstart mit fertigem Image

Der Schnellstart läuft auf demselben Rechner, auf dem du auch den Browser
öffnest. Du brauchst weder eine Domain noch eine Einstellung am Router.
Das Image enthält die Webversion und läuft als Linux-Container für
`amd64` (x86-64, Intel/AMD).

### Windows (PowerShell)

Installiere und starte [Docker Desktop](https://docs.docker.com/desktop/setup/install/windows-install/)
mit WSL 2 und Linux-Containern. Öffne anschließend **PowerShell** und führe
die Befehle nacheinander aus. Der Ordner in deinem Benutzerverzeichnis ist
dein Compose-Projektordner. Verwende ihn auch später für Updates.

```powershell
New-Item -ItemType Directory -Force "$env:USERPROFILE\meineinkauf" | Out-Null
Set-Location "$env:USERPROFILE\meineinkauf"
Invoke-WebRequest -Uri "https://raw.githubusercontent.com/robatsh/meinEinkauf/main/server/compose.image.yaml" -OutFile "compose.image.yaml"
New-Item -ItemType Directory -Force backups | Out-Null
docker compose -f compose.image.yaml up -d
Invoke-RestMethod http://127.0.0.1:18080/health
```

### Linux (Terminal)

Installiere zuerst Docker Engine mit dem Compose-Plugin für dein System,
zum Beispiel nach der [Docker-Anleitung für Debian](https://docs.docker.com/engine/install/debian/)
oder [Ubuntu](https://docs.docker.com/engine/install/ubuntu/). Die
Docker-Befehle setzen Zugriff auf den Docker-Dienst voraus. Wenn deine
Installation dafür Root-Rechte braucht, setze jeweils `sudo` davor.

```sh
mkdir -p ~/meineinkauf
cd ~/meineinkauf
curl -fsSLo compose.image.yaml https://raw.githubusercontent.com/robatsh/meinEinkauf/main/server/compose.image.yaml
mkdir -p backups
sudo chown 10001:10001 backups
docker compose -f compose.image.yaml up -d
curl -fsS http://127.0.0.1:18080/health
```

### Erster Aufruf

Unter Linux zeigt `/health` die Antwort `{"status":"ok"}`. PowerShell
zeigt `ok` in der Spalte `status`. Dann kannst du
[die Webversion](http://127.0.0.1:18080/app/) öffnen. Wenn der Aufruf
scheitert, prüfe mit `docker compose -f compose.image.yaml ps`, ob der
Dienst `einkauf` läuft, und sieh in die [Fehlersuche](zugang.md#wo-hängt-es).
Läuft Docker auf einem anderen Rechner, kannst du die Ersteinrichtung
über einen [SSH-Tunnel](installation.md#lokal-vom-eigenen-pc-zugreifen)
durchführen.

## Server einrichten (Schritt für Schritt)

1. **Konto anlegen.** Registriere dich in der Webversion. Das Passwort
   braucht mindestens zwölf Zeichen.
2. **Adminzugang einrichten.** Führe im Compose-Projektordner
   `docker compose -f compose.image.yaml logs --tail 80 einkauf` aus.
   Suche nach dem **Setup-Code**. Öffne
   [die Verwaltung](http://127.0.0.1:18080/admin), melde dich mit deinem
   Konto an und gib den Code ein.
3. **Registrierung einstellen.** Wähle in der Verwaltung für einen
   privaten Server „Nur mit Einladung oder Code“ oder „Geschlossen“.
   Prüfe unter „Sicherungen“, ob eine tägliche Kopie geschrieben wurde.
   Bei einer Warnung hilft die [Anleitung zur Datensicherung](betrieb.md#update-und-datensicherung).
4. **Zugang für weitere Geräte wählen.** Für einen privaten Haushalt
   funktioniert ein [VPN mit HTTPS](zugang.md#privater-zugang-mit-tailscale-serve)
   ohne Routerfreigaben. Für eine öffentliche Adresse findest du
   [DynDNS und Reverse-Proxys](zugang.md#öffentlicher-zugang-mit-dyndns).
5. **Haushalt einrichten.** Hinterlege die endgültige HTTPS-Adresse unter
   „Adresse der App“ in der Verwaltung. Nutze in der App „Gemeinsam
   einkaufen“ → „Ich richte es neu ein“, trage die Serveradresse ein und
   lade die anderen ein.

## Weiterführende Anleitungen

| Thema | Anleitung |
| --- | --- |
| Geräte und Installationswege | [VirtualBox, DietPi, Raspberry Pi, VPS und eigener Docker-Build](installation.md) |
| Netzwerk und HTTPS | [Tailscale, DynDNS, Caddy, nginx, Nginx Proxy Manager und Fehlersuche](zugang.md) |
| Serververwaltung | [Konten, Registrierung, E-Mail, Sicherheit und rechtliche Texte](verwaltung.md) |
| Wartung | <a id="update-und-datensicherung"></a>[Update und Datensicherung](betrieb.md#update-und-datensicherung) · <a id="befehle-im-container"></a>[Befehle im Container](betrieb.md#befehle-im-container) · <a id="mit-einem-handy-im-lan-testen"></a>[LAN-Test mit Handy](betrieb.md#mit-einem-handy-im-lan-testen) |
| Entwicklung | [Lokaler Dart-Start und Datenbank](entwicklung.md) · <a id="tests"></a>[Tests](entwicklung.md#tests) |
| Schnittstellen | [Interne REST-API](api.md) · <a id="api-für-externe-apps"></a>[API für externe Apps](api.md#api-für-externe-apps) |
