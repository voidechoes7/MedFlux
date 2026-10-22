import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:qynx_qbank/src/application/app_controller.dart';
import 'package:qynx_qbank/src/domain/study_models.dart';
import 'package:qynx_qbank/src/presentation/pages/study_screen.dart';
import 'package:qynx_qbank/src/presentation/widgets/performance_widgets.dart';

class SessionResultsPage extends ConsumerWidget {
  const SessionResultsPage({required this.sessionId, super.key});

  final String sessionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appState = ref.watch(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);
    final summary = controller
        .sessions()
        .firstWhere((session) => session.id == sessionId);
    final session = controller.session(sessionId);
    final assessmentSlot = controller.assessmentSlotForSession(sessionId);
    final systems = controller.systemPerformance(sessionId: sessionId);
    final subjects = controller.subjectPerformance(sessionId: sessionId);
    final lifetimeSystems = controller.systemPerformance(slot: assessmentSlot);
    final lifetimeSubjects = controller.subjectPerformance(slot: assessmentSlot);
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Block results'),
          bottom: const TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'Overview', icon: Icon(Icons.dashboard_rounded)),
              Tab(text: 'Systems', icon: Icon(Icons.hub_rounded)),
              Tab(text: 'Disciplines', icon: Icon(Icons.category_rounded)),
              Tab(text: 'Review', icon: Icon(Icons.fact_check_rounded)),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _OverviewTab(
              summary: summary,
              systems: systems,
              subjects: subjects,
              lifetimeStats: assessmentSlot == 0 && appState.activeSlot == 0
                  ? appState.stats
                  : controller.userDatabase.dashboardStats(
                      controller.assessments[assessmentSlot]?.questionCount ??
                          (controller.userDatabase.activeContent()?['question_count'] as num?)?.toInt() ?? 0,
                      slot: assessmentSlot,
                      packageId: controller.assessments[assessmentSlot]?.packageId),
              onReview: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => StudyScreen(
                    sessionId: sessionId,
                    initialPosition: 0,
                  ),
                ),
              ),
            ),
            _ComparisonBreakdownTab(
              blockItems: systems,
              lifetimeItems: lifetimeSystems,
              emptyMessage: 'This block has no system performance yet.',
            ),
            _ComparisonBreakdownTab(
              blockItems: subjects,
              lifetimeItems: lifetimeSubjects,
              emptyMessage: 'This block has no discipline performance yet.',
            ),
            _ReviewTab(session: session),
          ],
        ),
      ),
    );
  }
}

class _OverviewTab extends StatelessWidget {
  const _OverviewTab({
    required this.summary,
    required this.systems,
    required this.subjects,
    required this.lifetimeStats,
    required this.onReview,
  });

  final SessionSummary summary;
  final List<PerformanceItem> systems;
  final List<PerformanceItem> subjects;
  final DashboardStats lifetimeStats;
  final VoidCallback onReview;

  @override
  Widget build(BuildContext context) {
    final reliableSystems = systems.where((item) => item.hasReliableSample);
    final focus = sortedPerformance(
      reliableSystems,
      PerformanceSort.focusFirst,
    ).take(3).toList(growable: false);
    final strengths = sortedPerformance(
      reliableSystems,
      PerformanceSort.strongestFirst,
    ).take(3).toList(growable: false);
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 36),
      children: [
        Card(
          color: Theme.of(context)
              .colorScheme
              .primaryContainer
              .withValues(alpha: .34),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                Icon(
                  Icons.workspace_premium_rounded,
                  color: Theme.of(context).colorScheme.primary,
                  size: 42,
                ),
                const SizedBox(height: 8),
                Text(
                  '${(summary.percentCorrect * 100).round()}%',
                  style: Theme.of(context).textTheme.displaySmall,
                ),
                Text(
                  '${summary.mode.name.toUpperCase()} · ${DateFormat.yMMMd().add_jm().format(summary.startedAt)}',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    _ResultChip(
                      label: 'Correct',
                      value: summary.correct,
                      color: const Color(0xFF059669),
                    ),
                    _ResultChip(
                      label: 'Incorrect',
                      value: summary.incorrect,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    _ResultChip(
                      label: 'Omitted',
                      value: summary.omitted,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: onReview,
                  icon: const Icon(Icons.rate_review_rounded),
                  label: const Text('Review all answers'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        _PerformanceContextCard(
          block: summary,
          lifetime: lifetimeStats,
        ),
        const SizedBox(height: 18),
        _CoverageCard(systems: systems.length, subjects: subjects.length),
        const SizedBox(height: 18),
        if (reliableSystems.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(20),
              child: Text(
                'Complete at least 5 attempts in a category before it is labeled a strength or focus area. The Systems and Disciplines tabs still show every result.',
              ),
            ),
          )
        else ...[
          _HighlightCard(
            title: 'Focus areas from this block',
            icon: Icons.trending_down_rounded,
            items: focus,
            color: Theme.of(context).colorScheme.error,
          ),
          const SizedBox(height: 14),
          _HighlightCard(
            title: 'Strong areas from this block',
            icon: Icons.trending_up_rounded,
            items: strengths,
            color: const Color(0xFF059669),
          ),
        ],
      ],
    );
  }
}

class _PerformanceContextCard extends StatelessWidget {
  const _PerformanceContextCard({required this.block, required this.lifetime});

  final SessionSummary block;
  final DashboardStats lifetime;

  @override
  Widget build(BuildContext context) {
    final completion = lifetime.totalQuestions == 0
        ? 0.0
        : lifetime.answered / lifetime.totalQuestions;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Performance context',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(
              'Compare this block with your cumulative QBank performance.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 18),
            LayoutBuilder(
              builder: (context, constraints) {
                final cards = [
                  _ContextMetric(
                    label: 'This block',
                    value: '${(block.percentCorrect * 100).round()}%',
                    detail: '${block.correct} correct of '
                        '${block.correct + block.incorrect} scored',
                    icon: Icons.view_agenda_rounded,
                  ),
                  _ContextMetric(
                    label: 'Overall accuracy',
                    value: '${(lifetime.percentCorrect * 100).round()}%',
                    detail: '${lifetime.correct} correct across all attempts',
                    icon: Icons.insights_rounded,
                  ),
                  _ContextMetric(
                    label: 'QBank completed',
                    value: '${(completion * 100).round()}%',
                    detail:
                        '${lifetime.answered} of ${lifetime.totalQuestions} questions',
                    icon: Icons.donut_large_rounded,
                  ),
                ];
                if (constraints.maxWidth >= 700) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var index = 0; index < cards.length; index++) ...[
                        if (index > 0) const SizedBox(width: 10),
                        Expanded(child: cards[index]),
                      ],
                    ],
                  );
                }
                return Column(
                  children: [
                    for (var index = 0; index < cards.length; index++) ...[
                      if (index > 0) const SizedBox(height: 10),
                      cards[index],
                    ],
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _ContextMetric extends StatelessWidget {
  const _ContextMetric({
    required this.label,
    required this.value,
    required this.detail,
    required this.icon,
  });

  final String label;
  final String value;
  final String detail;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: .28),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: scheme.primary),
          const SizedBox(height: 10),
          Text(value, style: Theme.of(context).textTheme.headlineMedium),
          Text(label, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(detail, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}

class _CoverageCard extends StatelessWidget {
  const _CoverageCard({required this.systems, required this.subjects});
  final int systems;
  final int subjects;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            const Icon(Icons.account_tree_outlined, size: 32),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Block coverage',
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text('$systems systems · $subjects disciplines'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HighlightCard extends StatelessWidget {
  const _HighlightCard({
    required this.title,
    required this.icon,
    required this.items,
    required this.color,
  });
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
            Row(
              children: [
                Icon(icon, color: color),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(title,
                      style: Theme.of(context).textTheme.titleMedium),
                ),
              ],
            ),
            const SizedBox(height: 12),
            for (final item in items)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(item.label),
                subtitle: Text('${item.attempts} attempts'),
                trailing: Text(
                  '${(item.accuracy * 100).round()}%',
                  style: TextStyle(color: color, fontWeight: FontWeight.w800),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ResultChip extends StatelessWidget {
  const _ResultChip({
    required this.label,
    required this.value,
    required this.color,
  });
  final String label;
  final int value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        '$value $label',
        style: TextStyle(color: color, fontWeight: FontWeight.w800),
      ),
    );
  }
}

class _ComparisonBreakdownTab extends StatelessWidget {
  const _ComparisonBreakdownTab({
    required this.blockItems,
    required this.lifetimeItems,
    required this.emptyMessage,
  });
  final List<PerformanceItem> blockItems;
  final List<PerformanceItem> lifetimeItems;
  final String emptyMessage;

  @override
  Widget build(BuildContext context) {
    final sorted =
        sortedPerformance(blockItems, PerformanceSort.mostAttempts);
    if (sorted.isEmpty) return Center(child: Text(emptyMessage));
    final lifetimeById = {for (final item in lifetimeItems) item.id: item};
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 36),
      itemCount: sorted.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final block = sorted[index];
        final lifetime = lifetimeById[block.id];
        return Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(block.label,
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _AccuracyLine(
                        label: 'This block',
                        accuracy: block.accuracy,
                        attempts: block.attempts,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: _AccuracyLine(
                        label: 'Overall',
                        accuracy: lifetime?.accuracy ?? 0,
                        attempts: lifetime?.attempts ?? 0,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _AccuracyLine extends StatelessWidget {
  const _AccuracyLine({
    required this.label,
    required this.accuracy,
    required this.attempts,
  });

  final String label;
  final double accuracy;
  final int attempts;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(label)),
            Text('${(accuracy * 100).round()}%',
                style: const TextStyle(fontWeight: FontWeight.w800)),
          ],
        ),
        const SizedBox(height: 7),
        LinearProgressIndicator(
          value: accuracy,
          minHeight: 8,
          borderRadius: BorderRadius.circular(10),
        ),
        const SizedBox(height: 5),
        Text('$attempts attempts',
            style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

class _ReviewTab extends ConsumerWidget {
  const _ReviewTab({required this.session});
  final StudySession session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(appControllerProvider.notifier);
    final slot = controller.assessmentSlotForSession(session.id);
    final subjectLabels = {
      for (final subject in slot == 0
          ? controller.subjects()
          : controller.assessments[slot]!.database.subjects())
        subject.id: subject.label,
    };
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 36),
      itemCount: session.questionIds.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final id = session.questionIds[index];
        final result = session.submittedResults[id] ?? 'unanswered';
        final question = controller.question(id);
        final color = switch (result) {
          'correct' => const Color(0xFF059669),
          'incorrect' => Theme.of(context).colorScheme.error,
          _ => Theme.of(context).colorScheme.onSurfaceVariant,
        };
        return Card(
          margin: EdgeInsets.zero,
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: color.withValues(alpha: .12),
              child: Text('${index + 1}', style: TextStyle(color: color)),
            ),
            title: Text('Question ID ${controller.displayQuestionId(id)}'),
            subtitle: Text(
              '${subjectLabels[question.subjectId] ?? 'Discipline ${question.subjectId}'} · ${_resultLabel(result)}',
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => StudyScreen(
                  sessionId: session.id,
                  initialPosition: index,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  static String _resultLabel(String value) => switch (value) {
        'correct' => 'Correct',
        'incorrect' => 'Incorrect',
        'omitted' => 'Omitted',
        _ => 'Unanswered',
      };
}
