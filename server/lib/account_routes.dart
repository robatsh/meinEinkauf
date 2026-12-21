part of 'server.dart';

/// Registrierung, E-Mail-Bestätigung und Passwort vergessen – ohne
/// Anmeldung erreichbar, alles hinter dem Limit pro Client-IP.
extension _AccountRoutes on EinkaufServer {
  /// Registrierungsmodus: Einstellung aus `/admin`, sonst
  /// `EINKAUF_REGISTRATION`.
  RegistrationMode get registrationMode =>
      RegistrationMode.parse(accounts.setting('registration')) ??
      (registrationOpen ? RegistrationMode.open : RegistrationMode.closed);

  /// Zugang zum Mailserver oder `null`, solange er nicht eingerichtet ist.
  SmtpSettings? get smtpSettings {
    final host = accounts.setting('smtp_host');
    final from = accounts.setting('smtp_from');
    if (host == null || host.isEmpty || from == null || from.isEmpty) {
      return null;
    }
    final security = SmtpSecurity.parse(accounts.setting('smtp_security'));
    return SmtpSettings(
      host: host,
      port:
          int.tryParse(accounts.setting('smtp_port') ?? '') ??
          (security == SmtpSecurity.ssl ? 465 : 587),
      security: security,
      from: from,
      username: accounts.setting('smtp_user'),
      password: accounts.setting('smtp_password'),
    );
  }

  /// Adresse der App für Links (E-Mails, Einladungen): Einstellung aus
  /// `/admin`, sonst die erste HTTPS-Adresse mit Namen aus
  /// `EINKAUF_ORIGIN`. Nie eine IP-Adresse (die gilt meist nur im
  /// Heimnetz) und nie der Host-Header der Anfrage – den könnte ein
  /// Angreifer setzen und den Reset-Link umlenken. `null`: E-Mails kommen
  /// ohne Link aus.
  Uri? get publicUrl {
    final configured = Uri.tryParse(accounts.setting('public_url') ?? '');
    if (configured != null && configured.hasAuthority) return configured;
    return origins
        .where((o) => o.scheme == 'https' && !_isIpAddress(o.host))
        .firstOrNull;
  }

  static bool _isIpAddress(String host) =>
      InternetAddress.tryParse(host.replaceAll(RegExp(r'^\[|\]$'), '')) != null;

  /// Die zur Registrierung verwendete Einladung wird beim Anlegen des
  /// Kontos reserviert. Ein gültiger Registrierungscode genügt auch allein.
  ({String? invitation, _AuthResult? error}) _registrationGate(
    Map<String, Object?> input,
  ) {
    const allow = (invitation: null, error: null);
    switch (registrationMode) {
      case RegistrationMode.open:
        return allow;
      case RegistrationMode.closed:
        return (
          invitation: null,
          error: EinkaufServer._fail(
            403,
            'Auf diesem Server ist die Registrierung geschlossen.',
            AccountProtocol.codeRegistrationClosed,
          ),
        );
      case RegistrationMode.restricted:
        final invite = input['invite'];
        if (invite is String && accounts.invitationValid(invite)) {
          return (invitation: invite, error: null);
        }
        final code = input['code'];
        final expected = accounts.setting('registration_code') ?? '';
        if (code is String && code.isNotEmpty && expected.isNotEmpty) {
          if (_sameSecret(code.trim(), expected)) return allow;
          return (
            invitation: null,
            error: EinkaufServer._fail(
              403,
              'Der Registrierungscode stimmt nicht.',
              AccountProtocol.codeRegistrationRestricted,
            ),
          );
        }
        return (
          invitation: null,
          error: EinkaufServer._fail(
            403,
            'Für die Registrierung auf diesem Server brauchst du eine '
            'Einladung oder den Registrierungscode des Betreibers.',
            AccountProtocol.codeRegistrationRestricted,
          ),
        );
    }
  }

  static bool _sameSecret(String a, String b) {
    var difference = a.length ^ b.length;
    for (var i = 0; i < a.length && i < b.length; i++) {
      difference |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return difference == 0;
  }

  /// Bestätigungscode an das neue Konto, Hinweis an die Betreiber.
  void _afterRegistration(String email, bool verify) {
    if (verify) _sendVerification(email);
    if (accounts.flag('notify_admin')) {
      for (final admin in accounts.adminEmails()) {
        _sendInBackground(
          Mail(
            to: admin,
            subject: 'meinEinkauf: neues Konto $email',
            text:
                'Auf deinem meinEinkauf-Server hat sich gerade ein neues '
                'Konto registriert:\n\n  $email\n\n'
                '${switch (publicUrl) {
                  final url? => 'Konten verwalten: ${url.resolve('/admin')}\n',
                  null => '',
                }}',
          ),
        );
      }
    }
  }

  /// Hinweis an den Kontoinhaber, wenn falsche Passwörter eine Sperre
  /// ausgelöst haben (abschaltbar unter `/admin/sicherheit`).
  void _lockNotice(String email) {
    if (accounts.flag('lock_notify_off')) return;
    final account = accounts.accountByEmail(email);
    if (account == null) return;
    final minutes = accounts.lockPolicy.duration.inMinutes;
    _sendInBackground(
      Mail(
        to: account['email'] as String,
        subject: 'meinEinkauf: viele falsche Anmeldeversuche',
        text:
            'Hallo,\n\nbei deinem meinEinkauf-Konto wurde mehrmals ein '
            'falsches Passwort eingegeben. Neue Anmeldungen von dort sind '
            'deshalb für $minutes Minuten gesperrt. Deine angemeldeten '
            'Geräte sind nicht betroffen.\n\n'
            'Warst du das selbst, musst du nichts tun – oder du setzt in der '
            'App mit „Passwort vergessen“ ein neues Passwort, dann ist die '
            'Sperre sofort aufgehoben.\n\n'
            'Warst du das nicht, versucht vermutlich jemand, dein Passwort '
            'zu erraten. Ein langes, nur hier genutztes Passwort schützt '
            'dich zuverlässig.\n',
      ),
    );
  }

  /// Hinweis an den Kontoinhaber bei jeder neuen Anmeldung (abschaltbar
  /// unter `/admin/sicherheit`).
  void _newDeviceNotice(String email, String device) {
    if (accounts.flag('login_notify_off')) return;
    final account = accounts.accountByEmail(email);
    if (account == null) return;
    _sendInBackground(
      Mail(
        to: account['email'] as String,
        subject: 'meinEinkauf: neue Anmeldung',
        text:
            'Hallo,\n\ndein meinEinkauf-Konto wurde gerade auf einem Gerät '
            'angemeldet:\n\n    $device\n\n'
            'Warst du das selbst, musst du nichts tun.\n\n'
            'Warst du das nicht, ändere sofort dein Passwort (in der App '
            'unter Konto oder mit „Passwort vergessen“). Dabei werden alle '
            'Geräte abgemeldet.\n',
      ),
    );
  }

  /// Anmeldecode per E-Mail (zweiter Faktor).
  void _sendLoginCode(String email, String code) => _sendInBackground(
    Mail(
      to: email,
      subject: 'Dein Anmeldecode für meinEinkauf: $code',
      text:
          'Hallo,\n\nmit diesem Code schließt du die Anmeldung bei '
          'meinEinkauf ab:\n\n    $code\n\n'
          'Der Code gilt ${TwoFactor.loginCodeLifetime.inMinutes} Minuten.\n\n'
          'Hast du dich nicht gerade angemeldet? Dann kennt jemand dein '
          'Passwort: Ändere es bitte sofort.\n',
    ),
  );

  /// Hinweis, wenn sich die Zwei-Faktor-Anmeldung ändert.
  void _twoFactorNotice(String email, String what) => _sendInBackground(
    Mail(
      to: email,
      subject: 'meinEinkauf: Zwei-Faktor-Anmeldung $what',
      text:
          'Hallo,\n\ndie Zwei-Faktor-Anmeldung deines meinEinkauf-Kontos '
          'wurde gerade $what.\n\n'
          'Warst du das nicht, ändere sofort dein Passwort und prüfe die '
          'Einstellung in der App unter Konto.\n',
    ),
  );

  void _sendVerification(String email) {
    final account = accounts.accountByEmail(email);
    if (account == null || account['email_verified_at'] != null) return;
    final issued = accounts.issueCode(
      account['id'] as String,
      CodePurpose.verify,
    );
    if (issued == null) return;
    _sendInBackground(
      Mail(
        to: email,
        subject: 'Dein Bestätigungscode für meinEinkauf: ${issued.code}',
        text:
            'Hallo,\n\nmit diesem Code bestätigst du deine E-Mail-Adresse '
            'in meinEinkauf:\n\n    ${issued.code}\n\n'
            'Der Code gilt ${AccountRecovery.codeLifetime.inMinutes} Minuten. '
            'Wenn du dich nicht registriert hast, ignoriere diese E-Mail.\n',
      ),
    );
  }

  void _sendInBackground(Mail mail) {
    final settings = smtpSettings;
    if (settings == null) return;
    unawaited(
      mailer.send(settings, mail).catchError((Object error) {
        stderr.writeln('E-Mail-Versand fehlgeschlagen (${error.runtimeType}).');
      }),
    );
  }

  Future<Response> _accountRoute(Request request, List<String> route) async {
    final method = request.method;
    if (method == 'GET' && route.length == 1 && route.first == 'server-info') {
      return EinkaufServer._json(200, {
        'registration': switch (registrationMode) {
          RegistrationMode.open => AccountProtocol.registrationOpen,
          RegistrationMode.restricted => AccountProtocol.registrationRestricted,
          RegistrationMode.closed => AccountProtocol.registrationClosed,
        },
        'password_reset': smtpSettings != null,
        'email_verification':
            accounts.flag('verify_email') && smtpSettings != null,
        // Für Einladungslinks: dieselbe Adresse wie in den E-Mails.
        'public_url': ?publicUrl?.origin,
      });
    }
    if (method != 'POST') {
      return EinkaufServer._error(404, 'Unbekannter Endpunkt.');
    }
    final input = await EinkaufServer._jsonInput(request);
    final address = input['email'];
    final email = address is String ? Accounts.normalizeEmail(address) : '';
    if (!_limiter.allow(_clientIp(request))) return EinkaufServer._tooMany();
    if ((route.first == 'email' ||
            route.last == 'forgot' ||
            (route.last == 'reset' && input['token'] == null)) &&
        !AccountProtocol.isEmail(email)) {
      return EinkaufServer._error(400, 'Ungültige E-Mail-Adresse.');
    }
    switch (route) {
      case ['email', 'verify']:
        final code = input['code'];
        if (code is! String || code.length > 16) {
          return EinkaufServer._error(400, 'Bitte den Code eingeben.');
        }
        return _codeResponse(accounts.verifyEmail(email, code.trim()));
      case ['email', 'resend']:
        if (smtpSettings == null) return _mailUnavailable();
        // Auch während der Versandsperre keine Auskunft über das Konto.
        _sendVerification(email);
        return Response(204);
      case ['password', 'forgot']:
        if (smtpSettings == null) return _mailUnavailable();
        final account = accounts.accountByEmail(email);
        // Immer dieselbe Antwort: verrät nicht, ob es das Konto gibt.
        if (account == null) return Response(204);
        final issued = accounts.issueCode(
          account['id'] as String,
          CodePurpose.reset,
        );
        if (issued == null) return Response(204);
        final base = publicUrl;
        final link = base == null || !_hasWeb
            ? null
            : base.resolve('/app/#reset=${issued.token}');
        _sendInBackground(
          Mail(
            to: account['email'] as String,
            subject: 'Neues Passwort für meinEinkauf',
            text:
                'Hallo,\n\njemand möchte das Passwort für dein '
                'meinEinkauf-Konto zurücksetzen. Gib dazu in der App diesen '
                'Code ein:\n\n    ${issued.code}\n\n'
                '${link == null ? '' : 'Oder öffne diesen Link:\n\n    $link\n\n'}'
                'Code und Link gelten '
                '${AccountRecovery.codeLifetime.inMinutes} Minuten. Danach '
                'musst du dich auf allen Geräten neu anmelden.\n\n'
                'Warst du das nicht? Dann ignoriere diese E-Mail; dein '
                'Passwort bleibt unverändert.\n',
          ),
        );
        return Response(204);
      case ['password', 'reset', 'email']:
        // Die App leitet das neue Passwort mit der Adresse ab; ein Link aus
        // der E-Mail trägt sie nicht selbst.
        final token = input['token'];
        final found = token is String ? accounts.resetEmail(token) : null;
        if (found == null) {
          return EinkaufServer._error(
            400,
            'Der Link ist ungültig oder abgelaufen.',
            code: AccountProtocol.codeInvalidCode,
          );
        }
        return EinkaufServer._json(200, {'email': found});
      case ['password', 'reset']:
        final secret = EinkaufServer._secret(input, register: true);
        final code = input['code'];
        final token = input['token'];
        if (secret == null) {
          return EinkaufServer._error(
            400,
            'Das neue Passwort braucht 12 bis 128 Zeichen.',
          );
        }
        if (token != null &&
            (token is! String || token.isEmpty || token.length > 128)) {
          return EinkaufServer._error(400, 'Ungültiger Link.');
        }
        if (token == null &&
            (code is! String || code.length > 16 || email.isEmpty)) {
          return EinkaufServer._error(400, 'Bitte den Code eingeben.');
        }
        if (!await _hashing.acquire()) return EinkaufServer._tooMany();
        try {
          return _codeResponse(
            await accounts.resetPassword(
              email: email,
              code: code is String ? code.trim() : null,
              token: token is String ? token : null,
              secret: secret,
              otp: switch (input[AccountProtocol.fieldOtp]) {
                final String otp when otp.length <= 32 => otp,
                _ => null,
              },
            ),
          );
        } finally {
          _hashing.release();
        }
    }
    return EinkaufServer._error(404, 'Unbekannter Endpunkt.');
  }

  static Response _codeResponse(CodeStatus status) => switch (status) {
    CodeStatus.ok => Response(204),
    CodeStatus.invalid => EinkaufServer._error(
      400,
      'Der Code stimmt nicht.',
      code: AccountProtocol.codeInvalidCode,
    ),
    CodeStatus.expired => EinkaufServer._error(
      400,
      'Der Code ist abgelaufen. Lass dir einen neuen schicken.',
      code: AccountProtocol.codeExpiredCode,
    ),
    CodeStatus.secondFactor => EinkaufServer._error(
      401,
      'Gib zusätzlich den Code aus deiner Authenticator-App ein (oder einen '
      'Wiederherstellungscode).',
      code: AccountProtocol.codeSecondFactorTotp,
    ),
    CodeStatus.secondFactorInvalid => EinkaufServer._error(
      401,
      'Der Code aus der Authenticator-App stimmt nicht.',
      code: AccountProtocol.codeSecondFactorInvalid,
    ),
  };

  static Response _mailUnavailable() => EinkaufServer._error(
    503,
    'Dieser Server verschickt keine E-Mails. Wende dich an den Betreiber.',
    code: AccountProtocol.codeMailUnavailable,
  );
}
