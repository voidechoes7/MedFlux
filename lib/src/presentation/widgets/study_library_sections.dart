import 'package:flutter/material.dart';
import 'package:qynx_qbank/src/presentation/qynx_design.dart';

enum QynxExam {
  step1('Step 1', 'Foundational sciences'),
  step2ck('Step 2 CK', 'Clinical knowledge'),
  step3('Step 3', 'Clinical decision making');

  const QynxExam(this.label, this.focus);

  final String label;
  final String focus;

  static QynxExam fromId(Object? id) => switch (id) {
    'step2ck' => step2ck,
    'step3' => step3,
    _ => step1,
  };
}

enum QynxBank {
  uworld('UWorld', Icons.menu_book_outlined),
  amboss('AMBOSS', Icons.fact_check_outlined),
  mehlman('Mehlman', Icons.description_outlined),
  cms('CMS', Icons.assignment_outlined),
  nbme('NBME', Icons.timer_outlined),
  free120('Free 120', Icons.quiz_outlined),
  other('Other collections', Icons.folder_outlined);

  const QynxBank(this.label, this.icon);
  final String label;
  final IconData icon;

  static QynxBank fromCollection(Map<String, dynamic> row) {
    final title = ('${row['title'] ?? ''}').toLowerCase();
    if (row['id'] == 'step1-main' || title.startsWith('uworld')) return uworld;
    if (title.startsWith('amboss')) return amboss;
    if (title.startsWith('mehlman')) return mehlman;
    if (title == 'cms' || title.startsWith('cms ')) return cms;
    if (title.startsWith('nbme')) return nbme;
    if (title.startsWith('free 120')) return free120;
    return other;
  }
}

class StudyLibraryExamPicker extends StatelessWidget {
  const StudyLibraryExamPicker({
    required this.selected,
    required this.onChanged,
    super.key,
  });

  final QynxExam selected;
  final ValueChanged<QynxExam> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Choose an exam', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final exam in QynxExam.values)
              ChoiceChip(
                label: Text(exam.label),
                selected: exam == selected,
                onSelected: (_) => onChanged(exam),
                tooltip: exam.focus,
              ),
          ],
        ),
      ],
    );
  }
}

class StudyLibraryPendingCollections extends StatelessWidget {
  const StudyLibraryPendingCollections({required this.exam, super.key});

  final QynxExam exam;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final collections = [
      if (exam != QynxExam.step1)
        (Icons.menu_book_outlined, 'Question bank'),
      (Icons.timer_outlined, 'Self-assessments'),
      (Icons.fact_check_outlined, 'AMBOSS'),
      (Icons.description_outlined, 'Mehlman'),
    ];
    return QynxPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            exam == QynxExam.step1 ? 'More study resources' : 'Collections',
            style: theme.textTheme.titleLarge,
          ),
          const SizedBox(height: 6),
          Text('Pending publication', style: theme.textTheme.bodyMedium),
          const SizedBox(height: 8),
          for (final (icon, label) in collections)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(icon, color: theme.colorScheme.primary),
              title: Text(label),
            ),
        ],
      ),
    );
  }
}

