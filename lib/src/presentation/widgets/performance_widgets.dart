import 'package:flutter/material.dart';
import 'package:qynx_qbank/src/domain/study_models.dart';

enum PerformanceSort { focusFirst, strongestFirst, mostAttempts }

List<PerformanceItem> sortedPerformance(
  Iterable<PerformanceItem> source,
  PerformanceSort sort,
) {
  final items = source.toList(growable: false);
  items.sort((a, b) {
    final int result;
    switch (sort) {
      case PerformanceSort.focusFirst:
        result = a.accuracy.compareTo(b.accuracy);
        break;
      case PerformanceSort.strongestFirst:
        result = b.accuracy.compareTo(a.accuracy);
        break;
      case PerformanceSort.mostAttempts:
        result = b.attempts.compareTo(a.attempts);
        break;
    }
    return result != 0 ? result : a.label.compareTo(b.label);
  });
  return items;
}

class PerformanceBreakdownPage extends StatefulWidget {
  const PerformanceBreakdownPage({
    required this.title,
    required this.subtitle,
    required this.items,
    super.key,
  });

  final String title;
  final String subtitle;
  final List<PerformanceItem> items;

  @override
  State<PerformanceBreakdownPage> createState() =>
      _PerformanceBreakdownPageState();
}

class _PerformanceBreakdownPageState extends State<PerformanceBreakdownPage> {
  var _sort = PerformanceSort.focusFirst;

  @override
  Widget build(BuildContext context) {
    final items = sortedPerformance(widget.items, _sort);
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
              child: Text(
                widget.subtitle,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
              child: SegmentedButton<PerformanceSort>(
                segments: const [
                  ButtonSegment(
                    value: PerformanceSort.focusFirst,
                    label: Text('Focus'),
                    icon: Icon(Icons.trending_down_rounded),
                  ),
                  ButtonSegment(
                    value: PerformanceSort.strongestFirst,
                    label: Text('Strong'),
                    icon: Icon(Icons.trending_up_rounded),
                  ),
                  ButtonSegment(
                    value: PerformanceSort.mostAttempts,
                    label: Text('Attempts'),
                    icon: Icon(Icons.format_list_numbered_rounded),
                  ),
                ],
                selected: {_sort},
                onSelectionChanged: (value) =>
                    setState(() => _sort = value.single),
              ),
            ),
            Expanded(
              child: items.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(28),
                        child: Text(
                          'Complete a study block to populate this breakdown.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(18, 4, 18, 28),
                      itemCount: items.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (context, index) =>
                          PerformanceRowCard(item: items[index]),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class PerformanceRowCard extends StatelessWidget {
  const PerformanceRowCard({required this.item, super.key});

  final PerformanceItem item;

  @override
  Widget build(BuildContext context) {
    final color = performanceColor(context, item);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    item.label,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: .12),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    item.strengthLabel,
                    style: TextStyle(color: color, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Text(
                  '${(item.accuracy * 100).round()}%',
                  style: Theme.of(context)
                      .textTheme
                      .headlineSmall
                      ?.copyWith(color: color),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: LinearProgressIndicator(
                    value: item.accuracy,
                    color: color,
                    minHeight: 9,
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 14,
              runSpacing: 5,
              children: [
                _Count(label: 'Correct', value: item.correct),
                _Count(label: 'Incorrect', value: item.incorrect),
                if (item.omitted > 0)
                  _Count(label: 'Omitted', value: item.omitted),
                _Count(label: 'Questions', value: item.uniqueQuestions),
                _Count(label: 'Blocks', value: item.blocks),
              ],
            ),
            if (!item.hasReliableSample) ...[
              const SizedBox(height: 8),
              Text(
                'At least 5 attempts are needed before labeling this a strength or focus area.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

Color performanceColor(BuildContext context, PerformanceItem item) {
  if (!item.hasReliableSample) {
    return Theme.of(context).colorScheme.onSurfaceVariant;
  }
  if (item.accuracy >= .80) return const Color(0xFF059669);
  if (item.accuracy >= .65) return const Color(0xFFD97706);
  return Theme.of(context).colorScheme.error;
}

class _Count extends StatelessWidget {
  const _Count({required this.label, required this.value});
  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    return Text(
      '$value $label',
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
    );
  }
}
