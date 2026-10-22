import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qynx_qbank/src/application/app_controller.dart';
import 'package:qynx_qbank/src/domain/study_models.dart';
import 'package:qynx_qbank/src/presentation/pages/session_results_page.dart';
import 'package:qynx_qbank/src/presentation/pages/study_screen.dart';
import 'package:qynx_qbank/src/presentation/widgets/page_frame.dart';

/// Optional assessment files are installed locally on each device. The app
/// binary and the cloud sync payload contain study progress, not the media.
class AssessmentsPage extends ConsumerWidget {
  const AssessmentsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);
    final installed = controller.assessments;
    return PageFrame(
      title: 'Step 1 self assessments',
      subtitle: 'Four timed 40 question blocks per assessment. Import each '
          'extracted package locally on every device where you want to review it.',
      children: [
        if (state.importing) ...[
          LinearProgressIndicator(value: state.importProgress),
          const SizedBox(height: 8),
          Text(state.importLabel),
          const SizedBox(height: 18),
        ],
        if (state.error != null) ...[
          Card(
            color: Theme.of(context).colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SelectableText(state.error!),
            ),
          ),
          const SizedBox(height: 12),
        ],
        for (var slot = 1; slot <= 3; slot++) ...[
          _AssessmentCard(
            slot: slot,
            installedCount: installed[slot]?.questionCount,
            busy: state.importing,
            onImport: () => controller.chooseAndImportAssessment(slot),
            onStart: (block) async {
              try {
                final id = controller.createAssessmentBlock(slot, block);
                final completed = await Navigator.of(context).push<bool>(
                  MaterialPageRoute<bool>(
                    builder: (_) => StudyScreen(sessionId: id),
                    fullscreenDialog: true,
                  ),
                );
                if (completed == true && context.mounted) {
                  await Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => SessionResultsPage(sessionId: id),
                    ),
                  );
                }
              } on StateError catch (error) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(error.message)),
                  );
                }
              }
            },
            sessions: controller.assessmentSessions(slot),
          ),
          const SizedBox(height: 18),
        ],
        const Card(
          child: Padding(
            padding: EdgeInsets.all(18),
            child: Text('Each assessment has its own question IDs and history. '
                'The main QBank progress stays separate. Import the same package '
                'on your other devices before restoring its synced sessions. '
                'The package files stay on each device.'),
          ),
        ),
      ],
    );
  }
}

class _AssessmentCard extends StatelessWidget {
  const _AssessmentCard({
    required this.slot,
    required this.installedCount,
    required this.busy,
    required this.onImport,
    required this.onStart,
    required this.sessions,
  });

  final int slot;
  final int? installedCount;
  final bool busy;
  final VoidCallback onImport;
  final ValueChanged<int> onStart;
  final List<SessionSummary> sessions;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Self assessment $slot',
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 6),
              Text(installedCount == null
                  ? 'No local package installed'
                  : '$installedCount questions installed locally'),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: busy ? null : onImport,
                icon: const Icon(Icons.folder_open_rounded),
                label: Text(installedCount == null
                    ? 'Import extracted folder'
                    : 'Replace local package'),
              ),
              if (installedCount != null) ...[
                const SizedBox(height: 14),
                const Text('Start a timed block'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var block = 1; block <= 4; block++)
                      FilledButton.tonal(
                        onPressed: busy ? null : () => onStart(block),
                        child: Text('Block $block'),
                      ),
                  ],
                ),
              ],
              if (sessions.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text('${sessions.length} saved block${sessions.length == 1 ? '' : 's'} '
                    '· Open Previous tests to resume or review.'),
              ],
            ],
          ),
        ),
      );
}
