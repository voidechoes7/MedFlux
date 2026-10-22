import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qynx_qbank/src/application/app_controller.dart';
import 'package:qynx_qbank/src/domain/study_models.dart';
import 'package:qynx_qbank/src/presentation/widgets/page_frame.dart';
import 'package:qynx_qbank/src/presentation/widgets/performance_widgets.dart';

class ProgressPage extends ConsumerWidget {
  const ProgressPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(appControllerProvider).stats;
    final systems = ref
        .read(appControllerProvider.notifier)
        .systemPerformance();
    final subjects = ref
        .read(appControllerProvider.notifier)
        .subjectPerformance();
    final reliable = systems.where((item) => item.hasReliableSample);
    final weakest =
        sortedPerformance(reliable, PerformanceSort.focusFirst).take(5).toList();
    final strongest = sortedPerformance(
      reliable,
      PerformanceSort.strongestFirst,
    ).take(5).toList();
    final answeredFraction =
        stats.totalQuestions == 0 ? 0.0 : stats.answered / stats.totalQuestions;
    return PageFrame(
      title: 'My progress',
      subtitle:
          'Lifetime local performance. Repeated attempts remain in your history.',
      children: [
        ResponsiveGrid(
          children: [
            MetricCard(
                label: 'Unique answered',
                value: '${stats.answered}',
                icon: Icons.done_all_rounded),
            MetricCard(
                label: 'Correct attempts',
                value: '${stats.correct}',
                icon: Icons.check_circle_outline_rounded,
                tint: const Color(0xFF059669)),
            MetricCard(
                label: 'Incorrect attempts',
                value: '${stats.incorrect}',
                icon: Icons.cancel_outlined,
                tint: const Color(0xFFE11D48)),
            MetricCard(
                label: 'Marked',
                value: '${stats.marked}',
                icon: Icons.bookmark_outline_rounded,
                tint: const Color(0xFF7C3AED)),
          ],
        ),
        const SizedBox(height: 24),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                        child: Text('QBank completion',
                            style: Theme.of(context).textTheme.titleLarge)),
                    Text('${(answeredFraction * 100).round()}%',
                        style: Theme.of(context).textTheme.titleLarge),
                  ],
                ),
                const SizedBox(height: 14),
                LinearProgressIndicator(
                    value: answeredFraction,
                    minHeight: 12,
                    borderRadius: BorderRadius.circular(20)),
                const SizedBox(height: 10),
                Text('${stats.answered} answered · ${stats.unused} unused'),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Overall accuracy',
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 18),
                Center(
                  child: SizedBox.square(
                    dimension: 190,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        CircularProgressIndicator(
                          value: stats.percentCorrect,
                          strokeWidth: 18,
                          backgroundColor:
                              Theme.of(context).colorScheme.errorContainer,
                        ),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('${(stats.percentCorrect * 100).round()}%',
                                style:
                                    Theme.of(context).textTheme.headlineLarge),
                            const Text('correct'),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Center(
                    child: Text(
                        '${stats.correct} correct · ${stats.incorrect} incorrect · ${stats.omitted} omitted')),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        Card(
          child: Column(
            children: [
              ListTile(
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                leading: const CircleAvatar(
                    child: Icon(Icons.category_outlined)),
                title: const Text('Performance by discipline'),
                subtitle: Text(
                  '${subjects.length} disciplines attempted · cumulative local history',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => PerformanceBreakdownPage(
                      title: 'Disciplines',
                      subtitle:
                          'Cumulative results across subjects such as anatomy, microbiology, pathology, and pharmacology.',
                      items: subjects,
                    ),
                  ),
                ),
              ),
              const Divider(height: 1),
              ListTile(
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                leading:
                    const CircleAvatar(child: Icon(Icons.hub_outlined)),
                title: const Text('Performance by system'),
                subtitle: Text(
                  '${systems.length} systems attempted · questions and blocks counted',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => PerformanceBreakdownPage(
                      title: 'Systems',
                      subtitle:
                          'Cumulative performance by organ system and QBank category.',
                      items: systems,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (systems.isNotEmpty && reliable.isEmpty) ...[
          const SizedBox(height: 14),
          const Card(
            child: Padding(
              padding: EdgeInsets.all(20),
              child: Text(
                'Your results are being tracked. Complete at least 5 attempts in a system before it is labeled a strength or focus area.',
              ),
            ),
          ),
        ],
        if (weakest.isNotEmpty) ...[
          const SizedBox(height: 18),
          LayoutBuilder(
            builder: (context, constraints) {
              final weak = _PerformanceCard(
                title: 'Weakest systems',
                icon: Icons.trending_down_rounded,
                items: weakest,
                color: Theme.of(context).colorScheme.error,
              );
              final strong = _PerformanceCard(
                title: 'Strongest systems',
                icon: Icons.trending_up_rounded,
                items: strongest,
                color: const Color(0xFF059669),
              );
              return constraints.maxWidth >= 760
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                          Expanded(child: weak),
                          const SizedBox(width: 14),
                          Expanded(child: strong)
                        ])
                  : Column(
                      children: [weak, const SizedBox(height: 14), strong]);
            },
          ),
        ],
      ],
    );
  }
}

class _PerformanceCard extends StatelessWidget {
  const _PerformanceCard(
      {required this.title,
      required this.icon,
      required this.items,
      required this.color});
  final String title;
  final IconData icon;
  final List<PerformanceItem> items;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(icon, color: color),
              const SizedBox(width: 9),
              Text(title, style: Theme.of(context).textTheme.titleLarge)
            ]),
            const SizedBox(height: 18),
            for (final item in items) ...[
              Row(children: [
                Expanded(
                    child: Text(item.label,
                        maxLines: 1, overflow: TextOverflow.ellipsis)),
                Text('${(item.accuracy * 100).round()}%')
              ]),
              const SizedBox(height: 6),
              LinearProgressIndicator(
                  value: item.accuracy,
                  color: color,
                  minHeight: 7,
                  borderRadius: BorderRadius.circular(12)),
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 12),
                child: Text('${item.attempts} attempts',
                    style: Theme.of(context).textTheme.bodySmall),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
