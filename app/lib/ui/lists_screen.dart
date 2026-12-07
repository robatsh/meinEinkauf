import 'package:material_ui/material_ui.dart';
import 'package:mein_einkauf_shared/mein_einkauf_shared.dart';

import '../data/database.dart';
import '../sync/sync_service.dart';
import 'dialogs.dart';
import 'list_screen.dart';
import 'review_screen.dart';
import 'sync_screen.dart';

/// Startseite: alle Einkaufslisten.
class ListsScreen extends StatefulWidget {
  const ListsScreen({
    super.key,
    required this.db,
    required this.sync,
    this.invite,
    this.passwordReset,
  });

  final AppDatabase db;
  final SyncService sync;

  /// Link zum Zurücksetzen des Passworts (Webversion).
  final PasswordResetStart? passwordReset;

  /// Einladungslink, mit dem die App geöffnet wurde (Webversion).
  final InviteLink? invite;

  @override
  State<ListsScreen> createState() => _ListsScreenState();
}

class _ListsScreenState extends State<ListsScreen> {
  // Einmal anlegen, nicht bei jedem build – sonst startet die Abfrage bei
  // jedem Neuzeichnen von vorn und die Ladeanzeige blitzt auf.
  late final Stream<List<ListSummary>> _summaries = db.watchListSummaries();

  AppDatabase get db => widget.db;

  @override
  void initState() {
    super.initState();
    final invite = widget.invite;
    if (invite != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) openSyncScreen(context, widget.sync, invite: invite);
      });
    }
    final reset = widget.passwordReset;
    if (reset != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        final password = await openPasswordReset(
          context,
          server: reset.server,
          token: reset.token,
        );
        if (password != null && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Passwort geändert. Melde dich auf deinen Geräten mit dem '
                'neuen Passwort an.',
              ),
            ),
          );
        }
      });
    }
  }

  void _open(BuildContext context, String listId, {bool isNew = false}) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ListScreen(
          db: db,
          listId: listId,
          focusInput: isNew,
          sync: widget.sync,
        ),
      ),
    );
  }

  /// Zuletzt gewählter Speicherort neuer Listen (Haushalts-ID, leer = nur
  /// auf diesem Gerät); wird beim nächsten Mal vorgeschlagen.
  static const _lastStorageKey = 'lists.last_storage';

  Future<void> _create(BuildContext context) async {
    final last = await db.setting(_lastStorageKey);
    if (!context.mounted) return;
    final result = await showCreateListDialog(context, {
      for (final h in widget.sync.households.value)
        h.id: h.config.value.householdName,
    }, suggested: last);
    if (result == null || !context.mounted) return;
    await db.setSetting(_lastStorageKey, result.household ?? '');
    final id = await db.createList(result.name, household: result.household);
    if (context.mounted) _open(context, id, isNew: true);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<HouseholdSync>>(
      valueListenable: widget.sync.households,
      builder: (context, households, _) => _build(context, households),
    );
  }

  Widget _build(BuildContext context, List<HouseholdSync> households) {
    return StreamBuilder<List<ListSummary>>(
      stream: _summaries,
      builder: (context, snapshot) {
        final lists = snapshot.data;
        return Scaffold(
          appBar: AppBar(
            title: const Text('Meine Listen'),
            actions: [
              IconButton(
                tooltip: 'Rückblick',
                icon: const Icon(Icons.insights_outlined),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => ReviewScreen(db: widget.db),
                  ),
                ),
              ),
              ProfileButton(sync: widget.sync),
              const SizedBox(width: 4),
            ],
          ),
          floatingActionButton: (lists == null || lists.isEmpty)
              ? null
              : FloatingActionButton.extended(
                  onPressed: () => _create(context),
                  icon: const Icon(Icons.add),
                  label: const Text('Neue Liste'),
                ),
          body: _body(context, lists, households),
        );
      },
    );
  }

  Widget _body(
    BuildContext context,
    List<ListSummary>? lists,
    List<HouseholdSync> households,
  ) {
    if (lists == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (lists.isEmpty) {
      return _EmptyState(onCreate: () => _create(context));
    }
    // Nach Haushalt gruppieren; lokale Listen (und solche eines nicht mehr
    // verbundenen Haushalts) zuletzt.
    final names = {
      for (final h in households) h.id: h.config.value.householdName,
    };
    final groups = <(HouseholdSync?, List<ListSummary>)>[
      for (final h in households)
        (
          h,
          [
            for (final s in lists)
              if (s.list.household == h.id) s,
          ],
        ),
      (
        null,
        [
          for (final s in lists)
            if (!names.containsKey(s.list.household)) s,
        ],
      ),
    ];
    final headers =
        households.length > 1 ||
        (households.length == 1 && groups.last.$2.isNotEmpty);
    final theme = Theme.of(context);
    final rows = <Widget>[
      for (final (household, group) in groups)
        if (group.isNotEmpty) ...[
          if (headers)
            InkWell(
              onTap: household == null
                  ? null
                  : () => openHousehold(context, widget.sync, household),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
                child: Row(
                  children: [
                    Icon(
                      household == null
                          ? Icons.smartphone_outlined
                          : Icons.home_outlined,
                      size: 20,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        household == null
                            ? 'Weitere Listen'
                            : names[household.id]!,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ),
                    if (household != null)
                      Icon(
                        Icons.chevron_right,
                        size: 20,
                        color: theme.colorScheme.primary,
                      ),
                  ],
                ),
              ),
            ),
          for (final summary in group)
            _tile(context, summary, storage: !headers),
        ],
    ];
    return ListView(padding: const EdgeInsets.only(bottom: 88), children: rows);
  }

  /// [storage]: Speicherort nennen (nur ohne Gruppenüberschriften, sonst
  /// steht er schon darüber).
  Widget _tile(
    BuildContext context,
    ListSummary summary, {
    required bool storage,
  }) => ListTile(
    leading: const Icon(Icons.list_alt),
    title: Text(summary.list.name),
    subtitle: Text(
      storage
          ? '${_storageLabel(summary.list)} · ${_describe(summary)}'
          : _describe(summary),
    ),
    onTap: () => _open(context, summary.list.id),
    trailing: ListMenu(
      db: db,
      list: summary.list,
      itemCount: summary.totalCount,
      households: {
        for (final h in widget.sync.households.value)
          h.id: h.config.value.householdName,
      },
    ),
  );

  String _storageLabel(ShoppingList list) {
    final id = list.household;
    if (id == null) return 'Nur auf diesem Gerät';
    final household = widget.sync.household(id);
    return household == null
        ? 'Haushalt nicht verbunden'
        : 'Haushalt: ${household.config.value.householdName}';
  }

  static String _describe(ListSummary s) {
    if (s.totalCount == 0) return 'Leer';
    if (s.openCount == 0) return 'Alles erledigt';
    return '${s.openCount} offen · ${s.totalCount} gesamt';
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onCreate});

  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.shopping_basket_outlined,
              size: 72,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text('Noch keine Einkaufsliste', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            const Text(
              'Lege deine erste Liste an, z. B. „Wocheneinkauf“.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: onCreate,
              icon: const Icon(Icons.add),
              label: const Text('Liste anlegen'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Menü „Umbenennen / Löschen“ für eine Liste.
class ListMenu extends StatelessWidget {
  const ListMenu({
    super.key,
    required this.db,
    required this.list,
    required this.itemCount,
    this.onDeleted,
    this.households = const {},
    this.showAuthors,
    this.onToggleAuthors,
  });

  final AppDatabase db;
  final ShoppingList list;
  final int itemCount;
  final VoidCallback? onDeleted;

  /// Namen an Artikeln gerade sichtbar? `null` = kein Menüpunkt (lokale
  /// Liste).
  final bool? showAuthors;
  final VoidCallback? onToggleAuthors;

  /// Verbundene Haushalte (ID → Name); leer = kein „Verschieben“.
  final Map<String, String> households;

  /// Ziele außer dem aktuellen; `null` = nur auf diesem Gerät.
  List<(String?, String)> get _targets => [
    for (final MapEntry(key: id, value: name) in households.entries)
      if (id != list.household) (id, name),
    if (list.household != null) (null, 'Nur auf diesem Gerät'),
  ];

  Future<void> _move(BuildContext context) async {
    final target = await showDialog<(String?, String)>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text('„${list.name}“ verschieben nach'),
        children: [
          for (final t in _targets)
            SimpleDialogOption(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              onPressed: () => Navigator.pop(context, t),
              child: Row(
                children: [
                  Icon(
                    t.$1 == null
                        ? Icons.phone_android_outlined
                        : Icons.home_outlined,
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(
                      t.$2,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    if (target == null || !context.mounted) return;
    final from = households[list.household];
    if (list.household != null) {
      final confirmed = await showConfirmDialog(
        context,
        title: 'Liste verschieben?',
        message:
            '„${list.name}“ verschwindet für alle anderen in '
            '„${from ?? 'diesem Haushalt'}“'
            '${target.$1 == null ? ' und bleibt nur auf diesem Gerät.' : ' und erscheint in „${target.$2}“.'}',
        confirmLabel: 'Verschieben',
      );
      if (!confirmed) return;
    }
    await db.moveList(list.id, target.$1);
  }

  Future<void> _rename(BuildContext context) async {
    final name = await showNameDialog(
      context,
      title: 'Liste umbenennen',
      confirmLabel: 'Speichern',
      initial: list.name,
    );
    if (name != null) await db.renameList(list.id, name);
  }

  Future<void> _delete(BuildContext context) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Liste löschen?',
      message: itemCount == 0
          ? '„${list.name}“ wird gelöscht.'
          : '„${list.name}“ und ihre $itemCount Artikel werden gelöscht.',
      confirmLabel: 'Löschen',
    );
    if (!confirmed) return;
    onDeleted?.call();
    await db.deleteList(list.id);
  }

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<VoidCallback>(
      tooltip: 'Listenoptionen',
      onSelected: (action) => action(),
      // Bewusst den äußeren context verwenden: der des Menüs ist nach dem
      // Schließen nicht mehr gültig.
      itemBuilder: (_) => [
        PopupMenuItem(
          value: () => _rename(context),
          child: const Text('Umbenennen'),
        ),
        if (_targets.isNotEmpty && households.isNotEmpty)
          PopupMenuItem(
            value: () => _move(context),
            child: const Text('Verschieben …'),
          ),
        if (showAuthors != null && onToggleAuthors != null)
          PopupMenuItem(
            value: onToggleAuthors,
            child: Text(
              showAuthors!
                  ? 'Namen an Artikeln ausblenden'
                  : 'Namen an Artikeln zeigen',
            ),
          ),
        PopupMenuItem(
          value: () => _delete(context),
          child: const Text('Liste löschen'),
        ),
      ],
    );
  }
}
