# Was meinEinkauf heute kann

meinEinkauf ist eine Einkaufsliste für Einzelpersonen, Familien und Haushalte. Auf Android und im Browser lassen sich Listen lokal und ohne Konto führen. Wer gemeinsam plant, kann mehrere Geräte und Personen über einen selbst betriebenen Server verbinden. Die App enthält keine Werbung oder Tracking-Integration.

## App für Android und Browser

| Funktion | Was sie im Alltag bringt |
| --- | --- |
| Mehrere Einkaufslisten | Listen frei benennen, umbenennen und löschen. Die Übersicht zeigt, wie viele Artikel noch offen sind. |
| Artikel schnell erfassen | Name, Menge und Einheit getrennt eingeben oder etwa „2 kg Mehl“ ins Namensfeld tippen. Die App zerlegt die Eingabe in die passenden Felder. Menge und Einheit sind optional. |
| Artikel verwalten | Einträge antippen zum Abhaken, über den Stift (oder lange drücken) bearbeiten und löschen, wegwischen zum Löschen. Ein Hinweis beim ersten Öffnen erklärt die Bedienung. Entfernte Artikel lassen sich direkt wiederherstellen. Abgehakte Artikel können gesammelt entfernt werden. |
| Einkaufsmodus | Über den Knopf „Einkaufen“ unten in der Liste. Große Bedienflächen erleichtern das Abhaken im Laden. Auf Android bleibt der Bildschirm dabei an. Am Ende lässt sich Erledigtes gesammelt entfernen. |
| Gleiche Artikel zusammenfassen | Gleichnamige Einträge erscheinen in einer Zeile. Umrechenbare Mengen werden addiert, etwa 500 g und 1 kg zu 1,5 kg. Bei Artikeln aus verbundenen Apps kann die Zeile zeigen, von wem die Wünsche stammen. Einzelne Wünsche bleiben bearbeitbar. |
| Lokale Nutzung | Listen werden auf dem Gerät beziehungsweise im Browser gespeichert. Für lokale Listen sind weder ein Konto noch eine laufende Serververbindung erforderlich. |
| Gemeinsame Listen | Mit einem Konto auf dem eigenen Server einen Haushalt anlegen oder beitreten. Mitglieder teilen die Listen dieses Haushalts. Ein Konto kann mehreren Haushalten auf seinem Server angehören. Eine App kann gleichzeitig Haushalte auf verschiedenen Servern verbinden. Jeder Haushalt hat einen eigenen Schlüssel und einen getrennten Abgleich. |
| Listen verschieben | Eine vorhandene Liste einem Haushalt zuordnen, zwischen verbundenen Haushalten verschieben oder wieder als lokale Liste führen. |
| Personen und Geräte einladen | Einladungslink kopieren oder als QR-Code zeigen. Android kann den Code in der App scannen. Im Browser funktioniert der Link direkt. Sie gewährt Zugang zu allen Listen des Haushalts. Jede Einladung gilt sieben Tage und lässt sich einmal einlösen. Ist das Gerät beim Server schon angemeldet, genügt ein Tipp – ohne erneute Anmeldung. |
| Unterwegs weiterarbeiten | Bereits verfügbare gemeinsame Listen lassen sich bei unterbrochener Verbindung weiter bearbeiten. Sobald der Server wieder erreichbar ist, gleicht die App Änderungen ab. Abhaken und Inhaltsänderungen werden getrennt zusammengeführt. |
| Haushalt und Geräte verwalten | Mitglieder und Rollen einsehen, als Verwalter Personen entfernen oder ihre Rolle ändern und eigene Geräte einzeln abmelden. Im Haushalt lässt sich der Abgleich manuell anstoßen. Gibt es einen Haushalt auf dem Server nicht mehr, bietet die App an, ihn zu entfernen; die Listen bleiben auf dem Gerät. |
| Anmelden genügt | Auf einem neuen Gerät oder in der Webversion anmelden, und alle Haushalte samt Listen sind da – ohne Einladung. Bei der regulären Anmeldung sendet die App einen abgeleiteten Nachweis. Nur bei der Migration eines alten Kontos kann sie mit Zustimmung das Passwort über HTTPS senden. Die verbundenen Geräte hinterlegen die Schlüssel verschlüsselt für das Konto (wie bei Bitwarden). |
| Zwei-Faktor-Anmeldung | Optional im Profil: Neue Anmeldungen brauchen zusätzlich einen Code aus einer Authenticator-App (Aegis, 2FAS, Google Authenticator, Bitwarden …) oder per E-Mail. Zehn Wiederherstellungscodes helfen, wenn das Handy weg ist. Angemeldete Geräte laufen weiter. |
| Wiederherstellungsschlüssel | Im Profil lässt sich ein Code anlegen, den man aufschreibt oder im Passwortmanager speichert. Gehen alle Geräte verloren, meldet man sich auf einem neuen Gerät an, gibt den Code ein und hat die Listen wieder. Der Server kann mit ihm nichts entschlüsseln; Passwortänderung und „Passwort vergessen“ lassen ihn bestehen. |
| Konto verwalten | Passwort ändern, abmelden, wieder anmelden oder das Konto löschen. „Meine Daten“ zeigt die serverseitigen Kontodaten und lässt sie als JSON kopieren. Mit eingerichtetem Mailversand ist auch das Zurücksetzen des Passworts möglich. |
| Andere Apps verbinden | Haushaltsverwalter erstellen einen API-Key für eine konkrete Liste. Eine Rezept-App könnte damit Zutaten schicken. Im Haushalt sind die Verbindungen und ihre Nutzung einsehbar. Verwalter können Zugänge pausieren und löschen sowie Rückmeldungen ein- oder ausschalten. |
| Sehen, von wem ein Artikel ist | In Haushaltslisten steht klein unter dem Artikel, wer ihn eingetragen und wer ihn abgehakt hat, etwa „von Anna · abgehakt von dir“. Gespeichert wird nur der aktuelle Stand, verschlüsselt wie der Artikel selbst. Im Listenmenü lässt sich das je Gerät ausblenden. |
| Rückblick | Je Monat: wie oft eingekauft wurde, im Vergleich zum Vormonat, was am häufigsten gekauft wurde, was doppelt gekauft wurde und was seit über zwei Wochen auf der Liste steht. Ohne Personen und nur auf dem Gerät berechnet, höchstens gut ein Jahr. |
| Darstellung | Die App folgt dem hellen oder dunklen Systemmodus. Auf unterstützten Android-Geräten übernimmt sie die Systemfarben. |

Die Android-App und der Browser verwenden dieselbe Flutter-Oberfläche. Das Server-Docker-Image bringt die Webversion unter `/app/` mit. Die vorhandenen App-Buildziele im Repository sind Android und Web.

## Server für gemeinsame Nutzung

| Funktion | Was Betreiber oder Haushalte damit tun können |
| --- | --- |
| Selbst betreiben | Den Server mit Docker Compose oder direkt mit Dart betreiben. SQLite speichert die Serverdaten. Für den regulären Zugriff von außen wird HTTPS über einen Reverse-Proxy eingerichtet. |
| Zugang steuern | Registrierung öffnen, auf Einladungen oder einen Registrierungscode beschränken oder schließen. Eine separate Server-Adminrolle verwaltet den Betrieb. Den ersten Admin richtet man ohne Kommandozeile mit einem Setup-Code aus dem Server-Log ein, weitere werden im Adminbereich ernannt oder entzogen. Mitgliedschaft und Rollen in Haushalten werden separat vergeben. |
| Konten verwalten | Konten und letzte Aktivität einsehen, Konten sperren, entsperren oder löschen. Für die Sammellöschung lassen sich Treffer nach E-Mail-Domain oder Inaktivität vorab anzeigen. |
| E-Mail einrichten | SMTP und die öffentliche Adresse für Links hinterlegen, Testmails versenden, E-Mail-Bestätigung verlangen und Admins über neue Konten benachrichtigen lassen. Der Mailversand ermöglicht die Passwortwiederherstellung. |
| Änderungen verteilen | Der Server speichert die verschlüsselten Änderungen und stellt sie weiteren Geräten des Haushalts bereit. Geräte holen nach einer Unterbrechung fehlende Änderungen nach. |
| Zugang entziehen | Nach einem Widerruf, etwa beim Entfernen eines Mitglieds, verfallen offene Einladungen. Ein Gerät des Haushalts leitet beim Abgleich den Schlüsselwechsel für künftige Änderungen ein. Bereits empfangene Inhalte können auf dem früher verbundenen Gerät verbleiben. |
| Artikel aus anderen Apps annehmen | Die externe Schnittstelle nimmt Artikel für die freigegebene Liste an. Ein Gerät des Haushalts übernimmt sie beim nächsten Abgleich. Zugänge unterstützen Ablaufdatum und Tageslimit. Die optionale Statusrückmeldung gilt für die über diesen Zugang eingereichten Artikel. |
| Vor Angriffen schützen | Nach zu vielen falschen Passwörtern sperrt der Server die Anmeldung für dieses Konto von dieser Adresse eine Weile; angemeldete Geräte laufen weiter, „Passwort vergessen“ hebt die Sperre auf. Eine kleine Web-Firewall sperrt Scanner, nie aber Adressen aus dem Heimnetz. Auf Wunsch gibt es E-Mails bei Sperren und neuen Anmeldungen. Ein Sicherheitsprotokoll zeigt Sperren und Änderungen in der Verwaltung. Jeder Schutz ist einzeln abschaltbar und verlangt kein HTTPS. |
| Daten sichern und wiederherstellen | Der Server erstellt tägliche Sicherungen und sichert vor Datenbankmigrationen. Betreiber können Sicherungen im Adminbereich einsehen und per Kommandozeile erstellen oder wiederherstellen. Beim Wiederherstellen prüft der Server die Sicherungsdatei. |
| Rechtliche Texte pflegen | Impressum, Datenschutzerklärung und Nutzungsbedingungen im Adminbereich selbst schreiben, als Entwurf speichern und veröffentlichen. Vorlagen helfen beim Start; erlaubt ist eine einfache Formatierung ohne HTML. Die App verlinkt die Texte unter „Impressum und Datenschutz“. |
| Weboberflächen bereitstellen | Mit Web-Build liefert der Server die Einkaufs-App im Browser aus. Der Adminbereich unter `/admin` hat einen Menüpunkt je Thema, Rechtstexte unter `/impressum`, `/datenschutz`, `/nutzungsbedingungen` und gesammelt unter `/rechtliches`. |

## Datenschutz im Detail

- **Offline und ohne Konto** gilt für lokale Listen. Für das Einrichten gemeinsamer Listen, Einladungen und den Abgleich ist der eigene Server erforderlich. Offline-Änderungen an bereits verfügbaren Listen werden nachgereicht.
- **Ende-zu-Ende-Verschlüsselung** gilt für den regulären Abgleich von Listen- und Artikelinhalten. Kontodaten, Haushaltsnamen, Mitgliedschaften und technische Metadaten verarbeitet der Server für den Betrieb.
- **Bei verbundenen Apps** verarbeitet der Server eingereichte Artikel kurz im Klartext und verschlüsselt sie vor dem Speichern für die Geräte des Haushalts. API-Keys beschränken den Zugriff auf das Einreichen und die Statusabfrage eigener Artikel. Detaillierte Rückmeldungen wie „gekauft“ sind standardmäßig ausgeschaltet.
- **Datenauskunft und Sicherung** erfüllen unterschiedliche Zwecke. „Meine Daten“ liefert serverseitige Kontodaten. Die Serversicherung enthält die Serverdatenbank mit verschlüsselten Listeninhalten. Haushaltsschlüssel liegen auf den Geräten. Ein Passwort-Reset stellt verlorene Haushaltsschlüssel nicht wieder her – dafür gibt es den Wiederherstellungsschlüssel.

## Weiterführende Dokumentation

- [Tipps, Tricks und Praxiswissen](tipps-und-tricks.md)
- [App entwickeln und bauen](../app/README.md)
- [Server einrichten, betreiben und sichern](../server/README.md)
- [Externe Apps anbinden](api-fuer-apps.md)
- [Architektur und Sicherheit](architektur.md)
