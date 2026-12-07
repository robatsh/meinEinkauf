part of 'sync_screen.dart';

typedef _TwoFactorState = ({
  String? method,
  int backupCodes,
  bool emailAvailable,
});

/// Optionale Zwei-Faktor-Anmeldung: Authenticator-App oder Code per
/// E-Mail, dazu Wiederherstellungscodes. Gilt für neue Anmeldungen;
/// angemeldete Geräte laufen weiter.
class _TwoFactorPage extends StatefulWidget {
  const _TwoFactorPage({required this.sync, required this.email});

  final HouseholdSync sync;
  final String email;

  @override
  State<_TwoFactorPage> createState() => _TwoFactorPageState();
}

class _TwoFactorPageState extends State<_TwoFactorPage> {
  late Future<_TwoFactorState>? _state = widget.sync.api?.twoFactor();

  /// Authenticator-App wird gerade eingerichtet.
  ({String secret, String uri})? _pending;
  final _code = TextEditingController();

  /// Frisch erzeugte Wiederherstellungscodes, einmal zum Aufschreiben.
  List<String>? _backup;
  String? _error;
  bool _busy = false;

  ServerApi? get _api => widget.sync.api;

  void _reload() => setState(() => _state = _api?.twoFactor());

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<String?> _password(String title, String confirm) async {
    final values = await _askPasswords(
      context,
      title: title,
      message: 'Passwort für ${widget.email}',
      labels: const ['Passwort'],
      confirmLabel: confirm,
    );
    return values?.single;
  }

  Future<void> _run(Future<void> Function(ServerApi api) action) async {
    final api = _api;
    if (api == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action(api);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _startTotp() async {
    final password = await _password('Authenticator-App einrichten', 'Weiter');
    if (password == null) return;
    await _run((api) async {
      final pending = await api.startTotp(widget.email, password);
      _code.clear();
      setState(() => _pending = pending);
    });
  }

  Future<void> _confirmTotp() => _run((api) async {
    final code = _code.text.replaceAll(RegExp(r'\s'), '');
    if (code.length != 6) {
      setState(() => _error = 'Der Code hat 6 Ziffern.');
      return;
    }
    final codes = await api.confirmTotp(code);
    setState(() {
      _pending = null;
      _backup = codes;
    });
  });

  Future<void> _enableEmail() async {
    final password = await _password('Code per E-Mail einschalten', 'Weiter');
    if (password == null) return;
    await _run((api) async {
      final codes = await api.enableEmailTwoFactor(widget.email, password);
      setState(() => _backup = codes);
    });
  }

  Future<void> _renew() async {
    final password = await _password(
      'Neue Wiederherstellungscodes',
      'Erzeugen',
    );
    if (password == null) return;
    await _run((api) async {
      final codes = await api.renewBackupCodes(widget.email, password);
      setState(() => _backup = codes);
    });
  }

  Future<void> _disable() async {
    final password = await _password(
      'Zwei-Faktor-Anmeldung ausschalten?',
      'Ausschalten',
    );
    if (password == null) return;
    await _run((api) async {
      await api.disableTwoFactor(widget.email, password);
      if (mounted) _snack(context, 'Zwei-Faktor-Anmeldung ausgeschaltet.');
      _reload();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final backup = _backup;
    final pending = _pending;
    return _Frame(
      title: 'Zwei-Faktor-Anmeldung',
      children: [
        if (_error != null) ...[_Notice(_error!), const SizedBox(height: 16)],
        if (backup != null)
          ..._backupCodes(context, backup)
        else if (pending != null)
          ..._totpSetup(context, pending, muted)
        else
          _Loaded<_TwoFactorState>(
            future: _state,
            error: 'Der Stand konnte nicht geladen werden.',
            onRetry: _reload,
            builder: (state) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: state.method == null
                  ? _off(state, muted)
                  : _on(state, muted),
            ),
          ),
      ],
    );
  }

  List<Widget> _off(_TwoFactorState state, TextStyle? muted) => [
    Text(
      'Mit der Zwei-Faktor-Anmeldung reicht dein Passwort allein nicht mehr, '
      'um dich auf einem neuen Gerät anzumelden. Geräte, auf denen du schon '
      'angemeldet bist, laufen einfach weiter.',
      style: muted,
    ),
    const SizedBox(height: 16),
    _ChoiceCard(
      icon: Icons.phonelink_lock,
      title: 'Authenticator-App (empfohlen)',
      text:
          'Ein Code aus einer App wie Aegis, 2FAS, Google Authenticator '
          'oder Bitwarden.',
      onTap: _busy ? null : _startTotp,
    ),
    if (state.emailAvailable)
      _ChoiceCard(
        icon: Icons.mark_email_unread_outlined,
        title: 'Code per E-Mail',
        text:
            'Bei jeder neuen Anmeldung kommt ein Code an ${widget.email}. '
            'Einfacher, aber nur so sicher wie dein Postfach.',
        onTap: _busy ? null : _enableEmail,
      ),
  ];

  List<Widget> _on(_TwoFactorState state, TextStyle? muted) => [
    _Notice(
      state.method == 'totp'
          ? 'Eingeschaltet: Code aus der Authenticator-App.'
          : 'Eingeschaltet: Code per E-Mail.',
      success: true,
    ),
    const SizedBox(height: 16),
    Text(
      state.backupCodes == 1
          ? 'Noch 1 Wiederherstellungscode übrig.'
          : 'Noch ${state.backupCodes} Wiederherstellungscodes übrig.',
      style: muted,
    ),
    if (state.method == 'totp') ...[
      const SizedBox(height: 8),
      Text(
        'Auch „Passwort vergessen“ braucht dann den Code aus der App oder '
        'einen Wiederherstellungscode.',
        style: muted,
      ),
    ],
    const SizedBox(height: 16),
    FilledButton.tonalIcon(
      onPressed: _busy ? null : _renew,
      icon: const Icon(Icons.refresh),
      label: const Text('Neue Wiederherstellungscodes'),
    ),
    const SizedBox(height: 8),
    OutlinedButton.icon(
      onPressed: _busy ? null : _disable,
      icon: const Icon(Icons.lock_open),
      label: const Text('Ausschalten'),
    ),
  ];

  List<Widget> _totpSetup(
    BuildContext context,
    ({String secret, String uri}) pending,
    TextStyle? muted,
  ) => [
    Text(
      '1. Scanne den QR-Code mit deiner Authenticator-App – oder tippe, '
      'wenn die App auf diesem Gerät ist, auf „In der App öffnen“.',
      style: muted,
    ),
    const SizedBox(height: 16),
    Center(child: QrCode(pending.uri, size: 200)),
    const SizedBox(height: 12),
    SelectableText(
      pending.secret.replaceAllMapped(RegExp(r'.{4}'), (m) => '${m.group(0)} '),
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodyMedium
          ?.copyWith(fontFamily: 'monospace'),
    ),
    const SizedBox(height: 8),
    Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      children: [
        TextButton.icon(
          onPressed: () => openUrl(Uri.parse(pending.uri)),
          icon: const Icon(Icons.open_in_new),
          label: const Text('In der App öffnen'),
        ),
        TextButton.icon(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: pending.secret));
            if (context.mounted) _snack(context, 'Schlüssel kopiert.');
          },
          icon: const Icon(Icons.copy),
          label: const Text('Schlüssel kopieren'),
        ),
      ],
    ),
    const SizedBox(height: 16),
    Text('2. Gib den Code ein, den die App jetzt zeigt.', style: muted),
    const SizedBox(height: 12),
    TextField(
      controller: _code,
      keyboardType: TextInputType.number,
      autofillHints: const [AutofillHints.oneTimeCode],
      maxLength: 7,
      decoration: const InputDecoration(
        labelText: 'Code aus der App',
        border: OutlineInputBorder(),
        counterText: '',
      ),
      onSubmitted: (_) => _confirmTotp(),
    ),
    const SizedBox(height: 16),
    FilledButton(
      onPressed: _busy ? null : _confirmTotp,
      child: const Text('Einschalten'),
    ),
    TextButton(
      onPressed: _busy ? null : () => setState(() => _pending = null),
      child: const Text('Abbrechen'),
    ),
  ];

  List<Widget> _backupCodes(BuildContext context, List<String> codes) => [
    const _Notice('Zwei-Faktor-Anmeldung ist eingeschaltet.', success: true),
    const SizedBox(height: 16),
    Text(
      'Deine Wiederherstellungscodes',
      style: Theme.of(context).textTheme.titleMedium,
    ),
    const SizedBox(height: 8),
    Text(
      'Schreib sie auf oder speichere sie in deinem Passwortmanager. Jeder '
      'Code gilt einmal – statt des Codes aus der App oder der E-Mail, etwa '
      'wenn dein Handy weg ist. Sie werden nur jetzt angezeigt.',
      style: Theme.of(context).textTheme.bodyMedium
          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
    const SizedBox(height: 16),
    Card.filled(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: SelectableText(
          codes.join('\n'),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontFamily: 'monospace'),
        ),
      ),
    ),
    const SizedBox(height: 16),
    FilledButton.tonalIcon(
      onPressed: () async {
        await Clipboard.setData(ClipboardData(text: codes.join('\n')));
        if (context.mounted) _snack(context, 'Codes kopiert.');
      },
      icon: const Icon(Icons.copy),
      label: const Text('Codes kopieren'),
    ),
    const SizedBox(height: 8),
    FilledButton(
      onPressed: () => setState(() {
        _backup = null;
        _state = _api?.twoFactor();
      }),
      child: const Text('Ich habe sie gesichert'),
    ),
  ];
}
