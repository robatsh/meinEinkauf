import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/review.dart';

/// Monatsrückblick: wie oft eingekauft, was am häufigsten, was doppelt
/// und was lange auf der Liste steht. Ohne Personen, nur auf dem Gerät.
class ReviewScreen extends StatefulWidget {
  const ReviewScreen({super.key, required this.db});

  final AppDatabase db;

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  static const _months = [
    'Januar', 'Februar', 'März', 'April', 'Mai', 'Juni', 'Juli', //
    'August', 'September', 'Oktober', 'November', 'Dezember',
  ];

  /// Lange offen: so lange steht ein Artikel schon auf der Liste.
  static const _longOpen = Duration(days: 14);

  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  late Future<(Review, List<Item>)> _data = _load();

  Future<(Review, List<Item>)> _load() async {
    final from = _month;
    final to = DateTime(from.year, from.month + 1);
    final previous = DateTime(from.year, from.month - 1);
    final purchases = await widget.db.purchasesSince(previous.toUtc());
    final review = Review.compute(
      purchases,
      from: from.toUtc(),
      to: to.toUtc(),
      previousFrom: previous.toUtc(),
    );
    final open = await widget.db.longOpenItems(
      DateTime.now().toUtc().subtract(_longOpen),
    );
    return (review, open);
  }

  void _shift(int months) => setState(() {
    _month = DateTime(_month.year, _month.month + months);
    _data = _load();
  });

  bool get _isCurrentMonth {
    final now = DateTime.now();
    return _month.year == now.year && _month.month == now.month;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Rückblick')),
      body: FutureBuilder<(Review, List<Item>)>(
        future: _data,
        builder: (context, snapshot) {
          final data = snapshot.data;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: 'Vormonat',
                    icon: const Icon(Icons.chevron_left),
                    onPressed: () => _shift(-1),
                  ),
                  Expanded(
                    child: Text(
                      '${_months[_month.month - 1]} ${_month.year}',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Nächster Monat',
                    icon: const Icon(Icons.chevron_right),
                    onPressed: _isCurrentMonth ? null : () => _shift(1),
                  ),
                ],
              ),
              if (data == null)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                )
              else ...[
                _summary(context, data.$1),
                if (data.$1.top.isNotEmpty)
                  _section(
                    context,
                    'Am häufigsten gekauft',
                    'Lohnt sich vielleicht als Vorrat oder Großpackung.',
                    [
                      for (final entry in data.$1.top)
                        '${entry.name} · ${entry.count}×',
                    ],
                  ),
                if (data.$1.duplicates.isNotEmpty)
                  _section(
                    context,
                    'Doppelt gekauft',
                    'Innerhalb von drei Tagen bei verschiedenen Einkäufen – '
                        'vielleicht hatte es schon jemand besorgt.',
                    data.$1.duplicates,
                  ),
                if (data.$2.isNotEmpty)
                  _section(
                    context,
                    'Lange auf der Liste',
                    'Seit über zwei Wochen offen. Noch gebraucht?',
                    [for (final item in data.$2.take(10)) item.name],
                  ),
                const SizedBox(height: 16),
                Text(
                  'Gezählt wird, was auf diesem Gerät abgehakt wurde oder '
                  'beim Abgleich ankam – ohne Namen, nur auf diesem Gerät, '
                  'höchstens gut ein Jahr lang.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _summary(BuildContext context, Review review) {
    final theme = Theme.of(context);
    if (review.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('In diesem Monat wurde noch nichts abgehakt.'),
        ),
      );
    }
    String trips(int n) => n == 1 ? '1 Einkauf' : '$n Einkäufe';
    String items(int n) => n == 1 ? '1 Artikel' : '$n Artikel';
    final compare = review.previousItems == 0
        ? null
        : 'Vormonat: ${trips(review.previousTrips)}, '
              '${items(review.previousItems)}';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${trips(review.trips)} · ${items(review.items)}',
              style: theme.textTheme.headlineSmall,
            ),
            if (compare != null) ...[
              const SizedBox(height: 4),
              Text(
                compare,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              'Jeder Einkauf weniger ist eine Gelegenheit weniger für '
              'Spontankäufe.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(
    BuildContext context,
    String title,
    String hint,
    List<String> lines,
  ) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleMedium),
          const SizedBox(height: 2),
          Text(
            hint,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(line),
            ),
        ],
      ),
    );
  }
}
