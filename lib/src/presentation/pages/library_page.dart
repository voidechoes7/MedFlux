import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qynx_qbank/src/application/app_controller.dart';
import 'package:qynx_qbank/src/domain/library_catalog.dart';
import 'package:qynx_qbank/src/presentation/pages/qbank_page.dart';
import 'package:qynx_qbank/src/presentation/pages/session_results_page.dart';
import 'package:qynx_qbank/src/presentation/pages/study_screen.dart';
import 'package:qynx_qbank/src/presentation/widgets/page_frame.dart';

class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({required this.onNavigate, super.key});
  final ValueChanged<int> onNavigate;

  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends ConsumerState<LibraryPage> {
  LibrarySource? _source;
  LibraryPackage? _package;
  bool _showBank = false;

  void _back() => setState(() {
    if (_showBank) {
      _showBank = false;
    } else if (_package != null) {
      _package = null;
    } else {
      _source = null;
    }
  });

  Future<void> _import(LibraryPackage item) async {
    final controller = ref.read(appControllerProvider.notifier);
    final success = item.slot == 0
        ? await controller.chooseAndImportContent()
        : item.slot <= 3
            ? await controller.chooseAndImportAssessment(item.slot)
            : await controller.chooseAndImportLibraryPackage(item.slot);
    if (success && mounted) {
      controller.selectLibraryPackage(item.slot);
      setState(() {});
    }
  }

  Future<void> _startBlock(LibraryPackage item, int block) async {
    final controller = ref.read(appControllerProvider.notifier);
    try {
      final id = controller.createAssessmentBlock(item.slot, block);
      final completed = await Navigator.of(context).push<bool>(
          MaterialPageRoute(builder: (_) => StudyScreen(sessionId: id),
              fullscreenDialog: true));
      if (completed == true && mounted) {
        await Navigator.of(context).push<void>(MaterialPageRoute(
            builder: (_) => SessionResultsPage(sessionId: id)));
      }
    } on StateError catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(error.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);
    if (_showBank) {
      return QBankPage(onBack: _back,
          onCreateTest: () => widget.onNavigate(2));
    }
    final source = _source;
    final item = _package;
    final installed = item == null ? null : item.slot == 0
        ? (controller.userDatabase.activeContent()?['question_count'] as num?)?.toInt()
        : controller.installedPackage(item.slot)?.questionCount;
    final entries = source == null ? const <LibraryPackage>[]
        : LibraryCatalog.packagesFor('usmle', source.id);

    return PageFrame(
      title: item?.title ?? source?.title ?? 'USMLE library',
      subtitle: item != null
          ? '${source!.title} · ${item.group} · Local content and separate study history'
          : source != null
              ? 'Choose a question bank or assessment package.'
              : 'Choose a source, then import each extracted package on this device.',
      actions: [if (source != null) TextButton.icon(onPressed: _back,
          icon: const Icon(Icons.arrow_back_rounded),
          label: Text(item == null ? 'Sources' : 'Packages'))],
      children: [
        if (state.importing) ...[
          LinearProgressIndicator(value: state.importProgress),
          const SizedBox(height: 8), Text(state.importLabel),
          const SizedBox(height: 16),
        ],
        if (state.error != null) ...[
          Card(color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(padding: const EdgeInsets.all(16),
                  child: SelectableText(state.error!))),
          const SizedBox(height: 16),
        ],
        if (source == null) ...[
          const _IntroCard(),
          const SizedBox(height: 18),
          for (final entry in LibraryCatalog.sources) ...[
            _LibraryCard(title: entry.title, detail: entry.description,
                badge: '${LibraryCatalog.packagesFor('usmle', entry.id).length} packages',
                onTap: () => setState(() => _source = entry)),
            const SizedBox(height: 12),
          ],
        ] else if (item == null) ...[
          for (final group in entries.map((e) => e.group).toSet()) ...[
            Padding(padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(group, style: Theme.of(context).textTheme.titleLarge)),
            for (final entry in entries.where((e) => e.group == group)) ...[
              _LibraryCard(title: entry.title,
                  detail: entry.isAssessment ? 'Timed blocks and saved results'
                      : 'Practice, search, and progress',
                  badge: entry.slot == 0
                      ? (controller.userDatabase.activeContent() == null
                          ? 'Import locally' : 'Installed')
                      : (controller.installedPackage(entry.slot) == null
                          ? 'Import locally' : 'Installed'),
                  onTap: () {
                    final available = entry.slot == 0
                        ? controller.userDatabase.activeContent() != null
                        : controller.installedPackage(entry.slot) != null;
                    if (available && !entry.isAssessment) {
                      controller.selectLibraryPackage(entry.slot);
                      setState(() { _package = entry; _showBank = true; });
                    } else {
                      setState(() => _package = entry);
                    }
                  }),
              const SizedBox(height: 10),
            ],
          ],
        ] else ...[
          Card(child: Padding(padding: const EdgeInsets.all(20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(installed == null ? 'No package installed' :
                        '$installed questions installed locally',
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    const Text('Select the innermost extracted folder containing '
                        'one question database and its media folder. The app '
                        'validates and copies it into private device storage.'),
                    const SizedBox(height: 16),
                    OutlinedButton.icon(onPressed: state.importing
                        ? null : () => _import(item),
                        icon: const Icon(Icons.folder_open_rounded),
                        label: Text(installed == null ? 'Import local folder' :
                            'Import same package again')),
                    if (installed != null && !item.isAssessment) ...[
                      const SizedBox(height: 12),
                      FilledButton.icon(onPressed: () {
                        controller.selectLibraryPackage(item.slot);
                        setState(() => _showBank = true);
                      }, icon: const Icon(Icons.menu_book_rounded),
                          label: const Text('Open QBank')),
                    ],
                    if (installed != null && item.isAssessment) ...[
                      const SizedBox(height: 18),
                      const Text('Start a timed block'),
                      const SizedBox(height: 8),
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        for (var block = 1; block <= 4; block++)
                          FilledButton.tonal(onPressed: () => _startBlock(item, block),
                              child: Text('Block $block')),
                      ]),
                      if (item.slot >= 12 && item.slot <= 14) ...[
                        const SizedBox(height: 12),
                        const Text('This source form lacks explanations for its questions.'),
                      ],
                    ],
                  ]))),
        ],
        const SizedBox(height: 18),
        const Text('Questions and media stay on this device. Your progress uses the existing encrypted sync.'),
      ],
    );
  }
}

class _IntroCard extends StatelessWidget {
  const _IntroCard();
  @override
  Widget build(BuildContext context) => Card(child: Padding(
      padding: const EdgeInsets.all(22), child: Column(
      crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Your USMLE workspace', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        const Text('UWorld, AMBOSS, and NBME have separate local libraries. '
            'Your original Step 1 bank and its progress remain in place.'),
      ])));
}

class _LibraryCard extends StatelessWidget {
  const _LibraryCard({required this.title, required this.detail,
      required this.badge, required this.onTap});
  final String title;
  final String detail;
  final String badge;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Card(clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: Padding(
          padding: const EdgeInsets.all(18), child: Row(children: [
            Icon(Icons.local_library_outlined,
                color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 14),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                children: [Text(title,
                    style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 4), Text(detail),
                  const SizedBox(height: 4), Text(badge,
                      style: TextStyle(color: Theme.of(context).colorScheme.primary)),
                ])),
            const Icon(Icons.chevron_right_rounded),
          ]))));
}
