# Vom Heimnetz und von unterwegs zugreifen

[Zurück zum Server-Einstieg](README.md)

Prüfe zuerst auf dem Server, ob `http://127.0.0.1:18080/health`
`{"status":"ok"}` liefert. Bei direktem Dart-Betrieb, etwa auf dem
Raspberry Pi, verwendest du in dieser Anleitung Port `8080` als Ziel.

| Ziel | Passender Weg |
| --- | --- |
| Nur dein Haushalt, auch unterwegs | [Tailscale Serve](#privater-zugang-mit-tailscale-serve). Jedes zugreifende Gerät braucht Tailscale. |
| Öffentliche Adresse ohne zusätzliche App | [DynDNS und Caddy](#öffentlicher-zugang-mit-dyndns). Der Heimanschluss muss von außen erreichbar sein. |
| Nur zu Hause, ohne externen Zugangsdienst | [Caddy im Heimnetz](#caddy-im-heimnetz). Du richtest einen lokalen Namen ein und verteilst ein eigenes Stammzertifikat. |

## Privater Zugang mit Tailscale Serve

Tailscale verbindet deine Geräte in einem privaten Netz (Tailnet).
Serve gibt der Anwendung eine HTTPS-Adresse in diesem Netz. Das
funktioniert ohne Portweiterleitung am Heimrouter, auch bei CGNAT.
Für private Nutzung gibt es einen kostenlosen Personal-Tarif mit
Nutzungslimits. [Tailscale-Tarife](https://tailscale.com/pricing)

1. Installiere [Tailscale](https://tailscale.com/download) auf dem
   Rechner, auf dem Port `18080` erreichbar ist, und auf deinem Handy.
   Wenn der Server in einer VM läuft, installiere Tailscale in der VM.
2. Melde den Server und dein Handy im selben Tailnet an. Gib weiteren
   Haushaltsmitgliedern Zugriff mit ihren eigenen Tailscale-Konten.
3. Führe diesen Befehl auf dem Server aus, unter Windows in PowerShell.
   Unter Linux kann je nach Installation `sudo` nötig sein. Falls der
   Befehl einen Link zum Aktivieren von HTTPS ausgibt, folge ihm und
   führe den Befehl erneut aus.
   [Tailscale Serve](https://tailscale.com/docs/reference/tailscale-cli/serve)

   ```sh
   tailscale serve --bg http://127.0.0.1:18080
   tailscale serve status
   ```

4. Schalte am Handy WLAN aus, lass Tailscale verbunden und rufe die
   ausgegebene HTTPS-Adresse mit `/health` am Ende auf. Wenn `status: ok`
   erscheint, hinterlege die HTTPS-Adresse ohne `/health` unter
   „Adresse der App“ in `/admin` und verwende sie in der App.

## Öffentlicher Zugang mit DynDNS

**DynDNS** hält einen Namen wie `mein-haushalt.duckdns.org` aktuell, wenn
dein Internetanbieter die öffentliche IP-Adresse ändert. Ein
**Reverse-Proxy** nimmt Browser- und App-Anfragen entgegen und reicht
sie lokal an meinEinkauf weiter. Der Proxy kümmert sich um das
**HTTPS-Zertifikat**, mit dem Browser und App die Verbindung prüfen und
verschlüsseln.

| Anbieter | Was du bekommst |
| --- | --- |
| [Duck DNS](https://www.duckdns.org/) | Kostenloser Name unter `duckdns.org`. Ein Updater im Router oder auf dem Server meldet IP-Änderungen. |
| [No-IP](https://www.noip.com/personal) | Kostenloser Einstieg mit Bestätigung alle 30 Tage. Bezahlte Tarife sparen die regelmäßige Bestätigung. |
| Eigene Domain | Jährliche Domainkosten. Bei wechselnder IP brauchst du einen Router oder DNS-Client, der den Anbieter aktualisieren kann. Bei einer festen VPS-IP reicht ein DNS-Eintrag. |

### Duck DNS einrichten

1. Melde dich bei Duck DNS an und lege eine freie Subdomain an. Ersetze
   `mein-haushalt.duckdns.org` in den folgenden Beispielen durch deinen
   Namen.
2. Halte den DNS-Eintrag aktuell. Nutzt dein Router Duck DNS, richte den
   Updater dort ein. Andernfalls verwende für den Server die Anleitung
   „linux cron“ oder „windows-powershell“ bei
   [Duck DNS](https://www.duckdns.org/install.jsp). Bewahre den
   Update-Token wie ein Passwort auf.
3. Prüfe mit `nslookup -type=A mein-haushalt.duckdns.org`, ob der Name
   auf die öffentliche IPv4 deines Anschlusses zeigt. Wenn du zusätzlich
   einen AAAA-Eintrag setzt, muss diese IPv6-Adresse von außen erreichbar
   sein und zum Proxy führen.
4. Leite TCP `80` und `443` im Router an die feste LAN-Adresse des
   Proxy-Rechners weiter und erlaube die Ports in dessen Firewall. Beim
   VPS öffnest du die Ports in der Anbieter- und Server-Firewall. Der
   Backend-Port `18080` bleibt an `127.0.0.1` gebunden.

**Keine erreichbare IPv4?** Vergleiche die IPv4, die der Router als
Internetadresse anzeigt, mit deiner von außen sichtbaren IPv4. Eine
Adresse aus `100.64.0.0/10`, eine private IPv4 oder ein Anschluss mit
DS-Lite sind Hinweise darauf, dass IPv4-Portweiterleitungen am eigenen
Router allein nicht ausreichen. Für den Haushalt kannst du direkt
[Tailscale](#privater-zugang-mit-tailscale-serve) nutzen. Für eine
öffentliche Adresse für IPv4- und IPv6-Geräte kommt ein
[VPS](installation.md#vps-mieten) infrage. Ein DNS-basiertes Zertifikat
allein schafft noch keinen Zugang vom Internet.
[Zertifikatsprüfungen bei Let's Encrypt](https://letsencrypt.org/docs/challenge-types/)

## Caddy

Führe die folgenden Schritte **auf dem Linux-Server** aus, auf dem
meinEinkauf läuft. Installiere [Caddy als Dienst](https://caddyserver.com/docs/install).
Ergänze in `/etc/caddy/Caddyfile` diesen Block mit deinem Namen:

```caddyfile
mein-haushalt.duckdns.org {
    reverse_proxy 127.0.0.1:18080
}
```

```sh
sudo caddy validate --config /etc/caddy/Caddyfile
sudo systemctl reload caddy
```

Caddy beantragt und erneuert das Zertifikat automatisch. Für diesen
Aufbau müssen DNS und die Router- bzw. Firewallfreigaben schon stimmen.
Die Ports 80 und 443 müssen für Caddy frei sein.
[Automatisches HTTPS in Caddy](https://caddyserver.com/docs/automatic-https)

Teste mit ausgeschaltetem WLAN am Handy
`https://mein-haushalt.duckdns.org/health`. Wenn `{"status":"ok"}`
erscheint, öffne `/app/` für die Webversion oder trage die HTTPS-Adresse
in der installierten App ein. Prüfe auch die Anmeldung unter `/admin`
und hinterlege dort die neue „Adresse der App“.

### Caddy im Heimnetz

Für ein reines Heimnetz zeigst du mit einem lokalen DNS-Eintrag
`einkauf.home.arpa` auf die LAN-Adresse des Caddy-Rechners. Nutze auf
den Geräten den DNS-Server deines Heimnetzes. Verwende den folgenden
Block und lade Caddy wie oben neu:

```caddyfile
einkauf.home.arpa {
    tls internal
    reverse_proxy 127.0.0.1:18080
}
```

Gib TCP 443 in der Host-Firewall für dein LAN frei. Installiere die
öffentliche Datei `root.crt` der lokalen Caddy-CA als vertrauenswürdiges
Stammzertifikat auf jedem Gerät, das zugreifen soll. Lass den privaten
CA-Schlüssel auf dem Server. Öffne anschließend
`https://einkauf.home.arpa/health`. Wenn die installierte App
benutzerinstallierte Zertifikate ablehnt, nutze einen der Wege mit
öffentlich vertrauenswürdigem Zertifikat, etwa Tailscale Serve.
[Caddys lokale Zertifikate](https://caddyserver.com/docs/automatic-https#local-https)

## nginx

Wenn nginx bereits auf demselben Linux-Host läuft, ergänze einen
eigenen virtuellen Host. Der Block startet mit HTTP, damit Certbot
danach das Zertifikat ausstellen und die HTTPS-Weiterleitung einrichten
kann. Teste bis dahin nur `/health`.

```nginx
server {
    listen 80;
    server_name mein-haushalt.duckdns.org;

    location / {
        proxy_pass http://127.0.0.1:18080;
        proxy_http_version 1.1;
        proxy_set_header Host $http_host;
        proxy_set_header X-Forwarded-Host $http_host;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header X-Forwarded-For $remote_addr;
        proxy_read_timeout 60s;
    }
}
```

Auf Debian oder Ubuntu kannst du die Datei in
`/etc/nginx/sites-available/meineinkauf` anlegen und unter `sites-enabled`
verlinken. Installiere [Certbot mit nginx-Plugin](https://certbot.eff.org/)
für dein System. Teste und lade nginx neu, bevor du das Zertifikat anforderst:

```sh
sudo nginx -t
sudo systemctl reload nginx
sudo certbot --nginx -d mein-haushalt.duckdns.org
sudo certbot renew --dry-run
```

Wenn du DNS über IPv6 eingerichtet hast, ergänze für den virtuellen
Host auch `listen [::]:80;` und prüfe nach der Certbot-Einrichtung
zusätzlich die IPv6-HTTPS-Bindung. Für Anfragen, die bis zu 25 Sekunden
auf neue Einkaufsdaten warten, soll das Proxy-Lese-Timeout mindestens
60 Sekunden betragen.

## Nginx Proxy Manager

Bei einem vorhandenen [Nginx Proxy Manager](https://nginxproxymanager.com/guide/)
auf demselben Docker-Host erreichst du das Backend über ein gemeinsames
Docker-Netz. Jeder Container hat sein eigenes `127.0.0.1`.

1. Erstelle einmalig das Netz mit `docker network create einkauf-proxy`.
2. Ergänze im Compose-Projekt von Nginx Proxy Manager beim Proxy-Dienst
   das Netz `einkauf-proxy` **zusätzlich** zu dessen bisherigen Netzen
   und deklariere es auf oberster Ebene unter `networks` mit
   `external: true`. Bei einem Projekt ohne eigene Netze behältst du
   `default` ausdrücklich in der Netzliste des Proxy-Dienstes.
   Wende die Änderung mit `docker compose up -d` dort an.
3. Lege neben `compose.image.yaml` die Datei `compose.proxy.yaml` an:

   ```yaml
   services:
     einkauf:
       networks:
         - einkauf-proxy

   networks:
     einkauf-proxy:
       external: true
   ```

4. Führe im meinEinkauf-Ordner
   `docker compose -f compose.image.yaml -f compose.proxy.yaml up -d`
   aus. Verwende für künftige Compose-Aufrufe dieselben beiden Dateien.
5. Lege in Nginx Proxy Manager einen „Proxy Host“ mit deiner Domain an.
   Wähle als Schema `http`, als Ziel `einkauf` und als Port `8080`.
   Fordere im Bereich „SSL“ ein Let's-Encrypt-Zertifikat an und aktiviere
   „Force SSL“. Der Verwaltungsport von Nginx Proxy Manager bleibt intern.
   Prüfe anschließend `https://DEIN-HOSTNAME/health`.

## Wo hängt es?

| Was du siehst | Was du prüfen kannst |
| --- | --- |
| Lokal kommt kein `ok` zurück | Prüfe zuerst `docker compose -f compose.image.yaml ps` und `docker compose -f compose.image.yaml logs --tail 80 einkauf`. Beim Dart-Dienst hilft `sudo journalctl -u meineinkauf -n 40`. |
| Lokal geht es, über Mobilfunk kommt ein Timeout | Prüfe mit `nslookup` den DNS-Eintrag, dann Portweiterleitungen, Firewall und CGNAT. Bei Tailscale prüfe die Verbindung auf Handy und Server sowie `tailscale serve status`. |
| Der Name geht über Mobilfunk, zu Hause aber nicht | Dein Router unterstützt möglicherweise keinen Zugriff auf die eigene öffentliche IP aus dem LAN. Richte im Heimnetz einen DNS-Eintrag ein, der denselben Namen auf die LAN-IP des Proxys auflöst. |
| Proxy meldet `502 Bad Gateway` | Prüfe den Backend-Port und ob der Proxy das Ziel erreicht. Ein Proxy auf dem Host nutzt `127.0.0.1:18080`, Nginx Proxy Manager im gemeinsamen Docker-Netz nutzt `einkauf:8080`. |
| Zertifikat fehlt oder Browser warnt | Bei einem öffentlichen Namen prüfe A-/AAAA-Einträge und Erreichbarkeit von 80/443. Bei Caddy zeigt `sudo journalctl -u caddy -n 50` Details. Bei internem HTTPS prüfe am Client das Stammzertifikat. |
| `/health` geht, Anmeldung unter `/admin` scheitert | Prüfe die HTTPS-Adresse, die Proxy-Header und die Einstellungen für [Browser-Adressen](betrieb.md#ports-variablen-und-browser-adressen). Bei abweichendem Host kannst du die öffentliche URL explizit in `EINKAUF_ORIGIN` aufnehmen. |
