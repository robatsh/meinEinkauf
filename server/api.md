# Server-Schnittstellen

[Zurück zum Server-Einstieg](README.md)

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

**Anmeldung und Kontoschlüssel**
Die App leitet aus E-Mail und Passwort mit Argon2id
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
(`accounts.kdf = 0`) stellt die nächste vollständige Anmeldung mit dem
Passwort um. Die App fragt nur nach HTTP 409 mit `password_upgrade` bei
der Anmeldung um Zustimmung und überträgt das Passwort dann ausschließlich
per HTTPS. Sehr alte Server ohne Unterstützung für `auth` müssen vor
der Nutzung der neuen App aktualisiert werden.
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

## Anfragelimits

Die Limits gelten pro Serverprozess. Bei Überschreitung antwortet der
Server mit HTTP 429. Die Minutenlimits nutzen gleitende Zeitfenster.

| Vorgang | Grenze |
| --- | --- |
| Passwortprüfung, Registrierung und Kontowiederherstellung | Standardmäßig zusammen 20 pro Minute und Client-IP (`EINKAUF_AUTH_PER_MINUTE`) |
| Passwortberechnungen | Zwei gleichzeitig, höchstens 32 wartende Anfragen für maximal zehn Sekunden |
| Einrichtung der Authenticator-App bestätigen | Fünf Versuche pro Minute und Konto, nur in der ursprünglichen Sitzung innerhalb von zehn Minuten |
| Haushalte, Einladungen, API-Keys und zusätzliche Gerätesitzungen anlegen | Zusammen 30 pro Minute und Konto |
| Long-Polling | Bis zu 32 gleichzeitig wartende Anfragen pro Konto |
| Externe API | 120 Anfragen pro Minute und Key, bei ungültigen Keys 60 pro Minute und IP |

Der Server liest den Anfragekörper innerhalb von zehn Sekunden, bei
Endpunkten mit mehr als 8 KiB erlaubter Größe innerhalb von 60 Sekunden.
Die App folgt keinen HTTP-Weiterleitungen. Die Serveradresse muss daher
direkt auf die API zeigen.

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
