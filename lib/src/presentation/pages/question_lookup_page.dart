import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qynx_qbank/src/application/app_controller.dart';
import 'package:qynx_qbank/src/domain/content_models.dart';
import 'package:qynx_qbank/src/presentation/pages/study_screen.dart';
import 'package:qynx_qbank/src/presentation/widgets/page_frame.dart';

class QuestionLookupPage extends ConsumerStatefulWidget {
  const QuestionLookupPage({this.initialQuestionId, super.key});

  final int? initialQuestionId;

  @override
  ConsumerState<QuestionLookupPage> createState() =>
      _QuestionLookupPageState();
}

class _QuestionLookupPageState extends ConsumerState<QuestionLookupPage> {
  final _id = TextEditingController();
  final _text = TextEditingController();
  Question? _question;
  List<QuestionBrief> _results = const [];
  var _searchMode = 'id';
  var _searched = false;
  var _revealed = false;

  AppController get _controller => ref.read(appControllerProvider.notifier);

  @override
  void initState() {
    super.initState();
    if (widget.initialQuestionId != null) {
      _id.text = '${widget.initialQuestionId}';
      _question = _controller.findQuestionById(widget.initialQuestionId!);
      _searched = true;
    }
  }

  @override
  void dispose() {
    _id.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(appControllerProvider);
    final question = _question;
    return PageFrame(
      title: 'Find questions',
      subtitle:
          'Search the selected local bank by ID or text. Looking up a question never records an attempt.',
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'id', label: Text('Question ID')),
                    ButtonSegment(value: 'text', label: Text('Search text')),
                  ],
                  selected: {_searchMode},
                  onSelectionChanged: (selection) => setState(() {
                    _searchMode = selection.single;
                    _searched = false;
                    _question = null;
                    _results = const [];
                    _revealed = false;
                  }),
                ),
                const SizedBox(height: 16),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final field = _searchMode == 'id'
                        ? TextField(
                            controller: _id,
                            keyboardType: TextInputType.number,
                            textInputAction: TextInputAction.search,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            decoration: const InputDecoration(
                              labelText: 'Question ID',
                              hintText: 'Example: 118742',
                              prefixIcon: Icon(Icons.tag_rounded),
                            ),
                            onSubmitted: (_) => _search(),
                          )
                        : TextField(
                            controller: _text,
                            textInputAction: TextInputAction.search,
                            decoration: const InputDecoration(
                              labelText: 'Words in title, question, or explanation',
                              hintText: 'Example: mitral stenosis',
                              prefixIcon: Icon(Icons.search_rounded),
                            ),
                            onSubmitted: (_) => _search(),
                          );
                    final button = FilledButton.icon(
                      onPressed: _search,
                      icon: const Icon(Icons.search_rounded),
                      label: const Text('Search'),
                    );
                    if (constraints.maxWidth < 560) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [field, const SizedBox(height: 12), button],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: field),
                        const SizedBox(width: 12),
                        button,
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (_searched && question == null && _results.isEmpty)
          EmptyPanel(
            icon: Icons.search_off_rounded,
            title: _searchMode == 'id' ? 'Question ID not found' : 'No results',
            message: _searchMode == 'id'
                ? 'IDs are intentionally sparse, so many numbers between the lowest and highest ID do not exist.'
                : 'Enter at least two characters. Search stays on this device and uses the selected package.',
          ),
        if (_results.isNotEmpty && question == null)
          Card(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    '${_results.length} matching questions${_results.length == 80 ? ' (first 80)' : ''}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                for (final item in _results)
                  ListTile(
                    title: Text(item.title,
                        maxLines: 2, overflow: TextOverflow.ellipsis),
                    subtitle: Text('Question ID ${item.id}'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => setState(() {
                      _question = _controller.findQuestionById(item.id);
                      _revealed = false;
                    }),
                  ),
              ],
            ),
          ),
        if (question != null && _searchMode == 'text')
          TextButton.icon(
            onPressed: () => setState(() {
              _question = null;
              _revealed = false;
            }),
            icon: const Icon(Icons.arrow_back_rounded),
            label: const Text('Search results'),
          ),
        if (question != null) _QuestionLookupResult(
          question: question,
          revealed: _revealed,
          subjectLabel: _controller.subjectLabel(question.subjectId),
          systemLabel: _controller.systemLabel(question.systemId),
          resolveMedia: _controller.resolveMedia,
          onReveal: () => setState(() => _revealed = true),
          onOpenReference: _openLocalReference,
        ),
      ],
    );
  }

  void _search() {
    FocusScope.of(context).unfocus();
    if (_searchMode == 'text') {
      setState(() {
        _searched = true;
        _revealed = false;
        _question = null;
        _results = _controller.searchQuestions(_text.text);
      });
      return;
    }
    final parsed = int.tryParse(_id.text.trim());
    setState(() {
      _searched = true;
      _revealed = false;
      _results = const [];
      _question = parsed == null ? null : _controller.findQuestionById(parsed);
    });
  }

  Future<void> _openLocalReference(String? reference) async {
    if (reference == null || reference.trim().isEmpty) return;
    final cleanReference = reference.trim().split('#').first.split('?').first;
    final resolved = _controller.resolveMedia(cleanReference);
    if (resolved == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'This legacy reference is not included in the offline content package.',
          ),
        ),
      );
      return;
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Exhibit'),
            leading: IconButton(
              icon: const Icon(Icons.close_rounded),
              onPressed: () => Navigator.pop(context),
            ),
          ),
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: LocalQuestionMedia(path: resolved, interactive: true),
            ),
          ),
        ),
      ),
    );
  }
}

class _QuestionLookupResult extends StatelessWidget {
  const _QuestionLookupResult({
    required this.question,
    required this.revealed,
    required this.subjectLabel,
    required this.systemLabel,
    required this.resolveMedia,
    required this.onReveal,
    required this.onOpenReference,
  });

  final Question question;
  final bool revealed;
  final String subjectLabel;
  final String systemLabel;
  final String? Function(String name) resolveMedia;
  final VoidCallback onReveal;
  final Future<void> Function(String? reference) onOpenReference;

  static final RegExp _mediaReferencePattern = RegExp(
    r'''(?:src|href)\s*=\s*["']([^"']+\.(?:png|jpe?g|gif|mp4|mp3))(?:\?[^"']*)?["']''',
    caseSensitive: false,
  );

  Iterable<String> _referencesIn(String html) =>
      _mediaReferencePattern.allMatches(html).map((match) => match.group(1)!);

  List<String> _resolvedMedia(Iterable<String> names) {
    final seen = <String>{};
    final paths = <String>[];
    for (final name in names) {
      final path = resolveMedia(name);
      if (path != null && seen.add(path)) paths.add(path);
    }
    return paths;
  }

  @override
  Widget build(BuildContext context) {
    final stemMedia = _resolvedMedia({
      if (question.mediaName != null) question.mediaName!,
      ..._referencesIn(question.stemHtml),
    });
    final explanationMedia = _resolvedMedia({
      ...question.otherMediaNames,
      ..._referencesIn(question.explanationHtml),
    });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Chip(label: Text('ID ${question.id}')),
            Chip(label: Text(subjectLabel)),
            Chip(label: Text(systemLabel)),
            const Chip(
              avatar: Icon(Icons.visibility_off_outlined, size: 18),
              label: Text('No attempt recorded'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: SafeQuestionHtml(
              html: question.stemHtml,
              onLocalLink: onOpenReference,
            ),
          ),
        ),
        if (stemMedia.isNotEmpty) ...[
          const SizedBox(height: 12),
          QuestionMediaGallery(paths: stemMedia),
        ],
        const SizedBox(height: 16),
        for (var index = 0; index < question.answers.length; index++) ...[
          _LookupAnswer(
            index: index,
            answer: question.answers[index],
            correct: revealed &&
                question.answers[index].answerId == question.correctAnswerId,
            mediaPaths:
                _resolvedMedia(_referencesIn(question.answers[index].html)),
            onOpenReference: onOpenReference,
          ),
          const SizedBox(height: 9),
        ],
        const SizedBox(height: 8),
        if (!revealed)
          FilledButton.icon(
            onPressed: onReveal,
            icon: const Icon(Icons.visibility_rounded),
            label: const Text('Reveal answer and explanation'),
          )
        else ...[
          Card(
            color: Theme.of(context)
                .colorScheme
                .secondaryContainer
                .withValues(alpha: .28),
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.lightbulb_rounded,
                          color: Theme.of(context).colorScheme.primary),
                      const SizedBox(width: 10),
                      Text('Explanation',
                          style: Theme.of(context).textTheme.titleLarge),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SafeQuestionHtml(
                    html: question.explanationHtml,
                    onLocalLink: onOpenReference,
                  ),
                  if (explanationMedia.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    QuestionMediaGallery(paths: explanationMedia),
                  ],
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _LookupAnswer extends StatelessWidget {
  const _LookupAnswer({
    required this.index,
    required this.answer,
    required this.correct,
    required this.mediaPaths,
    required this.onOpenReference,
  });

  final int index;
  final AnswerChoice answer;
  final bool correct;
  final List<String> mediaPaths;
  final Future<void> Function(String? reference) onOpenReference;

  @override
  Widget build(BuildContext context) {
    const success = Color(0xFF059669);
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: correct
            ? success.withValues(alpha: .09)
            : scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: correct ? success : scheme.outlineVariant,
          width: correct ? 1.6 : 1,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 17,
            backgroundColor:
                correct ? success : scheme.surfaceContainerHighest,
            foregroundColor: correct ? Colors.white : scheme.onSurface,
            child: Text(
              String.fromCharCode(65 + index),
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SafeQuestionHtml(
                  html: answer.html,
                  onLocalLink: onOpenReference,
                ),
                if (mediaPaths.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  QuestionMediaGallery(paths: mediaPaths, compact: true),
                ],
              ],
            ),
          ),
          if (correct)
            const Padding(
              padding: EdgeInsets.only(left: 8, top: 7),
              child: Icon(Icons.check_circle_rounded, color: success),
            ),
        ],
      ),
    );
  }
}
