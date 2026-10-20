import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:qynx_qbank/src/application/app_controller.dart';
import 'package:qynx_qbank/src/presentation/widgets/page_frame.dart';

class NotesPage extends ConsumerWidget {
  const NotesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(appControllerProvider);
    final notes = ref.read(appControllerProvider.notifier).notes();
    return PageFrame(
      title: 'Study notes',
      subtitle: 'Private notes attached to stable question IDs.',
      children: [
        if (notes.isEmpty)
          const EmptyPanel(
            icon: Icons.note_add_outlined,
            title: 'No notes yet',
            message:
                'Open the note tool inside a question to capture a learning point.',
          )
        else
          ...notes.map(
            (note) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.all(18),
                  leading: const CircleAvatar(
                      child: Icon(Icons.sticky_note_2_rounded)),
                  title: Text('Question ${note.questionId}'),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(note.body,
                        maxLines: 4, overflow: TextOverflow.ellipsis),
                  ),
                  trailing: Text(DateFormat.MMMd().format(note.updatedAt)),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
