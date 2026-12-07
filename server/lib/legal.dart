part of 'server.dart';

/// Ein Rechtstext, den Betreiber unter `/admin/rechtliches` selbst
/// erfassen und veröffentlichen.
class _LegalDoc {
  const _LegalDoc(
    this.slug,
    this.title,
    this.why,
    this.template, {
    this.alwaysPublic = false,
  });

  /// Adresse der öffentlichen Seite (`/<slug>`) und Teil der
  /// Einstellungsschlüssel (`legal_<slug>…`).
  final String slug;
  final String title;

  /// Wozu der Text da ist und wann er nötig ist (Hilfe im Adminbereich).
  final String why;

  /// Ausgangstext, bis der Betreiber etwas Eigenes speichert.
  final String template;

  /// Auch ohne Veröffentlichung erreichbar (dann mit der Vorlage).
  final bool alwaysPublic;

  String get textKey => 'legal_$slug';
  String get publishedKey => 'legal_${slug}_published';
  String get updatedKey => 'legal_${slug}_updated';
}

/// Höchstlänge eines Rechtstexts.
const _legalMaxLength = 50000;

const _legalDocs = [
  _LegalDoc(
    'impressum',
    'Impressum',
    'Pflicht für geschäftsmäßige Angebote im Netz (§ 5 Digitale-Dienste-'
        'Gesetz), auch ohne Geld, sobald Fremde den Dienst nutzen können. '
        'Betreibst du den Server nur für deine eigene Familie, ist meist '
        'keins nötig.',
    '''# Angaben gemäß § 5 DDG
Vorname Nachname
Straße Hausnummer
PLZ Ort

# Kontakt
E-Mail: [name@example.net](mailto:name@example.net)

# Verantwortlich für den Inhalt
Vorname Nachname, Anschrift wie oben
''',
  ),
  _LegalDoc(
    'datenschutz',
    'Datenschutzerklärung',
    'Pflicht, sobald personenbezogene Daten verarbeitet werden – hier '
        'E-Mail-Adressen, IP-Adressen und Geräte (Art. 13 DSGVO). Ausnahme: '
        'rein familiäre Nutzung (Art. 2 Abs. 2 lit. c DSGVO). Bis du einen '
        'eigenen Text veröffentlichst, zeigt der Server die Vorlage.',
    '''# Verantwortlich
Vorname Nachname, Anschrift, E-Mail – bitte ergänzen.

Nutzt nur eine Familie den Server für sich, gilt oft die Haushaltsausnahme (Art. 2 Abs. 2 lit. c DSGVO).

# Was gespeichert wird
- **Konto:** E-Mail-Adresse, ein in der App aus dem Passwort abgeleiteter Anmeldenachweis nur als Hash (das Passwort selbst erhält der Server nur bei der Anmeldung auf seinen eigenen Webseiten), Zeitpunkt der Registrierung und der Bestätigung, letzte Aktivität.
- **E-Mails:** Bestätigungs- und Reset-Codes nur als Hash, höchstens 30 Minuten gültig. Verschickt werden die E-Mails über den Mailserver, den der Betreiber eingerichtet hat.
- **Geräte:** Gerätename, Anmeldezeitpunkt, letzte Aktivität, öffentlicher Geräteschlüssel.
- **Zwei-Faktor-Anmeldung (wenn eingeschaltet):** die Methode, das Geheimnis für die Authenticator-App, Wiederherstellungscodes nur als Hash und ein kurz gültiger Anmeldecode per E-Mail, ebenfalls nur als Hash.
- **Kontoschlüssel:** sein öffentlicher Teil und die damit verschlüsselten Haushaltsschlüssel. Den privaten Teil leitet die App bei der Anmeldung aus dem Passwort ab; der Server kann nichts davon öffnen.
- **Wiederherstellungsschlüssel (freiwillig):** sein öffentlicher Teil, der Zeitpunkt des Anlegens und die damit verschlüsselten Haushaltsschlüssel. Den Code selbst kennt nur der Nutzer; ohne ihn kann der Server nichts davon öffnen.
- **Haushalte:** Name, Mitglieder und Rollen.
- **Listen und Artikel:** nur Ende-zu-Ende-verschlüsselt, auch wer einen Artikel eingetragen oder abgehakt hat. Der Server kann sie nicht lesen.
- **Verbundene Apps (API-Keys):** Name des Keys, ein Hash des Keys, Einstellungen und pro eingetragenem Artikel Zeitpunkt und Status (offen, gekauft, gelöscht). Den Artikel selbst bekommt der Server nur verschlüsselt für die Geräte des Haushalts. IP-Adressen fremder Apps werden nicht gespeichert.
- **Schutz vor Angriffen:** Bei falschem Passwort E-Mail-Adresse, IP-Adresse und Zeitpunkt des Versuchs (für die Anmeldesperre). Gesperrte Scanner-Adressen nur im Arbeitsspeicher. Ein Sicherheitsprotokoll für die Betreiber hält Sperren und Änderungen in der Verwaltung fest, keine normalen Anmeldungen.
- **Cookies:** nur ein technisch nötiges Sitzungs-Cookie für die Anmeldung zur Verwaltung. Kein Tracking, keine Werbung.

# Weitergabe an fremde Apps
Eine App mit API-Key erfährt nur dann, ob ihr Artikel gekauft oder gelöscht wurde, wenn ein Verwalter des Haushalts die Rückmeldung für diesen Key eingeschaltet hat. Für die Verarbeitung in der fremden App ist deren Anbieter verantwortlich.

# Speicherdauer
- Verschlüsselte Artikel fremder Apps: bis ein Gerät sie abholt, höchstens 90 Tage.
- Status und Nutzungsstatistik der API-Keys: 90 Tage.
- Fehlgeschlagene Anmeldeversuche: 24 Stunden (bei längerer Sperrdauer so lange wie die Sperre). Gesperrte Scanner: eine Stunde. Sicherheitsprotokoll: 90 Tage.
- Sicherungen der Datenbank: tägliche 7 Tage, vor Updates die letzten 10.
- Unbestätigte Konten (Code aus der E-Mail nie eingegeben): 7 Tage.
- Haushalte, in denen kein Gerät mehr angemeldet ist und deren Mitglieder lange nicht aktiv waren, löscht der Betreiber oder – je nach Einstellung – der Server automatisch. Ihre Listen kann ohnehin niemand mehr lesen.
- Ein gelöschter Key verschwindet sofort samt Status und Statistik; ebenso alles beim Löschen des Kontos oder Haushalts (in Sicherungen bis zu deren Ablauf).

# Deine Rechte
Du hast das Recht auf Auskunft, Berichtigung, Löschung, Einschränkung, Datenübertragbarkeit und Widerspruch sowie auf Beschwerde bei einer Datenschutz-Aufsichtsbehörde. In der App kannst du unter „Meine Daten“ deine Daten einsehen und kopieren, Geräte abmelden, Haushalte verlassen und dein Konto löschen. Für alles andere wende dich an den Betreiber.
''',
    alwaysPublic: true,
  ),
  _LegalDoc(
    'nutzungsbedingungen',
    'Nutzungsbedingungen',
    'Freiwillig. Sinnvoll, wenn Fremde den Server nutzen: Regeln, '
        'Haftung, Kündigung. Für die eigene Familie meist überflüssig.',
    '''# Angebot
Dieser Server stellt die Einkaufsliste meinEinkauf für Haushalte bereit. Die Nutzung ist kostenlos und ohne Anspruch auf ständige Verfügbarkeit.

# Konto
Ein Konto ist persönlich. Halte dein Passwort geheim. Der Betreiber kann Konten sperren oder löschen, die missbraucht werden.

# Daten
Listen werden Ende-zu-Ende-verschlüsselt; der Betreiber kann sie nicht lesen und deshalb auch nicht wiederherstellen, wenn alle Geräte eines Haushalts verloren sind.

# Kündigung
Du kannst dein Konto jederzeit in der App löschen. Der Betreiber kann den Dienst mit angemessener Ankündigung einstellen.
''',
  ),
];

/// Öffentliche Rechtstexte und ihre Pflege unter `/admin/rechtliches`.
extension _Legal on EinkaufServer {
  _LegalDoc? _legalDoc(String slug) =>
      _legalDocs.where((d) => d.slug == slug).firstOrNull;

  /// Gespeicherter Text oder `null` (dann gilt die Vorlage).
  String? _legalText(_LegalDoc doc) => accounts.setting(doc.textKey);

  bool _legalPublished(_LegalDoc doc) => accounts.flag(doc.publishedKey);

  /// Öffentlich sichtbare Texte (für Fußzeile und Übersicht).
  List<_LegalDoc> get _publicLegalDocs => [
    for (final doc in _legalDocs)
      if (doc.alwaysPublic || _legalPublished(doc)) doc,
  ];

  /// `/impressum`, `/datenschutz`, `/nutzungsbedingungen`; `null`, wenn die
  /// Seite nicht (mehr) veröffentlicht ist.
  Response? _legalPage(String slug, Row? account) {
    final doc = _legalDoc(slug);
    if (doc == null) return null;
    final published = _legalPublished(doc);
    if (!published && !doc.alwaysPublic) return null;
    final text = published ? _legalText(doc) ?? doc.template : doc.template;
    final updated = published
        ? int.tryParse(accounts.setting(doc.updatedKey) ?? '')
        : null;
    final draft = published
        ? ''
        : '<p class="muted">Vorlage für den Betreiber dieses Servers. Bitte '
              'unter Verwaltung → Rechtliches anpassen und vor öffentlichem '
              'Betrieb fachlich prüfen lassen.</p>';
    return _page(200, doc.title, '''
      <section class="card legal">
        $draft
        ${renderMarkdown(text)}
        ${updated == null ? '' : '<p class="muted">Stand: ${_Web._date(updated)}</p>'}
      </section>''', account: account);
  }

  /// `/rechtliches`: alle veröffentlichten Texte (Ziel der App).
  Response _legalIndex(Row? account) => _page(200, 'Rechtliches', '''
      <section class="card">
        <ul>${_publicLegalDocs.map((d) => '<li><a href="/${d.slug}">${_Web._html(d.title)}</a></li>').join()}</ul>
      </section>''', account: account);

  // Verwaltung

  String _legalSection() {
    final cards = [
      for (final doc in _legalDocs)
        () {
          final saved = _legalText(doc);
          final published = _legalPublished(doc);
          final text = saved ?? doc.template;
          final status = published
              ? '<strong>Veröffentlicht</strong> unter '
                    '<a href="/${doc.slug}">/${doc.slug}</a>'
              : saved == null
              ? 'Noch nicht bearbeitet – das Feld enthält die Vorlage.'
              : 'Entwurf, nicht veröffentlicht.';
          return '''
      <section class="card">
        <h2>${_Web._html(doc.title)}</h2>
        <p class="muted">${_Web._html(doc.why)}</p>
        <p>$status${!published && doc.alwaysPublic ? ' Öffentlich ist bis dahin die Vorlage.' : ''}</p>
        <form method="post" action="/admin/rechtliches" class="stack wide">
          <input type="hidden" name="doc" value="${doc.slug}">
          <label>Text
            <textarea name="text" rows="14" maxlength="$_legalMaxLength">${_Web._html(text)}</textarea></label>
          <label class="check"><input type="checkbox" name="veroeffentlichen" value="1"${published ? ' checked' : ''}><span>Veröffentlichen
            <br><span class="muted">Sichtbar unter /${doc.slug}, in der Fußzeile und in der App unter „Impressum und Datenschutz“.</span></span></label>
          <div class="actions">
            <button>Speichern</button>
            ${saved == null ? '' : '<button class="secondary" name="vorlage" value="1">Auf Vorlage zurücksetzen</button>'}
          </div>
        </form>
        <details><summary class="plain">Vorschau</summary>
          <div class="legal preview">${renderMarkdown(text)}</div>
        </details>
      </section>''';
        }(),
    ].join();
    return '''
      <section class="card">
        <h2>Rechtliche Texte</h2>
        <p class="muted">Hier erfasst du Impressum, Datenschutzerklärung
        und Nutzungsbedingungen selbst. Jeder Text ist zuerst ein Entwurf
        und erst mit „Veröffentlichen“ öffentlich. Die Vorlagen sind
        Ausgangspunkte, keine Rechtsberatung.</p>
        <details><summary class="plain">Erlaubte Formatierung</summary>
          <ul>
            <li><code># Überschrift</code>, <code>## Unterüberschrift</code>,
            <code>### kleinere Überschrift</code></li>
            <li><code>- Punkt</code> für Aufzählungen</li>
            <li><code>**fett**</code></li>
            <li><code>[Linktext](https://…)</code> – auch
            <code>mailto:</code> und <code>tel:</code></li>
            <li>Leerzeile = neuer Absatz; einfache Zeilenumbrüche bleiben
            (für Anschriften).</li>
          </ul>
          <p class="muted">HTML, Bilder und Skripte sind nicht möglich: Alles
          andere erscheint als normaler Text. So kann ein Text die Seite
          weder verändern noch angreifbar machen. Höchstens
          ${_legalMaxLength ~/ 1000}&nbsp;000 Zeichen je Text.</p>
        </details>
      </section>
      $cards''';
  }

  Future<Response> _legalAction(
    Request request,
    Row account,
    Map<String, String> form,
  ) async {
    final doc = _legalDoc(form['doc'] ?? '');
    if (doc == null) return _Web._redirect('/admin/rechtliches');
    if (form['vorlage'] == '1') {
      accounts
        ..setSetting(doc.textKey, null)
        ..setSetting(doc.publishedKey, null)
        ..setSetting(doc.updatedKey, null);
      _audit(account, 'einstellung', '${doc.title}: auf Vorlage zurückgesetzt');
      return _Web._redirect('/admin/rechtliches?ok=rechtliches');
    }
    // Browser schicken Zeilenumbrüche als CRLF.
    final text = (form['text'] ?? '').replaceAll('\r\n', '\n').trim();
    if (text.length > _legalMaxLength) {
      return _adminMessage(
        'rechtliches',
        request,
        account,
        '${doc.title}: höchstens $_legalMaxLength Zeichen.',
      );
    }
    final publish = form['veroeffentlichen'] == '1';
    if (publish && text.isEmpty) {
      return _adminMessage(
        'rechtliches',
        request,
        account,
        '${doc.title}: Ein leerer Text lässt sich nicht veröffentlichen.',
      );
    }
    final changed =
        text != (_legalText(doc) ?? '') || publish != _legalPublished(doc);
    accounts
      ..setSetting(doc.textKey, text.isEmpty ? null : text)
      ..setSetting(doc.publishedKey, publish ? '1' : null);
    if (changed) {
      accounts.setSetting(
        doc.updatedKey,
        '${DateTime.now().millisecondsSinceEpoch}',
      );
      _audit(
        account,
        'einstellung',
        '${doc.title}: ${publish ? 'veröffentlicht' : 'Entwurf gespeichert'}',
      );
    }
    return _Web._redirect('/admin/rechtliches?ok=rechtliches');
  }
}
