# Was meinEinkauf heute kann

meinEinkauf ist eine Einkaufsliste für Einzelpersonen, Familien und Haushalte. Auf Android und im Browser lassen sich Listen lokal und ohne Konto führen. Wer gemeinsam plant, kann mehrere Geräte und Personen über einen selbst betriebenen Server verbinden. Die App enthält keine Werbung oder Tracking-Integration.

Geprüft für **1.1.3**. Die [Praxisfragen](#praxisfragen) erklären Sonderfälle.
Die [Quellen und Tests](#quellen-und-tests) zeigen, wo sich Aussagen bei Änderungen nachprüfen lassen.

## App für Android und Browser

| Funktion | Was sie im Alltag bringt |
| --- | --- |
| Mehrere Einkaufslisten | Listen frei benennen, umbenennen und löschen. Die Übersicht zeigt, wie viele Artikel noch offen sind. |
| Artikel schnell erfassen | Name, Menge und Einheit getrennt eingeben oder etwa „2 kg Mehl“ ins Namensfeld tippen. Die App zerlegt die Eingabe in die passenden Felder. Menge und Einheit sind optional. |
| Artikel verwalten | Einträge antippen zum Abhaken, über den Stift (oder lange drücken) bearbeiten und löschen, wegwischen zum Löschen. Ein Hinweis beim ersten Öffnen erklärt die Bedienung. Entfernte Artikel lassen sich direkt wiederherstellen. Abgehakte Artikel können gesammelt entfernt werden. |
| Einkaufsmodus | Über den Knopf „Einkaufen“ unten in der Liste. Große Bedienflächen erleichtern das Abhaken im Laden. Unter jedem Artikel steht die Menge mit Einheit oder ausdrücklich „keine Menge“. Auf Android bleibt der Bildschirm dabei an. Am Ende lässt sich Erledigtes gesammelt entfernen. |
| Gleiche Artikel zusammenfassen | Gleichnamige Einträge erscheinen in einer Zeile. Umrechenbare Mengen werden addiert, etwa 500 g und 1 kg zu 1,5 kg. Bei Artikeln aus verbundenen Apps kann die Zeile zeigen, von wem die Wünsche stammen. Einzelne Wünsche bleiben bearbeitbar. |
| Lokale Nutzung | Listen werden auf dem Gerät beziehungsweise im Browser gespeichert. Für lokale Listen sind weder ein Konto noch eine laufende Serververbindung erforderlich. |
| Gemeinsame Listen | Mit einem Konto auf dem eigenen Server einen Haushalt anlegen oder beitreten. Mitglieder teilen die Listen dieses Haushalts. Ein Konto kann mehreren Haushalten auf seinem Server angehören. Eine App kann gleichzeitig Haushalte auf verschiedenen Servern verbinden. Jeder Haushalt hat einen eigenen Schlüssel und einen getrennten Abgleich. |
| Listen verschieben | Eine vorhandene Liste einem Haushalt zuordnen, zwischen verbundenen Haushalten verschieben oder wieder als lokale Liste führen. |
| Personen und Geräte einladen | Jedes Haushaltsmitglied kann einladen. Einladungslink kopieren oder als QR-Code zeigen. Android kann den Code in der App scannen. Im Browser funktioniert der Link direkt. Sie gewährt Zugang zu allen Listen des Haushalts. Jede Einladung gilt sieben Tage und lässt sich einmal einlösen. Ist das Gerät beim Server schon angemeldet, genügt ein Tipp – ohne erneute Anmeldung. |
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

## Praxisfragen

### Wer sieht meine Liste nach dem Einrichten?

| Aktion | Ergebnis |
| --- | --- |
| Selbst einen Haushalt anlegen, während keiner verbunden ist | Alle lokalen Listen dieses Geräts wechseln in den neuen Haushalt. Vor der ersten Einladung prüfen, was andere lesen dürfen. |
| Einladung annehmen oder bestehenden Haushalt bei der Anmeldung öffnen | Lokale Listen bleiben auf dem Gerät. Eine Einladung gilt für den gesamten betreffenden Haushalt. |
| Weitere Familie auf demselben Server aufnehmen | Bei eingeschränkter Registrierung einen Registrierungscode für ein eigenes Konto geben. Eine Haushaltseinladung würde Zugriff auf bestehende Listen gewähren. |
| Neue Liste anlegen | Die App schlägt den zuletzt gewählten Speicherort vor. Prüfe „Nur auf diesem Gerät“ oder den gewünschten Haushalt. |
| Geteilte Liste verschieben | Die Liste verschwindet nach dem Abgleich für die Mitglieder des bisherigen Haushalts. Am Ziel liegt sie lokal oder im anderen Haushalt. |
| Verbindung trennen | Die Listen bleiben auf diesem Gerät und werden dort nicht mehr abgeglichen. Die Mitgliedschaft bleibt bestehen. „Haushalt verlassen“ beendet sie dagegen für das Konto auf allen Geräten. |

**Rollen:** Mitglieder können einladen und Listen bearbeiten. Haushaltsverwalter
verwalten außerdem Rollen, Mitglieder und API-Zugänge. Serveradmins betreiben
die Instanz. Die Adminrolle allein gibt keinen Zugriff auf die Listen.
Unter „Meine Daten“ lassen sich die serverseitigen Kontodaten als JSON kopieren.
Das ist kein Export der entschlüsselten Einkaufslisten.

### Was passiert im Laden?

- **Schnelleingabe:** Sind Menge und Einheit leer, erkennt die App etwa „3x Joghurt“, „Milch 2x“ und „1,5 l Milch“. „Mehl Type 405“ bleibt ein Name. Enter übernimmt den Artikel und lässt den Fokus im Eingabefeld.
- **Zusammenfassen:** Gleiche Namen werden unabhängig von Groß- und Kleinschreibung gruppiert. 500 g und 1 kg ergeben 1,5 kg. Nicht umrechenbare Einheiten bleiben getrennt. Der Stift öffnet die Auswahl eines einzelnen Wunsches. Ein Tipp auf die Zeile schaltet die ganze Gruppe um.
- **Aufräumen:** Abgehakte Artikel wandern nach unten. In der normalen Listenansicht gibt es nach dem Löschen oder dem Entfernen abgehakter Artikel fünf Sekunden „Rückgängig“. Im Einkaufsmodus zeigt ein Balken den Fortschritt nach Gruppen. Sind alle erledigt, erscheint der Abschlussknopf.
- **Verbindung:** Ein Punkt am Profil weist auf Verbindungsprobleme hin. Im Haushalt stehen der letzte erfolgreiche Abgleich und „Jetzt abgleichen“. Ein bereits geladener Zettel funktioniert auch ohne Netz.

### Was zählt der Rückblick?

Die Monatsansicht zählt Einkäufe und abgehakte Einträge und vergleicht sie
mit dem vorherigen Kalendermonat. Erst eine Pause von mehr als zwei Stunden
beginnt einen neuen Einkauf. Bis zu fünf mehrfach gekaufte Artikel erscheinen
in der Rangliste. Gleiche Artikel in verschiedenen Einkäufen innerhalb von
drei Tagen im ausgewählten Monat gelten als mögliche Doppelkäufe.

Das Entfernen erledigter Artikel erhält die Käufe. Ein innerhalb von 24 Stunden
zurückgenommenes Häkchen korrigiert das Protokoll. Die Auswertung nutzt die
auf diesem Gerät verfügbaren Käufe ohne Personennamen. Beim Abruf werden
Einträge älter als 400 Tage aufgeräumt. „Lange auf der Liste“ zeigt bis zu
zehn **heute** seit über zwei Wochen offene Artikel, auch beim Blättern in ältere Monate.

### Was kann eine verbundene App sehen?

Den API-Key direkt beim Erstellen sichern. Er wird nur einmal vollständig
angezeigt. Bei einer Wiederholung nach einem Verbindungsabbruch denselben
`idempotency_key` für denselben Vorgang verwenden. Ein neuer Wunsch braucht
einen neuen Schlüssel für den Vorgang.

Die externe App bekommt ohne aktivierte Rückmeldung nur „angenommen“.
Mit Rückmeldung kann sie für ihre Einträge zwischen ausstehend, offen,
gekauft und gelöscht unterscheiden. Die Haushaltsansicht zeigt pro API-Key
das heutige Kontingent, die letzte Nutzung und eine 90-Tage-Statistik mit
eingetragenen, gekauften und gelöschten Artikeln. Das Löschen des Keys
entfernt die zugehörigen Rückmeldungen und Statistiken. Bereits in die Liste
übernommene Artikel bleiben dort.

### Was sollte ich als Betreiber prüfen?

Die Übersicht unter `/admin` weist unter anderem auf offene Registrierung,
fehlende Mailkonfiguration und Sicherungsprobleme hin. Ist der vorgesehene
Backup-Ordner nicht beschreibbar, kann die Sicherung im Datenbank-Volume
landen. Den tatsächlichen Speicherort prüfen und Kopien extern sichern.

Aufbewahrt werden die letzten sieben täglichen Sicherungen, zehn vor
Datenbankmigrationen, zehn manuelle und fünf vor Wiederherstellungen.
Beim Wiederherstellen wird die Eingabedatei geprüft und eine vorhandene
Datenbank vorher gesichert. Für verwaiste Haushalte ohne angemeldetes Gerät
gilt standardmäßig eine Inaktivitätsfrist von 90 Tagen. Alternativen sind
30 Tage, 365 Tage oder keine automatische Löschung. Ein hinterlegter
Wiederherstellungsschlüssel zählt dabei als Gerät.

## Quellen und Tests

| Thema | Umsetzung | Bestehende Tests |
| --- | --- | --- |
| Eingabe und Gruppierung | [Eingabe](../app/lib/data/item_input.dart), [Gruppen](../app/lib/data/item_groups.dart) | [Schreibweisen](../app/test/item_input_test.dart), [Mengen](../app/test/item_groups_test.dart) |
| Rückblick | [Berechnung](../app/lib/data/review.dart), [Speicherung](../app/lib/data/database.dart), [Monatsansicht](../app/lib/ui/review_screen.dart) | [Käufe und Korrekturen](../app/test/authors_review_test.dart) |
| Beitritt und Wechsel | [Verbindungen](../app/lib/sync/sync_service.dart), [Einrichtung](../app/lib/ui/sync_setup.dart) | [Lokale Listen](../app/test/sync_service_test.dart), [Abgleich mit Testserver](../app/test/sync_integration_test.dart) |
| API | [Zugänge](../app/lib/ui/sync_api_keys.dart), [Speicherung](../server/lib/api_store.dart) | [Berechtigungen und Status](../server/test/api_keys_test.dart) |
| Betrieb | [Sicherungen](../server/lib/backup.dart), [Aufräumen](../server/lib/maintenance.dart) | [Backup](../server/test/backup_test.dart), [Fristen](../server/test/maintenance_test.dart) |

## Weiterführende Dokumentation

- [Tipps, Tricks und Praxiswissen](tipps-und-tricks.md)
- [App entwickeln und bauen](../app/README.md)
- [Server einrichten, betreiben und sichern](../server/README.md)
- [Externe Apps anbinden](api-fuer-apps.md)
- [Architektur und Sicherheit](architektur.md)
