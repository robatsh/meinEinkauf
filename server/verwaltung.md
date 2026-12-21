# Serververwaltung und Weboberfläche

[Zurück zum Server-Einstieg](README.md)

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
  genau eine Registrierung ohne Code. Bei eingeschränkter Registrierung
  reserviert der Server den Beitritt dann für dieses Konto, auch während
  der E-Mail-Bestätigung. Den Registrierungscode (mindestens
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
  Codes frühestens nach einer Minute. Passwortwechsel und Kontosperren
  entwerten vorhandene Links und E-Mail-Codes. Ein Reset meldet alle Geräte ab. Ob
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
