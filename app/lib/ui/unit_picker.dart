import 'package:material_ui/material_ui.dart';

import '../data/units.dart';

/// Kompakte Einheiten-Auswahl: zeigt die gewählte Einheit, öffnet ein Menü
/// mit dem Katalog.
class UnitPicker extends StatelessWidget {
  const UnitPicker({super.key, required this.value, required this.onChanged});

  final Unit? value;
  final ValueChanged<Unit?> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MenuAnchor(
      menuChildren: [
        MenuItemButton(
          onPressed: () => onChanged(null),
          child: const Text('Keine Einheit'),
        ),
        const Divider(height: 1),
        for (final unit in Unit.values)
          MenuItemButton(
            onPressed: () => onChanged(unit),
            trailingIcon: unit == value
                ? const Icon(Icons.check, size: 18)
                : null,
            child: Text(unit.label),
          ),
      ],
      builder: (context, controller, _) => Tooltip(
        message: 'Einheit',
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () =>
              controller.isOpen ? controller.close() : controller.open(),
          child: Container(
            constraints: const BoxConstraints(minWidth: 64, minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  value?.label ?? 'Einh.',
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: value == null
                        ? theme.colorScheme.onSurfaceVariant
                        : theme.colorScheme.onSurface,
                  ),
                ),
                Icon(
                  Icons.arrow_drop_down,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
