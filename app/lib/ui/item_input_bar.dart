import 'package:material_ui/material_ui.dart';

import '../data/item_input.dart';
import '../data/units.dart';
import 'unit_picker.dart';

typedef AddItem = Future<void> Function(
  String name,
  double? quantity,
  Unit? unit,
);

/// Eingabezeile unter der Liste: Artikel, Menge, Einheit.
///
/// Enter im Artikelfeld fügt sofort hinzu – die meisten Artikel brauchen
/// keine Menge. Wer „2 kg Mehl“ in das Artikelfeld tippt, bekommt Menge und
/// Einheit trotzdem in die eigenen Felder zerlegt.
class ItemInputBar extends StatefulWidget {
  const ItemInputBar({super.key, required this.onAdd, this.autofocus = false});

  final AddItem onAdd;
  final bool autofocus;

  @override
  State<ItemInputBar> createState() => ItemInputBarState();
}

class ItemInputBarState extends State<ItemInputBar> {
  final _name = TextEditingController();
  final _quantity = TextEditingController();
  final _nameFocus = FocusNode();
  Unit? _unit;

  @override
  void dispose() {
    _name.dispose();
    _quantity.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  /// Tastatur schließen (z. B. vor dem Einkaufsmodus).
  void unfocus() => FocusScope.of(context).unfocus();

  Future<void> _submit() async {
    var name = _name.text.trim();
    if (name.isEmpty) return;
    var quantity = parseQuantity(_quantity.text);
    var unit = _unit;
    if (quantity == null && unit == null) {
      final parsed = parseItemInput(name);
      (name, quantity, unit) = (parsed.name, parsed.quantity, parsed.unit);
    }
    _name.clear();
    _quantity.clear();
    setState(() => _unit = null);
    _nameFocus.requestFocus();
    await widget.onAdd(name, quantity, unit);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    InputDecoration decoration(String hint) => InputDecoration(
      hintText: hint,
      filled: true,
      fillColor: scheme.surfaceContainerHighest,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide.none,
      ),
    );

    return Material(
      color: scheme.surfaceContainer,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
          // IntrinsicHeight + stretch: alle Felder gleich hoch.
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: TextField(
                    controller: _name,
                    focusNode: _nameFocus,
                    autofocus: widget.autofocus,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.send,
                    decoration: decoration('Artikel'),
                    onSubmitted: (_) => _submit(),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 76,
                  child: TextField(
                    controller: _quantity,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    textInputAction: TextInputAction.send,
                    textAlign: TextAlign.center,
                    decoration: decoration('Menge').copyWith(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 14,
                      ),
                    ),
                    onSubmitted: (_) => _submit(),
                  ),
                ),
                const SizedBox(width: 8),
                UnitPicker(
                  value: _unit,
                  onChanged: (unit) => setState(() => _unit = unit),
                ),
                const SizedBox(width: 4),
                Center(
                  child: IconButton.filled(
                    tooltip: 'Hinzufügen',
                    onPressed: _submit,
                    icon: const Icon(Icons.add),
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
