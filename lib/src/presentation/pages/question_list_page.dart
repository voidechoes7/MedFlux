import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qynx_qbank/src/application/app_controller.dart';
import 'package:qynx_qbank/src/domain/study_models.dart';
import 'package:qynx_qbank/src/presentation/pages/question_lookup_page.dart';
import 'package:qynx_qbank/src/presentation/widgets/page_frame.dart';

class QuestionListPage extends ConsumerWidget {
  const QuestionListPage({
    required this.pool,
    required this.title,
    this.subjectId,
    this.systemId,
    super.key,
  });
  final QuestionPool pool;
  final String title;
  final int? subjectId;
  final int? systemId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(appControllerProvider);
    final questions =
        ref.read(appControllerProvider.notifier).questionList(
          pool,
          subjectId: subjectId,
          systemId: systemId,
        );
    return PageFrame(
      title: title,
      subtitle: questions.length == 250
          ? 'Showing the first 250 matching questions.'
          : '${questions.length} matching questions.',
      children: [
        if (questions.isEmpty)
          EmptyPanel(
            icon: pool == QuestionPool.marked
                ? Icons.bookmark_add_outlined
                : Icons.auto_awesome_rounded,
            title: pool == QuestionPool.unused
                ? 'You used every question'
                : 'Nothing here yet',
            message: pool == QuestionPool.marked
                ? 'Mark questions during a session to collect them here.'
                : pool == QuestionPool.incorrect
                    ? 'Questions whose latest result is incorrect will appear here.'
                    : 'No questions match this list.',
          )
        else
          Card(
            child: Column(
              children: [
                for (var index = 0; index < questions.length; index++) ...[
                  ListTile(
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 20, vertical: 5),
                    leading: CircleAvatar(child: Text('${index + 1}')),
                    title: Text(questions[index].title,
                        maxLines: 2, overflow: TextOverflow.ellipsis),
                    subtitle: Builder(
                      builder: (context) {
                        final controller = ref.read(appControllerProvider.notifier);
                        final status = controller.questionStatus(questions[index].id);
                        return Text('Question ID ${questions[index].id} · $status');
                      },
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => Scaffold(
                          appBar: AppBar(title: const Text('Question review')),
                          body: QuestionLookupPage(
                            initialQuestionId: questions[index].id,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (index != questions.length - 1) const Divider(height: 1),
                ],
              ],
            ),
          ),
      ],
    );
  }
}
