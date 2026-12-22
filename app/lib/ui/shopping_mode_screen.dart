import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/item_groups.dart';
import '../platform/system.dart';

/// Einkaufsmodus: große Felder zum Abhaken, Bildschirm bleibt an.
class ShoppingModeScreen extends StatefulWidget {
  const ShoppingModeScreen({
    super.key,
    required this.db,
    required this.listId,
    required this.title,
    this.showAuthors = false,
    this.me,
  });

  final AppDatabase db;
  final String listId;
  final String title;

  /// Wer eingetragen und wer abgehakt hat (nur Haushaltslisten, Schalter
  /// „Namen an Artikeln“ wie in der Listenansicht).
  final bool showAuthors;

  /// Eigenes Konto im Haushalt, damit „dir“ statt des Namens erscheint.
  final String? me;

  @override
  State<ShoppingModeScreen> createState() => _ShoppingModeScreenState();
}

class _ShoppingModeScreenState extends State<ShoppingModeScreen> {
  late final Stream<List<Item>> _items = widget.db.watchItems(widget.listId);

  @override
  void initState() {
    super.initState();
    SystemBridge.keepScreenOn(true);
  }

  @override
  void dispose() {
    SystemBridge.keepScreenOn(false);
    super.dispose();
  }

  Future<void> _finish() async {
    await widget.db.removeChecked(widget.listId);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return StreamBuilder<List<Item>>(
      stream: _items,
      builder: (context, snapshot) {
        final all = snapshot.data ?? const <Item>[];
        // Gleiche Artikel (z. B. Wünsche von Arthur und Oma) als eine Kachel.
        final items = [
          ...groupItems(all.where((i) => !i.checked)),
          ...groupItems(all.where((i) => i.checked)),
        ];
        final doneCount = items.where((g) => g.checked).length;
        final allDone = items.isNotEmpty && doneCount == items.length;
        return Scaffold(
          appBar: AppBar(
            title: Text(widget.title),
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(28),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: LinearProgressIndicator(
                        value: items.isEmpty ? 0 : doneCount / items.length,
                        minHeight: 8,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      '$doneCount / ${items.length}',
                      style: theme.textTheme.titleMedium,
                    ),
                  ],
                ),
              ),
            ),
          ),
          body: ListView.separated(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 100),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) => _BigItem(
              group: items[index],
              authors: widget.showAuthors
                  ? items[index].authors(widget.me)
                  : null,
              onTap: () async {
                final group = items[index];
                for (final id in group.ids) {
                  await widget.db.setChecked(id, !group.checked);
                }
              },
            ),
          ),
          floatingActionButtonLocation:
              FloatingActionButtonLocation.centerFloat,
          floatingActionButton: allDone
              ? FloatingActionButton.extended(
                  onPressed: _finish,
                  icon: const Icon(Icons.done_all),
                  label: const Text('Einkauf fertig – Erledigtes entfernen'),
                )
              : null,
        );
      },
    );
  }
}

class _BigItem extends StatelessWidget {
  const _BigItem({required this.group, required this.onTap, this.authors});

  final ItemGroup group;
  final VoidCallback onTap;

  /// „von Anna · abgehakt von dir“; `null` blendet die Zeile aus.
  final String? authors;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final amount = group.amount;
    // Wie in der Listenansicht: Wünsche und Namen in einer kleinen Zeile.
    final breakdown = [group.breakdown, authors].nonNulls.join(' · ');
    final checked = group.checked;
    final fg = checked ? scheme.onSurfaceVariant : scheme.onSurface;
    return Material(
      color: checked
          ? scheme.surfaceContainerLow
          : scheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 76),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Icon(
                  checked ? Icons.check_circle : Icons.radio_button_unchecked,
                  size: 36,
                  color: checked ? scheme.primary : scheme.outline,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        group.name,
                        style: text.headlineSmall?.copyWith(
                          color: fg,
                          decoration: checked
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                      // Menge immer sichtbar, auch wenn keine angegeben ist.
                      Text(
                        amount.isEmpty ? 'keine Menge' : amount,
                        style: text.titleMedium?.copyWith(
                          color: amount.isEmpty || checked
                              ? scheme.onSurfaceVariant
                              : scheme.primary,
                          fontWeight: amount.isEmpty ? null : FontWeight.w600,
                          fontStyle: amount.isEmpty ? FontStyle.italic : null,
                        ),
                      ),
                      if (breakdown.isNotEmpty)
                        Text(
                          breakdown,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
