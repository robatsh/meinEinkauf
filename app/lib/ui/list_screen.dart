import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/item_groups.dart';
import '../data/item_input.dart';
import '../data/units.dart';
import '../sync/sync_service.dart';
import 'dialogs.dart';
import 'item_input_bar.dart';
import 'lists_screen.dart';
import 'shopping_mode_screen.dart';
import 'sync_screen.dart';

/// Eine Einkaufsliste mit Schnelleingabe.
class ListScreen extends StatefulWidget {
  const ListScreen({
    super.key,
    required this.db,
    required this.listId,
    this.focusInput = false,
    this.sync,
  });

  final AppDatabase db;
  final String listId;

  /// Für Haushaltszeile und Profil-Symbol; ohne Angabe (Tests) entfallen sie.
  final SyncService? sync;

  /// Eingabefeld sofort aktivieren (z. B. bei einer neuen Liste).
  final bool focusInput;

  @override
  State<ListScreen> createState() => _ListScreenState();
}

class _ListScreenState extends State<ListScreen> {
  late final Stream<ShoppingList?> _list = widget.db.watchList(widget.listId);
  late final Stream<List<Item>> _items = widget.db.watchItems(widget.listId);
  final _inputBar = GlobalKey<ItemInputBarState>();
  ScaffoldMessengerState? _messenger;

  /// „von Anna · abgehakt von dir“ an Artikeln in Haushaltslisten
  /// (Einstellung je Gerät, siehe [ListMenu]).
  bool _showAuthors = true;

  @override
  void initState() {
    super.initState();
    db.setting(showAuthorsKey).then((value) {
      if (mounted && value == '0') setState(() => _showAuthors = false);
    });
    db.setting(listHintKey).then((value) {
      if (mounted && value == null) setState(() => _showHint = true);
    });
  }

  /// Kurze Bedienhilfe über der Liste, bis man sie wegtippt.
  bool _showHint = false;

  Future<void> _hideHint() async {
    setState(() => _showHint = false);
    await db.setSetting(listHintKey, '1');
  }

  Future<void> _toggleAuthors() async {
    setState(() => _showAuthors = !_showAuthors);
    await db.setSetting(showAuthorsKey, _showAuthors ? null : '0');
  }

  /// Eigenes Konto im Haushalt der Liste, für „dir“ statt des Namens.
  String? _me(ShoppingList? list) {
    final household = list?.household;
    if (household == null) return null;
    return widget.sync?.household(household)?.config.value.email;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _messenger = ScaffoldMessenger.maybeOf(context);
  }

  @override
  void dispose() {
    // „Rückgängig“ gehört zu dieser Liste: nicht auf die Startseite mitnehmen.
    _messenger?.hideCurrentSnackBar();
    super.dispose();
  }

  AppDatabase get db => widget.db;

  Future<void> _add(String name, double? quantity, Unit? unit) {
    return db.addItem(widget.listId, name, quantity: quantity, unit: unit);
  }

  Future<void> _edit(Item item) async {
    // Sonst springt die Tastatur nach dem Dialog wieder auf.
    _inputBar.currentState?.unfocus();
    final result = await showItemDialog(context, item);
    switch (result) {
      case ItemSaved(:final name, :final quantity, :final unit):
        await db.updateItem(
          item.id,
          name: name,
          quantity: quantity,
          unit: unit,
        );
      case ItemDeleted():
        await _delete([item.id], '„${item.name}“ gelöscht');
      case null:
        break;
    }
  }

  /// Mehrere Wünsche in einer Zeile: erst den Eintrag wählen.
  Future<void> _editGroup(ItemGroup group) async {
    if (group.items.length == 1) return _edit(group.first);
    _inputBar.currentState?.unfocus();
    final item = await showModalBottomSheet<Item>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(
                '${group.name}: welcher Wunsch?',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            for (final item in group.items)
              ListTile(
                leading: Icon(
                  item.apiKeyId != null
                      ? Icons.apps_outlined
                      : Icons.person_outline,
                ),
                title: Text(item.requestedBy ?? 'Selbst eingetragen'),
                trailing: Text(formatAmount(item.quantity, item.unit)),
                onTap: () => Navigator.pop(context, item),
              ),
          ],
        ),
      ),
    );
    if (item != null) await _edit(item);
  }

  Future<void> _toggle(ItemGroup group) async {
    final checked = !group.checked;
    for (final id in group.ids) {
      await db.setChecked(id, checked);
    }
  }

  Future<void> _delete(List<String> ids, String message) async {
    if (ids.isEmpty) return;
    await db.deleteItems(ids);
    _showUndo(message, () => db.restoreItems(ids));
  }

  Future<void> _removeChecked() async {
    final ids = await db.removeChecked(widget.listId);
    if (ids.isEmpty) return;
    _showUndo(
      ids.length == 1 ? '1 Artikel entfernt' : '${ids.length} Artikel entfernt',
      () => db.restoreItems(ids),
    );
  }

  void _showUndo(String message, VoidCallback undo) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          action: SnackBarAction(label: 'Rückgängig', onPressed: undo),
          // Mit Aktion bliebe der Hinweis sonst stehen (Flutter: persist).
          persist: false,
          duration: const Duration(seconds: 5),
        ),
      );
  }

  /// Listenname, darunter der Haushalt mit Zustand; antippen öffnet ihn.
  Widget _title(BuildContext context, ShoppingList? list) {
    final name = Text(list?.name ?? '', overflow: TextOverflow.ellipsis);
    final sync = widget.sync;
    final household = list?.household == null
        ? null
        : sync?.household(list!.household!);
    final theme = Theme.of(context);
    if (list == null) return name;
    if (sync == null || household == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          name,
          Text(
            list.household == null
                ? 'Nur auf diesem Gerät'
                : 'Haushalt nicht verbunden',
            style: theme.textTheme.bodySmall,
          ),
        ],
      );
    }
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => openHousehold(context, sync, household),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          name,
          ValueListenableBuilder<SyncStatus>(
            valueListenable: household.status,
            builder: (context, status, _) => Text(
              // Nur Abweichungen nennen, sonst reicht der Haushalt.
              [
                'Haushalt: ${household.config.value.householdName}',
                switch (status.phase) {
                  SyncPhase.offline => 'offline',
                  SyncPhase.error => 'Problem beim Abgleichen',
                  _ => null,
                },
              ].nonNulls.join(' · '),
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: status.phase == SyncPhase.error
                    ? theme.colorScheme.error
                    : theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _openShoppingMode(ShoppingList list) {
    _inputBar.currentState?.unfocus();
    // Wie in der Liste: Namen nur bei Haushaltslisten und wenn eingeschaltet.
    final showAuthors = _showAuthors && list.household != null;
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ShoppingModeScreen(
          db: db,
          listId: widget.listId,
          title: list.name,
          showAuthors: showAuthors,
          me: showAuthors ? _me(list) : null,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<ShoppingList?>(
      stream: _list,
      builder: (context, listSnapshot) {
        final list = listSnapshot.data;
        return StreamBuilder<List<Item>>(
          stream: _items,
          builder: (context, itemSnapshot) {
            final items = itemSnapshot.data;
            final open = groupItems(items?.where((i) => !i.checked) ?? []);
            final done = groupItems(items?.where((i) => i.checked) ?? []);
            return Scaffold(
              appBar: AppBar(
                title: _title(context, list),
                actions: [
                  if (list != null)
                    ListMenu(
                      db: db,
                      list: list,
                      itemCount: items?.length ?? 0,
                      onDeleted: () => Navigator.pop(context),
                      showAuthors: list.household == null ? null : _showAuthors,
                      onToggleAuthors: _toggleAuthors,
                      households: {
                        for (final h
                            in widget.sync?.households.value ??
                                const <HouseholdSync>[])
                          h.id: h.config.value.householdName,
                      },
                    ),
                  if (widget.sync != null) ProfileButton(sync: widget.sync!),
                  const SizedBox(width: 4),
                ],
              ),
              body: Column(
                children: [
                  Expanded(
                    child: items == null
                        ? const Center(child: CircularProgressIndicator())
                        : items.isEmpty
                        ? const _EmptyList()
                        : ListView(
                            children: [
                              if (_showHint) _Hint(onClose: _hideHint),
                              for (final group in open) _groupTile(group, list),
                              if (done.isNotEmpty)
                                _DoneHeader(
                                  count: done.length,
                                  onRemove: _removeChecked,
                                ),
                              for (final group in done) _groupTile(group, list),
                            ],
                          ),
                  ),
                  // Beschriftet statt nur Symbol in der Titelleiste, damit
                  // man den Einkaufsmodus ohne Vorwissen findet. Bei offener
                  // Tastatur ausgeblendet, damit die Eingabe Platz hat.
                  if (list != null &&
                      open.isNotEmpty &&
                      MediaQuery.viewInsetsOf(context).bottom == 0)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                      child: SizedBox(
                        width: double.infinity,
                        child: FilledButton.tonalIcon(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(52),
                            textStyle: Theme.of(context).textTheme.titleMedium,
                          ),
                          icon: const Icon(Icons.shopping_cart_outlined),
                          label: const Text('Einkaufen'),
                          onPressed: () => _openShoppingMode(list),
                        ),
                      ),
                    ),
                  ItemInputBar(
                    key: _inputBar,
                    onAdd: _add,
                    autofocus: widget.focusInput,
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _groupTile(ItemGroup group, ShoppingList? list) {
    final theme = Theme.of(context);
    final amount = group.amount;
    final authors = _showAuthors && list?.household != null
        ? group.authors(_me(list))
        : null;
    final breakdown = [group.breakdown, authors].nonNulls.join(' · ').ifEmpty;
    final checked = group.checked;
    final muted = theme.colorScheme.onSurfaceVariant;
    return Dismissible(
      key: ValueKey(group.ids.join()),
      background: Container(
        color: theme.colorScheme.errorContainer,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Icon(
          Icons.delete_outline,
          color: theme.colorScheme.onErrorContainer,
        ),
      ),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => _delete(group.ids, '„${group.name}“ gelöscht'),
      child: ListTile(
        leading: Checkbox(value: checked, onChanged: (_) => _toggle(group)),
        title: Text(
          group.name,
          style: checked
              ? TextStyle(decoration: TextDecoration.lineThrough, color: muted)
              : null,
        ),
        // Menge immer unter dem Namen, auch wenn keine angegeben ist.
        subtitle: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              amount.isEmpty ? 'keine Menge' : amount,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: amount.isEmpty || checked
                    ? muted
                    : theme.colorScheme.primary,
                fontStyle: amount.isEmpty ? FontStyle.italic : null,
              ),
            ),
            if (breakdown != null)
              Text(
                breakdown,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
          ],
        ),
        // Bearbeiten sichtbar als Knopf; langes Drücken geht weiterhin.
        trailing: IconButton(
          tooltip: '„${group.name}“ bearbeiten',
          icon: const Icon(Icons.edit_outlined),
          color: muted,
          onPressed: () => _editGroup(group),
        ),
        contentPadding: const EdgeInsetsDirectional.only(start: 16, end: 4),
        onTap: () => _toggle(group),
        onLongPress: () => _editGroup(group),
      ),
    );
  }
}

class _DoneHeader extends StatelessWidget {
  const _DoneHeader({required this.count, required this.onRemove});

  final int count;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Erledigt ($count)',
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          TextButton.icon(
            onPressed: onRemove,
            icon: const Icon(Icons.delete_sweep_outlined),
            label: const Text('Entfernen'),
          ),
        ],
      ),
    );
  }
}

/// Einstellung: Bedienhilfe über der Liste wurde weggetippt.
const listHintKey = 'ui.list_hint_seen';

/// Bedienhilfe, damit niemand die Gesten zufällig finden muss.
class _Hint extends StatelessWidget {
  const _Hint({required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyLarge?.copyWith(
      color: theme.colorScheme.onSecondaryContainer,
    );
    Widget line(IconData icon, String text) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Icon(icon, color: theme.colorScheme.onSecondaryContainer),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: style)),
        ],
      ),
    );
    return Card(
      color: theme.colorScheme.secondaryContainer,
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('So geht’s', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            line(Icons.check_box_outlined, 'Artikel antippen: abhaken'),
            line(Icons.edit_outlined, 'Stift antippen: ändern oder löschen'),
            line(Icons.swipe_left, 'Nach links wischen: löschen'),
            line(
              Icons.shopping_cart_outlined,
              '„Einkaufen“ unten: große Felder für den Laden',
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: onClose,
                child: const Text('Verstanden'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyList extends StatelessWidget {
  const _EmptyList();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Text(
          'Die Liste ist leer.\n\n'
          'Unten Artikel eintippen, Menge und Einheit sind optional.\n'
          'Antippen hakt ab, der Stift ändert, wischen löscht.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

extension on String {
  String? get ifEmpty => isEmpty ? null : this;
}
