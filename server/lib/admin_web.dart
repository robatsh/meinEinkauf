part of 'server.dart';

/// Ein Thema der Serververwaltung: eigene Seite unter `/admin/<slug>`
/// (Übersicht: `/admin`) und die Formulare dazu (`POST /admin/<aktion>`).
/// Ein neues Thema ist ein weiterer Eintrag in `_adminModules`; Menü und
/// Routen entstehen daraus.
class _AdminModule {
  const _AdminModule(
    this.slug,
    this.title,
    this.render, {
    this.group,
    this.badge,
    this.actions = const {},
  });

  final String slug;
  final String title;

  /// Überschrift der Gruppe im Menü; `null` steht ganz oben.
  final String? group;

  /// Zähler im Menü, wenn etwas zu tun ist (0 = keiner).
  final int Function()? badge;

  /// Inhalt der Seite (Abschnitte als HTML).
  final String Function(Request request, Row account) render;

  /// Formulare: Aktion → Verarbeitung; liefert die Antwort.
  final Map<String, _AdminAction> actions;

  String get path => slug.isEmpty ? '/admin' : '/admin/$slug';
}

typedef _AdminAction =
    Future<Response> Function(
      Request request,
      Row account,
      Map<String, String> form,
    );

/// Serververwaltung unter `/admin`, ein Menüpunkt je Thema.
extension _AdminWeb on EinkaufServer {
  static const _idleChoices = [3, 6, 12, 24];

  List<_AdminModule> get _adminModules => [
    _AdminModule('', 'Übersicht', (request, account) => _overviewSection()),
    _AdminModule(
      'konten',
      'Konten',
      (request, account) =>
          '${_accountsSection(account)}${_cleanupSection(request)}',
      group: 'Nutzer',
      actions: {'konto': _accountAction, 'aufraeumen': _cleanupAction},
    ),
    _AdminModule(
      'haushalte',
      'Haushalte',
      (request, account) => _householdsSection(),
      group: 'Nutzer',
      badge: () => accounts.orphanedHouseholds().length,
      actions: {
        'haushalte': _orphanSettingAction,
        'haushalte-loeschen': _deleteHouseholdsAction,
      },
    ),
    _AdminModule(
      'registrierung',
      'Registrierung',
      (request, account) => _registrationSection(),
      group: 'Nutzer',
      actions: {'registrierung': _registrationAction},
    ),
    _AdminModule(
      'sicherheit',
      'Sicherheit',
      (request, account) => _securitySection(),
      group: 'Schutz',
      badge: () => _activeLocks.length,
      actions: {'sicherheit': _securityAction, 'freigeben': _unlockAction},
    ),
    _AdminModule(
      'sicherungen',
      'Sicherungen',
      (request, account) => _backupSection(),
      group: 'Schutz',
    ),
    _AdminModule(
      'mail',
      'E-Mail',
      (request, account) => _mailSection(request, account),
      group: 'Einstellungen',
      actions: {'mail': _mailAction, 'testmail': _testMailAction},
    ),
    _AdminModule(
      'adresse',
      'Adresse',
      (request, account) => _addressSection(request),
      group: 'Einstellungen',
      actions: {'adresse': _addressAction},
    ),
    _AdminModule(
      'rechtliches',
      'Rechtliches',
      (request, account) => _legalSection(),
      group: 'Einstellungen',
      actions: {'rechtliches': _legalAction},
    ),
  ];

  /// Aktive Anmeldesperren und gesperrte IP-Adressen, lesbar.
  List<String> get _activeLocks {
    final locks = accounts.activeLoginLocks().length;
    final bans = accounts.flag('firewall_off') ? 0 : firewall.bans.length;
    return [
      if (locks > 0) '$locks Anmeldesperre${locks == 1 ? '' : 'n'}',
      if (bans > 0) '$bans gesperrte IP-Adresse${bans == 1 ? '' : 'n'}',
    ];
  }

  /// Alles unter `/admin`: Seiten per GET, Formulare per POST.
  Future<Response> _adminRoute(
    Request request,
    String path,
    String? token,
  ) async {
    final name = path == 'admin' ? '' : path.substring('admin/'.length);
    if (name == _setupAction) return _setupRoute(request, token);
    final modules = _adminModules;
    final get = request.method == 'GET';
    final module = get
        ? modules.where((m) => m.slug == name).firstOrNull
        : request.method == 'POST'
        ? modules.where((m) => m.actions.containsKey(name)).firstOrNull
        : null;
    if (module == null) return _page(404, 'Seite nicht gefunden', '');
    final form = get
        ? <String, String>{}
        : await _Web._formInput(
            request,
            // Rechtstexte: Umlaute kommen URL-kodiert bis zu neunmal so lang.
            limit: name == 'rechtliches' ? _legalMaxLength * 9 + 4096 : 8192,
          );
    if (form == null) return _page(415, 'Formulardaten erforderlich', '');
    final account = await accounts.account(token);
    if (account == null) return _Web._redirect('/login');
    if (account['is_admin'] != 1) {
      if (get && accounts.activeAdminCount == 0) {
        return _setupPage(account);
      }
      return _page(403, 'Zugriff verweigert', '', account: account);
    }
    if (get) return _adminPage(module, request, account);
    return module.actions[name]!(request, account, form);
  }

  // Ersteinrichtung

  static const _setupAction = 'ersteinrichtung';

  /// Seite „Ersteinrichtung“: angemeldet, aber es gibt noch keinen Admin.
  Response _setupPage(Row account, {String? error, int status = 200}) {
    announceSetup();
    final alert = error == null
        ? ''
        : '<p class="notice error" role="alert">${_Web._html(error)}</p>';
    return _page(status, 'Ersteinrichtung', '''
      <div class="card">
        <h1>Ersteinrichtung</h1>
        <p>Dieser Server hat noch keinen Serveradmin. Mit dem Setup-Code wird
        dein Konto <strong>${_Web._html(account['email'] as String)}</strong>
        zum Admin.</p>
        <p class="muted">Den Code schreibt der Server beim Start in sein Log,
        z. B. <code>docker compose logs einkauf</code> oder die Log-Ansicht
        von Portainer bzw. Dockge. Er gilt bis zum nächsten Neustart.</p>
        $alert
        <form method="post" action="/admin/$_setupAction">
          <label>Setup-Code
            <input name="code" autocomplete="off" autocapitalize="characters"
              spellcheck="false" maxlength="40" required
              placeholder="XXXX-XXXX-XXXX-XXXX"></label>
          <button>Ich werde Admin</button>
        </form>
      </div>''', account: account);
  }

  Future<Response> _setupRoute(Request request, String? token) async {
    if (request.method != 'POST') return _Web._redirect('/admin');
    final form = await _Web._formInput(request);
    if (form == null) return _page(415, 'Formulardaten erforderlich', '');
    final account = await accounts.account(token);
    if (account == null) return _Web._redirect('/login');
    if (account['is_admin'] == 1 || accounts.activeAdminCount > 0) {
      return _Web._redirect('/admin');
    }
    if (!_limiter.allow(_clientIp(request))) {
      return _setupPage(
        account,
        error: 'Zu viele Versuche. Bitte warte einen Moment.',
        status: 429,
      );
    }
    switch (setupCode.check(form['code'] ?? '')) {
      case SetupCheck.ok:
        break;
      case SetupCheck.replaced:
        accounts.logSecurityEvent(
          'admin',
          'Setup-Code nach ${SetupCode.maxAttempts} Fehlversuchen ersetzt',
        );
        return _setupPage(
          account,
          error:
              'Zu viele falsche Codes. Der Server hat einen neuen Code '
              'ins Log geschrieben.',
          status: 400,
        );
      case SetupCheck.wrong || SetupCheck.inactive:
        return _setupPage(
          account,
          error: 'Der Setup-Code stimmt nicht.',
          status: 400,
        );
    }
    accounts.setAdmin(account['id'] as String, true);
    setupCode.clear();
    accounts.logSecurityEvent(
      'admin',
      '${account['email']} (Ersteinrichtung mit Setup-Code)',
    );
    stdout.writeln(
      'Ersteinrichtung abgeschlossen: ${account['email']} ist Serveradmin.',
    );
    return _Web._redirect('/admin?ok=ersteinrichtung');
  }

  Response _adminPage(
    _AdminModule module,
    Request request,
    Row account, {
    String? message,
    bool error = false,
  }) {
    final notice = message == null
        ? _notice(request)
        : '<p class="notice${error ? ' error' : ''}" '
              'role="${error ? 'alert' : 'status'}">'
              '${_Web._html(message)}</p>';
    final links = StringBuffer();
    String? group;
    for (final m in _adminModules) {
      if (m.group != group) {
        group = m.group;
        if (group != null) {
          links.write('<p class="group">${_Web._html(group)}</p>');
        }
      }
      final count = m.badge?.call() ?? 0;
      links.write(
        '<a href="${m.path}"'
        '${m.slug == module.slug ? ' aria-current="page"' : ''}>'
        '<span>${_Web._html(m.title)}</span>'
        '${count > 0 ? '<span class="badge" aria-label="$count offen">$count</span>' : ''}'
        '</a>',
      );
    }
    final nav =
        '<nav class="admin-nav" aria-label="Bereiche der Verwaltung">'
        '$links</nav>';
    final title = _Web._html(module.title);
    // Breit: feste Seitenleiste. Schmal: aufklappbares Menü mit dem
    // aktuellen Bereich (ohne Skript, die Seiten erlauben keins).
    return _page(
      200,
      module.slug.isEmpty ? 'Serververwaltung' : module.title,
      '''
      <div class="admin">
        <aside class="admin-side"><p class="admin-label">Serververwaltung</p>$nav</aside>
        <details class="admin-menu"><summary><strong>Serververwaltung</strong>
          <span class="muted">Menü</span></summary>$nav</details>
        <div class="admin-content"><h1>$title</h1>$notice${module.render(request, account)}</div>
      </div>''',
      account: account,
      wide: true,
    );
  }

  /// Meldung auf der Seite des Moduls [slug] (ohne Umleitung).
  Response _adminMessage(
    String slug,
    Request request,
    Row account,
    String message, {
    bool error = true,
  }) => _adminPage(
    _adminModules.firstWhere((m) => m.slug == slug),
    request,
    account,
    message: message,
    error: error,
  );

  /// Protokolleintrag für eine Änderung durch [account].
  void _audit(Row account, String kind, String detail) =>
      accounts.logSecurityEvent(kind, '$detail (durch ${account['email']})');

  /// Hinweis an das Konto, wenn sich seine Adminrolle ändert.
  void _adminRoleNotice(String email, bool granted) => _sendInBackground(
    Mail(
      to: email,
      subject: granted
          ? 'meinEinkauf: Du bist jetzt Serveradmin'
          : 'meinEinkauf: Adminrechte entzogen',
      text: granted
          ? 'Hallo,\n\ndein meinEinkauf-Konto ist jetzt Serveradmin. Die '
                'Serververwaltung findest du unter /admin.\n\n'
                'Hast du das nicht erwartet, melde dich bitte beim '
                'Betreiber des Servers.\n'
          : 'Hallo,\n\ndie Adminrechte deines meinEinkauf-Kontos wurden '
                'entzogen. Dein Konto, deine Haushalte und Listen bleiben '
                'unverändert.\n',
    ),
  );

  // Übersicht

  String _overviewSection() {
    final todo = <String>[];
    if (publicUrl == null) {
      todo.add(
        '<a href="/admin/adresse">Adresse der App eintragen</a> – sonst '
        'kommen E-Mails ohne Link aus.',
      );
    }
    if (smtpSettings == null) {
      todo.add(
        '<a href="/admin/mail">E-Mail-Versand einrichten</a> – sonst gibt '
        'es kein „Passwort vergessen“.',
      );
    }
    final store = backups;
    if (store != null) {
      if (store.warning != null) {
        todo.add(
          '<a href="/admin/sicherungen">Sicherungsordner prüfen</a> – '
          'Sicherungen liegen im selben Volume wie die Datenbank.',
        );
      } else if (store.list().isEmpty) {
        todo.add('<a href="/admin/sicherungen">Noch keine Sicherung</a>.');
      }
    }
    if (registrationMode == RegistrationMode.open) {
      todo.add(
        '<a href="/admin/registrierung">Registrierung ist offen</a> – '
        'jeder mit der Adresse kann ein Konto anlegen.',
      );
    }
    final orphaned = accounts.orphanedHouseholds().length;
    if (orphaned > 0) {
      todo.add(
        '<a href="/admin/haushalte">${_haushalte(orphaned)} ohne '
        'angemeldetes Gerät</a> – ihre Listen kann niemand mehr lesen.',
      );
    }
    final active = _activeLocks;
    final list = todo.isEmpty
        ? '<p>Alles eingerichtet.</p>'
        : '<ul>${todo.map((t) => '<li>$t</li>').join()}</ul>';
    final security = active.isEmpty
        ? ''
        : '<p class="notice error">Aktiv: <a href="/admin/sicherheit">'
              '${active.join(', ')}</a></p>';
    return '''
      <div class="stats">
        <div class="card"><strong>${accounts.accountCount}</strong>Konten</div>
        <div class="card"><strong>${accounts.householdCount}</strong>Haushalte</div>
        <div class="card"><strong>${accounts.deviceCount}</strong>Geräte</div>
        <div class="card"><strong>${accounts.recentLoginFailures}</strong>falsche Passwörter (24 h)</div>
      </div>
      <section class="card">
        <h2>Zu prüfen</h2>
        $list
        $security
      </section>''';
  }

  // Sicherheit

  static const _eventLabels = {
    'sperre': 'Anmeldesperre',
    'freigabe': 'Sperre aufgehoben',
    'firewall': 'IP gesperrt',
    'einstellung': 'Einstellung geändert',
    'konto': 'Konto geändert',
    'admin': 'Adminrechte',
    'haushalt': 'Haushalt gelöscht',
    'aufraeumen': 'Automatisch aufgeräumt',
  };

  String _securitySection() {
    final policy = accounts.lockPolicy;
    final firewallOn = !accounts.flag('firewall_off');
    final mail = smtpSettings != null;
    String check(String name, bool checked, String label, String help) =>
        '<label class="check"><input type="checkbox" name="$name" value="1"'
        '${checked ? ' checked' : ''}><span>$label'
        '<br><span class="muted">$help</span></span></label>';
    String unlock(Map<String, String> fields) =>
        '<form method="post" action="/admin/freigeben" class="inline">'
        '${fields.entries.map((e) => '<input type="hidden" name="${e.key}" value="${_Web._html(e.value)}">').join()}'
        '<button class="small secondary">Aufheben</button></form>';
    final lockRows = [
      for (final lock in accounts.activeLoginLocks())
        '<tr><td>${_Web._html(lock.email)}</td>'
            '<td>${lock.ip == null ? 'alle Adressen' : _Web._html(lock.ip!)}</td>'
            '<td>${lock.failures}</td>'
            '<td>${_formatTime(lock.until)}</td>'
            '<td>${unlock({'email': lock.email, 'ip': ?lock.ip})}</td></tr>',
    ].join();
    final banRows = [
      if (firewallOn)
        for (final MapEntry(key: ip, value: ban) in firewall.bans.entries)
          '<tr><td>${_Web._html(ip)}</td><td>${ban.reason.label}</td>'
              '<td>${_formatTime(ban.until.toUtc())}</td>'
              '<td>${unlock({'firewall': ip})}</td></tr>',
    ].join();
    final events = [
      for (final e in accounts.securityEvents())
        '<tr><td>${_formatTime(e.at)}</td>'
            '<td>${_eventLabels[e.kind] ?? _Web._html(e.kind)}</td>'
            '<td>${_Web._html(e.detail)}</td></tr>',
    ].join();
    final mailHint = mail
        ? null
        : 'Wirkt erst, wenn der E-Mail-Versand eingerichtet ist.';
    return '''
      <section class="card">
        <h2>Schutz</h2>
        <p class="muted">Alles hier stört im Alltag nicht: Angemeldete Geräte
        bleiben angemeldet, Adressen aus dem Heimnetz sperrt die
        Web-Firewall nie, und HTTPS wird nirgends erzwungen. Zum Entwickeln
        lässt sich jeder Schutz einzeln abschalten. Immer gilt:
        höchstens ${_limiter.limit} Anmeldeversuche pro Minute und IP
        (<code>EINKAUF_AUTH_PER_MINUTE</code>).</p>
        <form method="post" action="/admin/sicherheit" class="stack wide">
          ${check('lock', policy.enabled, 'Anmeldesperre', 'Nach zu vielen falschen Passwörtern für ein Konto von derselben Adresse ist die Anmeldung dort eine Weile gesperrt. Mit „Passwort vergessen“ hebt man sie selbst auf.')}
          <div class="row">
            <label>Falsche Passwörter bis zur Sperre
              <input name="attempts" value="${policy.attempts}" inputmode="numeric" maxlength="3"></label>
            <label>Minuten gesperrt
              <input name="minutes" value="${policy.duration.inMinutes}" inputmode="numeric" maxlength="4"></label>
          </div>
          <label>Für alle Adressen sperren ab
            <input name="account_attempts" value="${policy.accountAttempts}" inputmode="numeric" maxlength="4">
            <span class="muted">Falsche Passwörter für ein Konto von beliebigen
            Adressen im selben Zeitraum (verteilter Angriff). 0 schaltet das
            ab.</span></label>
          ${check('lock_notify', !accounts.flag('lock_notify_off'), 'Kontoinhaber bei einer Sperre per E-Mail informieren', mailHint ?? 'Mit Hinweis auf „Passwort vergessen“.')}
          ${check('login_notify', !accounts.flag('login_notify_off'), 'Bei jeder neuen Anmeldung eine E-Mail schicken', mailHint ?? 'So fällt sofort auf, wenn sich jemand Fremdes anmeldet.')}
          ${check('firewall', firewallOn, 'Web-Firewall: Scanner sperren', 'Wer nach typischen Angriffszielen sucht (z. B. /.env, /wp-login.php) oder sehr viele nicht vorhandene Seiten abfragt, ist eine Stunde gesperrt. Heimnetz und Proxy nie.')}
          <button>Speichern</button>
        </form>
      </section>
      <section class="card">
        <h2>Aktive Sperren</h2>
        ${lockRows.isEmpty && banRows.isEmpty ? '<p class="muted">Keine.</p>' : ''}
        ${lockRows.isEmpty ? '' : '<div class="table"><table><thead><tr><th>Konto</th><th>Adresse</th><th>Fehlversuche</th><th>Bis (UTC)</th><th></th></tr></thead><tbody>$lockRows</tbody></table></div>'}
        ${banRows.isEmpty ? '' : '<h3>Gesperrte IP-Adressen</h3><div class="table"><table><thead><tr><th>Adresse</th><th>Grund</th><th>Bis (UTC)</th><th></th></tr></thead><tbody>$banRows</tbody></table></div>'}
      </section>
      <section class="card">
        <h2>Sicherheitsprotokoll</h2>
        <p class="muted">Sperren und Änderungen in der Verwaltung der
        letzten ${Security.eventRetention.inDays} Tage. Normale Anmeldungen
        und Listeninhalte stehen hier nicht.</p>
        ${events.isEmpty ? '<p class="muted">Noch keine Einträge.</p>' : '<div class="table"><table><thead><tr><th>Zeitpunkt (UTC)</th><th>Ereignis</th><th>Details</th></tr></thead><tbody>$events</tbody></table></div>'}
      </section>''';
  }

  Future<Response> _securityAction(
    Request request,
    Row account,
    Map<String, String> form,
  ) async {
    int? number(String key) => int.tryParse((form[key] ?? '').trim());
    final attempts = number('attempts');
    final minutes = number('minutes');
    final all = number('account_attempts');
    String? problem;
    if (attempts == null || attempts < 3 || attempts > 100) {
      problem = 'Falsche Passwörter bis zur Sperre: 3 bis 100.';
    } else if (minutes == null || minutes < 1 || minutes > 1440) {
      problem = 'Minuten gesperrt: 1 bis 1440.';
    } else if (all == null || (all != 0 && (all < attempts || all > 9999))) {
      problem =
          'Für alle Adressen: 0 (aus) oder mindestens so viele wie für '
          'eine Adresse.';
    }
    if (problem != null) {
      return _adminMessage('sicherheit', request, account, problem);
    }
    String? off(String key) => form[key] == '1' ? null : '1';
    accounts
      ..setSetting('lock_off', off('lock'))
      ..setSetting(
        'lock_attempts',
        attempts == Security.defaultAttempts ? null : '$attempts',
      )
      ..setSetting(
        'lock_minutes',
        minutes == Security.defaultMinutes ? null : '$minutes',
      )
      ..setSetting(
        'lock_account_attempts',
        all == Security.defaultAccountAttempts ? null : '$all',
      )
      ..setSetting('lock_notify_off', off('lock_notify'))
      ..setSetting('login_notify_off', off('login_notify'))
      ..setSetting('firewall_off', off('firewall'));
    _audit(
      account,
      'einstellung',
      'Sicherheit: Sperre ${form['lock'] == '1' ? 'an ($attempts/$minutes min/$all)' : 'aus'}, '
          'Firewall ${form['firewall'] == '1' ? 'an' : 'aus'}',
    );
    return _Web._redirect('/admin/sicherheit?ok=sicherheit');
  }

  Future<Response> _unlockAction(
    Request request,
    Row account,
    Map<String, String> form,
  ) async {
    final ip = form['firewall'];
    if (ip != null && ip.isNotEmpty) {
      firewall.lift(ip);
      _audit(account, 'freigabe', 'IP $ip');
    } else {
      final email = Accounts.normalizeEmail(form['email'] ?? '');
      final from = form['ip'];
      accounts.clearLoginFailures(email, ip: from);
      _audit(account, 'freigabe', '$email${from == null ? '' : ' von $from'}');
    }
    return _Web._redirect('/admin/sicherheit?ok=freigegeben');
  }

  String _addressSection(Request request) {
    final configured = _Web._html(accounts.setting('public_url') ?? '');
    final effective = publicUrl;
    final suggestion = _Web._html(_requestOrigin(request) ?? '');
    final status = configured.isNotEmpty
        ? ''
        : effective != null
        ? ' Nicht eingetragen – verwendet wird '
              '${_Web._html(effective.origin)} aus <code>EINKAUF_ORIGIN</code>.'
        : ' Nicht eingetragen – E-Mails kommen deshalb ohne Link aus, und '
              'Einladungen tragen die Adresse, über die das einladende Gerät '
              'verbunden ist (z. B. eine IP im Heimnetz).';
    return '''
      <section class="card">
        <h2>Adresse der App</h2>
        <p class="muted">Unter dieser Adresse ist der Server von überall
        erreichbar. Sie steht in den Links der E-Mails („Passwort vergessen“,
        Hinweise an Admins) und in Einladungen.$status</p>
        <form method="post" action="/admin/adresse" class="stack wide">
          <label>Öffentliche Adresse
            <input name="public_url" value="$configured" maxlength="200"
              placeholder="${suggestion.isEmpty ? 'https://einkauf.example.net' : suggestion}">
            <span class="muted">Zum Beispiel https://einkauf.example.net –
            keine IP-Adresse aus dem Heimnetz.</span>
          </label>
          <button>Speichern</button>
        </form>
      </section>''';
  }

  String _backupSection() {
    final store = backups;
    if (store == null) return '';
    final list = store.list();
    String size(int bytes) => bytes < 1024 * 1024
        ? '${(bytes / 1024).ceil()} KB'
        : '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
    const reasons = {
      'taeglich': 'täglich',
      'vor-update': 'vor Update',
      'manuell': 'von Hand',
      'vor-wiederherstellung': 'vor Wiederherstellung',
    };
    final rows = [
      for (final b in list.take(8))
        '<tr><td>${_Web._html(_formatTime(b.createdAt))}</td>'
            '<td>${reasons[b.reason] ?? _Web._html(b.reason)}</td>'
            '<td>${size(b.size)}</td></tr>',
    ].join();
    return '''
      <section class="card">
        <h2>Sicherungen</h2>
        <p class="muted">Der Server sichert die Datenbank täglich und vor
        jedem Update, das die Datenbank umbaut, nach
        <code>${_Web._html(store.directory.path)}</code>. Für den Fall, dass
        das ganze Volume verloren geht, lege den Ordner auf den Host
        (siehe README).</p>
        ${store.warning == null ? '' : '<p class="notice error" role="alert">${_Web._html(store.warning!)}</p>'}
        ${list.isEmpty ? '<p class="notice error">Noch keine Sicherung vorhanden.</p>' : '<table><thead><tr><th>Zeitpunkt (UTC)</th><th>Anlass</th><th>Größe</th></tr></thead><tbody>$rows</tbody></table>'}
      </section>''';
  }

  static String _formatTime(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(t.day)}.${two(t.month)}.${t.year} '
        '${two(t.hour)}:${two(t.minute)}';
  }

  String _registrationSection() {
    final mode = registrationMode;
    final mail = smtpSettings != null;
    String radio(RegistrationMode value, String label, String help) =>
        '<label class="check"><input type="radio" name="modus" '
        'value="${value.name}"${mode == value ? ' checked' : ''}>'
        '<span><strong>$label</strong><br><span class="muted">$help</span>'
        '</span></label>';
    String checkbox(String name, String label, String help) =>
        '<label class="check"><input type="checkbox" name="$name" value="1"'
        '${accounts.flag(name) ? ' checked' : ''}><span>$label'
        '<br><span class="muted">$help</span></span></label>';
    final code = _Web._html(accounts.setting('registration_code') ?? '');
    return '''
      <section class="card">
        <h2>Registrierung</h2>
        <form method="post" action="/admin/registrierung" class="stack wide">
          ${radio(RegistrationMode.open, 'Offen', 'Jeder, der die Adresse kennt, kann ein Konto anlegen.')}
          ${radio(RegistrationMode.restricted, 'Nur mit Einladung oder Code', 'Wer einen Einladungslink zu einem Haushalt hat oder den Registrierungscode kennt.')}
          ${radio(RegistrationMode.closed, 'Geschlossen', 'Keine neuen Konten.')}
          <label>Registrierungscode
            <input name="code" value="$code" maxlength="64" autocomplete="off"
              placeholder="z. B. Sommerwiese-42">
            <span class="muted">Gib ihn an Leute weiter, die sich ohne
            Einladung registrieren dürfen. Ändern macht den alten ungültig.</span>
          </label>
          ${checkbox('verify_email', 'E-Mail-Adresse bestätigen lassen', mail ? 'Neue Konten bekommen einen Code per E-Mail und können sich erst danach anmelden.' : 'Wirkt erst, wenn der E-Mail-Versand eingerichtet ist.')}
          ${checkbox('notify_admin', 'Mich bei neuen Konten benachrichtigen', mail ? 'Alle Serveradmins bekommen eine E-Mail.' : 'Wirkt erst, wenn der E-Mail-Versand eingerichtet ist.')}
          <button>Speichern</button>
        </form>
      </section>''';
  }

  String _mailSection(Request request, Row account) {
    String value(String key) => _Web._html(accounts.setting(key) ?? '');
    final security = SmtpSecurity.parse(accounts.setting('smtp_security'));
    String option(SmtpSecurity value, String label) =>
        '<option value="${value.name}"'
        '${security == value ? ' selected' : ''}>$label</option>';
    final hasPassword = (accounts.setting('smtp_password') ?? '').isNotEmpty;
    final ready = smtpSettings != null;
    return '''
      <section class="card">
        <h2>E-Mail-Versand</h2>
        <p class="muted">Für „Passwort vergessen“, Bestätigungscodes und
        Hinweise. ${ready ? 'Eingerichtet.' : 'Noch nicht eingerichtet – ohne Mailserver gibt es kein „Passwort vergessen“.'}</p>
        <form method="post" action="/admin/mail" class="stack wide">
          <label>Mailserver (SMTP)
            <input name="host" value="${value('smtp_host')}" maxlength="253"
              placeholder="smtp.example.net" autocomplete="off"></label>
          <div class="row">
            <label>Verschlüsselung
              <select name="security">
                ${option(SmtpSecurity.starttls, 'STARTTLS (meist Port 587)')}
                ${option(SmtpSecurity.ssl, 'SSL/TLS (meist Port 465)')}
                ${option(SmtpSecurity.none, 'Ohne (nur im eigenen Netz)')}
              </select></label>
            <label>Port
              <input name="port" value="${value('smtp_port')}" inputmode="numeric"
                maxlength="5" placeholder="587"></label>
          </div>
          <label>Benutzer
            <input name="user" value="${value('smtp_user')}" maxlength="254"
              autocomplete="off"></label>
          <label>Passwort
            <input name="password" type="password" maxlength="256"
              autocomplete="new-password"
              placeholder="${hasPassword ? 'gespeichert – leer lassen zum Behalten' : ''}"></label>
          ${hasPassword ? '<label class="check"><input type="checkbox" name="passwort_loeschen" value="1"><span>Gespeichertes Passwort entfernen</span></label>' : ''}
          <label>Absender
            <input name="from" type="email" value="${value('smtp_from')}"
              maxlength="254" placeholder="einkauf@example.net"></label>
          <p class="muted">Das Passwort liegt im Klartext in der Datenbank des
          Servers, weil er sich damit beim Mailserver anmelden muss. Nimm
          möglichst ein eigenes Postfach oder App-Passwort.</p>
          <button>Speichern</button>
        </form>
        ${ready ? '''
        <form method="post" action="/admin/testmail" class="actions">
          <button class="secondary">Test-E-Mail an ${_Web._html(account['email'] as String)} senden</button>
        </form>''' : ''}
      </section>''';
  }

  String _cleanupSection(Request request) {
    final query = request.url.queryParameters;
    final domain = query['domain']?.trim().toLowerCase() ?? '';
    final months = int.tryParse(query['monate'] ?? '');
    List<CleanupCandidate>? found;
    var what = '';
    if (query['aufraeumen'] == 'domain' && _validDomain(domain)) {
      found = accounts.cleanupByDomain(domain);
      what = 'mit E-Mail auf ${_Web._html(domain)}';
    } else if (query['aufraeumen'] == 'inaktiv' &&
        _idleChoices.contains(months)) {
      found = accounts.cleanupInactive(Duration(days: 30 * months!));
      what = 'seit $months Monaten ohne Aktivität';
    }
    final options = [
      for (final m in _idleChoices)
        '<option value="$m"${m == (months ?? 12) ? ' selected' : ''}>'
            '$m Monaten</option>',
    ].join();
    final result = found == null
        ? ''
        : found.isEmpty
        ? '<p class="notice">Keine Konten $what. Serveradmins werden nie '
              'aufgeräumt.</p>'
        : '''
        <h3>${_konten(found.length)} $what</h3>
        <div class="table"><table>
          <thead><tr><th>E-Mail</th><th>Zuletzt aktiv</th><th>Haushalte</th></tr></thead>
          <tbody>${found.map((c) => '<tr><td>${_Web._html(c.email)}</td><td>${_Web._date(c.lastActive)}</td><td>${c.households}</td></tr>').join()}</tbody>
        </table></div>
        <form method="post" action="/admin/aufraeumen" class="actions">
          <input type="hidden" name="ids" value="${_Web._html(found.map((c) => c.id).join(','))}">
          <button class="danger">${found.length == 1 ? 'Dieses Konto' : 'Diese ${found.length} Konten'} endgültig löschen</button>
        </form>
        <p class="muted">Haushalte, in denen danach niemand mehr Mitglied
        ist, werden samt Listen gelöscht.</p>''';
    return '''
      <section class="card">
        <h2>Aufräumen</h2>
        <p class="muted">Erst anzeigen, dann löschen. Serveradmins sind
        immer ausgenommen.</p>
        <form method="get" action="/admin/konten" class="actions">
          <input type="hidden" name="aufraeumen" value="domain">
          <label class="inline-label">Konten mit E-Mail auf
            <input name="domain" value="${_Web._html(domain.isEmpty ? '@example.net' : domain)}"
              maxlength="100" required></label>
          <button class="secondary">Anzeigen</button>
        </form>
        <form method="get" action="/admin/konten" class="actions">
          <input type="hidden" name="aufraeumen" value="inaktiv">
          <label class="inline-label">Konten ohne Aktivität seit
            <select name="monate">$options</select></label>
          <button class="secondary">Anzeigen</button>
        </form>
        $result
      </section>''';
  }

  static String _konten(int n) => n == 1 ? '1 Konto' : '$n Konten';

  static bool _validDomain(String domain) =>
      RegExp(r'^@[^@\s]+\.[^@\s]+$').hasMatch(domain);

  String _accountsSection(Row account) {
    final me = account['id'] as String;
    final rows = accounts.adminAccounts().map((row) {
      final id = _Web._html(row['id'] as String);
      final disabled = row['disabled'] == 1;
      final role = row['is_admin'] == 1 ? 'Serveradmin' : 'Benutzer';
      String action(String name, String label, String style) =>
          '<form method="post" action="/admin/konto" class="inline">'
          '<input type="hidden" name="id" value="$id">'
          '<input type="hidden" name="aktion" value="$name">'
          '<button class="small $style">$label</button></form>';
      final admin = row['is_admin'] == 1;
      final actions = row['id'] == me
          ? '<span class="muted">eigenes Konto</span>'
          : '${disabled ? action('entsperren', 'Entsperren', 'secondary') : action('sperren', 'Sperren', 'secondary')}'
                '${admin
                    ? '<details><summary>Adminrechte entziehen</summary>'
                          '<p class="muted">Das Konto bleibt bestehen, nur '
                          'die Serververwaltung ist dann nicht mehr möglich.</p>'
                          '${action('admin-entziehen', 'Adminrechte entziehen', 'danger')}</details>'
                    : disabled
                    ? ''
                    : '<details><summary>Zum Admin machen</summary>'
                          '<p class="muted">Serveradmins sehen alle Konten '
                          'und ändern alle Einstellungen. Haushalte und '
                          'Listen sehen sie nicht.</p>'
                          '${action('admin-geben', 'Zum Serveradmin machen', 'secondary')}</details>'}'
                '${row['two_factor'] == null ? '' : '<details><summary>2FA abschalten</summary>'
                          '<p class="muted">Nur, wenn jemand Handy und '
                          'Wiederherstellungscodes verloren hat. Prüfe vorher, '
                          'dass die Person es wirklich ist.</p>'
                          '${action('zweifaktor-aus', 'Zwei-Faktor-Anmeldung abschalten', 'danger')}</details>'}'
                '<details><summary>Löschen</summary>'
                '<p class="muted">Löscht das Konto endgültig.</p>'
                '${action('loeschen', 'Endgültig löschen', 'danger')}</details>';
      final status =
          '${disabled
              ? 'Gesperrt'
              : row['email_verified_at'] == null
              ? 'Unbestätigt'
              : 'Aktiv'}'
          '${switch (row['two_factor']) {
            'totp' => ' · 2FA (App)',
            'email' => ' · 2FA (E-Mail)',
            _ => '',
          }}';
      return '<tr><td>${_Web._html(row['email'] as String)}</td>'
          '<td>${_Web._date(row['created_at'])}</td>'
          '<td>${_Web._date(row['last_active_at'])}</td><td>$role</td>'
          '<td>$status</td><td>$actions</td></tr>';
    }).join();
    return '''
      <section class="card">
        <h2>Konten</h2>
        <div class="table"><table>
          <thead><tr><th>E-Mail</th><th>Registriert</th><th>Zuletzt aktiv</th>
          <th>Rolle</th><th>Status</th><th>Aktionen</th></tr></thead>
          <tbody>$rows</tbody></table></div>
      </section>''';
  }

  /// Adresse, unter der die Verwaltung gerade geöffnet ist (Vorschlag für
  /// die öffentliche Adresse).
  String? _requestOrigin(Request request) {
    final origin = request.headers['origin'];
    if (origin != null && origin != 'null') return origin;
    final host = _viaTrustedProxy(request)
        ? request.headers['x-forwarded-host'] ?? request.headers['host']
        : request.headers['host'];
    if (host == null || host.isEmpty) return null;
    final proto = _viaTrustedProxy(request)
        ? request.headers['x-forwarded-proto'] ?? 'http'
        : request.requestedUri.scheme;
    return '$proto://$host';
  }

  // Formulare

  Future<Response> _registrationAction(
    Request request,
    Row account,
    Map<String, String> form,
  ) async {
    final mode = RegistrationMode.parse(form['modus']);
    final code = (form['code'] ?? '').trim();
    if (mode == null || code.length > 64) {
      return _adminMessage(
        'registrierung',
        request,
        account,
        'Ungültige Eingabe.',
      );
    }
    if (mode == RegistrationMode.restricted &&
        code.isNotEmpty &&
        code.length < 8) {
      return _adminMessage(
        'registrierung',
        request,
        account,
        'Der Registrierungscode braucht mindestens 8 Zeichen.',
      );
    }
    accounts
      ..setSetting('registration', mode.name)
      ..setSetting('registration_code', code.isEmpty ? null : code)
      ..setSetting('verify_email', form['verify_email'] == '1' ? '1' : null)
      ..setSetting('notify_admin', form['notify_admin'] == '1' ? '1' : null);
    _audit(account, 'einstellung', 'Registrierung: ${mode.name}');
    return _Web._redirect('/admin/registrierung?ok=einstellungen');
  }

  Future<Response> _mailAction(
    Request request,
    Row account,
    Map<String, String> form,
  ) async {
    final host = (form['host'] ?? '').trim();
    final portText = (form['port'] ?? '').trim();
    final port = portText.isEmpty ? null : int.tryParse(portText);
    final from = (form['from'] ?? '').trim();
    String? problem;
    if (host.contains(RegExp(r'[\s/]'))) {
      problem = 'Der Mailserver ist ein Rechnername wie smtp.example.net.';
    } else if (portText.isNotEmpty &&
        (port == null || port < 1 || port > 65535)) {
      problem = 'Der Port ist eine Zahl von 1 bis 65535.';
    } else if (host.isNotEmpty && !EinkaufServer._emailPattern.hasMatch(from)) {
      problem = 'Bitte eine gültige Absender-Adresse angeben.';
    }
    if (problem != null) {
      return _adminMessage('mail', request, account, problem);
    }
    accounts
      ..setSetting('smtp_host', host.isEmpty ? null : host)
      ..setSetting('smtp_port', port?.toString())
      ..setSetting('smtp_security', SmtpSecurity.parse(form['security']).name)
      ..setSetting(
        'smtp_user',
        (form['user'] ?? '').trim().isEmpty ? null : form['user']!.trim(),
      );
    final password = form['password'] ?? '';
    if (form['passwort_loeschen'] == '1') {
      accounts.setSetting('smtp_password', null);
    } else if (password.isNotEmpty) {
      accounts.setSetting('smtp_password', password);
    }
    accounts.setSetting('smtp_from', from.isEmpty ? null : from);
    _audit(
      account,
      'einstellung',
      'E-Mail-Versand: ${host.isEmpty ? 'aus' : host}',
    );
    return _Web._redirect('/admin/mail?ok=mail');
  }

  Future<Response> _testMailAction(
    Request request,
    Row account,
    Map<String, String> form,
  ) async {
    final settings = smtpSettings;
    if (settings == null) return _Web._redirect('/admin/mail');
    try {
      await mailer.send(
        settings,
        Mail(
          to: account['email'] as String,
          subject: 'meinEinkauf: Test-E-Mail',
          text: 'Der E-Mail-Versand deines meinEinkauf-Servers funktioniert.\n',
        ),
      );
      return _adminMessage(
        'mail',
        request,
        account,
        'Test-E-Mail an ${account['email']} verschickt.',
        error: false,
      );
    } on MailException catch (error) {
      return _adminMessage('mail', request, account, error.message);
    }
  }

  Future<Response> _addressAction(
    Request request,
    Row account,
    Map<String, String> form,
  ) async {
    final text = (form['public_url'] ?? '').trim();
    final public = text.isEmpty ? null : Uri.tryParse(text);
    if (text.isNotEmpty &&
        (public == null ||
            !public.hasAuthority ||
            !['http', 'https'].contains(public.scheme) ||
            !['', '/'].contains(public.path) ||
            public.hasQuery ||
            public.hasFragment)) {
      return _adminMessage(
        'adresse',
        request,
        account,
        'Die Adresse sieht so aus: https://einkauf.example.net',
      );
    }
    accounts.setSetting('public_url', public?.origin);
    _audit(account, 'einstellung', 'Adresse: ${public?.origin ?? 'leer'}');
    return _Web._redirect('/admin/adresse?ok=adresse');
  }

  Future<Response> _cleanupAction(
    Request request,
    Row account,
    Map<String, String> form,
  ) async {
    final ids = (form['ids'] ?? '')
        .split(',')
        .where((id) => id.isNotEmpty && id != account['id'])
        .toList();
    final deleted = accounts.deleteAccounts(ids);
    if (deleted > 0) _audit(account, 'konto', '${_konten(deleted)} aufgeräumt');
    return _adminMessage(
      'konten',
      request,
      account,
      '${_konten(deleted)} gelöscht.',
      error: false,
    );
  }

  Future<Response> _accountAction(
    Request request,
    Row account,
    Map<String, String> form,
  ) async {
    final me = account['id'] as String;
    final target = form['id'] ?? '';
    if (target == me) return _Web._redirect('/admin/konten');
    final email = accounts
        .adminAccounts()
        .where((row) => row['id'] == target)
        .firstOrNull?['email'];
    final notice = switch (form['aktion']) {
      'sperren' when accounts.setDisabled(target, true) => 'gesperrt',
      'entsperren' when accounts.setDisabled(target, false) => 'entsperrt',
      'loeschen' when accounts.deleteAccount(target) => 'geloescht',
      'zweifaktor-aus' when accounts.disableTwoFactor(target) =>
        'zweifaktor-aus',
      'admin-geben'
          when accounts.setAdmin(target, true) == AdminChange.changed =>
        'admin-ernannt',
      'admin-entziehen'
          when accounts.setAdmin(target, false) == AdminChange.changed =>
        'admin-entzogen',
      _ => null,
    };
    if (notice == null) return _Web._redirect('/admin/konten');
    if (notice.startsWith('admin-')) {
      _audit(account, 'admin', '$email $notice');
      if (email is String) _adminRoleNotice(email, notice == 'admin-ernannt');
    } else {
      _audit(account, 'konto', '$email $notice');
    }
    if (notice == 'zweifaktor-aus' && email is String) {
      _twoFactorNotice(email, 'vom Betreiber ausgeschaltet');
    }
    return _Web._redirect('/admin/konten?ok=$notice');
  }

  // Haushalte

  static String _haushalte(int n) => n == 1 ? '1 Haushalt' : '$n Haushalte';

  static String _size(int bytes) => bytes < 1024
      ? '$bytes B'
      : bytes < 1024 * 1024
      ? '${(bytes / 1024).toStringAsFixed(0)} KB'
      : '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';

  static String _lastActive(int at) => at == 0 ? '–' : _Web._date(at);

  String _deleteHouseholdsForm(Iterable<String> ids, String label) =>
      '<form method="post" action="/admin/haushalte-loeschen" class="inline">'
      '<input type="hidden" name="ids" value="${_Web._html(ids.join(','))}">'
      '<button class="small danger">$label</button></form>';

  String _householdsSection() {
    final days = accounts.orphanDays;
    final orphaned = accounts.orphanedHouseholds();
    final all = accounts.adminHouseholds();
    final options = [
      for (final d in Maintenance.orphanChoices)
        '<option value="$d"${d == days ? ' selected' : ''}>$d Tagen</option>',
      '<option value="aus"${days == null ? ' selected' : ''}>nie (nur '
          'von Hand)</option>',
    ].join();
    final orphanRows = orphaned
        .map(
          (h) =>
              '<tr><td>${_Web._html(h.name)}</td><td>${h.members}</td>'
              '<td>${_lastActive(h.lastActive)}</td>'
              '<td>${_size(h.bytes)}</td></tr>',
        )
        .join();
    final orphanList = orphaned.isEmpty
        ? '<p class="notice">Kein Haushalt ohne angemeldetes Gerät.</p>'
        : '''
        <div class="table"><table>
          <thead><tr><th>Name</th><th>Mitglieder</th><th>Zuletzt aktiv</th>
          <th>Daten</th></tr></thead>
          <tbody>$orphanRows</tbody>
        </table></div>
        <div class="actions">${_deleteHouseholdsForm(orphaned.map((h) => h.id), orphaned.length == 1 ? 'Diesen Haushalt jetzt löschen' : 'Diese ${orphaned.length} Haushalte jetzt löschen')}</div>''';
    final rows = all.map((h) {
      final devices = h.devices == 0
          ? '<span class="muted">keins</span>'
          : '${h.devices}';
      return '<tr><td>${_Web._html(h.name)}</td>'
          '<td>${_Web._date(h.createdAt)}</td><td>${h.members}</td>'
          '<td>$devices</td><td>${_lastActive(h.lastActive)}</td>'
          '<td>${_size(h.bytes)}</td><td><details><summary>Löschen</summary>'
          '<p class="muted">Löscht den Haushalt samt Listen für alle '
          'Mitglieder.</p>'
          '${_deleteHouseholdsForm([h.id], 'Endgültig löschen')}'
          '</details></td></tr>';
    }).join();
    final table = all.isEmpty
        ? '<p>Noch keine Haushalte.</p>'
        : '''
        <div class="table"><table>
          <thead><tr><th>Name</th><th>Angelegt</th><th>Mitglieder</th>
          <th>Geräte</th><th>Zuletzt aktiv</th><th>Daten</th>
          <th>Aktionen</th></tr></thead>
          <tbody>$rows</tbody></table></div>
        <p class="muted">Zuletzt aktiv: letzte Anmeldung oder letzter
        Abgleich eines Mitglieds. Daten: verschlüsselt gespeicherte Listen
        und Artikel.</p>''';
    return '''
      <section class="card">
        <h2>Haushalte ohne Gerät</h2>
        <p class="muted">Ist bei keinem Mitglied mehr ein Gerät angemeldet,
        kann niemand die Listen mehr lesen: Sie sind verschlüsselt, und der
        Schlüssel lag nur auf den Geräten. Meldet sich ein Mitglied wieder
        an, beginnt die Frist neu.</p>
        <form method="post" action="/admin/haushalte" class="actions">
          <label class="inline-label">Automatisch löschen, wenn seit
            <select name="tage">$options</select> niemand aktiv war</label>
          <button class="secondary">Speichern</button>
        </form>
        <p class="muted">Unbestätigte Konten (Code aus der E-Mail nie
        eingegeben) löscht der Server nach
        ${Maintenance.unverifiedRetention.inDays} Tagen.</p>
        $orphanList
      </section>
      <section class="card">
        <h2>Alle Haushalte</h2>
        $table
      </section>''';
  }

  Future<Response> _orphanSettingAction(
    Request request,
    Row account,
    Map<String, String> form,
  ) async {
    final value = form['tage'];
    final days = int.tryParse(value ?? '');
    if (value != 'aus' && !Maintenance.orphanChoices.contains(days)) {
      return _adminMessage('haushalte', request, account, 'Ungültige Eingabe.');
    }
    accounts.orphanDays = days;
    _audit(
      account,
      'einstellung',
      'Haushalte ohne Gerät: '
          '${days == null ? 'nicht automatisch löschen' : 'nach $days Tagen löschen'}',
    );
    return _Web._redirect('/admin/haushalte?ok=einstellungen');
  }

  Future<Response> _deleteHouseholdsAction(
    Request request,
    Row account,
    Map<String, String> form,
  ) async {
    final ids = (form['ids'] ?? '').split(',').where((id) => id.isNotEmpty);
    final deleted = accounts.deleteHouseholds(ids);
    if (deleted > 0) {
      _audit(account, 'haushalt', '${_haushalte(deleted)} gelöscht');
    }
    return _adminMessage(
      'haushalte',
      request,
      account,
      '${_haushalte(deleted)} gelöscht.',
      error: false,
    );
  }
}
