import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qynx_qbank/src/application/app_controller.dart';
import 'package:qynx_qbank/src/domain/study_models.dart';
import 'package:qynx_qbank/src/presentation/widgets/page_frame.dart';
import 'package:qynx_qbank/src/presentation/pages/question_list_page.dart';

class QBankPage extends ConsumerWidget {
  const QBankPage({this.onBack, this.onCreateTest, super.key});

  final VoidCallback? onBack;
  final VoidCallback? onCreateTest;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);
    final subjects = controller.subjects();
    return PageFrame(
      title: controller.activeLibraryPackage?.displayName ?? 'Step 1 QBank',
      subtitle:
          'Validated local content. Questions, media, and study history stay in their own package.',
      actions: [
        if (onBack != null)
          TextButton.icon(
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back_rounded),
            label: const Text('Packages'),
          ),
        if (onCreateTest != null)
          FilledButton.icon(
            onPressed: onCreateTest,
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('Create test'),
          ),
      ],
      children: [
        ResponsiveGrid(
          children: [
            MetricCard(
                label: 'Questions',
                value: '${state.questionCount}',
                icon: Icons.quiz_rounded),
            MetricCard(
                label: 'Subjects',
                value: '${subjects.length}',
                icon: Icons.category_rounded),
            MetricCard(
                label: 'Local media',
                value: '${state.mediaCount}',
                icon: Icons.perm_media_rounded),
            MetricCard(
                label: 'Content version',
                value: state.contentVersion?.split('-').last ?? '—',
                icon: Icons.verified_outlined),
          ],
        ),
        const SizedBox(height: 26),
        Text('Subjects', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 10),
        Card(
          child: Column(
            children: [
              for (var index = 0; index < subjects.length; index++) ...[
                ListTile(
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 5),
                  leading: CircleAvatar(child: Text('${index + 1}')),
                  title: Text(subjects[index].label),
                  subtitle: const Text('Browse questions and answer status'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('${subjects[index].count}',
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                      const SizedBox(width: 6),
                      const Icon(Icons.chevron_right_rounded),
                    ],
                  ),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => QuestionListPage(
                        pool: QuestionPool.all,
                        subjectId: subjects[index].id,
                        title: subjects[index].label,
                      ),
                    ),
                  ),
                ),
                if (index != subjects.length - 1) const Divider(height: 1),
              ],
            ],
          ),
        ),
        const SizedBox(height: 18),
        Card(
          color: Theme.of(context)
              .colorScheme
              .primaryContainer
              .withValues(alpha: .28),
          child: const ListTile(
            contentPadding: EdgeInsets.all(18),
            leading: Icon(Icons.shield_outlined),
            title: Text('Immutable content boundary'),
            subtitle: Text(
                'QYNX QBank opens content.db read-only. Attempts, notes, marks, and sessions are stored separately in user.db.'),
          ),
        ),
      ],
    );
  }
}
