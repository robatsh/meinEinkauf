part of 'sync_screen.dart';

// ------------------------------------------------------- Verbundene Apps

String _day(DateTime time) {
  final t = time.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(t.day)}.${two(t.month)}.${t.year}';
}

/// Listen dieses Haushalts (ID → Name) für die Anzeige der Keys.
Stream<Map<String, String>> _householdLists(HouseholdSync sync) =>
    sync.db.watchListSummaries().map(
      (lists) => {
        for (final s in lists)
          if (s.list.household == sync.id) s.list.id: s.list.name,
      },
    );

const _feedbackExplanation =
    'Die App erfährt dann, ob und wann ein Artikel gekauft oder gelöscht '
    'wurde. Das verrät Einkaufsgewohnheiten – nur einschalten, wenn du der '
    'App vertraust.';

/// API-Keys des Haushalts: andere Apps setzen damit Artikel auf eine Liste.
class _ApiKeysPage extends StatefulWidget {
  const _ApiKeysPage({required this.sync});

  final HouseholdSync sync;

  @override
  State<_ApiKeysPage> createState() => _ApiKeysPageState();
}

typedef _KeysAndRole = ({List<ApiKeyInfo> keys, bool owner});

class _ApiKeysPageState extends State<_ApiKeysPage> {
  late Future<_KeysAndRole>? _data = _load();
  late final Stream<Map<String, String>> _lists = _householdLists(widget.sync);

  Future<_KeysAndRole>? _load() {
    final api = widget.sync.api;
    if (api == null) return null;
    return () async {
      final results = await Future.wait([
        api.apiKeys(widget.sync.id),
        api.members(widget.sync.id),
      ]);
      final members = results[1] as List<Member>;
      return (
        keys: results[0] as List<ApiKeyInfo>,
        owner: members.any((m) => m.me && m.role == 'owner'),
      );
    }();
  }

  void _reload() => setState(() => _data = _load());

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
    final muted = theme.colorScheme.onSurfaceVariant;
    return StreamBuilder<Map<String, String>>(
      stream: _lists,
      builder: (context, listSnapshot) {
        final lists = listSnapshot.data ?? const <String, String>{};
        return _Frame(
          title: 'Verbundene Apps',
          children: [
            Text(
              'Andere Apps – zum Beispiel eine Fitness- oder Rezept-App – '
              'können Artikel auf eine eurer Listen setzen. Sie brauchen '
              'dafür nur die Serveradresse und einen API-Key. Der Server '
              'speichert die Artikel nur verschlüsselt; erst eure Geräte '
              'setzen sie auf die Liste.',
              style: theme.textTheme.bodyMedium?.copyWith(color: muted),
            ),
            const SizedBox(height: 16),
            _Loaded<_KeysAndRole>(
              future: _data,
              error: 'API-Keys konnten nicht geladen werden.',
              onRetry: _reload,
              builder: (data) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (data.owner) ...[
                    _PrimaryButton(
                      label: 'API-Key erstellen',
                      icon: Icons.key_outlined,
                      onPressed: lists.isEmpty
                          ? null
                          : () => _open(
                              _ApiKeyCreatePage(
                                sync: widget.sync,
                                lists: lists,
                              ),
                            ),
                    ),
                    if (lists.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'Lege zuerst eine Liste in diesem Haushalt an.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: muted,
                          ),
                        ),
                      ),
                    const SizedBox(height: 16),
                  ] else
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Text(
                        'Nur Verwalter können API-Keys erstellen und ändern.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: muted,
                        ),
                      ),
                    ),
                  if (data.keys.isEmpty)
                    Text(
                      'Noch keine App verbunden.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyLarge?.copyWith(color: muted),
                    )
                  else
                    Card.outlined(
                      margin: EdgeInsets.zero,
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          for (final (i, key) in data.keys.indexed) ...[
                            if (i > 0) const Divider(height: 1),
                            _NavTile(
                              icon: key.paused || key.expired
                                  ? Icons.pause_circle_outline
                                  : Icons.apps_outlined,
                              title: key.name,
                              subtitle: _keySummary(key, lists),
                              onTap: () => _open(
                                _ApiKeyDetailPage(
                                  sync: widget.sync,
                                  apiKey: key,
                                  listName: lists[key.listId],
                                  owner: data.owner,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

String _keySummary(ApiKeyInfo key, Map<String, String> lists) => [
  // Keine Pfeile o. Ä.: Die Schrift der Webversion kennt sie nicht.
  lists[key.listId] == null ? 'Liste gelöscht' : 'für „${lists[key.listId]}“',
  if (key.expired)
    'abgelaufen'
  else if (key.paused)
    'pausiert'
  else
    'heute ${key.usedToday} von ${key.dailyLimit}',
  if (!key.expired)
    key.expiresAt == null ? 'unbegrenzt' : 'bis ${_day(key.expiresAt!)}',
].join(' · ');

// ---------------------------------------------------------------- Anlegen

enum _Validity { unlimited, month, year, date }

class _ApiKeyCreatePage extends StatefulWidget {
  const _ApiKeyCreatePage({required this.sync, required this.lists});

  final HouseholdSync sync;
  final Map<String, String> lists;

  @override
  State<_ApiKeyCreatePage> createState() => _ApiKeyCreatePageState();
}

class _ApiKeyCreatePageState extends State<_ApiKeyCreatePage> {
  final _name = TextEditingController();
  late String _listId = widget.lists.keys.first;
  var _validity = _Validity.unlimited;
  DateTime? _date;
  var _limit = ApiProtocol.defaultDailyLimit;
  var _feedback = false;
  var _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  DateTime? get _expiresAt => switch (_validity) {
    _Validity.unlimited => null,
    _Validity.month => DateTime.now().add(const Duration(days: 30)),
    _Validity.year => DateTime.now().add(const Duration(days: 365)),
    _Validity.date => _date,
  };

  Future<void> _pickDate() async {
    // Sonst öffnet sich danach die Tastatur im Namensfeld wieder.
    FocusScope.of(context).unfocus();
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      firstDate: now.add(const Duration(days: 1)),
      lastDate: now.add(const Duration(days: 3650)),
      initialDate: _date ?? now.add(const Duration(days: 30)),
    );
    if (picked != null) {
      setState(() {
        // Bis zum Ende des gewählten Tages gültig.
        _date = DateTime(picked.year, picked.month, picked.day, 23, 59);
        _validity = _Validity.date;
      });
    }
  }

  Future<void> _create() async {
    final name = _name.text.trim();
    final api = widget.sync.api;
    if (name.isEmpty || api == null) return;
    if (_validity == _Validity.date && _date == null) return _pickDate();
    setState(() => _busy = true);
    try {
      final created = await api.createApiKey(
        widget.sync.id,
        listId: _listId,
        name: name,
        expiresAt: _expiresAt,
        feedback: _feedback,
        dailyLimit: _limit,
      );
      if (!mounted) return;
      await _showNewKey(
        context,
        server: widget.sync.config.value.server,
        token: created.token,
        name: name,
      );
      if (mounted) Navigator.pop(context);
    } on ApiException catch (error) {
      if (mounted) _snack(context, error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return _Frame(
      title: 'API-Key erstellen',
      children: [
        TextField(
          controller: _name,
          autofocus: true,
          maxLength: ApiProtocol.maxKeyName,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Name',
            helperText:
                'Wer oder welche App? Steht auf der Liste bei den Artikeln, '
                'z. B. „Arthur“ oder „Fitness-App“.',
            helperMaxLines: 3,
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          initialValue: _listId,
          decoration: const InputDecoration(labelText: 'Liste'),
          items: [
            for (final e in widget.lists.entries)
              DropdownMenuItem(value: e.key, child: Text(e.value)),
          ],
          onChanged: (value) => setState(() => _listId = value ?? _listId),
        ),
        const SizedBox(height: 24),
        Text('Gültig', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (value, label) in [
              (_Validity.unlimited, 'Unbegrenzt'),
              (_Validity.month, '30 Tage'),
              (_Validity.year, '1 Jahr'),
            ])
              ChoiceChip(
                label: Text(label),
                selected: _validity == value,
                onSelected: (_) => setState(() => _validity = value),
              ),
            ChoiceChip(
              label: Text(
                _validity == _Validity.date && _date != null
                    ? 'bis ${_day(_date!)}'
                    : 'Datum wählen',
              ),
              selected: _validity == _Validity.date,
              onSelected: (_) => _pickDate(),
            ),
          ],
        ),
        const SizedBox(height: 24),
        DropdownButtonFormField<int>(
          initialValue: _limit,
          decoration: const InputDecoration(
            labelText: 'Höchstens pro Tag',
            helperText: 'Schützt vor einer App, die zu viel einträgt.',
          ),
          items: [
            for (final n in {20, 50, ApiProtocol.defaultDailyLimit, 1000})
              DropdownMenuItem(value: n, child: Text('$n Artikel')),
          ],
          onChanged: (value) => setState(() => _limit = value ?? _limit),
        ),
        const SizedBox(height: 16),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Rückmeldung an die App'),
          subtitle: Text(
            _feedbackExplanation,
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
          isThreeLine: true,
          value: _feedback,
          onChanged: (value) => setState(() => _feedback = value),
        ),
        const SizedBox(height: 24),
        _PrimaryButton(
          label: 'Erstellen',
          icon: Icons.key_outlined,
          busy: _busy,
          busyLabel: 'Wird erstellt …',
          onPressed: _name.text.trim().isEmpty ? null : _create,
        ),
      ],
    );
  }
}

/// Zeigt Serveradresse und Key – der Key ist danach nie wieder sichtbar.
Future<void> _showNewKey(
  BuildContext context, {
  required Uri server,
  required String token,
  required String name,
}) {
  final theme = Theme.of(context);
  final address = server.toString().replaceFirst(RegExp(r'/$'), '');
  Widget field(String label, String value) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: theme.textTheme.labelMedium),
              SelectableText(value, style: theme.textTheme.bodyMedium),
            ],
          ),
        ),
        IconButton(
          tooltip: '$label kopieren',
          icon: const Icon(Icons.copy),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: value));
            if (context.mounted) _snack(context, '$label kopiert.');
          },
        ),
      ],
    ),
  );
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      title: Text('API-Key für „$name“'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Trage beides in der anderen App ein. Der Key wird nur jetzt '
            'angezeigt – geht er verloren, erstellst du einfach einen neuen.',
          ),
          field('Serveradresse', address),
          field('API-Key', token),
          const SizedBox(height: 12),
          Text(
            'Wer den Key hat, kann Artikel auf diese Liste setzen, sie aber '
            'nicht lesen.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Fertig'),
        ),
      ],
    ),
  );
}

// ---------------------------------------------------------------- Details

class _ApiKeyDetailPage extends StatefulWidget {
  const _ApiKeyDetailPage({
    required this.sync,
    required this.apiKey,
    required this.listName,
    required this.owner,
  });

  final HouseholdSync sync;
  final ApiKeyInfo apiKey;
  final String? listName;
  final bool owner;

  @override
  State<_ApiKeyDetailPage> createState() => _ApiKeyDetailPageState();
}

class _ApiKeyDetailPageState extends State<_ApiKeyDetailPage> {
  late ApiKeyInfo _key = widget.apiKey;
  late Future<List<ApiDayStats>>? _stats = _loadStats();

  Future<List<ApiDayStats>>? _loadStats() =>
      widget.sync.api?.apiStats(widget.sync.id, _key.id);

  Future<void> _update(Map<String, Object?> changes) async {
    final api = widget.sync.api;
    if (api == null) return;
    try {
      final updated = await api.updateApiKey(widget.sync.id, _key.id, changes);
      if (mounted) setState(() => _key = updated);
    } on ApiException catch (error) {
      if (mounted) _snack(context, error.message);
    }
  }

  Future<void> _setFeedback(bool value) async {
    if (value) {
      final confirmed = await showConfirmDialog(
        context,
        title: 'Rückmeldung einschalten?',
        message: _feedbackExplanation,
        confirmLabel: 'Einschalten',
      );
      if (!confirmed) return;
    }
    await _update({'feedback': value});
  }

  Future<void> _delete() async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'API-Key löschen?',
      message:
          '„${_key.name}“ kann danach nichts mehr eintragen. Statistik und '
          'Rückmeldungen dieses Keys werden sofort gelöscht; Artikel auf der '
          'Liste bleiben.',
      confirmLabel: 'Löschen',
    );
    final api = widget.sync.api;
    if (!confirmed || api == null) return;
    try {
      await api.deleteApiKey(widget.sync.id, _key.id);
      if (mounted) Navigator.pop(context);
    } on ApiException catch (error) {
      if (mounted) _snack(context, error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return _Frame(
      title: _key.name,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.list_alt_outlined),
          title: const Text('Liste'),
          subtitle: Text(widget.listName ?? 'Liste gelöscht'),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.key_outlined),
          title: const Text('Key'),
          subtitle: Text(
            '${ApiProtocol.tokenPrefix}${_key.hint} · erstellt am '
            '${_day(_key.createdAt)}',
          ),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event_outlined),
          title: const Text('Gültig'),
          subtitle: Text(
            _key.expired
                ? 'abgelaufen am ${_day(_key.expiresAt!)}'
                : _key.expiresAt == null
                ? 'unbegrenzt'
                : 'bis ${_day(_key.expiresAt!)}',
          ),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.speed_outlined),
          title: const Text('Heute'),
          subtitle: Text(
            '${_key.usedToday} von höchstens ${_key.dailyLimit} Artikeln'
            '${_key.lastUsedAt == null ? '' : ' · zuletzt am ${_day(_key.lastUsedAt!)}'}',
          ),
        ),
        const SizedBox(height: 8),
        Text('Nutzung (letzte 90 Tage)', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        _Loaded<List<ApiDayStats>>(
          future: _stats,
          error: 'Statistik konnte nicht geladen werden.',
          onRetry: () => setState(() => _stats = _loadStats()),
          builder: (days) => _ApiStatsView(days: days),
        ),
        if (widget.owner) ...[
          const SizedBox(height: 16),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Pausiert'),
            subtitle: const Text(
              'Die App kann vorübergehend nichts eintragen.',
            ),
            value: _key.paused,
            onChanged: (value) => _update({'paused': value}),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Rückmeldung an die App'),
            subtitle: Text(
              _key.feedback
                  ? 'Die App erfährt, ob ihre Artikel gekauft wurden.'
                  : 'Die App erfährt nur, dass ihr Artikel angekommen ist.',
            ),
            value: _key.feedback,
            onChanged: _setFeedback,
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: _delete,
            icon: const Icon(Icons.delete_outline),
            label: const Text('API-Key löschen'),
            style: OutlinedButton.styleFrom(
              foregroundColor: theme.colorScheme.error,
            ),
          ),
        ] else
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(
              _key.feedback
                  ? 'Die App erfährt, ob ihre Artikel gekauft wurden.'
                  : 'Die App erfährt nur, dass ihr Artikel angekommen ist.',
              style: theme.textTheme.bodyMedium?.copyWith(color: muted),
            ),
          ),
      ],
    );
  }
}

/// Summen und die letzten Tage mit Nutzung als Tabelle.
class _ApiStatsView extends StatelessWidget {
  const _ApiStatsView({required this.days});

  final List<ApiDayStats> days;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    if (days.isEmpty) {
      return Text(
        'Noch nichts eingetragen.',
        style: theme.textTheme.bodyMedium?.copyWith(color: muted),
      );
    }
    int total(int Function(ApiDayStats) f) => days.fold(0, (s, d) => s + f(d));
    Widget number(String label, int value) => Expanded(
      child: Column(
        children: [
          Text('$value', style: theme.textTheme.headlineSmall),
          Text(label, style: theme.textTheme.bodySmall?.copyWith(color: muted)),
        ],
      ),
    );
    final recent = days.reversed.take(7).toList();
    TableRow row(List<String> cells, {TextStyle? style}) => TableRow(
      children: [
        for (final (i, cell) in cells.indexed)
          Padding(
            padding: EdgeInsets.only(top: 4, bottom: 4, left: i == 0 ? 0 : 16),
            child: Text(
              cell,
              textAlign: i == 0 ? TextAlign.start : TextAlign.end,
              style: style,
            ),
          ),
      ],
    );
    String date(String day) {
      final parts = day.split('-');
      return parts.length == 3 ? '${parts[2]}.${parts[1]}.' : day;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            number('eingetragen', total((d) => d.added)),
            number('gekauft', total((d) => d.bought)),
            number('gelöscht', total((d) => d.deleted)),
          ],
        ),
        const SizedBox(height: 16),
        Table(
          columnWidths: const {
            0: FlexColumnWidth(),
            1: IntrinsicColumnWidth(),
            2: IntrinsicColumnWidth(),
            3: IntrinsicColumnWidth(),
          },
          children: [
            row([
              'Tag',
              'eingetragen',
              'gekauft',
              'gelöscht',
            ], style: theme.textTheme.labelMedium?.copyWith(color: muted)),
            for (final d in recent)
              row([date(d.day), '${d.added}', '${d.bought}', '${d.deleted}']),
          ],
        ),
      ],
    );
  }
}
