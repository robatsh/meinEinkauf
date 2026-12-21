part of 'sync_screen.dart';

/// Schritte der Einrichtung. Pro Seite eine Frage, damit auch Menschen
/// ohne Technikerfahrung durchfinden.
enum _Step {
  choose,
  invite,

  /// Einladung auf einem Server, bei dem das Gerät schon angemeldet ist.
  joinKnown,
  server,
  account,
  credentials,
  verify,
  household,
  done,
}

/// Geführte Einrichtung: einladen lassen oder neuen Haushalt anlegen.
///
/// Einladung:  Link → Konto ja/nein → Anmeldedaten → geschafft
///             (schon angemeldet: Link → „Annehmen“ → geschafft)
/// Neu:        Server → Konto ja/nein → Anmeldedaten → Haushalt → geschafft
///
/// Der Server wird geprüft, bevor jemand E-Mail und Passwort eintippt.
class _SetupFlow extends StatefulWidget {
  const _SetupFlow({required this.sync, required this.onFinished, this.invite});

  final SyncService sync;
  final InviteLink? invite;

  /// Die „Geschafft“-Seite wurde verlassen; ab jetzt die Haushaltsansicht.
  final VoidCallback onFinished;

  @override
  State<_SetupFlow> createState() => _SetupFlowState();
}

class _SetupFlowState extends State<_SetupFlow> {
  final _link = TextEditingController();
  final _server = TextEditingController(
    // Webversion: der Server, der sie ausliefert.
    text: kIsWeb ? Uri.base.origin : '',
  );
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _repeat = TextEditingController();
  final _household = TextEditingController();
  final _code = TextEditingController();
  final _verifyCode = TextEditingController();

  /// Was der Server bei Konten anbietet (Registrierung, Passwort vergessen).
  ServerInfo? _info;

  var _step = _Step.choose;
  InviteLink? _invite;
  Uri? _serverUri;
  bool _register = true;
  bool _showPassword = false;
  ServerApi? _api;
  List<Household> _existing = const [];

  /// Wiederherstellungsschlüssel des Kontos (nach der Anmeldung).
  RecoveryInfo? _recovery;

  /// Aus E-Mail und Passwort abgeleitet (nur während der Einrichtung im
  /// Speicher): Anmeldenachweis und Kontoschlüssel.
  AccountSecret? _secret;

  /// Kontoschlüssel beim Server und für welche Haushalte er etwas hat.
  RecoveryInfo? _accountKey;

  /// Haushalte mit dem Passwort geöffnet (statt neu angelegt).
  bool _reopened = false;

  /// Über „Ich habe schon ein Konto“: nur anmelden, ohne die Frage nach
  /// dem Konto; im Browser auch ohne Serveradresse (die Seite kommt vom
  /// Server).
  bool _loginOnly = false;
  String? _householdName;
  bool _busy = false;
  String? _error;
  final _errorKey = GlobalKey();

  /// Die Verbindung, die diese Einrichtung angelegt hat.
  HouseholdSync? _connected;

  /// Das Gerät ist schon mit einem anderen Haushalt verbunden.
  late final bool _adding = widget.sync.households.value.isNotEmpty;

  bool get _viaInvite => _invite != null;

  /// Konten, mit denen das Gerät beim Server der Einladung schon
  /// angemeldet ist (je Konto eine Verbindung). Leer: normal anmelden.
  List<SyncConfig> _knownAccounts = const [];

  @override
  void initState() {
    super.initState();
    final invite = widget.invite;
    if (invite != null) {
      _link.text = '$invite';
      _step = _Step.invite;
      WidgetsBinding.instance.addPostFrameCallback((_) => _useInvite());
    }
  }

  @override
  void dispose() {
    for (final c in [
      _link,
      _server,
      _email,
      _password,
      _repeat,
      _household,
      _code,
      _verifyCode,
    ]) {
      c.dispose();
    }
    _api?.close();
    super.dispose();
  }

  // ------------------------------------------------------------ Ablauf

  void _go(_Step step) => setState(() {
    _step = step;
    _error = null;
  });

  /// Zurück: einen Schritt, nicht gleich den ganzen Bildschirm.
  _Step? get _previous => switch (_step) {
    _Step.choose || _Step.done => null,
    _Step.invite || _Step.server => _Step.choose,
    _Step.joinKnown => _Step.invite,
    _Step.account when _viaInvite && _knownAccounts.isNotEmpty =>
      _Step.joinKnown,
    _Step.account => _viaInvite ? _Step.invite : _Step.server,
    _Step.credentials when _loginOnly => kIsWeb ? _Step.choose : _Step.server,
    _Step.household when _loginOnly => _Step.credentials,
    _Step.credentials || _Step.household => _Step.account,
    _Step.verify => _Step.credentials,
  };

  void _back() {
    final previous = _previous;
    if (previous == null) {
      Navigator.maybePop(context);
      return;
    }
    if (previous == _Step.choose) _invite = null;
    _go(previous);
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on ApiException catch (error) {
      if (mounted) _fail(error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _fail(String message) {
    setState(() => _error = message);
    // Auf kleinen Bildschirmen (Tastatur offen) die Meldung ins Bild holen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _errorKey.currentContext;
      if (target != null && target.mounted) {
        Scrollable.ensureVisible(
          target,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          duration: const Duration(milliseconds: 200),
        );
      }
    });
  }

  Future<void> _check(Uri server) async {
    final api = ServerApi(server);
    try {
      await api.checkServer();
      _info = await api.serverInfo();
    } finally {
      api.close();
    }
  }

  bool get _registrationClosed =>
      _info?.registration == AccountProtocol.registrationClosed;

  /// Registrierungscode nötig: Server lässt nur mit Einladung oder Code zu,
  /// und es gibt keine Einladung.
  bool get _needsCode =>
      !_viaInvite &&
      _info?.registration == AccountProtocol.registrationRestricted;

  // ------------------------------------------------------- Aktionen

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text == null || text.isEmpty) {
      _fail(
        'In der Zwischenablage ist nichts. Bitte den Link zuerst kopieren.',
      );
      return;
    }
    setState(() {
      _link.text = text;
      _error = null;
    });
  }

  Future<void> _scan() async {
    final invite = await _scanInvite(context);
    if (invite == null || !mounted) return;
    setState(() {
      _link.text = '$invite';
      _error = null;
    });
    await _useInvite();
  }

  Future<void> _useInvite() => _run(() async {
    final invite = InviteLink.tryParse(_link.text);
    if (invite == null) {
      _fail(
        'Das ist kein vollständiger Einladungslink. Er sieht etwa so aus: '
        'https://…/join#t=…&k=… – bitte den ganzen Link kopieren.',
      );
      return;
    }
    await _check(invite.server);
    _invite = invite;
    _serverUri = invite.server;
    _knownAccounts = _accountsOn(invite.server);
    _go(_knownAccounts.isEmpty ? _Step.account : _Step.joinKnown);
  });

  /// Je Konto eine bestehende Verbindung zu [server].
  List<SyncConfig> _accountsOn(Uri server) {
    final byEmail = <String, SyncConfig>{};
    for (final h in widget.sync.households.value) {
      final config = h.config.value;
      if (sameServer(config.server, server)) {
        byEmail.putIfAbsent(config.email.toLowerCase(), () => config);
      }
    }
    return byEmail.values.toList();
  }

  /// Einladung mit einer weiteren Sitzung des schon angemeldeten Kontos
  /// annehmen: ohne Passwort, ohne zweiten Faktor. Klappt das nicht (Gerät
  /// abgemeldet, älterer Server), geht es mit E-Mail und Passwort weiter.
  Future<void> _joinAs(SyncConfig known) => _run(() async {
    // Die geprüfte Adresse der Einladung: gleicher Server, einheitlich
    // geschrieben (die gespeicherte kann etwa auf „/“ enden).
    final server = _serverUri!;
    final source = ServerApi(server, token: known.token);
    String token;
    try {
      token = await source.cloneSession();
    } on ApiException {
      _email.text = known.email;
      _chooseAccount(register: false);
      _fail(
        'Die bestehende Anmeldung reicht dafür nicht. Bitte melde dich '
        'einmal mit E-Mail und Passwort an.',
      );
      return;
    } finally {
      source.close();
    }
    _api?.close();
    final api = _api = ServerApi(server, token: token);
    _email.text = known.email;
    try {
      await _afterLogin(api);
    } on ApiException {
      // Einladung abgelaufen o. Ä.: die neue Sitzung nicht liegen lassen.
      if (_connected == null) {
        try {
          await api.logout();
        } on ApiException {
          // Bleibt im Konto unter „Meine Geräte“ sichtbar.
        }
      }
      rethrow;
    }
  });

  Future<void> _useServer() => _run(() async {
    // Heimnetz-Adresse per VPN: dann darf sie ohne Entwicklungsmodus per
    // HTTP angesprochen werden.
    final typed = parseServerAddress(_server.text);
    if (typed != null) await TransportPolicy.refreshVpn(typed.host);
    final uri = parseServerAddress(_server.text);
    if (uri == null) {
      _fail(
        'Bitte die Adresse des Servers eingeben, z. B. '
        'einkauf.familie-mueller.de',
      );
      return;
    }
    if (!_server.text.contains('://') &&
        uri.scheme == 'https' &&
        TransportPolicy.isPrivateIpv4(uri.host) &&
        !TransportPolicy.lanHttp.value) {
      _fail(
        'Das ist eine Adresse im Heimnetz. Läuft der Server mit HTTPS, '
        'bitte https:// davor schreiben; ohne HTTPS unter „Für '
        'Fortgeschrittene“ den Entwicklungsmodus einschalten.',
      );
      return;
    }
    await _check(uri);
    _invite = null;
    _serverUri = uri;
    _go(_loginOnly ? _Step.credentials : _Step.account);
  });

  /// „Ich habe schon ein Konto“: im Browser gleich zur Anmeldung, in der
  /// App erst die Serveradresse.
  Future<void> _startLogin() async {
    _loginOnly = true;
    _register = false;
    _repeat.clear();
    if (!kIsWeb) {
      _go(_Step.server);
      return;
    }
    await _useServer();
  }

  void _startNew() {
    _loginOnly = false;
    _go(_Step.server);
  }

  void _chooseAccount({required bool register}) {
    _register = register;
    _repeat.clear();
    _go(_Step.credentials);
  }

  Future<void> _submitCredentials() => _run(() async {
    final email = _email.text.trim();
    final password = _password.text;
    if (!AccountProtocol.isEmail(email)) {
      _fail('Bitte eine gültige E-Mail-Adresse eingeben.');
      return;
    }
    if (_register) {
      if (password.runes.length < 12) {
        _fail('Das Passwort braucht mindestens 12 Zeichen.');
        return;
      }
      if (password.length > 128) {
        _fail('Das Passwort darf höchstens 128 Zeichen lang sein.');
        return;
      }
      if (password != _repeat.text) {
        _fail('Die beiden Passwörter sind nicht gleich.');
        return;
      }
    } else if (password.isEmpty) {
      _fail('Bitte dein Passwort eingeben.');
      return;
    }
    if (_register && _needsCode && _code.text.trim().isEmpty) {
      _fail('Bitte den Registrierungscode eingeben.');
      return;
    }
    _api?.close();
    final api = _api = ServerApi(_serverUri!);
    // Einmal ableiten (dauert einen Moment): Das Passwort selbst geht
    // nicht an den Server.
    final secret = _secret = await ServerApi.deriveSecret(email, password);
    if (_register) {
      final verify = await api.register(
        email,
        password,
        code: _needsCode ? _code.text.trim() : null,
        invite: _invite?.token,
        secret: secret,
      );
      if (verify) {
        _verifyCode.clear();
        _go(_Step.verify);
        return;
      }
    }
    if (!mounted) return;
    try {
      await _loginWithSecondFactor(context, api, email, password, secret);
    } on ApiException catch (error) {
      if (error.code != AccountProtocol.codeEmailUnverified) rethrow;
      _verifyCode.clear();
      _go(_Step.verify);
      _fail(error.message);
      return;
    }
    await _afterLogin(api);
  });

  /// Bestätigungscode eingeben, dann anmelden und weiter wie gewohnt.
  Future<void> _submitVerification() => _run(() async {
    final code = _verifyCode.text.trim();
    if (code.length != AccountProtocol.codeLength) {
      _fail('Der Code hat ${AccountProtocol.codeLength} Ziffern.');
      return;
    }
    final api = _api ??= ServerApi(_serverUri!);
    final email = _email.text.trim();
    await api.verifyEmail(email, code);
    final secret = _secret ??= await ServerApi.deriveSecret(
      email,
      _password.text,
    );
    if (!mounted) return;
    await _loginWithSecondFactor(context, api, email, _password.text, secret);
    await _afterLogin(api);
  });

  Future<void> _resendVerification() => _run(() async {
    final api = _api ??= ServerApi(_serverUri!);
    await api.resendVerification(_email.text.trim());
    if (mounted) {
      _snack(
        context,
        'Bitte prüfe dein Postfach. Pro Minute wird höchstens ein Code verschickt.',
      );
    }
  });

  Future<void> _forgotPassword() async {
    final password = await openPasswordReset(
      context,
      server: _serverUri!,
      email: _email.text.trim(),
    );
    if (password == null || !mounted) return;
    setState(() {
      _password.text = password;
      _error = null;
    });
    _snack(context, 'Passwort geändert. Du kannst dich jetzt anmelden.');
  }

  Future<void> _afterLogin(ServerApi api) async {
    final invite = _invite;
    if (invite != null) {
      final accepted = await api.acceptInvitation(invite.token);
      final blob = accepted.keyring;
      KeyRing ring;
      try {
        ring = blob == null
            // Ältere Einladung: der Link trägt den Haushaltsschlüssel selbst.
            ? KeyRing.single(invite.key)
            : await KeySeal.openWithSecret(blob, invite.key);
      } on RecordDecryptionException {
        throw const ApiException(
          400,
          'Der Einladungslink ist unvollständig oder beschädigt. Bitte um '
          'einen neuen Link.',
        );
      }
      await _connect(accepted.household, ring, joined: true);
      return;
    }
    _existing = await api.households();
    try {
      _recovery = await api.recoveryInfo();
    } on ApiException {
      _recovery = null; // Ältere Server kennen ihn nicht.
    }
    try {
      _accountKey = await api.recoveryInfo(KeyHolder.account);
    } on ApiException {
      _accountKey = null;
    }
    if (await _openWithPassword(api)) return;
    // Beim ersten Haushalt ein Vorschlag; bei weiteren lieber ein eigener
    // Name, damit man sie auseinanderhalten kann.
    if (_household.text.isEmpty && !_adding) _household.text = 'Unser Haushalt';
    _go(_Step.household);
  }

  Future<void> _createHousehold() => _run(() async {
    final name = _household.text.trim();
    if (name.isEmpty) {
      _fail('Bitte einen Namen für den Haushalt eingeben.');
      return;
    }
    final household = await _api!.createHousehold(name);
    await _connect(household, KeyRing.single(HouseholdKey.generate()));
  });

  Future<void> _connect(
    Household household,
    KeyRing ring, {
    bool joined = false,
  }) async {
    final api = _api!;
    if (widget.sync.household(household.id) != null) {
      // Nicht doppelt verbinden: die neue Anmeldung gleich wieder abmelden.
      try {
        await api.logout();
      } on ApiException {
        // Bleibt im Konto unter „Meine Geräte“ sichtbar.
      }
      _fail(
        'Dieses Gerät ist schon mit „${household.name}“ verbunden. Du '
        'findest den Haushalt unter „Gemeinsam einkaufen“.',
      );
      return;
    }
    _connected = await widget.sync.connect(
      SyncConfig(
        server: api.server,
        token: api.token!,
        email: _email.text.trim(),
        householdId: household.id,
        householdName: household.name,
        ring: ring,
      ),
      joined: joined,
    );
    _password.clear();
    _repeat.clear();
    _householdName = household.name;
    _go(_Step.done);
  }

  Future<void> _inviteNow() => _run(() async {
    final link = await _connected!.createInvite();
    if (!mounted) return;
    await _showInvite(context, link);
    widget.onFinished();
  });

  void _toLists() {
    widget.onFinished();
    Navigator.maybePop(context);
  }

  // ------------------------------------------------------------ Seiten

  @override
  Widget build(BuildContext context) {
    final children = switch (_step) {
      _Step.choose => _chooseStep(context),
      _Step.invite => _inviteStep(context),
      _Step.joinKnown => _joinKnownStep(context),
      _Step.server => _serverStep(context),
      _Step.account => _accountStep(context),
      _Step.credentials => _credentialsStep(context),
      _Step.verify => _verifyStep(context),
      _Step.household => _householdStep(context),
      _Step.done => _doneStep(context),
    };
    return PopScope(
      canPop: _previous == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) _back();
      },
      child: _Frame(
        title: 'Gemeinsam einkaufen',
        pageKey: ValueKey(_step),
        leading: _previous == null
            ? null
            : IconButton(
                tooltip: 'Zurück',
                icon: const Icon(Icons.arrow_back),
                onPressed: _busy ? null : _back,
              ),
        children: [
          ...children,
          if (_error != null) ...[
            const SizedBox(height: 16),
            _Notice(_error!, key: _errorKey),
          ],
        ],
      ),
    );
  }

  int get _total => _loginOnly
      ? (kIsWeb ? 1 : 2)
      : _viaInvite
      ? 3
      : 4;

  TextStyle? _muted(BuildContext context) =>
      Theme.of(context).textTheme.bodyLarge
          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);

  List<Widget> _chooseStep(BuildContext context) {
    final theme = Theme.of(context);
    return [
      const SizedBox(height: 8),
      Icon(Icons.family_restroom, size: 64, color: theme.colorScheme.primary),
      const SizedBox(height: 16),
      Text(
        _adding
            ? 'Weiteren Haushalt verbinden'
            : 'Einkaufslisten mit der Familie teilen',
        style: theme.textTheme.headlineSmall,
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 12),
      Text(
        'Alle sehen dieselben Listen. Was einer abhakt, ist bei allen '
        'abgehakt – auch wenn gerade kein Netz da ist.',
        style: _muted(context),
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 32),
      Text('Wie möchtest du anfangen?', style: theme.textTheme.titleLarge),
      const SizedBox(height: 12),
      _ChoiceCard(
        icon: Icons.login,
        title: 'Ich habe schon ein Konto',
        text: kIsWeb
            ? 'Anmelden – deine Haushalte und Listen sind danach sofort da.'
            : 'Anmelden mit E-Mail und Passwort – deine Haushalte und '
                  'Listen sind danach sofort da.',
        onTap: _busy ? null : _startLogin,
      ),
      _ChoiceCard(
        icon: Icons.mark_email_read_outlined,
        title: 'Ich habe eine Einladung bekommen',
        text:
            'Jemand aus deinem Haushalt hat dir einen Link oder einen '
            'QR-Code geschickt.',
        onTap: () => _go(_Step.invite),
      ),
      _ChoiceCard(
        icon: Icons.add_home_outlined,
        title: 'Ich richte es neu ein',
        text:
            'Du legst einen Haushalt an und lädst danach die anderen ein. '
            'Dafür brauchst du die Adresse eures Servers.',
        onTap: _startNew,
      ),
      const SizedBox(height: 16),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.lock_outline,
            size: 20,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Die Listen werden auf dem Gerät verschlüsselt. Der Server '
              'kann sie nicht lesen.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
      if (!kIsWeb)
        ListenableBuilder(
          listenable: SyncService.developerMode,
          builder: (context, _) => !_showDeveloperOptions
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(top: 24),
                  child: ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    shape: const Border(),
                    collapsedShape: const Border(),
                    title: const Text('Entwickleroptionen'),
                    initiallyExpanded: TransportPolicy.lanHttp.value,
                    children: [_LanHttpSwitch(sync: widget.sync)],
                  ),
                ),
        ),
      // Betreiber finden die Verwaltung auch, bevor ein Haushalt da ist.
      if (kIsWeb && !_adding) ...[
        const SizedBox(height: 24),
        Center(
          child: TextButton.icon(
            onPressed: () => openUrl(Uri.base.resolve('/login')),
            icon: const Icon(Icons.admin_panel_settings_outlined),
            label: const Text('Serververwaltung (für Betreiber)'),
          ),
        ),
      ],
      if (!_adding) ...[
        const SizedBox(height: 8),
        Center(
          child: TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => AboutScreen(sync: widget.sync),
              ),
            ),
            child: const Text('Über meinEinkauf'),
          ),
        ),
      ],
    ];
  }

  List<Widget> _inviteStep(BuildContext context) => [
    _StepHeader(step: 1, of: 3, title: 'Einladung annehmen'),
    Text(
      kIsWeb
          ? 'Den Link hast du per Nachricht bekommen. Halte ihn dort lange '
                'gedrückt, wähle „Kopieren“ und tippe dann hier auf '
                '„Einfügen“.'
          : 'Zeigt dir jemand den QR-Code, scanne ihn. Hast du den Link per '
                'Nachricht bekommen, kopiere ihn dort und tippe auf '
                '„Einfügen“.',
      style: _muted(context),
    ),
    const SizedBox(height: 20),
    if (!kIsWeb) ...[
      FilledButton.tonalIcon(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
        onPressed: _busy ? null : _scan,
        icon: const Icon(Icons.qr_code_scanner),
        label: const Text('QR-Code scannen'),
      ),
      const SizedBox(height: 12),
    ],
    OutlinedButton.icon(
      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(56)),
      onPressed: _busy ? null : _paste,
      icon: const Icon(Icons.content_paste),
      label: const Text('Einfügen'),
    ),
    const SizedBox(height: 12),
    TextField(
      controller: _link,
      minLines: 1,
      maxLines: 4,
      keyboardType: TextInputType.url,
      autocorrect: false,
      decoration: const InputDecoration(
        labelText: 'Einladungslink',
        border: OutlineInputBorder(),
      ),
    ),
    if (kIsWeb) ...[
      const SizedBox(height: 8),
      Text(
        'Du hast nur einen QR-Code? Scanne ihn mit der Kamera-App; der Link '
        'öffnet die Einladung direkt.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ],
    const SizedBox(height: 24),
    _PrimaryButton(
      label: 'Weiter',
      busy: _busy,
      busyLabel: 'Server wird geprüft …',
      onPressed: _useInvite,
    ),
  ];

  List<Widget> _serverStep(BuildContext context) => [
    _StepHeader(step: 1, of: _total, title: 'Wo liegt euer Server?'),
    Text(
      'Eure Listen werden über einen Server abgeglichen. Die Adresse '
      'bekommst du von der Person, die ihn eingerichtet hat.',
      style: _muted(context),
    ),
    const SizedBox(height: 20),
    TextField(
      controller: _server,
      keyboardType: TextInputType.url,
      autocorrect: false,
      textInputAction: TextInputAction.go,
      decoration: const InputDecoration(
        labelText: 'Adresse des Servers',
        hintText: 'z. B. einkauf.familie-mueller.de',
        border: OutlineInputBorder(),
      ),
      onSubmitted: (_) => _useServer(),
    ),
    const SizedBox(height: 24),
    _PrimaryButton(
      label: 'Weiter',
      busy: _busy,
      busyLabel: 'Server wird geprüft …',
      onPressed: _useServer,
    ),
  ];

  /// Webversion auf einem Android-Handy, per Einladungslink geöffnet: Wer
  /// die App hat, soll dort beitreten. Sonst ist nur der Browser verbunden,
  /// und die App bleibt außen vor.
  bool get _offerApp =>
      kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      _viaInvite &&
      widget.invite != null;

  List<Widget> _openInAppHint(BuildContext context) => [
    const SizedBox(height: 16),
    Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Hast du die App meinEinkauf auf diesem Handy?',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              'Dann nimm die Einladung in der App an. Machst du hier weiter, '
              'ist nur dieser Browser mit dem Haushalt verbunden – die App '
              'sieht davon nichts.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: () => openInApp(
                _invite!.toAndroidIntent(
                  package: 'de.meineinkauf.mein_einkauf',
                  fallback: Uri.parse('$_invite'),
                ),
              ),
              icon: const Icon(Icons.open_in_new),
              label: const Text('In der App öffnen'),
            ),
          ],
        ),
      ),
    ),
    const SizedBox(height: 8),
    Text(
      'Keine App? Dann einfach hier im Browser weitermachen.',
      style: Theme.of(context).textTheme.bodySmall,
    ),
  ];

  List<Widget> _joinKnownStep(BuildContext context) {
    final accounts = _knownAccounts;
    final single = accounts.length == 1;
    return [
      _StepHeader(step: 2, of: 2, title: 'Einladung annehmen'),
      _Notice(
        single
            ? 'Du bist bei diesem Server schon als ${accounts.single.email} '
                  'angemeldet. Ein Passwort brauchst du nicht.'
            : 'Du bist bei diesem Server schon angemeldet. Mit welchem Konto '
                  'möchtest du beitreten?',
        success: true,
      ),
      const SizedBox(height: 24),
      if (single)
        _PrimaryButton(
          label: 'Einladung annehmen',
          icon: Icons.check,
          busy: _busy,
          busyLabel: 'Einladung wird angenommen …',
          onPressed: () => _joinAs(accounts.single),
        )
      else
        for (final known in accounts)
          _ChoiceCard(
            icon: Icons.person_outline,
            title: known.email,
            text: 'Mit diesem Konto beitreten.',
            onTap: _busy ? null : () => _joinAs(known),
          ),
      const SizedBox(height: 16),
      TextButton(
        style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        onPressed: _busy ? null : () => _go(_Step.account),
        child: const Text('Mit einem anderen Konto annehmen'),
      ),
    ];
  }

  List<Widget> _accountStep(BuildContext context) => [
    _StepHeader(
      step: 2,
      of: _total,
      title: 'Hast du schon ein Konto auf diesem Server?',
    ),
    _Notice('Server gefunden: ${_serverUri?.authority}', success: true),
    if (_offerApp) ..._openInAppHint(context),
    const SizedBox(height: 20),
    _ChoiceCard(
      icon: Icons.person_add_alt,
      title: 'Nein, ich bin neu',
      text: _registrationClosed
          ? 'Auf diesem Server können gerade keine neuen Konten angelegt '
                'werden. Frag den Betreiber.'
          : _needsCode
          ? 'Du erstellst ein Konto. Dafür brauchst du den '
                'Registrierungscode vom Betreiber des Servers.'
          : 'Du erstellst ein Konto mit deiner E-Mail-Adresse und einem '
                'Passwort.',
      onTap: _registrationClosed ? null : () => _chooseAccount(register: true),
    ),
    _ChoiceCard(
      icon: Icons.login,
      title: 'Ja, ich habe schon ein Konto',
      text:
          'Zum Beispiel, weil du die App schon auf einem anderen Gerät '
          'benutzt.',
      onTap: () => _chooseAccount(register: false),
    ),
  ];

  List<Widget> _credentialsStep(BuildContext context) {
    // Nicht in der Tastatur-Reihenfolge: „Weiter“ springt sonst vom
    // Passwort auf diesen Knopf statt ins nächste Feld.
    final visibility = ExcludeFocus(
      child: IconButton(
        tooltip: _showPassword ? 'Passwort verbergen' : 'Passwort anzeigen',
        icon: Icon(_showPassword ? Icons.visibility_off : Icons.visibility),
        onPressed: () => setState(() => _showPassword = !_showPassword),
      ),
    );
    return [
      _StepHeader(
        step: _loginOnly ? _total : 3,
        of: _total,
        title: _register ? 'Konto erstellen' : 'Anmelden',
      ),
      if (_register)
        Text(
          'Merke dir E-Mail und Passwort gut – du brauchst sie, wenn du '
          'ein weiteres Gerät verbindest.',
          style: _muted(context),
        ),
      const SizedBox(height: 20),
      AutofillGroup(
        child: Column(
          children: [
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.email],
              decoration: const InputDecoration(
                labelText: 'E-Mail-Adresse',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _password,
              obscureText: !_showPassword,
              textInputAction: _register
                  ? TextInputAction.next
                  : TextInputAction.done,
              autofillHints: [
                _register ? AutofillHints.newPassword : AutofillHints.password,
              ],
              decoration: InputDecoration(
                labelText: 'Passwort',
                helperText: _register
                    ? 'Mindestens 12 Zeichen. Tipp: Ein kurzer Satz lässt '
                          'sich gut merken.'
                    : null,
                helperMaxLines: 2,
                border: const OutlineInputBorder(),
                suffixIcon: visibility,
              ),
              onSubmitted: _register ? null : (_) => _submitCredentials(),
            ),
            if (_register) ...[
              const SizedBox(height: 16),
              TextField(
                controller: _repeat,
                obscureText: !_showPassword,
                textInputAction: _needsCode
                    ? TextInputAction.next
                    : TextInputAction.done,
                decoration: const InputDecoration(
                  labelText: 'Passwort wiederholen',
                  border: OutlineInputBorder(),
                ),
                onSubmitted: _needsCode ? null : (_) => _submitCredentials(),
              ),
              if (_needsCode) ...[
                const SizedBox(height: 16),
                TextField(
                  controller: _code,
                  autocorrect: false,
                  textInputAction: TextInputAction.done,
                  decoration: const InputDecoration(
                    labelText: 'Registrierungscode',
                    helperText:
                        'Bekommst du vom Betreiber des Servers. Mit einem '
                        'Einladungslink brauchst du ihn nicht.',
                    helperMaxLines: 2,
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _submitCredentials(),
                ),
              ],
            ],
          ],
        ),
      ),
      const SizedBox(height: 24),
      _PrimaryButton(
        label: _register ? 'Konto erstellen' : 'Anmelden',
        busy: _busy,
        busyLabel: 'Einen Moment …',
        onPressed: _submitCredentials,
      ),
      if (!_register && (_info?.passwordReset ?? false))
        Center(
          child: TextButton(
            onPressed: _busy ? null : _forgotPassword,
            child: const Text('Passwort vergessen?'),
          ),
        ),
      if (_register)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            'Mit dem Konto speichert der Server deine E-Mail-Adresse. Was '
            'er sonst speichert, steht in seiner Datenschutzerklärung.',
            style: _muted(context),
            textAlign: TextAlign.center,
          ),
        ),
      // Rechtstexte des Servers, bevor jemand Daten an ihn schickt.
      Center(
        child: TextButton(
          onPressed: () => openUrl(_serverUri!.resolve('/rechtliches')),
          child: const Text('Datenschutz und Impressum des Servers'),
        ),
      ),
      if (_register || !_registrationClosed)
        Center(
          child: TextButton(
            onPressed: _busy
                ? null
                : () => _chooseAccount(register: !_register),
            child: Text(
              _register
                  ? 'Ich habe doch schon ein Konto'
                  : 'Ich habe noch kein Konto',
            ),
          ),
        ),
    ];
  }

  List<Widget> _verifyStep(BuildContext context) => [
    _StepHeader(step: 3, of: _total, title: 'E-Mail-Adresse bestätigen'),
    Text(
      'Wir haben dir einen Code an ${_email.text.trim()} geschickt. Gib ihn '
      'hier ein. Schau auch im Spam-Ordner nach.',
      style: _muted(context),
    ),
    const SizedBox(height: 20),
    TextField(
      controller: _verifyCode,
      keyboardType: TextInputType.number,
      autofillHints: const [AutofillHints.oneTimeCode],
      maxLength: AccountProtocol.codeLength,
      textInputAction: TextInputAction.done,
      style: Theme.of(context).textTheme.headlineSmall,
      decoration: const InputDecoration(
        labelText: 'Code aus der E-Mail',
        border: OutlineInputBorder(),
        counterText: '',
      ),
      onSubmitted: (_) => _submitVerification(),
    ),
    const SizedBox(height: 24),
    _PrimaryButton(
      label: 'Bestätigen',
      busy: _busy,
      busyLabel: 'Einen Moment …',
      onPressed: _submitVerification,
    ),
    const SizedBox(height: 8),
    Center(
      child: TextButton(
        onPressed: _busy ? null : _resendVerification,
        child: const Text('Code noch einmal schicken'),
      ),
    ),
  ];

  List<Widget> _householdStep(BuildContext context) => [
    _StepHeader(step: 4, of: 4, title: 'Wie soll euer Haushalt heißen?'),
    Text(
      'Zum Beispiel „Familie Müller“ oder „WG Sonnenstraße“. Alle, die du '
      'einlädst, sehen diesen Namen.',
      style: _muted(context),
    ),
    const SizedBox(height: 20),
    TextField(
      controller: _household,
      textCapitalization: TextCapitalization.sentences,
      textInputAction: TextInputAction.done,
      decoration: const InputDecoration(
        labelText: 'Name des Haushalts',
        border: OutlineInputBorder(),
      ),
      onSubmitted: (_) => _createHousehold(),
    ),
    const SizedBox(height: 12),
    Text(
      _adding
          ? 'Neue Listen kannst du danach diesem Haushalt zuordnen.'
          : 'Die Listen, die schon auf diesem Gerät sind, kommen mit in den '
                'Haushalt.',
      style: Theme.of(context).textTheme.bodyMedium,
    ),
    for (final h in _restorable) ...[
      const SizedBox(height: 16),
      _ChoiceCard(
        icon: Icons.key_outlined,
        title: '„${h.name}“ wiederherstellen',
        text:
            'Mit deinem Wiederherstellungsschlüssel. Danach sind die Listen '
            'wieder da.',
        onTap: _busy ? null : () => _restore(h),
      ),
    ],
    if (_otherExisting.length > _restorable.length) ...[
      const SizedBox(height: 16),
      _Notice(
        '${_accountKey?.publicKey == null ? '' : 'Noch hat keines deiner '
                  'Geräte den Schlüssel für deine Anmeldung hinterlegt. Öffne '
                  'meinEinkauf kurz auf einem Gerät, das schon verbunden ist, '
                  'und tippe dann hier auf „Erneut prüfen“. '}'
        'Dein Konto gehört schon zum Haushalt '
        '${_otherExisting.map((h) => '„${h.name}“').join(', ')}. Willst du '
        'stattdessen dort mitmachen, brauchst du eine Einladung für dieses '
        'Gerät – die kannst du dir selbst schicken: Öffne den Haushalt auf '
        'einem Gerät, das schon verbunden ist, und tippe auf „Jemanden '
        'einladen“. '
        '${kIsWeb ? '' : 'Bist du mit der Webversion beigetreten, geht das '
                  'auch dort im Browser; den Link kopierst du dann hier unter '
                  '„Ich habe eine Einladung bekommen“ hinein. '}'
        'Sonst kann dich jedes andere Mitglied neu einladen.',
      ),
      if (_accountKey?.publicKey != null)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _busy ? null : () => _run(() => _afterLogin(_api!)),
            icon: const Icon(Icons.refresh),
            label: const Text('Erneut prüfen'),
          ),
        ),
      if (!kIsWeb) ...[
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => openUrl(_webVersion),
            icon: const Icon(Icons.open_in_browser),
            label: const Text('Webversion öffnen'),
          ),
        ),
      ],
    ],
    const SizedBox(height: 24),
    _PrimaryButton(
      label: 'Haushalt anlegen',
      busy: _busy,
      busyLabel: 'Haushalt wird angelegt …',
      onPressed: _createHousehold,
    ),
  ];

  /// Webversion auf diesem Server; mit eingestellter Adresse der App
  /// dieselbe, unter der man im Browser vermutlich beigetreten ist.
  Uri get _webVersion {
    final public = _info?.publicUrl;
    final server = public != null && ['', '/'].contains(_serverUri!.path)
        ? public
        : _serverUri!;
    return Uri.parse('${'$server'.replaceAll(RegExp(r'/+$'), '')}/app/');
  }

  /// Haushalte, die sich mit dem Wiederherstellungsschlüssel öffnen lassen.
  List<Household> get _restorable => [
    for (final h in _otherExisting)
      if (_recovery?.households.contains(h.id) ?? false) h,
  ];

  /// Anmelden genügt: Haushalte, deren Schlüsselbund ein verbundenes Gerät
  /// für den Kontoschlüssel hinterlegt hat, gleich verbinden – den ersten
  /// mit dieser Sitzung, weitere mit zusätzlichen Sitzungen dieses Geräts.
  Future<bool> _openWithPassword(ServerApi api) async {
    final secret = _secret;
    final info = _accountKey;
    if (secret == null ||
        info == null ||
        info.publicKey != secret.keyPair.publicKey) {
      return false;
    }
    final opened = <(Household, KeyRing)>[];
    for (final h in _otherExisting) {
      if (!info.households.contains(h.id)) continue;
      final ring = await _openStored(h, secret.keyPair, KeyHolder.account);
      if (ring != null) opened.add((h, ring));
    }
    if (opened.isEmpty) return false;
    for (final (household, ring) in opened.skip(1)) {
      await widget.sync.connect(
        SyncConfig(
          server: api.server,
          token: await api.cloneSession(),
          email: _email.text.trim(),
          householdId: household.id,
          householdName: household.name,
          ring: ring,
        ),
        joined: true,
      );
    }
    _reopened = true;
    await _connect(opened.first.$1, opened.first.$2, joined: true);
    _householdName = opened.map((o) => o.$1.name).join('“, „');
    return true;
  }

  /// Hinterlegter Schlüsselbund samt späteren Umschlägen; `null`, wenn
  /// nichts da ist oder er sich nicht öffnen lässt.
  Future<KeyRing?> _openStored(
    Household household,
    DeviceKeyPair pair,
    KeyHolder holder,
  ) async {
    final stored = await _api!.householdRecovery(household.id, holder);
    final sealed = stored.ring;
    if (sealed == null) return null;
    KeyRing ring;
    try {
      ring = await KeySeal.openForDevice(sealed.data, pair);
    } on RecordDecryptionException {
      return null;
    }
    for (final envelope in stored.envelopes) {
      try {
        ring = ring.merge(await KeySeal.openForDevice(envelope.data, pair));
      } on RecordDecryptionException {
        // Umschlag für einen früheren Schlüssel: überspringen.
      }
    }
    return ring;
  }

  /// Verbindet einen bestehenden Haushalt mit dem Wiederherstellungsschlüssel.
  Future<void> _restore(Household household) async {
    final code = await _askRecoveryCode(context, household.name);
    if (code == null || !mounted) return;
    await _run(() async {
      final pair = await code.keyPair();
      if (pair.publicKey != _recovery?.publicKey) {
        _fail(
          'Dieser Wiederherstellungsschlüssel passt nicht zu deinem Konto. '
          'Prüfe die Eingabe – oder es gibt inzwischen einen neueren.',
        );
        return;
      }
      final ring = await _openStored(household, pair, KeyHolder.recovery);
      if (ring == null) {
        _fail(
          'Für diesen Haushalt ist nichts hinterlegt, oder es lässt sich '
          'nicht öffnen.',
        );
        return;
      }
      await _connect(household, ring, joined: true);
    });
  }

  /// Haushalte des Kontos, mit denen dieses Gerät noch nicht verbunden ist.
  List<Household> get _otherExisting => [
    for (final h in _existing)
      if (widget.sync.household(h.id) == null) h,
  ];

  List<Widget> _doneStep(BuildContext context) {
    final theme = Theme.of(context);
    final name = _householdName ?? '';
    return [
      const SizedBox(height: 24),
      Icon(
        Icons.check_circle_outline,
        size: 96,
        color: theme.colorScheme.primary,
      ),
      const SizedBox(height: 16),
      Text(
        'Geschafft!',
        style: theme.textTheme.headlineMedium,
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 12),
      Text(
        _reopened
            ? 'Angemeldet – „$name“ ist da. Die Listen erscheinen gleich.'
            : _viaInvite
            ? 'Du bist jetzt im Haushalt „$name“. Eure gemeinsamen Listen '
                  'erscheinen gleich. Deine bisherigen Listen bleiben nur '
                  'auf diesem Gerät – teilen kannst du sie im Menü der '
                  'Liste mit „Verschieben …“.'
            : 'Euer Haushalt „$name“ ist bereit. Jetzt fehlen nur noch die '
                  'anderen: Lade sie ein – mit einem Link oder einem QR-Code.',
        style: _muted(context),
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 32),
      if (_viaInvite || _reopened)
        _PrimaryButton(label: 'Zu meinen Listen', onPressed: _toLists)
      else ...[
        _PrimaryButton(
          label: 'Jetzt jemanden einladen',
          icon: Icons.person_add_alt,
          busy: _busy,
          onPressed: _inviteNow,
        ),
        const SizedBox(height: 8),
        Center(
          child: TextButton(
            onPressed: _busy ? null : widget.onFinished,
            child: const Text('Später'),
          ),
        ),
      ],
      if (!_viaInvite && _connected != null) ...[
        const SizedBox(height: 24),
        Card.outlined(
          margin: EdgeInsets.zero,
          child: ListTile(
            contentPadding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
            leading: const Icon(Icons.key_outlined),
            title: const Text('Wiederherstellungsschlüssel anlegen'),
            subtitle: const Text(
              'Empfohlen, wenn du allein bist: Gehen alle deine Geräte '
              'verloren, holst du die Listen damit zurück.',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => _RecoveryPage(connections: [_connected!]),
              ),
            ),
          ),
        ),
      ],
    ];
  }
}
