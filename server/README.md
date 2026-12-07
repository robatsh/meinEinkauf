# meinEinkauf-Server

Der optionale Server bietet Konten, Geräteanmeldungen, Haushalte mit
Einladungen, die verschlüsselte Synchronisierung der Listen, eine
Weboberfläche für Konto und Serververwaltung sowie die Auslieferung der
Webversion. Über API-Keys setzen andere Apps Artikel auf eine
Liste und erfahren bei aktivierter Rückmeldung, ob sie gekauft wurden.

Die [Funktionsübersicht](../docs/funktionsuebersicht.md#server-für-gemeinsame-nutzung)
beschreibt die Serverfunktionen für Haushalte und Betreiber.

## Lokal entwickeln

Voraussetzungen unter Ubuntu sind Dart ab 3.10 (auch im Flutter-SDK
enthalten) und die SQLite-Laufzeitbibliothek `libsqlite3-0`.

```sh
cd server
dart pub get
dart run bin/server.dart
```

Der Server lauscht standardmäßig auf `127.0.0.1:8080`. Im Browser öffnet
`http://127.0.0.1:8080/register` das Registrierungsformular. Ein Konto
braucht ein Passwort mit mindestens 12 Zeichen. Solange es keinen
Serveradmin gibt, schreibt der Server beim Start einen **Setup-Code** ins
Terminal. Eigenes Konto registrieren, unter `/admin` anmelden und den
Code eingeben – dann ist das Konto Admin. Alternativ in einem zweiten
Terminal im gleichen Verzeichnis:

```sh
dart run bin/server.dart grant-admin admin@example.net
```

Das Konto muss dir gehören. Standardmäßig ist die E-Mail-Bestätigung
ausgeschaltet. Mit eingerichtetem Mailversand lässt sie sich unter
`/admin` aktivieren. Anmeldung unter
`http://127.0.0.1:8080/login`, Adminübersicht unter `/admin`.
Die Datenbank liegt standardmäßig unter `server/data/einkauf.sqlite3`.

Mit `adb reverse tcp:8080 tcp:8080` kann ein per USB verbundenes
Android-Gerät den Entwicklungsserver unter `127.0.0.1:8080` erreichen.

## REST-API

Die interne API für die App liegt unter `/api/v1` und spricht JSON
(`Content-Type: application/json`, höchstens 8 KiB, Sync bis
`SyncProtocol.maxBodyBytes`). Fehler haben immer die Form
`{"error": "<Text>"}`, teilweise mit `"code"`. Geschützte Endpunkte
erwarten `Authorization: Bearer <token>`. Web-Sitzungen laufen nach zwölf
Stunden ab, Gerätesitzungen (Login mit `device`) laufen nicht ab und
werden über `/devices` verwaltet. Gesperrte Konten gelten als nicht
angemeldet. Zeitangaben sind ISO-8601 in UTC.

`GET /health` (ohne `/api/v1`, ohne Anmeldung) meldet nur die
Erreichbarkeit: `{"status": "ok"}`.

| Methode | Pfad | Eingabe oder Funktion |
| --- | --- | --- |
| GET | `/server-info` | `registration` (`open`, `restricted`, `closed`), `password_reset`, `email_verification` |
| POST | `/register` | `email`, `auth` und `account_key` (siehe unten; ältere Apps: `password`), optional `code` (Registrierungscode) oder `invite` (Token einer Einladung) → 201 mit `verify` (E-Mail bestätigen); sonst 403 mit `code` `registration_restricted` bzw. `registration_closed` |
| POST | `/email/verify` | `email`, `code` → 204; falsch oder abgelaufen 400 (`invalid_code`, `expired_code`) |
| POST | `/email/resend` | `email` → 204; ohne Mailversand 503 (`mail_unavailable`) |
| POST | `/password/forgot` | `email` → immer 204 (verrät nicht, ob es das Konto gibt); ohne Mailversand 503 |
| POST | `/password/reset` | `auth` + `account_key` (ältere Apps: `password`) und entweder `email` + `code` oder `token` (Link; mit `auth` auch `email`) → 204, beendet alle Sitzungen und ersetzt den Kontoschlüssel |
| POST | `/password/reset/email` | `token` (Link) → `email`; die App braucht die Adresse zum Ableiten; ungültig 400 `invalid_code` |
| POST | `/login` | `email`, `auth` + `account_key` (oder `password`; ältere Konten ohne Umstellung antworten auf `auth` mit 409 `password_upgrade`), optional `device` (1–80 Zeichen); → `token`, `expires_in` (bei Geräten `null`) und `device_id`; gesperrt → 403; E-Mail unbestätigt → 403 mit `code` `email_unverified` |
| POST | `/logout` | Aktuelle Sitzung beenden → 204 |
| GET | `/me` | `id`, `email`, `created_at` |
| GET | `/account/export` | Alles, was der Server über das Konto speichert (Geräte, Haushalte, API-Keys mit Statistik) |
| GET | `/devices` | `devices`: `id`, `name`, `created_at`, `last_seen_at`, `current`, `recovery` |
| PUT | `/devices/current/key` | `public_key` (X25519, Base64url) der aktuellen Gerätesitzung → 204; Web-Sitzung → 400 |
| DELETE | `/devices/{id}` | Eigenes Gerät abmelden (auch den Wiederherstellungsschlüssel) → 204 |
| GET | `/recovery` | Wiederherstellungsschlüssel: `device_id`, `public_key`, `created_at` (ohne Schlüssel `null`), `households` (IDs mit hinterlegtem Schlüsselbund) |
| PUT | `/recovery` | `public_key` → 200 `device_id`; ersetzt einen alten (dann Schlüsselwechsel); nur Gerätesitzungen |
| DELETE | `/recovery` | → 204 (danach Schlüsselwechsel); ohne Schlüssel 404 |
| GET | `/account-key` | Kontoschlüssel: `public_key` (oder `null`), `households` (IDs mit hinterlegtem Schlüsselbund) |
| POST | `/devices/current/session` | Weitere Sitzung dieses Geräts (für einen zweiten Haushalt, ohne Passwort) → `token` |
| POST | `/account/password` | `current`, `new` (12–128 Zeichen) → 204; beendet alle anderen Sitzungen |
| DELETE | `/account` | `password` → 204; löscht Konto, Sitzungen, Mitgliedschaften |
| GET | `/account/two-factor` | Zwei-Faktor-Anmeldung: `method` (`totp`, `email` oder `null`), `backup_codes` (übrig), `email_available` |
| POST | `/account/two-factor/totp` | Passwort (`auth` oder `password`) → `secret`, `uri` (`otpauth://`); gilt erst nach `…/confirm` |
| POST | `/account/two-factor/confirm` | `otp` (erster Code der App) → `backup_codes` (zehn, je einmal) |
| POST | `/account/two-factor/email` | Passwort → `backup_codes`; Code per E-Mail bei jeder neuen Anmeldung (nur mit Mailversand) |
| POST | `/account/two-factor/backup-codes` | Passwort → neue `backup_codes`, die alten verfallen |
| DELETE | `/account/two-factor` | Passwort → 204; schaltet den zweiten Faktor ab |
| GET | `/households` | `households`: `id`, `name`, `role`, `members`, `key_epoch` |
| POST | `/households` | `name` → 201 `id`, `name`, `role` |
| PATCH | `/households/{id}` | `name`; nur Verwalter |
| GET | `/households/{id}/members` | `members`: `account_id`, `email`, `role`, `me` |
| PATCH | `/households/{id}/members/{accountId}` | `role` (`owner` oder `member`); nur Verwalter → `account_id`, `email`, `role`, `me`; letzter Verwalter → 409 `last_owner` |
| DELETE | `/households/{id}/members/{accountId}` | Verlassen (eigenes Konto) oder Entfernen (Verwalter) → 204; letzter Verwalter bei weiteren Mitgliedern → 409 `last_owner` |
| GET | `/households/{id}/devices` | `devices`: `device_id`, `account_id`, `email`, `name`, `public_key`, `recovery` (Gerätesitzungen aller Mitglieder, Wiederherstellungsschlüssel eingeschlossen) |
| POST | `/households/{id}/keys` | `epoch` (= aktuelle Epoche + 1, sonst 409 `epoch_conflict`), `envelopes`: bis 200 × `device_id`, `data` → 204 |
| GET | `/households/{id}/keys?after=N` | `envelopes`: `epoch`, `data` für das aufrufende Gerät, Epoche > N aufsteigend |
| PUT | `/households/{id}/recovery` | `epoch` (= aktuelle Epoche, sonst 409 `epoch_conflict`), `data` (ganzer Schlüsselbund für den Wiederherstellungsschlüssel, bis 16384 Zeichen) → 204; ohne Schlüssel 404 |
| PUT, GET | `/households/{id}/account-key` | Wie `…/recovery`, für den Kontoschlüssel |
| GET | `/households/{id}/recovery` | `ring` (`epoch`, `data` oder `null`) und `envelopes` des Wiederherstellungsschlüssels nach dieser Epoche; ohne Schlüssel 404 |
| POST | `/households/{id}/invitations` | `keyring` (verschlüsselter Schlüsselbund, bis 16384 Zeichen), optional `epoch` (aktuelle Schlüsselepoche) → 201 `token`, `expires_at` (7 Tage, einmalig) |
| POST | `/invitations/accept` | `token` → `id`, `name`, `role`, `keyring` (bei alten Einladungen `null`); ungültig → 404 |
| POST | `/households/{id}/sync` | `SyncRequest` → `SyncResponse` mit `cursor`, `key_epoch`, `rotate`; `since` zu groß → 409 `cursor_ahead`, vor dem letzten Aufräumen → 409 `resync_required`; Zeitstempel über fünf Minuten in der Zukunft → 422 `clock_ahead` |
| GET | `/households/{id}/wait?since=N` | Long-Polling bis zur nächsten Änderung → `cursor` |

Beim Löschen eines Kontos werden Haushalte ohne weitere Mitglieder samt
Sync-Daten gelöscht. War das Konto einziger Verwalter, wird das am
längsten beigetretene Mitglied Verwalter. Einladungs- und Sitzungstoken
speichert der Server nur als SHA-256-Hash. Sync-Inhalte sind
Ende-zu-Ende-verschlüsselt (siehe `shared/`).

**Schlüsselwechsel:** Jedes Gerät hinterlegt seinen öffentlichen
Schlüssel. Wird ein Mitglied entfernt oder verlässt es den Haushalt, wird
ein Gerät abgemeldet (auch per Logout oder Passwortänderung) oder ein
Konto gesperrt oder gelöscht, meldet der Sync der betroffenen Haushalte
`rotate: true`. Ein Gerät erzeugt dann einen neuen Haushaltsschlüssel,
verschlüsselt ihn für jedes Gerät der Mitglieder und lädt die Umschläge
mit `POST …/keys` hoch. Der Server erwartet einen Umschlag für jedes aktuelle
Gerät mit hinterlegtem Schlüssel. Offene Einladungen verfallen bereits beim
Widerruf. Neue Einladungen sind wieder möglich, sobald der Server die neue
Epoche bestätigt und `rotate` zurückgesetzt hat. Andere Geräte holen neue Epochen mit `GET …/keys?after=N`.

**Wiederherstellungsschlüssel:** Ausweg, wenn kein Gerät mehr angemeldet
ist (wer allein nutzt und sein Handy verliert). Die App erzeugt einen
Code (120 Bit, 24 Zeichen Crockford-Base32, `RecoveryCode` in `shared/`)
und leitet daraus ein Schlüsselpaar ab; der Code verlässt das Gerät nie.
Der Server führt den öffentlichen Teil als Sitzung ohne nutzbares Token
(`sessions.recovery = 1`), daher bekommt er bei jedem Schlüsselwechsel wie
ein Gerät einen Umschlag. Einmal je Haushalt legt ein Gerät des Kontos
zusätzlich den ganzen Schlüsselbund ab (`recovery_rings`), damit auch
ältere Einträge lesbar bleiben. Abrufen kann beides nur das eigene,
angemeldete Konto. Passwort ändern, „Passwort vergessen“ und Sperren
lassen den Schlüssel bestehen; Verlassen eines Haushalts löscht dessen
Schlüsselbund. Ein Haushalt mit Wiederherstellungsschlüssel gilt in der
Verwaltung nicht als „ohne Gerät“.

**Zwei-Faktor-Anmeldung (optional):** Im Profil der App lässt sich ein
zweiter Faktor einschalten: ein Code aus einer Authenticator-App (TOTP,
30 s, 6 Ziffern) oder ein Code per E-Mail. Er wird nur bei einer neuen
Anmeldung verlangt (`/login` mit `otp`; fehlt er, antwortet der Server mit
401 und `second_factor_totp` bzw. `second_factor_email`, falsch:
`second_factor_invalid`). Angemeldete Geräte, Sync und API-Keys laufen
weiter. Falsche Codes zählen für die Anmeldesperre wie falsche
Passwörter; ein App-Code gilt nur einmal. Zehn Wiederherstellungscodes
ersetzen je einmal den Code. Bei einer Authenticator-App verlangt auch
„Passwort vergessen“ (`/password/reset`) zusätzlich `otp`, sonst hebelte
ein übernommenes Postfach den Schutz aus. Haben Nutzer Handy und Codes
verloren, schaltet der Betreiber unter `/admin/konten` den zweiten Faktor
ab (im Sicherheitsprotokoll, mit Hinweis-Mail).

**Anmeldung und Kontoschlüssel (wie bei Bitwarden):** Das Passwort
verlässt die App nicht. Sie leitet aus E-Mail und Passwort mit Argon2id
(19 MiB, 2 Durchläufe; Salz aus der E-Mail-Adresse) und HKDF zwei Dinge
ab (`AccountSecret` in `shared/`): den Anmeldenachweis `auth`, von dem der
Server nur einen weiteren Argon2id-Hash speichert, und das Schlüsselpaar
des Kontos. Dessen öffentlichen Teil (`account_key`) führt der Server wie
den Wiederherstellungsschlüssel als Sitzung ohne Token
(`sessions.recovery = 2`, nicht in der Geräteliste); die verbundenen
Geräte legen dafür von selbst je Haushalt den Schlüsselbund ab. Ein neues
Gerät oder die Webversion meldet sich an, leitet den Schlüssel ab und hat
sofort alle Haushalte. Passwort ändern und „Passwort vergessen“ ersetzen
den Kontoschlüssel; die Geräte legen dann neu ab. Ältere Konten
(`accounts.kdf = 0`) stellt die nächste Anmeldung mit dem Passwort um.
Die eigenen Webseiten des Servers (`/login`, `/konto`) nehmen das
Passwort selbst entgegen und leiten auf dem Server ab. Grenze wie bei
jeder Web-App: Die Webversion kommt vom Server selbst; am sichersten ist
die installierte App.

**Aufräumen:** Ein Gerät meldet lange gelöschte Datensätze in
`SyncRequest.purge`. Der Server entfernt alle ihre Feldgruppen und merkt
sich die aktuelle Änderungsnummer als `purge_seq`. Geräte, deren `since`
zwischen 0 und `purge_seq` liegt, erhalten 409 `resync_required` und
synchronisieren ab `since = 0` neu. Ohne `more` ist `cursor` die aktuelle
Änderungsnummer des Haushalts.

## Weboberfläche und Webversion

Liegt der Flutter-Web-Build im Verzeichnis `EINKAUF_WEB` (im
Docker-Image immer), liefert der Server ihn unter `/app/` aus, und es gibt
nur eine Oberfläche: die App. `/`, `/register` und `/konto` leiten nach
`/app/` weiter; Registrierung, Konto, Haushalte und API-Keys liegen dort im
Profil. Der Server zeigt selbst nur `/login` (Anmeldung für die
Serververwaltung, mit „Passwort vergessen?“), `/admin` und `/datenschutz`.
Einladungslinks `/join#…` leiten zur App.

## Serververwaltung (`/admin`)

Nur für Konten mit Adminrolle. Ein Menüpunkt je
Thema, in Gruppen: Übersicht (Kennzahlen und „Zu prüfen“); Nutzer: Konten,
Haushalte, Registrierung; Schutz: Sicherheit, Sicherungen; Einstellungen:
E-Mail, Adresse, Rechtliches. Breit steht das Menü als Seitenleiste links,
schmal als aufklappbares Menü (ohne Skript). Ein roter Zähler zeigt, wo
etwas zu tun ist (Haushalte ohne Gerät, aktive Sperren). Im Code ist jedes
Thema ein `_AdminModule` in `lib/admin_web.dart` (mit `group` und optional
`badge`); Menü und Routen entstehen aus der Liste `_adminModules`. Ein
neues Thema ist ein weiterer Eintrag dort.

- **Ersteinrichtung:** Gibt es keinen aktiven Serveradmin (gesperrte
  zählen nicht), erzeugt der Server beim Start einen Setup-Code
  (16 Zeichen, z. B. `E340-AH4H-Y2YA-XXCG`) und schreibt ihn ins Log. Wer
  angemeldet `/admin` öffnet, sieht statt „Zugriff verweigert“ die Seite
  „Ersteinrichtung“; der richtige Code macht das Konto zum Admin. Der Code
  liegt nur im Speicher, gilt bis zum nächsten Neustart und wird nach
  10 Fehlversuchen ersetzt (neuer Code im Log). Ohne Admin führt die
  Anmeldung unter `/login` direkt dorthin. Steht im Sicherheitsprotokoll.
- **Adminrolle:** Unter Konten weitere Konten „Zum Serveradmin machen“ oder
  ihnen die „Adminrechte entziehen“ – mit Eintrag im Sicherheitsprotokoll
  und Hinweis-Mail an die Person. Die eigene Rolle lässt sich dort nicht
  entziehen, so bleibt immer ein Admin. Auf der Kommandozeile gibt es
  `grant-admin` und `revoke-admin`; den letzten aktiven Admin entzieht auch
  `revoke-admin` nicht.
- **Registrierung:** offen, nur mit Einladung oder Registrierungscode,
  oder geschlossen. Ein gültiger Einladungslink zu einem Haushalt erlaubt
  die Registrierung auch ohne Code. Den Registrierungscode (mindestens
  8 Zeichen) legt der Admin fest; ändern macht den alten ungültig. Dazu
  „E-Mail-Adresse bestätigen lassen“ (6-stelliger Code, vor der ersten
  Anmeldung) und „Bei neuen Konten benachrichtigen“ (Mail an alle Admins).
  Bestehende Konten gelten als bestätigt.
- **E-Mail-Versand:** SMTP-Server, Port, Verschlüsselung (STARTTLS,
  SSL/TLS oder ohne – nur im eigenen Netz), Benutzer, Passwort, Absender
  und die öffentliche Adresse für Links. Das SMTP-Passwort liegt im
  Klartext in der Datenbank, weil der Server sich damit anmelden muss.
  „Test-E-Mail senden“ zeigt Fehler des Mailservers direkt an. Ohne
  Mailversand gibt es weder „Passwort vergessen“ noch die
  E-Mail-Bestätigung.
- **Passwort vergessen:** Die E-Mail enthält einen 6-stelligen Code (in App
  oder Webversion eingeben) und einen Link `/app/#reset=…`. Beides gilt
  30 Minuten und einmal; nach 5 falschen Codes ist er verbraucht. Neue
  Codes frühestens nach einer Minute. Ein Reset meldet alle Geräte ab. Ob
  es ein Konto gibt, verrät die Antwort nicht. Der Link nutzt nur die
  Adresse der App (siehe unten), nie den Host der Anfrage.
- **Adresse der App:** Öffentliche Adresse des Servers, z. B.
  `https://einkauf.example.net`. Sie steht in den Links der E-Mails und
  in Einladungslinks, auch wenn das einladende Gerät über eine IP im
  Heimnetz verbunden ist. Ohne Eintrag gilt die erste HTTPS-Adresse mit
  Namen aus `EINKAUF_ORIGIN`, nie eine IP; gibt es keine, kommen E-Mails
  ohne Link aus.
- **Aufräumen:** Konten einer Domain (z. B. `@example.net`) oder Konten
  ohne Aktivität seit 3, 6, 12 oder 24 Monaten erst anzeigen, dann
  gesammelt löschen. Admins sind immer ausgenommen. Aktiv heißt: Anmeldung
  oder Abgleich eines Geräts.
- **Konten:** Liste mit letzter Aktivität und Status (unbestätigt,
  gesperrt), sperren, entsperren, löschen; darunter „Aufräumen“.
- **Haushalte:** Liste mit Mitgliedern, angemeldeten Geräten, letzter
  Aktivität eines Mitglieds und Datenmenge; einzeln löschbar. Darüber die
  Haushalte ohne angemeldetes Gerät: Ihre Listen kann niemand mehr lesen,
  weil der Schlüssel nur auf den Geräten liegt (gesperrte Mitglieder
  zählen mit, Sperren meldet ihre Geräte ab). Der Server löscht sie
  automatisch, wenn seit 30, 90 (Vorgabe) oder 365 Tagen kein Mitglied
  aktiv war, oder nie (Einstellung `orphan_days`). Meldet sich ein
  Mitglied wieder an, beginnt die Frist neu.
- **Automatisches Aufräumen (stündlich):** abgelaufene Web-Sitzungen und
  Einladungen; unbestätigte Konten nach 7 Tagen, wenn sie nie angemeldet
  und in keinem Haushalt waren (die Adresse ist danach wieder frei);
  verwaiste Haushalte nach der Frist. Gelöschtes steht im
  Sicherheitsprotokoll.
- **Sicherheit:** Jeder Schutz ist einzeln abschaltbar, keiner verlangt
  HTTPS (Entwicklung im Heimnetz per HTTP bleibt möglich, kein HSTS).
  - *Anmeldesperre:* Nach 10 falschen Passwörtern für ein Konto von
    derselben IP ist die Anmeldung dort 15 Minuten gesperrt (beides
    einstellbar). Nach 50 von beliebigen Adressen gilt sie für alle
    (0 = aus). Gesperrt wird nur die Anmeldung, nicht das Konto:
    angemeldete Geräte laufen weiter, und „Passwort vergessen“ hebt die
    Sperre sofort auf. Unbekannte Adressen zählen genauso, die Antwort
    verrät also nicht, ob es ein Konto gibt. Fehlercode `login_locked`
    (HTTP 429). Dazu gilt weiter `EINKAUF_AUTH_PER_MINUTE` je IP.
  - *E-Mails an den Kontoinhaber:* bei einer Sperre und bei jeder neuen
    Anmeldung (je abschaltbar, nur mit eingerichtetem Mailversand).
  - *Web-Firewall:* Wer nach typischen Angriffszielen sucht (`/.env`,
    `/wp-login.php`, `/.git/…`, `*.php` …, dreimal in 10 Minuten) oder
    60 nicht vorhandene Seiten in 10 Minuten abfragt, ist eine Stunde
    gesperrt. Loopback und private Adressen (Heimnetz, Docker, Proxy,
    CGNAT) nie – ist der Proxy nicht als vertrauenswürdig eingestellt,
    träfe eine Sperre sonst alle. Sperren liegen nur im Speicher.
  - *Aktive Sperren* mit „Aufheben“ und ein *Sicherheitsprotokoll*
    (Sperren, Änderungen in der Verwaltung, Adminrolle; 90 Tage).
  - Jede Antwort trägt `Referrer-Policy: same-origin` (nicht `no-referrer`: dann senden Browser bei Formularen `Origin: null`, und die Anmeldung zur Verwaltung scheitert),
    `X-Content-Type-Options`, `Cross-Origin-Opener-Policy`,
    `Cross-Origin-Resource-Policy` und `Permissions-Policy`.

### Rechtliche Texte (`/admin/rechtliches`)

**Was:** Impressum, Datenschutzerklärung und Nutzungsbedingungen erfasst
der Betreiber selbst. Öffentlich erscheinen sie unter `/impressum`,
`/datenschutz` und `/nutzungsbedingungen`, gesammelt unter `/rechtliches`
(dorthin führt in der App „Impressum und Datenschutz“) und in der
Fußzeile jeder Serverseite.

**Warum:** Wer einen Dienst für andere betreibt, braucht je nach Fall ein
Impressum (§ 5 DDG, bei geschäftsmäßigen Angeboten, auch kostenlosen) und
eine Datenschutzerklärung (Art. 13 DSGVO, sobald personenbezogene Daten
wie E-Mail- und IP-Adressen verarbeitet werden). Nutzungsbedingungen sind
freiwillig. Für einen Server nur für die eigene Familie greift meist die
Haushaltsausnahme (Art. 2 Abs. 2 lit. c DSGVO), dann ist keins davon
Pflicht. Diese Hinweise und die Vorlagen sind Ausgangspunkte, keine
Rechtsberatung.

**Wie:**

1. Jeder Text startet mit einer Vorlage im Textfeld. Die
   Datenschutzvorlage beschreibt, was dieser Server tatsächlich speichert;
   bei Impressum und Verantwortlichem fehlen Name und Anschrift.
2. „Speichern“ ohne Haken legt einen **Entwurf** an. Er ist nur in der
   Verwaltung sichtbar (mit Vorschau).
3. Mit Haken „Veröffentlichen“ ist der Text öffentlich, samt „Stand:“
   (Datum der letzten Änderung). Haken entfernen nimmt ihn wieder offline.
4. „Auf Vorlage zurücksetzen“ verwirft den eigenen Text.

Die Datenschutzerklärung ist immer erreichbar: Bis ein eigener Text
veröffentlicht ist, zeigt `/datenschutz` die Vorlage mit dem Hinweis, dass
sie noch angepasst werden muss. Impressum und Nutzungsbedingungen gibt es
erst nach dem Veröffentlichen (vorher 404). Jede Änderung steht im
Sicherheitsprotokoll.

**Erlaubte Formatierung** (bewusst klein, `lib/markdown_lite.dart`):

| Eingabe | Ergebnis |
| --- | --- |
| `# Überschrift`, `## …`, `### …` | Überschriften in drei Stufen |
| `- Punkt` oder `* Punkt` | Aufzählung; eingerückte Folgezeilen gehören zum Punkt |
| `**fett**` | **fett** |
| `[Linktext](https://…)` | Link; erlaubt sind nur `https:`, `http:`, `mailto:` und `tel:` |
| Leerzeile | neuer Absatz |
| einfacher Zeilenumbruch | bleibt erhalten (für Anschriften) |

Alles andere erscheint als normaler Text. HTML, Bilder, Skripte und
`javascript:`-Links sind nicht möglich: Die Eingabe wird vollständig
maskiert, erst danach werden die erlaubten Zeichen umgesetzt. So kann ein
Text die Seite weder verändern noch angreifbar machen, und die strenge
Content-Security-Policy der Serverseiten bleibt unverändert. Höchstens
50 000 Zeichen je Text.

Gespeichert wird in der Tabelle `settings` (`legal_<seite>`,
`legal_<seite>_published`, `legal_<seite>_updated`), also auch in jeder
Sicherung. Neue Texte: ein weiterer Eintrag in `_legalDocs` in
`lib/legal.dart`; Seite, Verwaltung und Fußzeile entstehen daraus.

Ohne Webversion (lokale Entwicklung) bietet der Server weiter eigene
Seiten: `/` Startseite, `/login`, `/register` und `/konto` (Haushalte mit
Mitgliederverwaltung, Geräte, Passwort ändern, Konto löschen, Datenexport).
`/join` zeigt dann einen Hinweis, den Link in der App einzufügen.

## Datenbank und Migrationen

Das Schema steht in `lib/schema.dart` als Liste von Migrationsschritten;
`PRAGMA user_version` hält den Stand. Beim Start werden fehlende Schritte
je in einer Transaktion ausgeführt. Datenbanken aus der Zeit vor den
Migrationen gelten als Version 1. Beim Schritt auf Version 2 werden
bestehende Sitzungen verworfen (einmal neu anmelden). Version 3 ergänzt
Geräteschlüssel, Schlüsselepochen, Umschläge und `purge_seq`; alte
Einladungen haben keinen Schlüsselbund. Version 4 entwertet offene Einladungen
bei ausstehender Schlüsselrotation. Version 5 ergänzt API-Keys und den
Briefkasten, Version 6 die Reihenfolge der Statusmeldungen, Version 7
Admin-Einstellungen und E-Mail-Kontofunktionen. Version 8
speichert die Schlüsselepoche einer Einladung, Version 9 Fehlversuche für
die Anmeldesperre und das Sicherheitsprotokoll. Neue Schritte nur
anhängen, bestehende nie ändern.

Vor jeder Migration sichert der Server die Datenbank (siehe
[Update und Datensicherung](#update-und-datensicherung)); misslingt die
Sicherung, startet er nicht und lässt die Datenbank unverändert. Eine
Datenbank von einer neueren Serverversion öffnet er gar nicht – ein
versehentliches Zurückgehen auf ein älteres Image zerstört also nichts.

## Update und Datensicherung

Alle Daten liegen in einer SQLite-Datei im Volume `einkauf-data`
(`/data/einkauf.sqlite3`). Ein Update tauscht nur das Image; das Volume
bleibt.

**Update:**

```sh
git pull
docker compose up --build -d
docker compose logs einkauf | tail
```

Steht ein Umbau der Datenbank an, meldet das Log „Vor dem Update
gesichert: …“.

**Sicherungen** schreibt der Server selbst nach `/data/backups`
(`EINKAUF_BACKUP_DIR`), jeweils als vollständige Kopie per `VACUUM INTO`,
auch im laufenden Betrieb:

| Anlass | Wann | Aufbewahrt |
| --- | --- | --- |
| `vor-update` | vor jeder Schema-Migration | 10 |
| `taeglich` | beim Start und danach alle 24 Stunden | 7 |
| `manuell` | `docker compose exec einkauf einkauf-server backup` | 10 |
| `vor-wiederherstellung` | vor jedem `restore` | 5 |

Compose legt den Sicherungsordner auf den Host: `server/backups` neben
`compose.yaml` oder der Pfad in `EINKAUF_BACKUP_HOST_DIR` (z. B. in
`server/.env`: `EINKAUF_BACKUP_HOST_DIR=/srv/einkauf-backups`). So
überleben die Sicherungen auch ein gelöschtes Volume. Einmalig auf dem
Host:

```sh
cd server
mkdir -p backups && sudo chown 10001:10001 backups
```

Darf der Server dort nicht schreiben, sichert er mit Warnung (im Log und
unter `/admin`) nach `/data/backups-intern` im Volume. `/admin` zeigt die
letzten Sicherungen. Für den Fall, dass der ganze Rechner ausfällt, den
Ordner zusätzlich auf ein NAS oder einen anderen Rechner kopieren.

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
docker compose stop einkauf
docker compose run --rm einkauf restore /data/backups/einkauf-…-vor-update.sqlite3
docker compose up -d
```

`restore` prüft die Datei (Integrität, meinEinkauf-Datenbank, nicht von
einer neueren Version), sichert vorher den aktuellen Stand als
`vor-wiederherstellung` und weigert sich, solange die Datenbank noch
geöffnet ist. Nach einem Absturz lässt sich das mit `--force` übergehen.
Eine Sicherung von außerhalb einfach in den Host-Ordner `backups` legen
(Besitzer 10001).

## Tests

```sh
cd server
dart test
```

Die Tests rufen den Handler direkt mit einer SQLite-Datenbank im Speicher
auf und brauchen kein Netzwerk.

## Docker und Betrieb

### Schnellstart mit fertigem Image

Für jede Version liegt ein fertiges Image unter
`ghcr.io/robatsh/meineinkauf` (`:latest`, `:1.0`, `:1.0.0`; der Stand von
`main` als `:edge`). Ohne Repo und ohne eigenen Bau:

```sh
mkdir meineinkauf && cd meineinkauf
curl -fsSLO https://raw.githubusercontent.com/robatsh/meinEinkauf/main/server/compose.image.yaml
mkdir -p backups && sudo chown 10001:10001 backups
docker compose -f compose.image.yaml up -d
curl -fsS http://127.0.0.1:18080/health
```

Update: `docker compose -f compose.image.yaml pull` und danach erneut
`up -d`. Vor jeder Datenbankmigration legt der Server selbst eine
Sicherung an. Weiter mit dem Reverse-Proxy (Schritt 4 unten).

### Server einrichten (Schritt für Schritt)

Voraussetzungen: ein Linux-Rechner mit Docker und Docker Compose, eine
Domain (z. B. `einkauf.example.net`), die auf ihn zeigt, und ein
HTTPS-Reverse-Proxy (nginx, Caddy, Nginx Proxy Manager …).

1. **Repo holen.** Das Image wird aus dem Repo-Hauptverzeichnis gebaut,
   weil es das Paket `shared/` braucht.

   ```sh
   git clone https://github.com/robatsh/meinEinkauf.git
   cd meinEinkauf/server
   ```

2. **Ordner für Sicherungen anlegen.** Er liegt auf dem Host, damit
   Sicherungen auch ein gelöschtes Volume überleben, und muss dem
   Container-Benutzer 10001 gehören:

   ```sh
   mkdir -p backups && sudo chown 10001:10001 backups
   ```

   Anderer Ort: in `server/.env` `EINKAUF_BACKUP_HOST_DIR=/srv/einkauf-backups`
   setzen und diesen Ordner so anlegen.

3. **Starten und prüfen.**

   ```sh
   docker compose up --build -d
   curl -fsS http://127.0.0.1:18080/health
   docker compose logs einkauf | tail
   ```

   Der erste Bau dauert einige Minuten (Flutter-Webversion). Im Log darf
   keine Zeile „Achtung: … darf der Server nicht schreiben“ stehen, sonst
   Schritt 2 prüfen.

4. **Reverse-Proxy einrichten:** `https://einkauf.example.net` →
   `http://127.0.0.1:18080`. Den `Host`-Header unverändert weitergeben
   (bei nginx und Nginx Proxy Manager Standard) und das Lese-Timeout nicht
   unter 60 Sekunden setzen, weil die App bis zu 25 Sekunden auf Neues
   wartet. Läuft der Proxy selbst in Docker (z. B. Nginx Proxy Manager),
   erreicht er `127.0.0.1` des Hosts nicht. Dann in einer
   `compose.override.yaml` den Port an die Docker-Bridge binden oder beide
   Container in ein gemeinsames Netz hängen und `http://einkauf:8080`
   eintragen. Nach außen nur den HTTPS-Port des Proxys öffnen, nie 18080.

5. **Eigenes Konto anlegen und zum Admin machen.** Die Registrierung ist
   anfangs offen. In der App oder unter `https://einkauf.example.net/app/`
   ein Konto registrieren. Dann den **Setup-Code** aus dem Log holen – im
   Terminal oder in der Log-Ansicht von Portainer bzw. Dockge:

   ```sh
   docker compose logs einkauf | grep Setup-Code
   ```

   `https://einkauf.example.net/admin` öffnen, mit dem neuen Konto anmelden
   und den Code eingeben. Ohne Browser geht es auch per Kommandozeile:
   `docker compose exec einkauf einkauf-server grant-admin du@example.net`.

6. **Unter `https://einkauf.example.net/admin` einstellen:**
   - **Adresse der App:** `https://einkauf.example.net`. Sie steht in
     E-Mails und Einladungslinks.
   - **Registrierung:** „Nur mit Einladung oder Code“ oder „Geschlossen“.
     Sonst kann jeder, der die Adresse kennt, ein Konto anlegen.
   - **E-Mail-Versand** (optional, für „Passwort vergessen“ und
     Bestätigungscodes), danach Test-E-Mail schicken.
   - **Sicherungen:** Mindestens eine Sicherung „täglich“ muss da sein,
     ohne rote Warnung.
   - **Rechtliches:** Datenschutzerklärung (Verantwortlicher ergänzen) und,
     wenn Fremde den Server nutzen, Impressum anpassen und veröffentlichen.
   - **Sicherheit:** Die Voreinstellungen passen meist. Wichtig ist, dass
     der Server die echte IP der Besucher sieht (`EINKAUF_TRUST_PROXY`,
     siehe unten); sonst greifen Anmeldesperre und Web-Firewall nur
     eingeschränkt.

7. **Haushalt anlegen:** In der App „Gemeinsam einkaufen“ → „Ich richte
   es neu ein“ → `einkauf.example.net`. Die anderen lädst du danach in der
   App ein.

Updates und Wiederherstellung: siehe
[Update und Datensicherung](#update-und-datensicherung).

### Befehle im Container

Adminrolle vergeben oder entziehen (den letzten aktiven Admin entzieht
der Befehl nicht):

```sh
docker compose exec einkauf einkauf-server grant-admin du@example.net
docker compose exec einkauf einkauf-server revoke-admin ex@example.net
```

Testkonten einer Domain aufräumen (ohne `--yes` nur auflisten):

```sh
docker compose exec einkauf einkauf-server delete-accounts @example.net
docker compose exec einkauf einkauf-server delete-accounts @example.net --yes
```

Der Befehl öffnet dieselbe Datenbank wie der laufende Server; SQLite
regelt den gleichzeitigen Zugriff. Haushalte, in denen danach niemand mehr
Mitglied ist, werden mit gelöscht.

### Ports, Variablen und Browser-Adressen

Compose veröffentlicht den internen HTTP-Port `8080` des Containers auf
`127.0.0.1:18080` und speichert SQLite im Volume `einkauf-data`. Lokal ist
die Weboberfläche unter `http://127.0.0.1:18080/` erreichbar. Für externen
Betrieb leitet ein HTTPS-Reverse-Proxy auf dem Host an `127.0.0.1:18080`
weiter. Dort nur den HTTPS-Port
des Proxys bereitstellen. Für den privaten Betrieb die Registrierung unter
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
Der Proxy muss dafür den `Host`-Header unverändert weitergeben (bei nginx
und Nginx Proxy Manager Standard), sonst gilt `X-Forwarded-Host` (siehe
`EINKAUF_TRUST_PROXY`), oder die Adressen in `EINKAUF_ORIGIN` eintragen.
HTTP-Adressen im Heimnetz müssen immer in `EINKAUF_ORIGIN` stehen und
brauchen `EINKAUF_DEV_ALLOW_LAN_HTTP=1`.

### Mit einem Handy im LAN testen

Eine lokale `server/compose.override.yaml` kann die Loopback-Portbindung
durch die private IP des Docker-Hosts ersetzen. Im Beispiel ist das
`192.168.1.20`.

```yaml
services:
  einkauf:
    ports: !override
      - "192.168.1.20:18080:8080"
    environment:
      EINKAUF_ORIGIN: "http://192.168.1.20:18080"
      EINKAUF_DEV_ALLOW_LAN_HTTP: "1"
```

Danach `docker compose up --build -d` ausführen und auf dem Handy im LAN
`http://192.168.1.20:18080/` öffnen. HTTP überträgt Anmeldedaten und
Sitzungscookies unverschlüsselt. Diesen Modus im vertrauenswürdigen LAN
mit Testkonten verwenden. Für den regulären Betrieb HTTPS verwenden.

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

## API für externe Apps

Ein Haushaltsverwalter erstellt in der App einen API-Key für genau eine
Liste. Eine fremde App braucht nur **Serveradresse und Key**. Der Key
wird nur beim Erstellen einmal angezeigt; der Server speichert nur einen
Hash. Ablauf und Datenschutz: [Architektur](../docs/architektur.md#anbindung-anderer-apps-api-keys).
Anleitung mit Beispielen (curl, Kotlin, JavaScript) für Entwickler
fremder Apps: [docs/api-fuer-apps.md](../docs/api-fuer-apps.md).

Unter Profil → „Meine Daten“ zeigt die App alle Kontodaten als JSON
(`GET /api/v1/account/export`), einschließlich Keys und Statistik.
Ohne Webversion gibt es dieselben Daten und die Nutzung der Keys auch
unter `/konto`. `/datenschutz` ist eine Vorlage für Datenschutzhinweise,
die der Betreiber ergänzt.

| Methode | Pfad | Eingabe oder Funktion |
| --- | --- | --- |
| GET | `/api/ext/v1/key` | Name, `expires_at`, `paused`, `feedback`, `daily_limit`, `used_today` |
| POST | `/api/ext/v1/items` | `name` (1–200), optional `quantity` (> 0), `unit` (Einheitencode wie `g`, `kg`, `l`, `pc`), `from` (1–60, sonst Name des Keys), `idempotency_key` (oder Kopfzeile `Idempotency-Key`) → 201 `id`, `status`; Wiederholung → 200 mit demselben Eintrag |
| GET | `/api/ext/v1/items/{id}` | `status`: `pending` (wartet auf ein Gerät), `open`, `bought`, `deleted`, dazu `status_at`; ohne erlaubte Rückmeldung immer `accepted` |

Authentifizierung mit `Authorization: Bearer mek_…`. Fehlercodes im Feld
`code`: `invalid_key` (401, unbekannt, gelöscht oder abgelaufen),
`paused` (403), `daily_limit` (429), `no_device` (409, noch kein Gerät mit
Schlüssel im Haushalt).

```sh
curl -X POST https://einkauf.example.net/api/ext/v1/items   -H 'Authorization: Bearer mek_…' -H 'Content-Type: application/json'   -d '{"name": "Haferflocken", "quantity": 500, "unit": "g", "idempotency_key": "plan-17"}'
```

Der Server verschlüsselt jeden Artikel noch in der Anfrage für die
Geräteschlüssel des Haushalts und speichert nur diese Umschläge. Geräte
holen sie ab und melden den Status:

| Methode | Pfad | Eingabe oder Funktion |
| --- | --- | --- |
| GET | `/api/v1/households/{id}/api-keys` | Alle Keys mit Hinweis (`…abcd`), Ablauf, Pause, Rückmeldung, Limit und Nutzung heute; für alle Mitglieder |
| POST | `/api/v1/households/{id}/api-keys` | `list_id`, `name`, optional `expires_at` (Zukunft; fehlt = unbegrenzt), `feedback` (Standard `false`), `daily_limit` (Standard 200) → 201 `key` und einmalig `token`; nur Verwalter |
| PATCH | `/api/v1/households/{id}/api-keys/{key}` | `name`, `paused`, `feedback`, `daily_limit`, `expires_at` (`null` = unbegrenzt); nur Verwalter |
| DELETE | `/api/v1/households/{id}/api-keys/{key}` | Key samt Artikeln und Statistik löschen; nur Verwalter |
| GET | `/api/v1/households/{id}/api-keys/{key}/stats` | `days`: `day`, `added`, `bought`, `deleted` (UTC, 90 Tage) |
| GET | `/api/v1/households/{id}/api-inbox` | Umschläge für dieses Gerät (`ItemSeal`) |
| POST | `/api/v1/households/{id}/api-inbox/ack` | `ids`: Artikel stehen auf der Liste; Umschläge aller Geräte werden gelöscht |
| POST | `/api/v1/households/{id}/api-status` | `items`: `id`, `status` (`open`, `bought`, `deleted`), `at`; die jüngste Meldung gewinnt |

`GET …/wait` meldet zusätzlich `inbox` (Zahl wartender Umschläge) und
antwortet sofort, solange etwas im Briefkasten liegt. Artikel, Status und
Statistik löscht der Server nach 90 Tagen (beim Start und täglich).

