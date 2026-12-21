part of 'sync_screen.dart';

/// Gerüst aller Seiten von „Gemeinsam einkaufen“: App-Leiste, Warnhinweis
/// für den Entwicklungsmodus und schmaler, scrollbarer Inhalt.
class _Frame extends StatelessWidget {
  const _Frame({
    required this.title,
    required this.children,
    this.leading,
    this.pageKey,
  });

  final String title;
  final List<Widget> children;
  final Widget? leading;

  /// Neuer Schlüssel = neue Seite, die oben beginnt.
  final Key? pageKey;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title), leading: leading),
      body: Column(
        children: [
          const _LanHttpBanner(),
          Expanded(
            child: SafeArea(
              top: false,
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: SingleChildScrollView(
                    key: pageKey,
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: children,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// „Schritt 2 von 4“ mit Fortschrittsbalken und Überschrift.
class _StepHeader extends StatelessWidget {
  const _StepHeader({
    required this.step,
    required this.of,
    required this.title,
  });

  final int step;
  final int of;
  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Nur ein Schritt (Anmelden im Browser): kein Fortschritt zu zeigen.
        if (of > 1) ...[
          Text(
            'Schritt $step von $of',
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(value: step / of, minHeight: 6),
          ),
        ],
        const SizedBox(height: 24),
        Text(title, style: theme.textTheme.headlineSmall),
        const SizedBox(height: 12),
      ],
    );
  }
}

/// Große, gut treffbare Auswahl mit Symbol, Titel und einem erklärenden
/// Satz.
class _ChoiceCard extends StatelessWidget {
  const _ChoiceCard({
    required this.icon,
    required this.title,
    required this.text,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card.outlined(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              Icon(icon, size: 36, color: theme.colorScheme.primary),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleMedium),
                    const SizedBox(height: 4),
                    Text(
                      text,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}

/// Hauptknopf eines Schritts: volle Breite, groß, mit Ladeanzeige.
class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({
    required this.label,
    required this.onPressed,
    this.busy = false,
    this.busyLabel,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  final String? busyLabel;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final style = FilledButton.styleFrom(
      minimumSize: const Size.fromHeight(56),
      textStyle: Theme.of(context).textTheme.titleMedium,
    );
    if (busy) {
      return FilledButton.icon(
        style: style,
        onPressed: null,
        icon: const SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator(strokeWidth: 2.5),
        ),
        label: Text(busyLabel ?? label),
      );
    }
    return icon == null
        ? FilledButton(style: style, onPressed: onPressed, child: Text(label))
        : FilledButton.icon(
            style: style,
            onPressed: onPressed,
            icon: Icon(icon),
            label: Text(label),
          );
  }
}

/// Fehler- oder Erfolgsmeldung in einem Kasten, gut sichtbar.
class _Notice extends StatelessWidget {
  const _Notice(this.text, {super.key, this.success = false});

  final String text;
  final bool success;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (background, foreground, icon) = success
        ? (
            scheme.primaryContainer,
            scheme.onPrimaryContainer,
            Icons.check_circle_outline,
          )
        : (scheme.errorContainer, scheme.onErrorContainer, Icons.info_outline);
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: foreground),
            const SizedBox(width: 12),
            Expanded(
              child: Text(text, style: TextStyle(color: foreground)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Lädt Daten vom Server mit Fortschritt und „Erneut laden“.
class _Loaded<T> extends StatelessWidget {
  const _Loaded({
    required this.future,
    required this.error,
    required this.onRetry,
    required this.builder,
  });

  final Future<T>? future;
  final String error;
  final VoidCallback onRetry;
  final Widget Function(T data) builder;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<T>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.hasError || future == null) {
          return ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(error),
            trailing: IconButton(
              tooltip: 'Erneut laden',
              icon: const Icon(Icons.refresh),
              onPressed: onRetry,
            ),
          );
        }
        final data = snapshot.data;
        if (data == null) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: LinearProgressIndicator(),
          );
        }
        return builder(data);
      },
    );
  }
}

/// Entwicklungsmodus „HTTP im Heimnetz“ ein- und ausschalten.
class _LanHttpSwitch extends StatelessWidget {
  const _LanHttpSwitch({required this.sync});

  final SyncService sync;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: TransportPolicy.lanHttp,
      builder: (context, enabled, _) => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        secondary: const Icon(Icons.developer_mode),
        title: const Text('Entwicklung: HTTP im Heimnetz'),
        subtitle: const Text(
          'Erlaubt Server unter privaten Adressen wie '
          'http://192.168.x.x ohne HTTPS. Nur für Testkonten im eigenen WLAN.',
        ),
        value: enabled,
        onChanged: (value) => sync.setLanHttp(value),
      ),
    );
  }
}

/// Deutlicher Hinweis, solange „HTTP im Heimnetz“ eingeschaltet ist.
class _LanHttpBanner extends StatelessWidget {
  const _LanHttpBanner();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([
        TransportPolicy.lanHttp,
        TransportPolicy.vpnHosts,
      ]),
      builder: (context, _) => kIsWeb
          ? const SizedBox.shrink()
          : !TransportPolicy.lanHttp.value
          ? TransportPolicy.vpnHosts.value.isEmpty
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Row(
                      children: [
                        Icon(Icons.vpn_lock, size: 20, color: scheme.primary),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Verbunden über VPN – die Verbindung ins '
                            'Heimnetz läuft verschlüsselt durch den Tunnel.',
                            style: TextStyle(color: scheme.onSurfaceVariant),
                          ),
                        ),
                      ],
                    ),
                  )
          : Material(
              color: scheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Row(
                  children: [
                    Icon(Icons.lock_open, color: scheme.onErrorContainer),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Entwicklungsmodus: HTTP im Heimnetz ist an. '
                        'E-Mail, Passwort und Sitzungstoken gehen '
                        'unverschlüsselt durchs WLAN. Die Listen selbst '
                        'bleiben verschlüsselt.',
                        style: TextStyle(color: scheme.onErrorContainer),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

/// Einladung mit QR-Code und Link zum Kopieren.
Future<void> _showInvite(BuildContext context, InviteLink link) {
  final text = '$link';
  final theme = Theme.of(context);
  // Auf niedrigen Bildschirmen kleiner, damit alles ohne Scrollen passt.
  final qrSize = (MediaQuery.sizeOf(context).height * 0.28).clamp(140.0, 220.0);
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Jemanden einladen'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Ist die Person bei dir? Dann soll sie den Code mit der Kamera '
            'ihres Handys scannen. Sonst schick ihr den Link, zum Beispiel '
            'per Nachricht.',
          ),
          const SizedBox(height: 12),
          // Wichtiges vor dem QR-Code, damit es auf kleinen Bildschirmen
          // nicht unter den Buttons verschwindet.
          Text(
            'Der Link gilt 7 Tage und nur für ein Gerät. Wer ihn hat, kann '
            'eure Listen lesen – nur an Vertraute weitergeben.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          Center(child: QrCode(text, size: qrSize)),
          const SizedBox(height: 12),
          // Der Link ist lang; ganz kopiert wird er mit „Link kopieren“.
          Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Schließen'),
        ),
        FilledButton.icon(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: text));
            if (context.mounted) {
              Navigator.pop(context);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Link kopiert – jetzt in einer Nachricht '
                    'einfügen und verschicken.',
                  ),
                ),
              );
            }
          },
          icon: const Icon(Icons.copy),
          label: const Text('Link kopieren'),
        ),
      ],
    ),
  );
}

/// QR-Code, selbst gezeichnet (Paket `qr`, ohne Plugin). Immer dunkel auf
/// weiß mit Ruhezone – so lesen ihn alle Kameras, auch im Dunkelmodus.
class QrCode extends StatelessWidget {
  const QrCode(this.data, {super.key, this.size = 200});

  final String data;
  final double size;

  @override
  Widget build(BuildContext context) {
    final image = QrImage(QrCode._code(data));
    return Semantics(
      label: 'QR-Code der Einladung',
      image: true,
      child: Container(
        width: size * 8 / 7,
        height: size * 8 / 7,
        color: Colors.white,
        padding: EdgeInsets.all(size / 14),
        child: CustomPaint(size: Size.square(size), painter: _QrPainter(image)),
      ),
    );
  }

  static qr.QrCode _code(String data) => qr.QrCode(
    payload: qr.QrPayload.fromString(data),
    errorCorrectLevel: qr.QrErrorCorrectLevel.medium,
  );
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.image);

  final QrImage image;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    final cell = side / image.moduleCount;
    canvas.translate((size.width - side) / 2, (size.height - side) / 2);
    final paint = Paint()..color = Colors.black;
    for (var y = 0; y < image.moduleCount; y++) {
      for (var x = 0; x < image.moduleCount; x++) {
        if (image.isDark(y, x)) {
          canvas.drawRect(
            Rect.fromLTWH(x * cell, y * cell, cell + 0.5, cell + 0.5),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.image != image;
}

/// Nur eine ausdrücklich bestätigte Umstellung darf das Passwort übertragen.
/// Die Zustimmung gilt für diese Anmeldung einschließlich zweitem Faktor.
Future<void> _loginWithSecondFactor(
  BuildContext context,
  ServerApi api,
  String email,
  String password,
  AccountSecret secret,
) async {
  var migrate = false;
  await _withSecondFactor(context, (otp) async {
    Future<String> login() => api.login(
      email,
      password,
      deviceName(),
      secret: secret,
      otp: otp,
      migrateLegacyAccount: migrate,
    );
    try {
      return await login();
    } on ApiException catch (error) {
      if (migrate ||
          error.status != 409 ||
          error.code != AccountProtocol.codePasswordUpgrade ||
          !context.mounted) {
        rethrow;
      }
      if (api.server.scheme != 'https') {
        throw const ApiException(426, 'Die Kontoumstellung erfordert HTTPS.');
      }
      migrate = await showConfirmDialog(
        context,
        title: 'Altes Konto umstellen?',
        message:
            'Der Server ${api.server.origin} fordert für die Umstellung dein Passwort selbst an. '
            'Bestätige nur, wenn du dort ein älteres Konto hast und dem Betreiber vertraust.',
        confirmLabel: 'Passwort senden',
      );
      if (!migrate || !context.mounted) rethrow;
      return login();
    }
  });
}

/// Führt eine Anmeldung aus und fragt, wenn der Server es verlangt, nach
/// dem zweiten Faktor (Authenticator-App, E-Mail oder
/// Wiederherstellungscode). Abbrechen meldet den Fehler des Servers.
Future<T> _withSecondFactor<T>(
  BuildContext context,
  Future<T> Function(String? otp) action,
) async {
  String? otp;
  while (true) {
    try {
      return await action(otp);
    } on ApiException catch (error) {
      if (!ServerApi.needsSecondFactor(error) || !context.mounted) rethrow;
      otp = await _askSecondFactor(context, error);
      if (otp == null) rethrow;
    }
  }
}

Future<String?> _askSecondFactor(BuildContext context, ApiException error) {
  final controller = TextEditingController();
  final email = error.code == AccountProtocol.codeSecondFactorEmail;
  return showDialog<String>(
    context: context,
    builder: (context) {
      void submit() {
        final code = controller.text.trim();
        if (code.isNotEmpty) Navigator.pop(context, code);
      }

      final scheme = Theme.of(context).colorScheme;
      return AlertDialog(
        icon: const Icon(Icons.verified_user_outlined),
        title: const Text('Zwei-Faktor-Anmeldung'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              error.message,
              style: error.code == AccountProtocol.codeSecondFactorInvalid
                  ? TextStyle(color: scheme.error)
                  : null,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: controller,
              autofocus: true,
              autofillHints: const [AutofillHints.oneTimeCode],
              keyboardType: TextInputType.visiblePassword,
              maxLength: 32,
              decoration: InputDecoration(
                labelText: email ? 'Code aus der E-Mail' : 'Code',
                helperText: 'Oder einen Wiederherstellungscode',
                border: const OutlineInputBorder(),
                counterText: '',
              ),
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => submit(),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Abbrechen'),
          ),
          FilledButton(onPressed: submit, child: const Text('Bestätigen')),
        ],
      );
    },
  );
}
