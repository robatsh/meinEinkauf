part of 'sync_screen.dart';

/// Profil-Symbol oben rechts auf allen Hauptseiten: Anfangsbuchstabe des
/// Kontos, ein Punkt zeigt Verbindungsprobleme. Öffnet das Profil.
class ProfileButton extends StatelessWidget {
  const ProfileButton({super.key, required this.sync});

  final SyncService sync;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([sync.households, sync.status]),
      builder: (context, _) {
        final households = sync.households.value;
        final email = households.isEmpty
            ? null
            : households.first.config.value.email;
        final phase = sync.status.value.phase;
        final dot = households.isEmpty
            ? null
            : switch (phase) {
                SyncPhase.error => scheme.error,
                SyncPhase.offline => scheme.outline,
                _ => null,
              };
        final state = households.isEmpty
            ? 'gemeinsam einkaufen'
            : switch (phase) {
                SyncPhase.synced => 'alles abgeglichen',
                SyncPhase.syncing || SyncPhase.off => 'gleicht ab',
                SyncPhase.offline => 'offline',
                SyncPhase.error => 'Problem beim Abgleichen',
              };
        return IconButton(
          tooltip: 'Profil – $state',
          onPressed: () => openProfile(context, sync),
          icon: Badge(
            isLabelVisible: dot != null,
            backgroundColor: dot,
            smallSize: 10,
            child: CircleAvatar(
              radius: 16,
              backgroundColor: scheme.primaryContainer,
              foregroundColor: scheme.onPrimaryContainer,
              child: email == null || email.isEmpty
                  ? const Icon(Icons.person_outline, size: 20)
                  : Text(
                      email.characters.first.toUpperCase(),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
            ),
          ),
        );
      },
    );
  }
}

Future<void> openProfile(BuildContext context, SyncService sync) =>
    Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => ProfileScreen(sync: sync)),
    );

/// Öffnet die Seite eines verbundenen Haushalts (z. B. aus einer Liste).
Future<void> openHousehold(
  BuildContext context,
  SyncService service,
  HouseholdSync household,
) => Navigator.push(
  context,
  MaterialPageRoute<void>(
    builder: (_) => _HouseholdView(service: service, sync: household),
  ),
);

/// Ein Konto: dieselbe E-Mail auf demselben Server. Jeder Haushalt hat
/// auf dem Gerät eine eigene Anmeldung; hier werden sie zusammengefasst.
class _Account {
  _Account(this.server, this.email);

  final Uri server;
  final String email;
  final connections = <HouseholdSync>[];

  static List<_Account> of(List<HouseholdSync> households) {
    final byKey = <String, _Account>{};
    for (final h in households) {
      final c = h.config.value;
      byKey
          .putIfAbsent(
            '${c.server.origin}|${c.email.toLowerCase()}',
            () => _Account(c.server, c.email),
          )
          .connections
          .add(h);
    }
    return byKey.values.toList();
  }

  HouseholdSync get first => connections.first;

  bool get signedOut => connections.any(
    (h) =>
        h.status.value.phase == SyncPhase.error &&
        h.status.value.message == HouseholdSync.signedOutMessage,
  );
}

/// Profil: Konto, Haushalte und Einstellungen der App an einem Ort.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key, required this.sync});

  final SyncService sync;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        sync.households,
        for (final h in sync.households.value) h.status,
        SyncService.developerMode,
        TransportPolicy.lanHttp,
      ]),
      builder: (context, _) => _build(context, sync.households.value),
    );
  }

  Widget _build(BuildContext context, List<HouseholdSync> households) {
    final theme = Theme.of(context);
    final accounts = _Account.of(households);
    final servers = {for (final a in accounts) a.server.origin};
    Widget section(String title) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 28, 4, 12),
      child: Text(
        title,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
    );
    return _Frame(
      title: 'Profil',
      children: [
        if (accounts.isEmpty) ...[
          Icon(
            Icons.family_restroom,
            size: 64,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(height: 16),
          Text(
            'Gemeinsam einkaufen',
            style: theme.textTheme.headlineSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          Text(
            'Bisher bleiben deine Listen nur auf diesem Gerät. Mit einem '
            'Konto auf eurem Server teilt ihr Listen im Haushalt – '
            'Ende-zu-Ende-verschlüsselt.',
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          _PrimaryButton(
            label: 'Einrichten oder Einladung annehmen',
            icon: Icons.group_add_outlined,
            onPressed: () => _addHousehold(context, sync),
          ),
        ] else ...[
          section(accounts.length == 1 ? 'Konto' : 'Konten'),
          for (final account in accounts) ...[
            _AccountCard(service: sync, account: account),
            const SizedBox(height: 12),
          ],
          section('Haushalte'),
          for (final household in households) ...[
            _StatusCard(
              sync: household,
              onTap: () => openHousehold(context, sync, household),
            ),
            const SizedBox(height: 12),
          ],
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 56)),
            onPressed: () => _addHousehold(context, sync),
            icon: const Icon(Icons.add_home_outlined),
            label: const Text('Haushalt hinzufügen'),
          ),
        ],
        section('App'),
        Card.outlined(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: _divided([
              if (!kIsWeb && _showDeveloperOptions)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: _LanHttpSwitch(sync: sync),
                ),
              for (final server in servers)
                _NavTile(
                  icon: Icons.privacy_tip_outlined,
                  title: 'Impressum und Datenschutz',
                  subtitle: servers.length > 1
                      ? Uri.parse(server).authority
                      : 'Rechtliches des Servers',
                  // Übersicht aller Texte, die der Betreiber veröffentlicht.
                  onTap: () =>
                      openUrl(Uri.parse(server).resolve('/rechtliches')),
                ),
              // Die Webversion liegt auf dem Server selbst; die Anmeldung
              // zur Verwaltung ist sonst nur über /login zu finden.
              if (kIsWeb)
                _NavTile(
                  icon: Icons.admin_panel_settings_outlined,
                  title: 'Serververwaltung',
                  subtitle: 'Nur für Betreiber des Servers',
                  onTap: () => openUrl(Uri.base.resolve('/login')),
                ),
              _NavTile(
                icon: Icons.info_outline,
                title: 'Über meinEinkauf',
                subtitle: 'Version $appVersion · Lizenzen',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => AboutScreen(sync: sync),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ],
    );
  }
}

List<Widget> _divided(List<Widget> tiles) => [
  for (final (i, tile) in tiles.indexed) ...[
    if (i > 0) const Divider(height: 1),
    tile,
  ],
];

/// Konto-Karte: wer, wo, und was man mit dem Konto tun kann.
class _AccountCard extends StatelessWidget {
  const _AccountCard({required this.service, required this.account});

  final SyncService service;
  final _Account account;

  void _open(BuildContext context, Widget page) =>
      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final error = scheme.error;
    return Card.outlined(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
            leading: CircleAvatar(
              backgroundColor: scheme.primaryContainer,
              foregroundColor: scheme.onPrimaryContainer,
              child: Text(
                account.email.isEmpty
                    ? '?'
                    : account.email.characters.first.toUpperCase(),
              ),
            ),
            title: Text(
              account.email,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium,
            ),
            subtitle: Text(account.server.authority),
          ),
          if (account.signedOut) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: _Notice(
                'Dieses Gerät wurde abgemeldet, zum Beispiel nach einer '
                'Passwortänderung auf einem anderen Gerät.',
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: () => _signInAgain(context),
                    icon: const Icon(Icons.login),
                    label: const Text('Erneut anmelden'),
                  ),
                  TextButton(
                    onPressed: () => _forgotPassword(context),
                    child: const Text('Passwort vergessen?'),
                  ),
                ],
              ),
            ),
          ],
          const Divider(height: 1),
          _NavTile(
            icon: Icons.devices_outlined,
            title: 'Meine Geräte',
            subtitle: 'Wo du angemeldet bist',
            onTap: () => _open(context, _DevicesPage(sync: account.first)),
          ),
          const Divider(height: 1),
          _NavTile(
            icon: Icons.key_outlined,
            title: 'Wiederherstellungsschlüssel',
            subtitle:
                'Damit die Listen nicht weg sind, wenn alle Geräte '
                'verloren gehen',
            onTap: () =>
                _open(context, _RecoveryPage(connections: account.connections)),
          ),
          const Divider(height: 1),
          _NavTile(
            icon: Icons.verified_user_outlined,
            title: 'Zwei-Faktor-Anmeldung',
            subtitle: 'Neue Anmeldungen zusätzlich mit einem Code schützen',
            onTap: () => _open(
              context,
              _TwoFactorPage(sync: account.first, email: account.email),
            ),
          ),
          const Divider(height: 1),
          _NavTile(
            icon: Icons.password,
            title: 'Passwort ändern',
            subtitle: 'Andere Geräte musst du danach neu anmelden',
            onTap: () => _changePassword(context),
          ),
          const Divider(height: 1),
          _NavTile(
            icon: Icons.download_outlined,
            title: 'Meine Daten',
            subtitle: 'Was der Server über dich speichert',
            onTap: () => _open(context, _DataPage(sync: account.first)),
          ),
          const Divider(height: 1),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 8,
            ),
            leading: const Icon(Icons.logout, size: 28),
            title: const Text('Abmelden'),
            subtitle: const Text(
              'Nur auf diesem Gerät. Die Listen bleiben hier erhalten.',
            ),
            onTap: () => _signOut(context),
          ),
          const Divider(height: 1),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 8,
            ),
            leading: Icon(
              Icons.delete_forever_outlined,
              size: 28,
              color: error,
            ),
            title: Text('Konto löschen', style: TextStyle(color: error)),
            subtitle: const Text('Endgültig, auf allen Geräten'),
            onTap: () => _delete(context),
          ),
        ],
      ),
    );
  }

  /// Meldet alle Verbindungen des Kontos mit [password] neu an: einmal
  /// (mit zweitem Faktor, falls eingeschaltet), die übrigen Verbindungen
  /// als weitere Sitzungen davon. Mit [except] (noch angemeldet) ganz ohne
  /// neue Anmeldung.
  Future<void> _signInEverywhere(
    BuildContext context,
    String password, {
    HouseholdSync? except,
  }) async {
    final api = ServerApi(account.server);
    try {
      final valid = except?.api?.token;
      if (valid != null) {
        api.token = valid;
      } else {
        final secret = await ServerApi.deriveSecret(account.email, password);
        if (!context.mounted) return;
        await _loginWithSecondFactor(
          context,
          api,
          account.email,
          password,
          secret,
        );
      }
      var fresh = valid == null;
      for (final h in account.connections) {
        if (h == except) continue;
        await h.updateToken(fresh ? api.token! : await api.cloneSession());
        fresh = false;
      }
    } finally {
      api.close();
    }
  }

  /// Neues Passwort per E-Mail-Code, dann alle Verbindungen damit neu
  /// anmelden.
  Future<void> _forgotPassword(BuildContext context) async {
    final password = await openPasswordReset(
      context,
      server: account.server,
      email: account.email,
    );
    if (password == null) return;
    if (!context.mounted) return;
    try {
      await _signInEverywhere(context, password);
      if (context.mounted) {
        _snack(context, 'Passwort geändert, wieder angemeldet.');
      }
    } on ApiException catch (error) {
      if (context.mounted) _snack(context, error.message);
    }
  }

  Future<void> _signInAgain(BuildContext context) async {
    final values = await _askPasswords(
      context,
      title: 'Erneut anmelden',
      message: 'Passwort für ${account.email}',
      labels: const ['Passwort'],
      confirmLabel: 'Anmelden',
    );
    if (values == null) return;
    if (!context.mounted) return;
    try {
      await _signInEverywhere(context, values.single);
      if (context.mounted) _snack(context, 'Wieder angemeldet.');
    } on ApiException catch (error) {
      if (context.mounted) _snack(context, error.message);
    }
  }

  Future<void> _changePassword(BuildContext context) async {
    final api = account.first.api;
    if (api == null) return;
    final values = await _askPasswords(
      context,
      title: 'Passwort ändern',
      message:
          'Alle anderen Geräte werden dabei abgemeldet und müssen sich mit '
          'dem neuen Passwort wieder anmelden. Dieses Gerät bleibt '
          'angemeldet.',
      labels: const [
        'Aktuelles Passwort',
        'Neues Passwort',
        'Neues Passwort wiederholen',
      ],
      confirmLabel: 'Ändern',
      validate: (v) => v[1].runes.length < 12
          ? 'Das neue Passwort braucht mindestens 12 Zeichen.'
          : v[1].length > 128
          ? 'Das neue Passwort darf höchstens 128 Zeichen lang sein.'
          : v[1] != v[2]
          ? 'Die beiden neuen Passwörter sind nicht gleich.'
          : null,
    );
    if (values == null) return;
    try {
      await api.changePassword(account.email, values[0], values[1]);
      // Die übrigen Verbindungen dieses Geräts hat der Server mit
      // abgemeldet: gleich mit dem neuen Passwort neu anmelden.
      if (!context.mounted) return;
      await _signInEverywhere(context, values[1], except: account.first);
      account.first.syncNow().catchError((Object _) {});
      if (context.mounted) _snack(context, 'Passwort geändert.');
    } on ApiException catch (error) {
      if (context.mounted) _snack(context, error.message);
    }
  }

  Future<void> _signOut(BuildContext context) async {
    final names = account.connections
        .map((h) => '„${h.config.value.householdName}“')
        .join(', ');
    final confirmed = await showConfirmDialog(
      context,
      title: 'Auf diesem Gerät abmelden?',
      message:
          'Die Listen aus $names bleiben auf diesem Gerät, werden aber '
          'nicht mehr abgeglichen. Du bleibst Mitglied und kannst dich '
          'jederzeit wieder anmelden.',
      confirmLabel: 'Abmelden',
    );
    if (!confirmed) return;
    for (final h in [...account.connections]) {
      await h.disconnect();
    }
  }

  Future<void> _delete(BuildContext context) async {
    final api = account.first.api;
    if (api == null) return;
    final values = await _askPasswords(
      context,
      title: 'Konto endgültig löschen?',
      message:
          'Dein Konto, alle Geräteanmeldungen und deine Mitgliedschaften '
          'werden sofort gelöscht. Haushalte, in denen sonst niemand '
          'Mitglied ist, werden samt Listen auf dem Server gelöscht. Auf '
          'diesem Gerät bleiben die Listen erhalten.',
      labels: const ['Passwort zur Bestätigung'],
      confirmLabel: 'Konto löschen',
      destructive: true,
    );
    if (values == null) return;
    try {
      await api.deleteAccount(account.email, values.single);
      for (final h in [...account.connections]) {
        await h.disconnect();
      }
      if (context.mounted) _snack(context, 'Konto gelöscht.');
    } on ApiException catch (error) {
      if (context.mounted) _snack(context, error.message);
    }
  }
}

/// Dialog mit Passwortfeldern; liefert die Eingaben oder `null`.
Future<List<String>?> _askPasswords(
  BuildContext context, {
  required String title,
  required String message,
  required List<String> labels,
  required String confirmLabel,
  String? Function(List<String> values)? validate,
  bool destructive = false,
}) {
  final controllers = [for (final _ in labels) TextEditingController()];
  String? error;
  return showDialog<List<String>>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        void submit() {
          final values = [for (final c in controllers) c.text];
          final problem = values.any((v) => v.isEmpty)
              ? 'Bitte alle Felder ausfüllen.'
              : validate?.call(values);
          if (problem != null) {
            setState(() => error = problem);
            return;
          }
          Navigator.pop(context, values);
        }

        final scheme = Theme.of(context).colorScheme;
        return AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(message),
                for (final (i, label) in labels.indexed) ...[
                  const SizedBox(height: 16),
                  TextField(
                    controller: controllers[i],
                    obscureText: true,
                    autofocus: i == 0,
                    autofillHints: [
                      i == 0 && labels.length > 1 || labels.length == 1
                          ? AutofillHints.password
                          : AutofillHints.newPassword,
                    ],
                    decoration: InputDecoration(
                      labelText: label,
                      border: const OutlineInputBorder(),
                    ),
                    textInputAction: i == labels.length - 1
                        ? TextInputAction.done
                        : TextInputAction.next,
                    onSubmitted: i == labels.length - 1
                        ? (_) => submit()
                        : null,
                  ),
                ],
                if (error != null) ...[
                  const SizedBox(height: 12),
                  Text(error!, style: TextStyle(color: scheme.error)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Abbrechen'),
            ),
            FilledButton(
              style: destructive
                  ? FilledButton.styleFrom(
                      backgroundColor: scheme.error,
                      foregroundColor: scheme.onError,
                    )
                  : null,
              onPressed: submit,
              child: Text(confirmLabel),
            ),
          ],
        );
      },
    ),
  ).whenComplete(() {
    for (final c in controllers) {
      c.dispose();
    }
  });
}

/// Auskunft: was der Server über das Konto speichert, zum Kopieren.
class _DataPage extends StatefulWidget {
  const _DataPage({required this.sync});

  final HouseholdSync sync;

  @override
  State<_DataPage> createState() => _DataPageState();
}

class _DataPageState extends State<_DataPage> {
  late Future<String>? _data = widget.sync.api?.exportData();

  void _reload() => setState(() => _data = widget.sync.api?.exportData());

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _Frame(
      title: 'Meine Daten',
      children: [
        Text(
          'Alles, was der Server über dich speichert: Konto, Geräte, '
          'Haushalte und API-Keys. Listen und Artikel liegen dort nur '
          'verschlüsselt und sind deshalb nicht enthalten.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 16),
        _Loaded<String>(
          future: _data,
          error: 'Die Daten konnten nicht geladen werden.',
          onRetry: _reload,
          builder: (data) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton.tonalIcon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: data));
                  if (context.mounted) _snack(context, 'Kopiert.');
                },
                icon: const Icon(Icons.copy),
                label: const Text('Als JSON kopieren'),
              ),
              const SizedBox(height: 16),
              Card.filled(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: SelectableText(
                    data,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
