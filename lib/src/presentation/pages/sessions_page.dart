import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:qynx_qbank/src/application/app_controller.dart';
import 'package:qynx_qbank/src/domain/library_catalog.dart';
import 'package:qynx_qbank/src/presentation/pages/session_results_page.dart';
import 'package:qynx_qbank/src/presentation/pages/study_screen.dart';
import 'package:qynx_qbank/src/presentation/widgets/page_frame.dart';

class SessionsPage extends ConsumerWidget {
  const SessionsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);
    final sessions = controller.sessions();
    return PageFrame(
      title: 'Previous tests',
      subtitle: 'Resume an active session or review completed performance.',
      children: [
        if (sessions.isEmpty)
          const EmptyPanel(
              icon: Icons.history_toggle_off_rounded,
              title: 'No sessions yet',
              message: 'Your tutor and test sessions will appear here.')
        else
          Card(
            child: Column(
              children: [
                for (var index = 0; index < sessions.length; index++) ...[
                  ListTile(
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                    leading: CircleAvatar(
                      backgroundColor: sessions[index].status == 'completed'
                          ? Theme.of(context).colorScheme.primaryContainer
                          : Theme.of(context).colorScheme.tertiaryContainer,
                      child: Icon(sessions[index].status == 'completed'
                          ? Icons.done_rounded
                          : Icons.play_arrow_rounded),
                    ),
                    title: Text(
                        '${LibraryCatalog.forSlot(controller.assessmentSlotForSession(sessions[index].id))?.displayName ?? 'Question bank'} · ${sessions[index].questionCount} questions'),
                    subtitle: Text(
                        '${DateFormat.yMMMd().add_jm().format(sessions[index].startedAt)} · ${sessions[index].status}'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                            '${(sessions[index].percentCorrect * 100).round()}%',
                            style: Theme.of(context).textTheme.titleMedium),
                        const SizedBox(width: 8),
                        const Icon(Icons.chevron_right_rounded),
                      ],
                    ),
                    onTap: () async {
                      final item = sessions[index];
                      if (item.status == 'completed') {
                        await Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                SessionResultsPage(sessionId: item.id),
                          ),
                        );
                        return;
                      }
                      final completed = await Navigator.of(context).push<bool>(
                        MaterialPageRoute<bool>(
                          builder: (_) => StudyScreen(sessionId: item.id),
                        ),
                      );
                      if (completed == true && context.mounted) {
                        await Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                SessionResultsPage(sessionId: item.id),
                          ),
                        );
                      }
                    },
                  ),
                  if (index != sessions.length - 1) const Divider(height: 1),
                ],
              ],
            ),
          ),
      ],
    );
  }
}
