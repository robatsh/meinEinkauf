part of 'sync_screen.dart';

/// Wiederherstellungsschlüssel: anlegen, ersetzen, löschen.
///
/// Der Code entsteht hier und verlässt das Gerät nie; der Server bekommt
/// nur den öffentlichen Schlüssel und den damit verschlossenen
/// Schlüsselbund jedes Haushalts.
class _RecoveryPage extends StatefulWidget {
  const _RecoveryPage({required this.connections});

  /// Verbindungen eines Kontos (gleicher Server, gleiche E-Mail).
  final List<HouseholdSync> connections;

  @override
  State<_RecoveryPage> createState() => _RecoveryPageState();
}

class _RecoveryPageState extends State<_RecoveryPage> {
  ServerApi? get _api => widget.connections.first.api;

  late Future<RecoveryInfo>? _info = _api?.recoveryInfo();
  bool _busy = false;

  void _reload() => setState(() => _info = _api?.recoveryInfo());

  Future<void> _create({required bool replace}) async {
    final api = _api;
    if (api == null) return;
    if (replace) {
      final confirmed = await showConfirmDialog(
        context,
        title: 'Neuen Schlüssel anlegen?',
        message:
            'Der bisherige Code funktioniert danach nicht mehr. Schreib '
            'dir den neuen gleich auf.',
        confirmLabel: 'Neu anlegen',
      );
      if (!confirmed || !mounted) return;
    }
    setState(() => _busy = true);
    final code = RecoveryCode.generate();
    try {
      await api.setRecoveryKey((await code.keyPair()).publicKey);
      for (final connection in widget.connections) {
        try {
          await connection.storeRecoveryRing();
        } on ApiException {
          // Holt der nächste Abgleich nach.
        }
      }
    } on ApiException catch (error) {
      if (mounted) {
        setState(() => _busy = false);
        _snack(context, error.message);
      }
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    await _showRecoveryCode(context, code);
    if (mounted) _reload();
  }

  Future<void> _delete() async {
    final api = _api;
    if (api == null) return;
    final confirmed = await showConfirmDialog(
      context,
      title: 'Wiederherstellungsschlüssel löschen?',
      message:
          'Der aufgeschriebene Code funktioniert danach nicht mehr. '
          'Verlierst du dann alle Geräte, sind die Listen weg.',
      confirmLabel: 'Löschen',
    );
    if (!confirmed) return;
    try {
      await api.deleteRecoveryKey();
      for (final connection in widget.connections) {
        connection.syncNow().catchError((Object _) {});
      }
    } on ApiException catch (error) {
      if (mounted) _snack(context, error.message);
    }
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return _Frame(
      title: 'Wiederherstellungsschlüssel',
      children: [
        Text(
          'Eure Listen sind verschlüsselt, der Schlüssel liegt nur auf euren '
          'Geräten. Gehen alle Geräte verloren – etwa wenn du allein bist '
          'und dein Handy weg ist –, kann niemand die Listen mehr öffnen, '
          'auch der Betreiber des Servers nicht.',
          style: muted,
        ),
        const SizedBox(height: 12),
        Text(
          'Mit dem Wiederherstellungsschlüssel holst du sie zurück: auf '
          'einem neuen Gerät anmelden, Code eingeben, fertig. Bewahre ihn '
          'auf wie einen Haustürschlüssel – auf Papier oder im '
          'Passwortmanager.',
          style: muted,
        ),
        const SizedBox(height: 20),
        _Loaded<RecoveryInfo>(
          future: _info,
          error: 'Konnte nicht geladen werden.',
          onRetry: _reload,
          builder: (info) {
            if (info.publicKey == null) {
              return _PrimaryButton(
                label: 'Wiederherstellungsschlüssel anlegen',
                icon: Icons.key_outlined,
                busy: _busy,
                busyLabel: 'Wird angelegt …',
                onPressed: () => _create(replace: false),
              );
            }
            final at = info.createdAt?.toLocal();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Notice(
                  at == null
                      ? 'Du hast einen Wiederherstellungsschlüssel.'
                      : 'Du hast einen Wiederherstellungsschlüssel, '
                            'angelegt am ${_day(at)}.',
                  success: true,
                ),
                const SizedBox(height: 16),
                Text(
                  'Den Code zeigt die App nur beim Anlegen. Hast du ihn '
                  'verloren, leg einfach einen neuen an.',
                  style: muted,
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _busy ? null : () => _create(replace: true),
                      icon: const Icon(Icons.autorenew),
                      label: const Text('Neuen anlegen'),
                    ),
                    TextButton(
                      onPressed: _busy ? null : _delete,
                      style: TextButton.styleFrom(
                        foregroundColor: theme.colorScheme.error,
                      ),
                      child: const Text('Löschen'),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// Zeigt den Code einmal; erst nach Bestätigung geht es weiter.
Future<void> _showRecoveryCode(BuildContext context, RecoveryCode code) {
  final text = code.format();
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) {
      final theme = Theme.of(context);
      return AlertDialog(
        title: const Text('Dein Wiederherstellungsschlüssel'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Schreib ihn jetzt auf oder speichere ihn im Passwortmanager. '
              'Er wird nur dieses eine Mal angezeigt.',
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: SelectableText(
                text,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontFamily: 'monospace',
                  letterSpacing: 1.5,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Align(
              child: TextButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: text));
                  if (context.mounted) _snack(context, 'Kopiert.');
                },
                icon: const Icon(Icons.copy),
                label: const Text('Kopieren'),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Wer den Code und dein Passwort hat, kann deine Listen lesen. '
              'Gib ihn niemandem.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Ich habe ihn aufbewahrt'),
          ),
        ],
      );
    },
  );
}

/// Fragt den Wiederherstellungsschlüssel ab; `null` bei Abbruch.
Future<RecoveryCode?> _askRecoveryCode(BuildContext context, String household) {
  final controller = TextEditingController();
  String? error;
  return showDialog<RecoveryCode>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        void submit() {
          final code = RecoveryCode.parse(controller.text);
          if (code == null) {
            setState(
              () => error = 'Der Schlüssel hat 24 Zeichen, z. B. K7QM-2XRT-….',
            );
            return;
          }
          Navigator.pop(context, code);
        }

        return AlertDialog(
          title: Text('„$household“ wiederherstellen'),
          content: TextField(
            controller: controller,
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: TextCapitalization.characters,
            decoration: InputDecoration(
              labelText: 'Wiederherstellungsschlüssel',
              hintText: 'XXXX-XXXX-XXXX-XXXX-XXXX-XXXX',
              errorText: error,
              border: const OutlineInputBorder(),
            ),
            onSubmitted: (_) => submit(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Abbrechen'),
            ),
            FilledButton(
              onPressed: submit,
              child: const Text('Wiederherstellen'),
            ),
          ],
        );
      },
    ),
  ).whenComplete(controller.dispose);
}
