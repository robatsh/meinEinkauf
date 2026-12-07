part of 'server.dart';

/// Logo aus `img/logo.svg` (ohne Unterzeile, die wäre im Kopf zu klein);
/// Textfarben per CSS für den Dunkelmodus.
const _logo = '''
<svg class="logo" xmlns="http://www.w3.org/2000/svg" viewBox="0 0 590 220" role="img" aria-label="meinEinkauf">
  <rect x="12" y="12" width="196" height="196" rx="58" fill="#F06445"/>
  <circle cx="110" cy="105" r="68" fill="#FFD166"/>
  <path d="M56 104h108l-10 70H66z" fill="#174C3A"/>
  <path d="M72 105c2-42 78-42 80 0" fill="none" stroke="#174C3A" stroke-width="12" stroke-linecap="round"/>
  <path d="M84 101c-8-20 1-36 17-44 4 17 2 32-17 44Zm38-4c-2-24 10-37 29-40-1 19-9 33-29 40Z" fill="#46A36D"/>
  <path d="M98 122c-11 0-17 8-17 18s6 18 17 18h38c11 0 17-8 17-18s-6-18-17-18c-6 0-10 3-13 8-3-5-7-8-13-8-5 0-9 2-12 6-1-2-1-4 0-6Z" fill="#FFF7E8"/>
  <text class="wordmark" x="242" y="133" fill="#174C3A" font-family="Trebuchet MS, Arial, sans-serif" font-size="62" font-weight="800" letter-spacing="-3">mein<tspan class="brand" fill="#F06445">Einkauf</tspan></text>
</svg>''';

const _style = '''
:root {
  color-scheme: light dark;
  --accent: #174C3A; --on-accent: #fff; --bg: #FFF7E8; --card: #fff;
  --text: #1a1c19; --muted: #5d665c; --border: #dce3da; --danger: #b3261e;
  --ok-bg: #e3f1e3; --err-bg: #fbe4e2;
  font: 1rem/1.55 system-ui, -apple-system, "Segoe UI", Roboto, sans-serif;
}
@media (prefers-color-scheme: dark) {
  :root {
    --accent: #8FD3B0; --on-accent: #0b2219; --bg: #121411; --card: #1c1f1b;
    --text: #e2e3de; --muted: #a4ada2; --border: #30362f; --danger: #f2b8b5;
    --ok-bg: #1f3320; --err-bg: #3b1f1d;
  }
}
* { box-sizing: border-box }
body { margin: 0; background: var(--bg); color: var(--text) }
header { display: flex; align-items: center; justify-content: space-between;
  flex-wrap: wrap; gap: .75rem; max-width: 52rem; margin: 0 auto;
  padding: 1rem 1rem .5rem }
header a.home { display: inline-flex }
.logo { height: 2.75rem; width: auto }
.logo .wordmark { fill: var(--text) }
.logo .brand { fill: #F06445 }
nav { display: flex; gap: .5rem; flex-wrap: wrap; align-items: center }
nav form { margin: 0 }
main { max-width: 52rem; margin: 0 auto; padding: 0 1rem 3rem }
h1 { font-size: 1.6rem; margin: 1rem 0 }
h2 { font-size: 1.15rem; margin: 0 0 .75rem }
a { color: var(--accent) }
.card { background: var(--card); border: 1px solid var(--border);
  border-radius: 14px; padding: 1.25rem; margin: 0 0 1rem }
.danger-zone { border-color: var(--danger) }
.muted { color: var(--muted) }
footer { max-width: 760px; margin: 0 auto; padding: 0 16px 32px; font-size: .9rem }
footer a { color: var(--muted) }
.stats { display: grid; grid-template-columns: repeat(auto-fit, minmax(9rem, 1fr));
  gap: 1rem; margin-bottom: 1rem }
.stats .card { margin: 0 }
.stats strong { display: block; font-size: 1.8rem }
form.stack { display: grid; gap: .9rem; max-width: 24rem }
form.stack.wide { max-width: 34rem }
label { display: grid; gap: .3rem; font-weight: 500 }
label.check { display: flex; gap: .6rem; align-items: flex-start; font-weight: 400 }
label.check input { margin-top: .3rem }
.inline-label { display: flex; gap: .5rem; align-items: center; flex-wrap: wrap;
  font-weight: 400 }
.row { display: grid; grid-template-columns: 2fr 1fr; gap: .9rem }
select, input { font: inherit; padding: .6rem .7rem; border: 1px solid var(--border);
  border-radius: 8px; background: var(--bg); color: var(--text) }
button, .button { font: inherit; font-weight: 600; padding: .55rem 1.1rem;
  border: 1px solid var(--accent); border-radius: 999px; background: var(--accent);
  color: var(--on-accent); cursor: pointer; text-decoration: none;
  display: inline-block; justify-self: start; white-space: nowrap }
button.secondary, .button.secondary { background: transparent; color: var(--accent) }
button.danger { background: var(--danger); border-color: var(--danger);
  color: var(--card) }
button.small { padding: .25rem .8rem; font-size: .9rem }
.actions { display: flex; gap: .75rem; flex-wrap: wrap; margin-top: 1rem }
.inline { display: inline }
.notice { border-radius: 10px; padding: .75rem 1rem; margin: 0 0 1rem;
  background: var(--ok-bg) }
.notice.error { background: var(--err-bg) }
.table { overflow-x: auto }
table { border-collapse: collapse; width: 100%; text-align: left }
td, th { padding: .5rem .75rem .5rem 0; border-bottom: 1px solid var(--border);
  vertical-align: top; white-space: nowrap }
td:first-child { white-space: normal; overflow-wrap: anywhere; min-width: 8rem }
th { font-weight: 600; color: var(--muted); font-size: .9rem }
details summary { cursor: pointer; color: var(--danger) }
details form { margin-top: .5rem }
h3 { font-size: 1rem; margin: 0 0 .5rem }
.household { border-top: 1px solid var(--border); margin-top: 1rem;
  padding-top: 1rem }
td form.inline + form.inline { margin-left: .4rem }
textarea { font: inherit; padding: .6rem .7rem; border: 1px solid var(--border);
  border-radius: 8px; background: var(--bg); color: var(--text); width: 100%;
  resize: vertical; font-family: ui-monospace, Consolas, monospace; font-size: .9rem }
details summary.plain { color: var(--accent) }
.legal h2 { margin-top: 1.25rem } .legal h3, .legal h4 { margin: 1rem 0 .4rem }
.legal.preview { border-top: 1px solid var(--border); margin-top: .75rem;
  padding-top: .5rem }
.wide header, .wide main, .wide footer { max-width: 72rem }
.admin { display: grid; grid-template-columns: 13.5rem minmax(0, 1fr);
  gap: 2rem; align-items: start }
.admin-side { position: sticky; top: 1rem }
.admin-label { margin: .25rem .75rem .5rem; font-weight: 700; font-size: 1.05rem }
.admin-nav { display: grid; gap: 2px }
.admin-nav .group { margin: 1rem .75rem .25rem; font-size: .75rem; font-weight: 600;
  letter-spacing: .06em; text-transform: uppercase; color: var(--muted) }
.admin-nav a { display: flex; justify-content: space-between; align-items: center;
  gap: .5rem; padding: .45rem .75rem; border-radius: 10px; color: var(--text);
  text-decoration: none }
.admin-nav a:hover { background: var(--card) }
.admin-nav a[aria-current] { background: var(--accent); color: var(--on-accent);
  font-weight: 600 }
.badge { min-width: 1.4rem; padding: 0 .4rem; border-radius: 999px;
  background: var(--danger); color: var(--card); font-size: .75rem;
  font-weight: 700; line-height: 1.4rem; text-align: center }
.admin-content > h1 { margin-top: .25rem }
.admin-menu { display: none }
@media (max-width: 48rem) {
  .admin { grid-template-columns: minmax(0, 1fr); gap: 0 }
  .admin-side { display: none }
  .admin-menu { display: block; margin: .5rem 0 1rem; background: var(--card);
    border: 1px solid var(--border); border-radius: 14px }
  .admin-menu summary { display: flex; align-items: baseline; gap: .5rem;
    padding: .8rem 1rem; color: var(--text); list-style: none }
  .admin-menu summary::-webkit-details-marker { display: none }
  .admin-menu summary::after { content: "▾"; margin-left: auto; color: var(--muted) }
  .admin-menu[open] summary::after { content: "▴" }
  .admin-menu .admin-nav { padding: 0 .5rem .75rem }
  .admin-menu .admin-nav .group { margin-top: .75rem }
}
''';

/// Feste Meldungen für `?ok=` und `?fehler=` (keine freien Texte aus der URL).
const _notices = {
  'registriert': 'Konto angelegt. Du kannst dich jetzt anmelden.',
  'bestaetigen':
      'Konto angelegt. Bestätige deine E-Mail-Adresse mit dem Code aus der '
      'E-Mail in der App, dann kannst du dich anmelden.',
  'einstellungen': 'Einstellungen gespeichert.',
  'mail': 'E-Mail-Einstellungen gespeichert.',
  'adresse': 'Adresse der App gespeichert.',
  'sicherheit': 'Sicherheitseinstellungen gespeichert.',
  'freigegeben': 'Sperre aufgehoben.',
  'rechtliches': 'Text gespeichert.',
  'passwort': 'Passwort geändert. Alle anderen Sitzungen wurden beendet.',
  'geraet': 'Gerät abgemeldet.',
  'konto-geloescht': 'Dein Konto wurde gelöscht.',
  'gesperrt': 'Konto gesperrt. Alle Sitzungen wurden beendet.',
  'entsperrt': 'Konto entsperrt.',
  'geloescht': 'Konto gelöscht.',
  'zweifaktor-aus':
      'Zwei-Faktor-Anmeldung abgeschaltet. Die Person bekommt eine E-Mail.',
  'admin-ernannt': 'Konto ist jetzt Serveradmin.',
  'admin-entzogen': 'Adminrechte entzogen.',
  'ersteinrichtung':
      'Ersteinrichtung abgeschlossen: Du bist jetzt Serveradmin. Weitere '
      'Admins ernennst du unter Konten.',
  'rolle': 'Rolle geändert.',
  'entfernt':
      'Mitglied entfernt. Ein verbundenes Gerät wechselt automatisch den '
      'Haushaltsschlüssel.',
  'verlassen': 'Haushalt verlassen.',
};
const _errors = {
  'passwort-falsch': 'Das Passwort ist falsch.',
  'passwort-ungueltig': 'Das neue Passwort muss 12 bis 128 Zeichen lang sein.',
  'passwort-abweichend': 'Die neuen Passwörter stimmen nicht überein.',
  'limit': 'Zu viele Versuche. Bitte warte einen Moment.',
  'last_owner':
      'Der Haushalt braucht mindestens einen Verwalter. Ernenne zuerst ein '
      'anderes Mitglied zum Verwalter.',
  'haushalt': 'Haushalt oder Mitglied nicht gefunden.',
};

const _contentTypes = {
  'html': 'text/html; charset=utf-8',
  'js': 'text/javascript; charset=utf-8',
  'mjs': 'text/javascript; charset=utf-8',
  'json': 'application/json',
  'wasm': 'application/wasm',
  'png': 'image/png',
  'svg': 'image/svg+xml',
  'ico': 'image/x-icon',
  'ttf': 'font/ttf',
  'otf': 'font/otf',
  'css': 'text/css; charset=utf-8',
  'txt': 'text/plain; charset=utf-8',
};

const _appCsp =
    "default-src 'self'; script-src 'self' 'wasm-unsafe-eval'; "
    "style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; "
    "font-src 'self' data:; connect-src 'self'; worker-src 'self' blob:; "
    "frame-ancestors 'none'; base-uri 'self'";

extension _Web on EinkaufServer {
  bool get _hasWeb => _webRootPath != null;

  Future<Response> _web(Request request, String path) async {
    final method = request.method;
    if (path == 'app' || path.startsWith('app/')) {
      return _hasWeb ? _app(request) : _page(404, 'Seite nicht gefunden', '');
    }
    final token = _cookieToken(request);
    if (method == 'POST' && !_sameOrigin(request)) {
      return _page(
        403,
        'Zugriff verweigert',
        '<p>Ungültiger Ursprung der Anfrage.</p>',
      );
    }
    // Mit Webversion gibt es nur eine Oberfläche: Konto, Haushalte und
    // Registrierung liegen in der App. Der Server zeigt nur noch die
    // Anmeldung zur Verwaltung, /admin und die Datenschutzhinweise.
    if (_hasWeb &&
        (path == '' ||
            path == 'register' ||
            path == 'konto' ||
            path.startsWith('konto/'))) {
      return _redirect('/app/');
    }
    switch ((method, path)) {
      case ('GET', ''):
        return _home(request, await accounts.account(token));
      case ('GET', 'rechtliches'):
        return _legalIndex(await accounts.account(token));
      case ('GET', final page) when _legalDoc(page) != null:
        final legal = _legalPage(page, await accounts.account(token));
        if (legal != null) return legal;
        return _page(404, 'Seite nicht gefunden', '');
      case ('GET', 'join'):
        if (_hasWeb) return _redirect('/app/');
        return _page(
          200,
          'Einladung in der App einfügen',
          '<div class="card"><p>Du hast einen Einladungslink zu einem '
              'gemeinsamen Haushalt erhalten. Öffne die App meinEinkauf, '
              'wähle „Einladung annehmen“ und füge dort den vollständigen '
              'Link ein.</p><p class="muted">Der geheime Teil des Links wird '
              'nie an diesen Server übertragen.</p></div>',
        );
      case ('GET', 'login'):
        return _authForm(request, false);
      case ('GET', 'register'):
        if (registrationMode != RegistrationMode.closed) {
          return _authForm(request, true);
        }
        return _page(403, 'Registrierung geschlossen', '');
      case ('POST', 'login'):
      case ('POST', 'register'):
        final register = path == 'register';
        final form = await _formInput(request);
        if (form == null) return _page(415, 'Formulardaten erforderlich', '');
        final result = await _authenticate(request, form, register);
        if (result.status != 200) {
          final secondFactor = const {
            AccountProtocol.codeSecondFactorTotp,
            AccountProtocol.codeSecondFactorEmail,
            AccountProtocol.codeSecondFactorInvalid,
          }.contains(result.code);
          return _authForm(
            request,
            register,
            result.status,
            result.message,
            secondFactor ? '${form['email'] ?? ''}' : null,
          );
        }
        if (register) {
          return _redirect(
            '/login?ok=${result.verify ? 'bestaetigen' : 'registriert'}',
          );
        }
        if (await accounts.account(token) != null) {
          await accounts.logout(token!);
        }
        // Ohne Serveradmin führt die Anmeldung zur Ersteinrichtung.
        final admin =
            (await accounts.account(result.token))?['is_admin'] == 1 ||
            accounts.activeAdminCount == 0;
        return _redirect(
          !_hasWeb
              ? '/konto'
              : admin
              ? '/admin'
              : '/app/',
          cookie: _cookie(
            request,
            result.token!,
            Accounts.sessionLifetime.inSeconds,
          ),
        );
      case ('POST', 'logout'):
        if (await accounts.account(token) != null) {
          await accounts.logout(token!);
        }
        return _redirect(
          _hasWeb ? '/app/' : '/login',
          cookie: _cookie(request, '', 0),
        );
    }

    if (path == 'admin' || path.startsWith('admin/')) {
      return _adminRoute(request, path, token);
    }
    if (!const {
      ('GET', 'konto'),
      ('GET', 'konto/export'),
      ('POST', 'konto/passwort'),
      ('POST', 'konto/geraet'),
      ('POST', 'konto/loeschen'),
      ('POST', 'konto/haushalt'),
    }.contains((method, path))) {
      return _page(404, 'Seite nicht gefunden', '');
    }
    final form = method == 'POST'
        ? await _formInput(request)
        : <String, String>{};
    if (form == null) return _page(415, 'Formulardaten erforderlich', '');
    final account = await accounts.account(token);
    if (account == null) return _redirect('/login');
    final me = account['id'] as String;
    if (method == 'GET') {
      return switch (path) {
        'konto' => _accountPage(request, account),
        _ => _export(account),
      };
    }
    final session = account['session_id'] as String;
    switch (path) {
      case 'konto/geraet':
        accounts.revokeDevice(me, form['id'] ?? '');
        return _redirect('/konto?ok=geraet');
      case 'konto/haushalt':
        return _redirect(
          accounts.inSession(session, () => _householdAction(me, form)),
        );
      case 'konto/passwort':
        final current = form['current'] ?? '';
        final next = form['new'];
        if (!EinkaufServer._validPassword(next)) {
          return _redirect('/konto?fehler=passwort-ungueltig');
        }
        if (next != form['new2']) {
          return _redirect('/konto?fehler=passwort-abweichend');
        }
        if (current.isEmpty || current.length > 128) {
          return _redirect('/konto?fehler=passwort-falsch');
        }
        final changed = await _guarded(
          request,
          () => accounts.changePassword(
            me,
            account['session_id'] as String,
            Secret.password(current),
            Secret.password(next!),
          ),
        );
        return _redirect(switch (changed) {
          null => '/konto?fehler=limit',
          SecretCheck.ok => '/konto?ok=passwort',
          _ => '/konto?fehler=passwort-falsch',
        });
      case 'konto/loeschen':
        final password = form['password'] ?? '';
        final valid = password.isEmpty || password.length > 128
            ? false
            : await _guarded(
                request,
                () => accounts.deleteWithPassword(
                  me,
                  session,
                  Secret.password(password),
                ),
              );
        if (valid != SecretCheck.ok) {
          return _redirect(
            '/konto?fehler=${valid == null ? 'limit' : 'passwort-falsch'}',
          );
        }
        return _redirect(
          '/?ok=konto-geloescht',
          cookie: _cookie(request, '', 0),
        );
      default:
        return _redirect('/konto');
    }
  }

  /// Verwalter- und Mitgliederaktionen; liefert die Zieladresse.
  String _householdAction(String me, Map<String, String> form) {
    final household = form['haushalt'] ?? '';
    final role = accounts.role(household, me);
    final action = form['aktion'];
    if (role == null) return '/konto?fehler=haushalt';
    if (action == 'verlassen') {
      return switch (accounts.removeMember(household, me)) {
        RemoveStatus.lastOwner => '/konto?fehler=last_owner',
        RemoveStatus.notMember => '/konto?fehler=haushalt',
        _ => '/konto?ok=verlassen',
      };
    }
    final target = form['konto'] ?? '';
    if (role != 'owner' || target == me) return '/konto?fehler=haushalt';
    if (action == 'entfernen') {
      return switch (accounts.removeMember(household, target)) {
        RemoveStatus.lastOwner => '/konto?fehler=last_owner',
        RemoveStatus.notMember => '/konto?fehler=haushalt',
        _ => '/konto?ok=entfernt',
      };
    }
    if (action != 'owner' && action != 'member') return '/konto';
    return switch (accounts.setRole(household, target, action!)) {
      RoleStatus.lastOwner => '/konto?fehler=last_owner',
      RoleStatus.notMember => '/konto?fehler=haushalt',
      RoleStatus.changed => '/konto?ok=rolle',
    };
  }

  // Seiten

  Response _home(Request request, Row? account) {
    final links = account != null
        ? '<a class="button" href="/konto">Mein Konto</a>'
        : '<a class="button" href="/login">Anmelden</a>'
              '${registrationMode != RegistrationMode.closed ? ' <a class="button secondary" href="/register">Registrieren</a>' : ''}';
    final web = _hasWeb
        ? '<a class="button" href="/app/">Webversion öffnen</a>'
        : '';
    return _page(200, 'Gemeinsam einkaufen', '''
      ${_notice(request)}
      <div class="card">
        <p>meinEinkauf ist eine private Einkaufsliste für deinen Haushalt.
        Listen werden zwischen den Geräten aller Mitglieder abgeglichen –
        Ende-zu-Ende-verschlüsselt, dieser Server sieht keine Inhalte.</p>
        <p class="muted">Hier verwaltest du dein Konto, deine Geräte und
        deine Haushalte.</p>
        <div class="actions">$web $links</div>
      </div>''', account: account);
  }

  Response _accountPage(Request request, Row account) {
    final me = account['id'] as String;
    final households = accounts.households(me);
    final householdRows = households.map((row) {
      final role = row['role'] == 'owner' ? 'Verwalter' : 'Mitglied';
      return '<tr><td>${_html(row['name'] as String)}</td><td>$role</td>'
          '<td>${row['members']}</td></tr>';
    }).join();
    final householdDetails = households
        .map((row) => _householdBlock(me, row))
        .join();
    final devices = accounts.devices(me);
    final deviceRows = devices.map((row) {
      final id = _html(row['id'] as String);
      return '<tr><td>${_html(row['device_name'] as String)}</td>'
          '<td>${_date(row['created_at'])}</td>'
          '<td>${_date(row['last_seen_at'], time: true)}</td>'
          '<td><form method="post" action="/konto/geraet" class="inline">'
          '<input type="hidden" name="id" value="$id">'
          '<button class="small secondary">Abmelden</button></form></td></tr>';
    }).join();
    final admin = account['is_admin'] == 1
        ? '<p><a href="/admin">Serververwaltung öffnen</a></p>'
        : '';
    return _page(200, 'Mein Konto', '''
      ${_notice(request)}
      <section class="card">
        <h2>Konto</h2>
        <p>${_html(account['email'] as String)}<br>
        <span class="muted">Mitglied seit ${_date(account['created_at'])}</span></p>
        $admin
      </section>
      <section class="card">
        <h2>Haushalte</h2>
        ${households.isEmpty ? '<p class="muted">Noch keine Haushalte. Haushalte legst du in der App an.</p>' : '''
        <div class="table"><table>
          <thead><tr><th>Name</th><th>Rolle</th><th>Mitglieder</th></tr></thead>
          <tbody>$householdRows</tbody></table></div>
        $householdDetails'''}
      </section>
      <section class="card">
        <h2>Geräte</h2>
        ${devices.isEmpty ? '<p class="muted">Keine Geräte angemeldet.</p>' : '''
        <div class="table"><table>
          <thead><tr><th>Gerät</th><th>Angemeldet seit</th><th>Zuletzt aktiv</th><th></th></tr></thead>
          <tbody>$deviceRows</tbody></table></div>'''}
      </section>
      <section class="card">
        <h2>Passwort ändern</h2>
        <form method="post" action="/konto/passwort" class="stack">
          <label>Aktuelles Passwort <input name="current" type="password"
            autocomplete="current-password" maxlength="128" required></label>
          <label>Neues Passwort <input name="new" type="password"
            autocomplete="new-password" minlength="12" maxlength="128" required></label>
          <label>Neues Passwort wiederholen <input name="new2" type="password"
            autocomplete="new-password" minlength="12" maxlength="128" required></label>
          <button>Passwort ändern</button>
        </form>
        <p class="muted">Alle anderen Sitzungen und Geräte werden dabei abgemeldet.</p>
      </section>
      <section class="card">
        <h2>Meine Daten</h2>
        <p>Alles, was dieser Server über dich speichert – Konto, Geräte,
        Haushalte, API-Keys und deren Nutzung – als JSON-Datei. Listen und
        Artikel liegen hier nur verschlüsselt.</p>
        <p><a class="button secondary" href="/konto/export">Daten herunterladen</a></p>
      </section>
      <section class="card danger-zone">
        <h2>Konto löschen</h2>
        <p><strong>Achtung:</strong> Dein Konto, alle Geräteanmeldungen und
        deine Mitgliedschaften werden sofort und endgültig gelöscht.
        Haushalte, in denen sonst niemand Mitglied ist, werden samt allen
        Listen gelöscht. Das lässt sich nicht rückgängig machen.</p>
        <form method="post" action="/konto/loeschen" class="stack">
          <label>Passwort zur Bestätigung <input name="password" type="password"
            autocomplete="current-password" maxlength="128" required></label>
          <button class="danger">Konto endgültig löschen</button>
        </form>
      </section>
    ''', account: account);
  }

  /// Mitglieder (für Verwalter) und „Haushalt verlassen“.
  String _householdBlock(String me, Row household) {
    final id = _html(household['id'] as String);
    final name = _html(household['name'] as String);
    String action(String target, String name, String label, String style) =>
        '<form method="post" action="/konto/haushalt" class="inline">'
        '<input type="hidden" name="haushalt" value="$id">'
        '<input type="hidden" name="konto" value="${_html(target)}">'
        '<input type="hidden" name="aktion" value="$name">'
        '<button class="small $style">$label</button></form>';
    var members = '';
    if (household['role'] == 'owner') {
      final rows = accounts.members(household['id'] as String).map((member) {
        final target = member['account_id'] as String;
        final owner = member['role'] == 'owner';
        final actions = target == me
            ? '<span class="muted">du</span>'
            : '${owner ? action(target, 'member', 'Verwalterrolle entziehen', 'secondary') : action(target, 'owner', 'Zum Verwalter machen', 'secondary')}'
                  '${action(target, 'entfernen', 'Entfernen', 'danger')}';
        return '<tr><td>${_html(member['email'] as String)}</td>'
            '<td>${owner ? 'Verwalter' : 'Mitglied'}</td><td>$actions</td></tr>';
      }).join();
      members =
          '''
        <div class="table"><table>
          <thead><tr><th>Mitglied</th><th>Rolle</th><th>Aktionen</th></tr></thead>
          <tbody>$rows</tbody></table></div>
        <p class="muted">Nach dem Entfernen eines Mitglieds wechselt ein
        verbundenes Gerät des Haushalts automatisch den Schlüssel, damit
        neue Einträge für die entfernte Person unlesbar sind.</p>''';
    }
    return '''
      <div class="household">
        <h3>$name</h3>
        $members
        ${_apiKeysBlock(household['id'] as String)}
        <details><summary>Haushalt verlassen</summary>
          <p class="muted">Du verlierst den Zugriff auf alle Listen dieses
          Haushalts. Bist du das letzte Mitglied, wird der Haushalt samt
          Listen gelöscht.</p>
          ${action(me, 'verlassen', 'Haushalt endgültig verlassen', 'danger')}
        </details>
      </div>''';
  }

  /// Verbundene Apps eines Haushalts mit Nutzung (nur lesend; verwaltet
  /// wird in der App, die als einzige die Listennamen kennt).
  String _apiKeysBlock(String householdId) {
    final keys = accounts.apiKeys(householdId);
    if (keys.isEmpty) return '';
    final rows = keys.map((key) {
      final stats = accounts.apiStats(key['id'] as String);
      int total(String field) =>
          stats.fold(0, (sum, day) => sum + (day[field] as int? ?? 0));
      final state = key['paused'] == 1
          ? 'pausiert'
          : key['expires_at'] == null
          ? 'unbegrenzt'
          : 'bis ${_date(key['expires_at'])}';
      return '<tr><td>${_html(key['name'] as String)}'
          '<br><span class="muted">mek_…${_html(key['token_hint'] as String)}</span></td>'
          '<td>$state<br><span class="muted">Rückmeldung '
          '${key['feedback'] == 1 ? 'an' : 'aus'}</span></td>'
          '<td>${key['used_today']} / ${key['daily_limit']}</td>'
          '<td>${total('added')} · ${total('bought')} · ${total('deleted')}</td>'
          '<td>${_date(key['last_used_at'], time: true)}</td></tr>';
    }).join();
    return '''
        <h4>Verbundene Apps</h4>
        <div class="table"><table>
          <thead><tr><th>Name</th><th>Gültig</th><th>Heute</th>
          <th>90 Tage: eingetragen · gekauft · gelöscht</th><th>Zuletzt</th></tr></thead>
          <tbody>$rows</tbody></table></div>
        <p class="muted">Keys erstellen, pausieren und löschen kannst du in
        der App unter „Verbundene Apps“.</p>''';
  }

  /// Auskunft und Übertragbarkeit (Art. 15, 20 DSGVO).
  Response _export(Row account) => Response.ok(
    const JsonEncoder.withIndent('  ').convert(_exportData(account)),
    headers: {
      'content-type': 'application/json; charset=utf-8',
      'content-disposition': 'attachment; filename="meineinkauf-daten.json"',
      'cache-control': 'no-store',
      'x-content-type-options': 'nosniff',
    },
  );

  Map<String, Object?> _exportData(Row account) {
    final me = account['id'] as String;
    String? iso(Object? millis) => millis is int
        ? DateTime.fromMillisecondsSinceEpoch(
            millis,
            isUtc: true,
          ).toIso8601String()
        : null;
    final data = {
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'account': {
        'email': account['email'],
        'created_at': iso(account['created_at']),
        'two_factor': accounts.twoFactor(me)?.name,
      },
      'devices': [
        for (final d in accounts.devices(me))
          {
            'name': d['device_name'],
            'created_at': iso(d['created_at']),
            'last_seen_at': iso(d['last_seen_at']),
          },
      ],
      'households': [
        for (final h in accounts.households(me))
          {
            'name': h['name'],
            'role': h['role'],
            'members': h['members'],
            'api_keys': [
              for (final k in accounts.apiKeys(h['id'] as String))
                {
                  'name': k['name'],
                  'hint': '…${k['token_hint']}',
                  'list_id': k['list_id'],
                  'created_at': iso(k['created_at']),
                  'expires_at': iso(k['expires_at']),
                  'paused': k['paused'] == 1,
                  'feedback': k['feedback'] == 1,
                  'daily_limit': k['daily_limit'],
                  'last_used_at': iso(k['last_used_at']),
                  'stats': accounts.apiStats(k['id'] as String),
                },
            ],
          },
      ],
      'note':
          'Listen und Artikel speichert der Server nur Ende-zu-Ende-'
          'verschlüsselt; sie sind hier nicht lesbar enthalten.',
    };
    return data;
  }

  Response _authForm(
    Request request,
    bool register, [
    int status = 200,
    String message = '',
    // Zweiter Faktor gefragt: E-Mail vorausgefüllt, Feld für den Code.
    String? otpFor,
  ]) {
    final action = register ? 'register' : 'login';
    final label = register
        ? 'Registrieren'
        : _hasWeb
        ? 'Serververwaltung'
        : 'Anmelden';
    final intro = _hasWeb && !register
        ? '<p>Anmeldung für die Serververwaltung. Deine Listen, Haushalte '
              'und dein Konto findest du in der '
              '<a href="/app/">App</a>.</p>'
        : '';
    final autocomplete = register ? 'new-password' : 'current-password';
    return _page(status, label, '''
      ${message.isEmpty ? _notice(request) : '<p class="notice error" role="alert">${_html(message)}</p>'}
      <div class="card">
        $intro
        <form method="post" action="/$action" class="stack">
          <label>E-Mail <input name="email" type="email" autocomplete="username" maxlength="254" required${otpFor == null ? '' : ' value="${_html(otpFor)}"'}></label>
          <label>Passwort <input name="password" type="password" autocomplete="$autocomplete"
            ${register ? 'minlength="12"' : ''} maxlength="128" required></label>
          ${otpFor == null ? '' : '<label>Code (Authenticator-App, E-Mail oder Wiederherstellungscode) <input name="otp" autocomplete="one-time-code" maxlength="32" required autofocus></label>'}
          ${register && registrationMode == RegistrationMode.restricted ? '<label>Registrierungscode <input name="code" maxlength="64" autocomplete="off" required></label>' : ''}
          <button>${register ? 'Registrieren' : 'Anmelden'}</button>
        </form>
        ${!register && _hasWeb ? '<p><a href="/app/#forgot">Passwort vergessen?</a></p>' : ''}
        ${register ? '<p class="muted">Das Passwort braucht mindestens 12 Zeichen.</p>' : ''}
      </div>
    ''');
  }

  String _notice(Request request) {
    final query = request.url.queryParameters;
    final ok = _notices[query['ok']];
    if (ok != null) return '<p class="notice" role="status">$ok</p>';
    final error = _errors[query['fehler']];
    return error == null
        ? ''
        : '<p class="notice error" role="alert">$error</p>';
  }

  /// Seite im Rahmen des Servers. [wide]: breiter Rahmen ohne eigene
  /// Überschrift (die Verwaltung setzt sie neben ihr Menü).
  Response _page(
    int status,
    String title,
    String body, {
    Row? account,
    bool wide = false,
  }) {
    final nav = _hasWeb
        ? '<a href="/app/">Zur App</a>'
              '${account?['is_admin'] == 1 ? '<a href="/admin">Verwaltung</a>' : ''}'
              '${account != null ? '<form method="post" action="/logout"><button class="small secondary">Abmelden</button></form>' : ''}'
        : account != null
        ? '<a href="/konto">Mein Konto</a>'
              '${account['is_admin'] == 1 ? '<a href="/admin">Verwaltung</a>' : ''}'
              '<form method="post" action="/logout"><button class="small secondary">Abmelden</button></form>'
        : '<a href="/login">Anmelden</a>'
              '${registrationMode != RegistrationMode.closed ? '<a href="/register">Registrieren</a>' : ''}';
    return Response(
      status,
      headers: {
        'content-type': 'text/html; charset=utf-8',
        'cache-control': 'no-store',
        'content-security-policy':
            "default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'none'; form-action 'self'; base-uri 'none'",
        'x-content-type-options': 'nosniff',
      },
      body:
          '''
<!doctype html>
<html lang="de"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>$title · meinEinkauf</title>
<style>$_style</style></head>
<body${wide ? ' class="wide"' : ''}><header><a class="home" href="${_hasWeb ? '/app/' : '/'}">$_logo</a>
<nav aria-label="Hauptnavigation">$nav</nav></header>
<main>${wide ? '' : '<h1>$title</h1>'}$body</main>
<footer>${_publicLegalDocs.map((d) => '<a href="/${d.slug}">${_html(d.title)}</a>').join(' · ')}</footer></body></html>
''',
    );
  }

  // Webversion

  Future<Response> _app(Request request) async {
    if (request.url.path == 'app') return _redirect('/app/');
    if (request.method != 'GET' && request.method != 'HEAD') {
      return Response(405, headers: {'allow': 'GET, HEAD'});
    }
    var parts = request.url.pathSegments.sublist(1);
    if (parts.isEmpty || parts.last.isEmpty) {
      parts = [...parts.take(parts.length - 1), 'index.html'];
    }
    // Nur einfache Pfadsegmente: kein „..“, keine versteckten Dateien,
    // keine Trenner oder Laufwerksangaben innerhalb eines Segments.
    final unsafe = RegExp(r'[/\\:\x00-\x1f]');
    if (parts.any(
      (p) => p.isEmpty || p.startsWith('.') || unsafe.hasMatch(p),
    )) {
      return _notFound();
    }
    final root = _webRootPath!;
    final file = File([root, ...parts].join(Platform.pathSeparator));
    if (!file.existsSync()) return _notFound();
    final resolved = file.resolveSymbolicLinksSync();
    if (!resolved.startsWith(root + Platform.pathSeparator)) {
      return _notFound();
    }
    final name = parts.last;
    final extension = name.contains('.') ? name.split('.').last : '';
    // Flutter vergibt feste Dateinamen (main.dart.js …) ohne Versionsteil.
    // Darum immer nachfragen lassen: Nach einem Update bekommt der Browser
    // sofort die neue App; unverändert gibt es nur ein kurzes 304.
    final stat = file.statSync();
    final etag =
        '"${stat.modified.millisecondsSinceEpoch.toRadixString(36)}'
        '-${stat.size.toRadixString(36)}"';
    final headers = {
      'cache-control': 'no-cache',
      'etag': etag,
      'content-security-policy': _appCsp,
      'x-content-type-options': 'nosniff',
    };
    final known = request.headers['if-none-match'];
    if (known != null &&
        known.split(',').any((t) => t.trim() == etag || t.trim() == '*')) {
      return Response.notModified(headers: headers);
    }
    return Response(
      200,
      body: request.method == 'HEAD' ? null : file.openRead(),
      headers: {
        ...headers,
        'content-type':
            _contentTypes[extension.toLowerCase()] ??
            'application/octet-stream',
        'content-length': '${stat.size}',
      },
    );
  }

  static Response _notFound() => Response.notFound(
    'Nicht gefunden.',
    headers: {'content-type': 'text/plain; charset=utf-8'},
  );

  // Hilfsfunktionen

  static Future<Map<String, String>?> _formInput(
    Request request, {
    int limit = 8192,
  }) async {
    if (EinkaufServer._mediaType(request) !=
        'application/x-www-form-urlencoded') {
      return null;
    }
    return Uri.splitQueryString(
      await EinkaufServer._body(request, limit: limit),
    );
  }

  static String? _cookieToken(Request request) {
    for (final entry in (request.headers['cookie'] ?? '').split(';')) {
      final cookie = entry.trim();
      if (cookie.startsWith('session=')) return cookie.substring(8);
    }
    return null;
  }

  /// Schutz vor fremden Formularen (CSRF): Der Browser nennt im
  /// `Origin`-Header die Seite, von der das Formular kommt. Erlaubt sind die
  /// Adressen aus [origins] und die Adresse, unter der die Anfrage ankommt
  /// (`Host`, hinter eigenem Proxy `X-Forwarded-Host`). So funktioniert der
  /// Server unter mehreren Namen, etwa Domain und IP im Heimnetz. Per HTTP
  /// gilt die eigene Adresse nur für localhost; HTTP-Adressen im Heimnetz
  /// müssen in [origins] stehen.
  bool _sameOrigin(Request request) {
    final header = request.headers['origin'];
    if (header == null) return false;
    if (origins.any((allowed) => allowed.origin == header)) return true;
    final origin = Uri.tryParse(header);
    if (origin == null ||
        origin.host.isEmpty ||
        !(origin.scheme == 'https' ||
            (origin.scheme == 'http' && _isLoopback(origin.host))) ||
        origin.origin != header) {
      return false;
    }
    final forwarded = _viaTrustedProxy(request)
        ? request.headers['x-forwarded-host']?.split(',').first.trim()
        : null;
    final host = Uri.tryParse(
      '//${forwarded != null && forwarded.isNotEmpty ? forwarded : request.headers['host'] ?? ''}',
    );
    if (host == null || host.host.isEmpty) return false;
    // Ohne Port im Host-Header gilt der Standardport (443 bzw. 80).
    final defaultPort = origin.scheme == 'https' ? 443 : 80;
    return host.host.toLowerCase() == origin.host.toLowerCase() &&
        (host.hasPort ? host.port : defaultPort) == origin.port;
  }

  static bool _isLoopback(String host) =>
      const {'127.0.0.1', 'localhost', '::1'}.contains(host);

  /// Secure-Cookie, wenn das Formular per HTTPS kam.
  String _cookie(Request request, String token, int maxAge) {
    final cookie = Cookie('session', token)
      ..path = '/'
      ..httpOnly = true
      ..sameSite = SameSite.strict
      ..secure = request.headers['origin']?.startsWith('https://') ?? false
      ..maxAge = maxAge;
    return cookie.toString();
  }

  static Response _redirect(String path, {String? cookie}) => Response(
    303,
    headers: {
      'location': path,
      'cache-control': 'no-store',
      if (cookie != null) 'set-cookie': cookie,
    },
  );

  static String _html(String text) => const HtmlEscape().convert(text);

  static String _date(Object? millis, {bool time = false}) {
    if (millis is! int) return '–';
    final d = DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true);
    String two(int value) => value.toString().padLeft(2, '0');
    final day = '${two(d.day)}.${two(d.month)}.${d.year}';
    return time ? '$day, ${two(d.hour)}:${two(d.minute)} UTC' : day;
  }
}
