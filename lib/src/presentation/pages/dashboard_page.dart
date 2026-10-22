import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:qynx_qbank/src/application/app_controller.dart';
import 'package:qynx_qbank/src/domain/library_catalog.dart';
import 'package:qynx_qbank/src/domain/study_models.dart';
import 'package:qynx_qbank/src/presentation/pages/assessments_page.dart';
import 'package:qynx_qbank/src/presentation/pages/create_test_page.dart';
import 'package:qynx_qbank/src/presentation/pages/qbank_page.dart';
import 'package:qynx_qbank/src/presentation/pages/session_results_page.dart';
import 'package:qynx_qbank/src/presentation/pages/study_screen.dart';
import 'package:qynx_qbank/src/presentation/widgets/page_frame.dart';
import 'package:qynx_qbank/src/presentation/widgets/study_activity_card.dart';

class DashboardPage extends ConsumerWidget {
  const DashboardPage({required this.onNavigate, super.key});
  final ValueChanged<int> onNavigate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);
    final stats = state.stats;
    final installed = controller.installedPackages();
    final slots = installed.map((pack) => pack.slot).toSet();
    final recent = controller.sessions().where((session) =>
      slots.contains(controller.assessmentSlotForSession(session.id))).toList();
    final unfinished = recent.where((session) =>
      session.status == 'active' || session.status == 'paused').firstOrNull;
    final systems = controller.systemPerformance().where((item) =>
      item.hasReliableSample && item.accuracy < .65).toList()
      ..sort((a, b) => a.accuracy.compareTo(b.accuracy));
    final weakest = systems.firstOrNull;
    final packageName = controller.activeLibraryPackage?.displayName ?? 'Step 1';
    final scheme = Theme.of(context).colorScheme;
    return PageFrame(
      title: _greeting(),
      subtitle: '$packageName · your private study workspace',
      actions: [
        if (MediaQuery.sizeOf(context).width >= 920)
        OutlinedButton.icon(onPressed: () => onNavigate(9),
          icon: const Icon(Icons.manage_search_rounded), label: const Text('Find question')),
      ],
      children: [
        LayoutBuilder(builder: (context, constraints) {
          final momentum = Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              color: scheme.primaryContainer,
              border: Border.all(color: scheme.primary.withValues(alpha: .18)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 8, runSpacing: 6, children: [
                _Badge(icon: Icons.wifi_off_rounded, label: 'Offline ready'),
                if (MediaQuery.sizeOf(context).width >= 600)
                  _Badge(icon: Icons.menu_book_rounded, label: packageName),
              ]),
              const SizedBox(height: 22),
              Text(unfinished == null ? 'Ready to study' : 'Continue your block',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  color: scheme.onPrimaryContainer, fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              Text(unfinished == null
                  ? '${NumberFormat.decimalPattern().format(stats.unused)} unused questions in $packageName. Choose a manageable block and keep moving.'
                  : '${_sessionPackage(controller, unfinished)} · ${unfinished.mode.name.toUpperCase()} · ${unfinished.answered} of ${unfinished.questionCount} submitted',
                style: TextStyle(color: scheme.onPrimaryContainer, height: 1.5)),
              const SizedBox(height: 22),
              Wrap(spacing: 10, runSpacing: 10, children: [
                if (unfinished != null)
                  FilledButton.icon(onPressed: () => _openSession(context, controller, unfinished),
                    icon: const Icon(Icons.play_arrow_rounded), label: const Text('Resume session')),
                if (unfinished == null)
                  FilledButton.icon(onPressed: () => onNavigate(2),
                    icon: const Icon(Icons.add_task_rounded), label: const Text('Create a block'))
                else
                  OutlinedButton.icon(onPressed: () => onNavigate(2),
                    icon: const Icon(Icons.add_rounded), label: const Text('New block')),
              ]),
              const SizedBox(height: 22),
              LinearProgressIndicator(
                value: stats.totalQuestions == 0 ? 0 : (stats.answered / stats.totalQuestions).clamp(0.0, 1.0),
                minHeight: 6, borderRadius: BorderRadius.circular(6),
                backgroundColor: scheme.onPrimaryContainer.withValues(alpha: .12)),
              const SizedBox(height: 8),
              Text('${stats.answered} of ${stats.totalQuestions} unique questions answered',
                style: TextStyle(color: scheme.onPrimaryContainer, fontSize: 12)),
            ]),
          );
          final activity = StudyActivityCard(activity: controller.studyActivity(),
            goal: controller.dailyQuestionGoal,
            onEditGoal: () => _editGoal(context, controller));
          return constraints.maxWidth >= 840
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: momentum), const SizedBox(width: 18), Expanded(child: activity)])
            : Column(children: [momentum, const SizedBox(height: 14), activity]);
        }),
        const SizedBox(height: 18),
        ResponsiveGrid(minimumWidth: 150, children: [
          MetricCard(label: 'Accuracy', value: '${(stats.percentCorrect * 100).round()}%',
            detail: 'Scored attempts', icon: Icons.track_changes_rounded),
          MetricCard(label: 'Unused', value: NumberFormat.decimalPattern().format(stats.unused),
            detail: 'In $packageName', icon: Icons.fiber_new_rounded),
          MetricCard(label: 'Incorrect attempts', value: '${stats.incorrect}',
            detail: 'Including repeats', icon: Icons.error_outline_rounded, tint: const Color(0xFFE11D48)),
          MetricCard(label: 'Marked', value: '${stats.marked}',
            detail: 'Saved for review', icon: Icons.bookmark_outline_rounded),
        ]),
        const SizedBox(height: 26),
        _SectionTitle(title: 'Choose your next block', action: 'Customize', onTap: () => onNavigate(2)),
        const SizedBox(height: 6),
        Text('Presets open the setup screen so you can adjust them before starting.',
          style: TextStyle(color: scheme.onSurfaceVariant)),
        const SizedBox(height: 12),
        ResponsiveGrid(minimumWidth: 245, children: [
          _preset(context, controller, 'Quick 10', 'Ten unused questions in tutor mode',
            Icons.bolt_rounded, TestConfiguration(questionCount: 10, packageSlot: state.activeSlot)),
          _preset(context, controller, 'Exam block', '40 unused questions · up to 60 minutes',
            Icons.timer_outlined, TestConfiguration(mode: StudyMode.test, questionCount: 40,
              packageSlot: state.activeSlot)),
          _preset(context, controller, 'Review mistakes', 'Latest incorrect answers · tutor mode',
            Icons.refresh_rounded, TestConfiguration(pool: QuestionPool.incorrect,
              packageSlot: state.activeSlot)),
          _preset(context, controller, 'Marked review', 'Revisit your bookmarked questions',
            Icons.bookmark_outline_rounded, TestConfiguration(pool: QuestionPool.marked,
              packageSlot: state.activeSlot)),
        ]),
        const SizedBox(height: 18),
        if (weakest != null)
          Card(child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            leading: Icon(Icons.psychology_outlined, color: scheme.primary),
            title: Text('Focus next: ${weakest.label}', style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text('${(weakest.accuracy * 100).round()}% across ${weakest.scoredAttempts} scored attempts. Build a 10-question system review.'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => _configure(context, TestConfiguration(pool: QuestionPool.all,
              questionCount: 10, systemId: weakest.id, packageSlot: state.activeSlot)),
          ))
        else
          Card(child: ListTile(
            leading: Icon(Icons.insights_rounded, color: scheme.primary),
            title: const Text('Your next focus area'),
            subtitle: const Text('Recommendations appear when a system has at least 5 scored attempts and accuracy below 65%.'),
            onTap: () => onNavigate(3), trailing: const Icon(Icons.chevron_right_rounded))),
        const SizedBox(height: 26),
        _SectionTitle(title: 'Your question banks', action: 'Library', onTap: () => onNavigate(1)),
        const SizedBox(height: 10),
        if (installed.isEmpty)
          Card(child: ListTile(leading: const Icon(Icons.download_for_offline_outlined),
            title: const Text('Import a QBank or NBME'), onTap: () => onNavigate(1)))
        else
          ResponsiveGrid(minimumWidth: 260, children: [
            for (final package in installed)
              _QuickAccessCard(package: package, active: package.slot == state.activeSlot,
                onTap: () {
                  try {
                    controller.selectLibraryPackage(package.slot);
                    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => package.isAssessment
                      ? const AssessmentsPage()
                      : QBankPage(onCreateTest: () => _configure(context,
                          TestConfiguration(packageSlot: package.slot)))));
                  } on StateError catch (error) { _showError(context, error); }
                }),
          ]),
        const SizedBox(height: 26),
        _SectionTitle(title: 'Recent sessions', action: 'View all', onTap: () => onNavigate(4)),
        const SizedBox(height: 10),
        if (recent.isEmpty)
          EmptyPanel(icon: Icons.auto_awesome_rounded, title: 'Your first block starts here',
            message: 'Resume links and results will appear after you create a session.',
            action: FilledButton(onPressed: () => onNavigate(2), child: const Text('Create first test')))
        else
          Card(child: Column(children: [
            for (final session in recent.take(4)) ...[
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                leading: CircleAvatar(backgroundColor: scheme.primaryContainer,
                  foregroundColor: scheme.onPrimaryContainer,
                  child: Icon(session.status == 'completed' ? Icons.done_rounded : Icons.play_arrow_rounded)),
                title: Text('${_sessionPackage(controller, session)} · ${session.questionCount} questions',
                  maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: Text('${DateFormat.MMMd().add_jm().format(session.startedAt)} · ${session.mode.name} · ${session.status}'),
                trailing: session.status == 'completed'
                  ? Text('${(session.percentCorrect * 100).round()}%',
                      style: Theme.of(context).textTheme.titleMedium)
                  : const Icon(Icons.chevron_right_rounded),
                onTap: () => _openSession(context, controller, session),
              ),
              if (session != recent.take(4).last) const Divider(height: 1),
            ],
          ])),
      ],
    );
  }

  Widget _preset(BuildContext context, AppController controller, String title,
      String description, IconData icon, TestConfiguration configuration) {
    final available = controller.availableQuestionCount(configuration);
    return Card(child: ListTile(
      enabled: available > 0,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      leading: Icon(icon, color: available > 0 ? Theme.of(context).colorScheme.primary : null),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text('$description\n$available available'),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: available == 0 ? null : () => _configure(context, configuration),
    ));
  }

  void _configure(BuildContext context, TestConfiguration configuration) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => CreateTestPage(initialConfiguration: configuration)));
  }

  String _sessionPackage(AppController controller, SessionSummary session) =>
    LibraryCatalog.forSlot(controller.assessmentSlotForSession(session.id))?.displayName ?? 'Step 1';

  Future<void> _openSession(BuildContext context, AppController controller, SessionSummary session) async {
    try {
      final stored = controller.session(session.id);
      if (stored.questionIds.isEmpty) throw StateError('This session has no questions.');
      controller.question(stored.questionIds.first);
      if (session.status == 'completed') {
        await Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => SessionResultsPage(sessionId: session.id)));
        return;
      }
      final complete = await Navigator.of(context).push<bool>(MaterialPageRoute<bool>(
        builder: (_) => StudyScreen(sessionId: session.id)));
      if (complete == true && context.mounted) {
        await Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => SessionResultsPage(sessionId: session.id)));
      }
    } on StateError catch (error) {
      if (context.mounted) _showError(context, error);
    }
  }

  void _showError(BuildContext context, StateError error) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message)));

  void _editGoal(BuildContext context, AppController controller) {
    var goal = controller.dailyQuestionGoal.toDouble();
    showModalBottomSheet<void>(context: context, isScrollControlled: true,
      showDragHandle: true, builder: (context) => SafeArea(
        child: StatefulBuilder(builder: (context, update) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: Column(mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Daily question goal', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              const Text('Across all question banks. Omitted answers do not count.'),
              const SizedBox(height: 18),
              Text('${goal.round()} answers', style: Theme.of(context).textTheme.headlineSmall),
              Slider(value: goal, min: 5, max: 160, divisions: 31,
                label: '${goal.round()}', onChanged: (value) => update(() => goal = value)),
              Wrap(spacing: 8, runSpacing: 8, children: [for (final value in [10, 20, 40, 80])
                ChoiceChip(label: Text('$value / day'), selected: goal.round() == value,
                  onSelected: (_) => update(() => goal = value.toDouble()))]),
              const SizedBox(height: 20),
              SizedBox(width: double.infinity, child: FilledButton(
                onPressed: () { controller.setDailyQuestionGoal(goal.round()); Navigator.pop(context); },
                child: const Text('Save goal'))),
            ]),
        )),
      ));
  }

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 18) return 'Good afternoon';
    return 'Good evening';
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, required this.action, required this.onTap});
  final String title;
  final String action;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Row(children: [
    Expanded(child: Text(title, style: Theme.of(context).textTheme.titleLarge)),
    TextButton(onPressed: onTap, child: Text(action)),
  ]);
}

class _Badge extends StatelessWidget {
  const _Badge({required this.icon, required this.label});
  final IconData icon;
  final String label;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: scheme.surface.withValues(alpha: .65),
        borderRadius: BorderRadius.circular(10)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 14, color: scheme.primary), const SizedBox(width: 5),
        Flexible(child: Text(label, style: TextStyle(fontSize: 12,
          fontWeight: FontWeight.w600, color: scheme.onSurface))),
      ]));
  }
}

class _QuickAccessCard extends StatelessWidget {
  const _QuickAccessCard({required this.package, required this.active, required this.onTap});
  final LibraryPackage package;
  final bool active;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: active ? scheme.primary : scheme.outlineVariant,
          width: active ? 1.5 : 1)),
      child: ListTile(contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        leading: CircleAvatar(backgroundColor: scheme.primaryContainer,
          foregroundColor: scheme.onPrimaryContainer,
          child: Icon(package.isAssessment ? Icons.fact_check_outlined : Icons.menu_book_outlined)),
        title: Text(package.displayName, maxLines: 2, overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Text('${active ? 'Active' : 'Open'} · ${package.group}'),
        trailing: const Icon(Icons.chevron_right_rounded), onTap: onTap));
  }
}
