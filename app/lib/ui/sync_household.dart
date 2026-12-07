part of 'sync_screen.dart';

/// Geführte Einrichtung für einen weiteren Haushalt als eigene Seite.
Future<void> _addHousehold(BuildContext context, SyncService service) {
  return Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (route) =>
          _SetupFlow(sync: service, onFinished: () => Navigator.pop(route)),
    ),
  );
}

/// Seite eines verbundenen Haushalts: Zustand, einladen, Mitglieder,
/// verbundene Apps und weitere Einstellungen. Konto und Geräte stehen im
/// Profil.
class _HouseholdView extends StatefulWidget {
  const _HouseholdView({required this.service, required this.sync});

  final SyncService service;
  final HouseholdSync sync;

  @override
  State<_HouseholdView> createState() => _HouseholdViewState();
}

class _HouseholdViewState extends State<_HouseholdView> {
  late Future<List<Member>>? _members = _loadMembers();
  bool _inviting = false;
  DateTime? _lastSync;
  Timer? _refresh;

  @override
  void initState() {
    super.initState();
    widget.service.households.addListener(_householdsChanged);
    widget.sync.status.addListener(_statusChanged);
    // Beitritte ändern die Listen nicht; deshalb auch regelmäßig fragen.
    _refresh = Timer.periodic(const Duration(seconds: 30), (_) => _reload());
  }

  @override
  void dispose() {
    _refresh?.cancel();
    widget.sync.status.removeListener(_statusChanged);
    widget.service.households.removeListener(_householdsChanged);
    super.dispose();
  }

  /// Nach jedem Abgleich die Mitgliederzahl auffrischen.
  void _statusChanged() {
    if (widget.sync.status.value.gone && mounted) setState(() {});
    final last = widget.sync.status.value.lastSync;
    if (last != null && last != _lastSync && mounted) {
      _lastSync = last;
      _reload();
    }
  }

  /// Haushalt getrennt oder verlassen: eigene Seite (aus der Übersicht
  /// geöffnet) schließen.
  void _householdsChanged() {
    if (widget.service.household(widget.sync.id) == null &&
        mounted &&
        Navigator.canPop(context)) {
      Navigator.pop(context);
    }
  }

  Future<List<Member>>? _loadMembers() =>
      widget.sync.api?.members(widget.sync.id);

  void _reload() => setState(() => _members = _loadMembers());

  Future<void> _invite() async {
    setState(() => _inviting = true);
    try {
      final link = await widget.sync.createInvite();
      if (mounted) await _showInvite(context, link);
    } on ApiException catch (error) {
      if (mounted) _snack(context, error.message);
    } finally {
      if (mounted) setState(() => _inviting = false);
    }
  }

  Future<void> _open(Widget page) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => page),
    );
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (widget.sync.status.value.gone) {
      return _Frame(
        title: widget.sync.config.value.householdName,
        children: [_StatusCard(sync: widget.sync)],
      );
    }
    return _Frame(
      title: widget.sync.config.value.householdName,
      children: [
        _StatusCard(sync: widget.sync),
        const SizedBox(height: 24),
        _PrimaryButton(
          label: 'Jemanden einladen',
          icon: Icons.person_add_alt,
          busy: _inviting,
          busyLabel: 'Einladung wird erstellt …',
          onPressed: _invite,
        ),
        const SizedBox(height: 8),
        Text(
          'Für weitere Personen – oder für dein eigenes Tablet.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),
        Card.outlined(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              FutureBuilder<List<Member>>(
                future: _members,
                builder: (context, snapshot) {
                  final count = snapshot.data?.length;
                  return _NavTile(
                    icon: Icons.group_outlined,
                    title: 'Mitglieder',
                    subtitle: count == null
                        ? 'Wer gehört zum Haushalt?'
                        : count == 1
                        ? 'Bisher nur du'
                        : '$count Personen',
                    onTap: () => _open(_MembersPage(sync: widget.sync)),
                  );
                },
              ),
              const Divider(height: 1),
              _NavTile(
                icon: Icons.apps_outlined,
                title: 'Verbundene Apps',
                subtitle: 'API-Keys, damit andere Apps Artikel eintragen',
                onTap: () => _open(_ApiKeysPage(sync: widget.sync)),
              ),
              const Divider(height: 1),
              _NavTile(
                icon: Icons.tune,
                title: 'Weitere Einstellungen',
                subtitle: 'Verbindung trennen, Haushalt verlassen',
                onTap: () => _open(
                  _MorePage(service: widget.service, sync: widget.sync),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

void _snack(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

/// Entfernt die Verbindung zu einem Haushalt, den es nicht mehr gibt.
Future<void> _removeGone(BuildContext context, HouseholdSync sync) async {
  final confirmed = await showConfirmDialog(
    context,
    title: 'Haushalt entfernen?',
    message:
        '„${sync.config.value.householdName}“ verschwindet aus der App. '
        'Die Listen bleiben auf diesem Gerät und gehören dann nur dir.',
    confirmLabel: 'Entfernen',
  );
  if (confirmed) await sync.disconnect();
}

/// Haushaltsname und Zustand in Alltagssprache, mit „Jetzt abgleichen“.
class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.sync, this.onTap});

  final HouseholdSync sync;

  /// In der Übersicht mehrerer Haushalte: Haushalt öffnen.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card.filled(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 8, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.home_outlined, color: scheme.primary, size: 28),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ValueListenableBuilder<SyncConfig>(
                      valueListenable: sync.config,
                      builder: (context, config, _) => Text(
                        config.householdName,
                        style: theme.textTheme.titleLarge,
                      ),
                    ),
                  ),
                  if (onTap == null)
                    IconButton(
                      tooltip: 'Jetzt abgleichen',
                      icon: const Icon(Icons.sync),
                      onPressed: () => sync.syncNow().catchError((Object _) {}),
                    )
                  else
                    const Padding(
                      padding: EdgeInsets.all(8),
                      child: Icon(Icons.chevron_right),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              ValueListenableBuilder<SyncStatus>(
                valueListenable: sync.status,
                builder: (context, status, _) {
                  final (icon, color, text) = _describe(status, scheme);
                  final row = Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(icon, color: color, size: 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(text, style: theme.textTheme.bodyLarge),
                      ),
                      const SizedBox(width: 12),
                    ],
                  );
                  if (!status.gone) return row;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      row,
                      const SizedBox(height: 12),
                      FilledButton.tonalIcon(
                        onPressed: () => _removeGone(context, sync),
                        icon: const Icon(Icons.link_off),
                        label: const Text('Aus der App entfernen'),
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  static (IconData, Color, String) _describe(
    SyncStatus status,
    ColorScheme scheme,
  ) {
    final last = status.lastSync;
    final time = last == null
        ? null
        : '${last.hour.toString().padLeft(2, '0')}:'
              '${last.minute.toString().padLeft(2, '0')}';
    return switch (status.phase) {
      SyncPhase.synced => (
        Icons.check_circle_outline,
        scheme.primary,
        status.message ??
            'Alles auf dem neuesten Stand${time == null ? '' : ' ($time Uhr)'}',
      ),
      SyncPhase.syncing ||
      SyncPhase.off => (Icons.sync, scheme.primary, 'Wird abgeglichen …'),
      SyncPhase.offline => (
        Icons.cloud_off_outlined,
        scheme.onSurfaceVariant,
        'Gerade keine Verbindung. Du kannst weiter einkaufen – Änderungen '
            'werden gesendet, sobald wieder Netz da ist.',
      ),
      SyncPhase.error => (
        Icons.error_outline,
        scheme.error,
        status.message ?? 'Beim Abgleichen ist ein Fehler aufgetreten.',
      ),
    };
  }
}

class _NavTile extends StatelessWidget {
  const _NavTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
    leading: Icon(icon, size: 28),
    title: Text(title),
    subtitle: Text(subtitle),
    trailing: const Icon(Icons.chevron_right),
    onTap: onTap,
  );
}

// ------------------------------------------------------------ Mitglieder

enum _MemberAction { promote, demote, remove, leave }

class _MembersPage extends StatefulWidget {
  const _MembersPage({required this.sync});

  final HouseholdSync sync;

  @override
  State<_MembersPage> createState() => _MembersPageState();
}

class _MembersPageState extends State<_MembersPage> {
  late Future<List<Member>>? _members = _load();

  Future<List<Member>>? _load() => widget.sync.api?.members(widget.sync.id);

  void _reload() => setState(() => _members = _load());

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } on ApiException catch (error) {
      if (mounted) _snack(context, error.message);
    }
  }

  Future<void> _act(Member member, _MemberAction action) async {
    final api = widget.sync.api;
    final householdId = widget.sync.id;
    if (api == null) return;
    switch (action) {
      case _MemberAction.promote:
        await _guard(() => api.setRole(householdId, member.accountId, 'owner'));
      case _MemberAction.demote:
        await _guard(
          () => api.setRole(householdId, member.accountId, 'member'),
        );
      case _MemberAction.remove:
        final confirmed = await showConfirmDialog(
          context,
          title: 'Mitglied entfernen?',
          message:
              '${member.email} verliert den Zugriff auf eure Listen. Der '
              'Haushaltsschlüssel wird danach automatisch gewechselt.',
          confirmLabel: 'Entfernen',
        );
        if (!confirmed) return;
        await _guard(() async {
          await api.removeMember(householdId, member.accountId);
          // Sofort abgleichen, damit der Schlüsselwechsel gleich passiert.
          widget.sync.syncNow().catchError((Object _) {});
        });
      case _MemberAction.leave:
        if (await _confirmLeave(context, widget.sync, member.accountId) &&
            mounted) {
          Navigator.pop(context);
        }
        return;
    }
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _Frame(
      title: 'Mitglieder',
      children: [
        Text(
          'Alle Mitglieder sehen und ändern dieselben Listen. Verwalter '
          'können außerdem Mitglieder entfernen und andere zu Verwaltern '
          'machen.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 16),
        _Loaded<List<Member>>(
          future: _members,
          error: 'Mitglieder konnten nicht geladen werden.',
          onRetry: _reload,
          builder: (members) {
            final iAmOwner = members.any((m) => m.me && m.role == 'owner');
            return Column(
              children: [
                for (final m in members)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      m.role == 'owner'
                          ? Icons.admin_panel_settings_outlined
                          : Icons.person_outline,
                    ),
                    title: Text(
                      m.email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${m.role == 'owner' ? 'Verwaltung' : 'Mitglied'}'
                      '${m.me ? ' · du' : ''}',
                    ),
                    trailing: _menu(m, iAmOwner),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _menu(Member member, bool iAmOwner) {
    final actions = <(_MemberAction, String)>[
      if (iAmOwner && !member.me && member.role != 'owner')
        (_MemberAction.promote, 'Zum Verwalter machen'),
      if (iAmOwner && member.role == 'owner')
        (_MemberAction.demote, 'Verwalterrolle entziehen'),
      if (iAmOwner && !member.me)
        (_MemberAction.remove, 'Aus Haushalt entfernen'),
      if (member.me) (_MemberAction.leave, 'Haushalt verlassen'),
    ];
    if (actions.isEmpty) return const SizedBox.shrink();
    return PopupMenuButton<_MemberAction>(
      tooltip: 'Optionen',
      onSelected: (action) => _act(member, action),
      itemBuilder: (_) => [
        for (final (action, label) in actions)
          PopupMenuItem(value: action, child: Text(label)),
      ],
    );
  }
}

/// Fragt nach und verlässt den Haushalt; `true`, wenn verlassen.
Future<bool> _confirmLeave(
  BuildContext context,
  HouseholdSync sync,
  String ownAccountId,
) async {
  final confirmed = await showConfirmDialog(
    context,
    title: 'Haushalt verlassen?',
    message:
        'Du siehst die gemeinsamen Listen danach nicht mehr. Was jetzt auf '
        'diesem Gerät ist, bleibt hier erhalten.',
    confirmLabel: 'Verlassen',
  );
  if (!confirmed) return false;
  try {
    await sync.leaveHousehold(ownAccountId);
    return true;
  } on ApiException catch (error) {
    if (context.mounted) _snack(context, error.message);
    return false;
  }
}

// ---------------------------------------------------------------- Geräte

class _DevicesPage extends StatefulWidget {
  const _DevicesPage({required this.sync});

  final HouseholdSync sync;

  @override
  State<_DevicesPage> createState() => _DevicesPageState();
}

class _DevicesPageState extends State<_DevicesPage> {
  late Future<List<Device>>? _devices = widget.sync.api?.devices();

  void _reload() => setState(() => _devices = widget.sync.api?.devices());

  Future<void> _revoke(Device device) async {
    final api = widget.sync.api;
    if (api == null) return;
    final confirmed = device.recovery
        ? await showConfirmDialog(
            context,
            title: 'Wiederherstellungsschlüssel löschen?',
            message:
                'Der aufgeschriebene Code funktioniert danach nicht mehr. '
                'Verlierst du dann alle Geräte, sind die Listen weg.',
            confirmLabel: 'Löschen',
          )
        : await showConfirmDialog(
            context,
            title: 'Gerät abmelden?',
            message:
                '„${device.name}“ wird nicht mehr abgeglichen. Das ist '
                'richtig, wenn das Gerät verloren, verkauft oder kaputt ist. '
                'Der Haushaltsschlüssel wird danach automatisch gewechselt.',
            confirmLabel: 'Abmelden',
          );
    if (!confirmed) return;
    try {
      await api.revokeDevice(device.id);
      widget.sync.syncNow().catchError((Object _) {});
    } on ApiException catch (error) {
      if (mounted) _snack(context, error.message);
    }
    if (mounted) _reload();
  }

  static String _seen(Device device) {
    if (device.recovery) {
      final at = device.createdAt?.toLocal();
      return at == null
          ? 'Für den Notfall'
          : 'Für den Notfall, angelegt am ${_day(at)}';
    }
    final last = device.lastSeenAt?.toLocal();
    if (last == null) return 'Noch nicht aktiv';
    String two(int v) => v.toString().padLeft(2, '0');
    return 'Zuletzt aktiv am ${two(last.day)}.${two(last.month)}.'
        '${last.year} um ${two(last.hour)}:${two(last.minute)} Uhr';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _Frame(
      title: 'Meine Geräte',
      children: [
        Text(
          'Hier sind alle Geräte, auf denen du mit deinem Konto angemeldet '
          'bist. Ein verlorenes Gerät kannst du hier abmelden.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 16),
        _Loaded<List<Device>>(
          future: _devices,
          error: 'Geräte konnten nicht geladen werden.',
          onRetry: _reload,
          builder: (devices) => Column(
            children: [
              for (final d in devices)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    d.recovery
                        ? Icons.key_outlined
                        : d.name == 'Browser'
                        ? Icons.language
                        : Icons.smartphone_outlined,
                  ),
                  title: Text(d.current ? '${d.name} (dieses Gerät)' : d.name),
                  subtitle: Text(_seen(d)),
                  trailing: d.current
                      ? null
                      : TextButton(
                          onPressed: () => _revoke(d),
                          child: Text(d.recovery ? 'Löschen' : 'Abmelden'),
                        ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------- Weitere Einstellungen

class _MorePage extends StatelessWidget {
  const _MorePage({required this.service, required this.sync});

  final SyncService service;
  final HouseholdSync sync;

  SyncConfig get config => sync.config.value;

  Future<void> _leave(BuildContext context) async {
    final api = sync.api;
    if (api == null) return;
    try {
      final members = await api.members(config.householdId);
      final me = members.firstWhere((m) => m.me);
      if (!context.mounted) return;
      if (await _confirmLeave(context, sync, me.accountId) && context.mounted) {
        Navigator.pop(context);
      }
    } on ApiException catch (error) {
      if (context.mounted) _snack(context, error.message);
    }
  }

  Future<void> _disconnect(BuildContext context) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Verbindung trennen?',
      message:
          'Die Listen bleiben auf diesem Gerät, werden aber nicht mehr '
          'abgeglichen. Du bleibst Mitglied des Haushalts und kannst dich '
          'später wieder verbinden.',
      confirmLabel: 'Trennen',
    );
    if (!confirmed) return;
    await sync.disconnect();
    if (context.mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final error = theme.colorScheme.error;
    return _Frame(
      title: 'Weitere Einstellungen',
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.account_circle_outlined),
          title: const Text('Angemeldet als'),
          subtitle: Text('${config.email} · ${config.server.authority}'),
        ),
        const Divider(height: 32),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.link_off, color: error),
          title: Text('Verbindung trennen', style: TextStyle(color: error)),
          subtitle: const Text(
            'Dieses Gerät gleicht nicht mehr ab. Du bleibst im Haushalt.',
          ),
          onTap: () => _disconnect(context),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.logout, color: error),
          title: Text('Haushalt verlassen', style: TextStyle(color: error)),
          subtitle: const Text(
            'Du gehörst danach nicht mehr zum Haushalt – auf keinem Gerät.',
          ),
          onTap: () => _leave(context),
        ),
      ],
    );
  }
}
