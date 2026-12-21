import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/item_input.dart';
import '../data/units.dart';

/// Fragt einen Namen ab; `null` bei Abbruch oder leerer Eingabe.
Future<String?> showNameDialog(
  BuildContext context, {
  required String title,
  required String confirmLabel,
  String initial = '',
}) async {
  final result = await showDialog<({String name, String? household})>(
    context: context,
    builder: (context) =>
        _NameDialog(title: title, confirmLabel: confirmLabel, initial: initial),
  );
  return result?.name;
}

/// Name und Speicherort einer neuen Liste. [households]: verbundene
/// Haushalte (ID → Name); [suggested]: vorausgewählter Haushalt, sonst
/// „Nur auf diesem Gerät“.
Future<({String name, String? household})?> showCreateListDialog(
  BuildContext context,
  Map<String, String> households, {
  String? suggested,
}) => showDialog<({String name, String? household})>(
  context: context,
  builder: (context) => _NameDialog(
    title: 'Neue Liste',
    confirmLabel: 'Anlegen',
    initial: '',
    households: households,
    suggested: households.containsKey(suggested) ? suggested : null,
  ),
);

/// Eigenes Widget, damit der Controller erst freigegeben wird, wenn der
/// Dialog samt Ausblend-Animation wirklich verschwunden ist.
class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.confirmLabel,
    required this.initial,
    this.households,
    this.suggested,
  });

  final String title;
  final String confirmLabel;
  final String initial;
  final Map<String, String>? households;
  final String? suggested;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  late String? _household = widget.suggested;

  void _save() {
    final name = _controller.text.trim();
    if (name.isEmpty) return;
    Navigator.pop(context, (name: name, household: _household));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final households = widget.households;
    return AlertDialog(
      title: Text(widget.title),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Name'),
            onSubmitted: (_) => _save(),
          ),
          if (households != null) ...[
            const SizedBox(height: 16),
            if (households.isEmpty)
              const Text('Speicherort: Nur auf diesem Gerät')
            else ...[
              Text(
                'Speicherort',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(height: 4),
              _StorageOption(
                icon: Icons.smartphone_outlined,
                title: 'Nur auf diesem Gerät',
                subtitle:
                    'Siehst nur du. Teilen geht später im Menü der '
                    'Liste.',
                selected: _household == null,
                onTap: () => setState(() => _household = null),
              ),
              for (final entry in households.entries)
                _StorageOption(
                  icon: Icons.home_outlined,
                  title: 'Haushalt: ${entry.value}',
                  subtitle: 'Alle im Haushalt sehen und bearbeiten sie.',
                  selected: _household == entry.key,
                  onTap: () => setState(() => _household = entry.key),
                ),
            ],
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Abbrechen'),
        ),
        FilledButton(onPressed: _save, child: Text(widget.confirmLabel)),
      ],
    );
  }
}

/// Eine wählbare Zeile für den Speicherort.
class _StorageOption extends StatelessWidget {
  const _StorageOption({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Semantics(
        selected: selected,
        inMutuallyExclusiveGroup: true,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(
              color: selected ? scheme.primary : scheme.outlineVariant,
              width: selected ? 2 : 1,
            ),
          ),
          selected: selected,
          selectedTileColor: scheme.primaryContainer.withValues(alpha: 0.4),
          leading: Icon(icon),
          title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(subtitle),
          trailing: selected
              ? Icon(Icons.check_circle, color: scheme.primary)
              : null,
          onTap: onTap,
        ),
      ),
    );
  }
}

Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

sealed class ItemEditResult {}

class ItemSaved extends ItemEditResult {
  ItemSaved(this.name, this.quantity, this.unit);
  final String name;
  final double? quantity;
  final Unit? unit;
}

class ItemDeleted extends ItemEditResult {}

/// Dialog zum Bearbeiten eines Artikels.
Future<ItemEditResult?> showItemDialog(BuildContext context, Item item) {
  return showDialog<ItemEditResult>(
    context: context,
    builder: (context) => _ItemDialog(item: item),
  );
}

class _ItemDialog extends StatefulWidget {
  const _ItemDialog({required this.item});

  final Item item;

  @override
  State<_ItemDialog> createState() => _ItemDialogState();
}

class _ItemDialogState extends State<_ItemDialog> {
  late final _name = TextEditingController(text: widget.item.name);
  late final _quantity = TextEditingController(
    text: widget.item.quantity == null
        ? ''
        : formatNumber(widget.item.quantity!),
  );
  late Unit? _unit = widget.item.unit;

  @override
  void dispose() {
    _name.dispose();
    _quantity.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    Navigator.pop(
      context,
      ItemSaved(name, parseQuantity(_quantity.text), _unit),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Artikel bearbeiten'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Artikel'),
            ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    controller: _quantity,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(labelText: 'Menge'),
                    onSubmitted: (_) => _save(),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButtonFormField<Unit?>(
                    initialValue: _unit,
                    decoration: const InputDecoration(labelText: 'Einheit'),
                    items: [
                      const DropdownMenuItem(value: null, child: Text('–')),
                      for (final unit in Unit.values)
                        DropdownMenuItem(value: unit, child: Text(unit.label)),
                    ],
                    onChanged: (unit) => setState(() => _unit = unit),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      // Löschen links und beschriftet, damit man es nicht suchen muss.
      actionsAlignment: MainAxisAlignment.spaceBetween,
      actions: [
        TextButton.icon(
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.error,
          ),
          onPressed: () => Navigator.pop(context, ItemDeleted()),
          icon: const Icon(Icons.delete_outline),
          label: const Text('Löschen'),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Abbrechen'),
            ),
            const SizedBox(width: 8),
            FilledButton(onPressed: _save, child: const Text('Speichern')),
          ],
        ),
      ],
    );
  }
}
