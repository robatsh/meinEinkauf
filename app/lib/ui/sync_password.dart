part of 'sync_screen.dart';

/// Start von „Passwort vergessen“ über einen Link (Webversion).
typedef PasswordResetStart = ({Uri server, String? token});

/// „Passwort vergessen“: Code per E-Mail anfordern und neues Passwort
/// setzen – oder, mit dem [token] aus dem Link der E-Mail, direkt das neue
/// Passwort. Liefert das neue Passwort oder `null`.
Future<String?> openPasswordReset(
  BuildContext context, {
  required Uri server,
  String email = '',
  String? token,
}) => Navigator.push<String>(
  context,
  MaterialPageRoute(
    builder: (_) =>
        _PasswordResetPage(server: server, email: email, token: token),
  ),
);

class _PasswordResetPage extends StatefulWidget {
  const _PasswordResetPage({
    required this.server,
    required this.email,
    this.token,
  });

  final Uri server;
  final String email;
  final String? token;

  @override
  State<_PasswordResetPage> createState() => _PasswordResetPageState();
}

class _PasswordResetPageState extends State<_PasswordResetPage> {
  late final _email = TextEditingController(text: widget.email);
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _repeat = TextEditingController();
  late final _api = ServerApi(widget.server);

  /// Code verschickt (bzw. Link geöffnet): jetzt neues Passwort.
  late bool _sent = widget.token != null;
  bool _busy = false;
  bool _show = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_email, _code, _password, _repeat]) {
      c.dispose();
    }
    _api.close();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send() => _run(() async {
    final email = _email.text.trim();
    if (!AccountProtocol.isEmail(email)) {
      setState(() => _error = 'Bitte eine gültige E-Mail-Adresse eingeben.');
      return;
    }
    await _api.forgotPassword(email);
    if (!mounted) return;
    if (_sent) _snack(context, 'Neuer Code ist unterwegs.');
    setState(() => _sent = true);
  });

  Future<void> _reset() => _run(() async {
    final password = _password.text;
    final code = _code.text.trim();
    final String? problem;
    if (widget.token == null && code.length != AccountProtocol.codeLength) {
      problem = 'Der Code hat ${AccountProtocol.codeLength} Ziffern.';
    } else if (password.runes.length < 12) {
      problem = 'Das neue Passwort braucht mindestens 12 Zeichen.';
    } else if (password.length > 128) {
      problem = 'Das neue Passwort darf höchstens 128 Zeichen lang sein.';
    } else if (password != _repeat.text) {
      problem = 'Die beiden Passwörter sind nicht gleich.';
    } else {
      problem = null;
    }
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    await _withSecondFactor(
      context,
      (otp) => _api.resetPassword(
        email: widget.token == null ? _email.text.trim() : null,
        code: widget.token == null ? code : null,
        token: widget.token,
        password: password,
        otp: otp,
      ),
    );
    if (mounted) Navigator.pop(context, password);
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyLarge?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final visibility = ExcludeFocus(
      child: IconButton(
        tooltip: _show ? 'Passwort verbergen' : 'Passwort anzeigen',
        icon: Icon(_show ? Icons.visibility_off : Icons.visibility),
        onPressed: () => setState(() => _show = !_show),
      ),
    );
    return _Frame(
      title: 'Passwort vergessen',
      children: [
        if (!_sent) ...[
          Text(
            'Gib die E-Mail-Adresse deines Kontos ein. Wir schicken dir einen '
            'Code, mit dem du ein neues Passwort festlegst.',
            style: muted,
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            autofocus: widget.email.isEmpty,
            autofillHints: const [AutofillHints.email],
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(
              labelText: 'E-Mail-Adresse',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _send(),
          ),
          const SizedBox(height: 24),
          _PrimaryButton(
            label: 'Code schicken',
            busy: _busy,
            busyLabel: 'Einen Moment …',
            onPressed: _send,
          ),
        ] else ...[
          Text(
            widget.token != null
                ? 'Lege dein neues Passwort fest. Danach meldest du dich auf '
                      'deinen Geräten damit neu an.'
                : 'Wenn es ein Konto mit ${_email.text.trim()} gibt, ist ein '
                      'Code unterwegs. Schau auch im Spam-Ordner nach. Danach '
                      'meldest du dich auf deinen Geräten neu an.',
            style: muted,
          ),
          const SizedBox(height: 20),
          AutofillGroup(
            child: Column(
              children: [
                if (widget.token == null) ...[
                  TextField(
                    controller: _code,
                    keyboardType: TextInputType.number,
                    autofillHints: const [AutofillHints.oneTimeCode],
                    maxLength: AccountProtocol.codeLength,
                    textInputAction: TextInputAction.next,
                    style: theme.textTheme.headlineSmall,
                    decoration: const InputDecoration(
                      labelText: 'Code aus der E-Mail',
                      border: OutlineInputBorder(),
                      counterText: '',
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                TextField(
                  controller: _password,
                  obscureText: !_show,
                  autofillHints: const [AutofillHints.newPassword],
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: 'Neues Passwort',
                    helperText: 'Mindestens 12 Zeichen.',
                    border: const OutlineInputBorder(),
                    suffixIcon: visibility,
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _repeat,
                  obscureText: !_show,
                  textInputAction: TextInputAction.done,
                  decoration: const InputDecoration(
                    labelText: 'Neues Passwort wiederholen',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _reset(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          _PrimaryButton(
            label: 'Passwort ändern',
            busy: _busy,
            busyLabel: 'Einen Moment …',
            onPressed: _reset,
          ),
          if (widget.token == null) ...[
            const SizedBox(height: 8),
            Center(
              child: TextButton(
                onPressed: _busy ? null : _send,
                child: const Text('Code noch einmal schicken'),
              ),
            ),
          ],
        ],
        if (_error != null) ...[const SizedBox(height: 16), _Notice(_error!)],
      ],
    );
  }
}
