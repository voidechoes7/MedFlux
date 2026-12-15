import 'dart:math';
import 'package:qynx_qbank/src/data/clinical_reference.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/data/reading_cards.dart';
import 'package:qynx_qbank/src/presentation/widgets/study_library_sections.dart';
import 'package:qynx_qbank/src/presentation/study_page.dart';

Future<void> practiceTopic(
  BuildContext context,
  QynxApi api,
  List<int> ids, {
  String? title,
}) async {
  final block = await showModalBottomSheet<String>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => TopicPicker(api: api, ids: ids, title: title),
  );
  if (context.mounted && block != null) {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => StudyPage(blockId: block)),
    );
  }
}

class TopicPicker extends StatefulWidget {
  const TopicPicker({
    required this.api,
    required this.ids,
    this.title,
    super.key,
  });
  final QynxApi api;
  final List<int> ids;
  final String? title;
  @override
  State<TopicPicker> createState() => _TopicPickerState();
}

class _TopicPickerState extends State<TopicPicker> {
  String exam = 'all', pool = 'all', mode = 'tutor';
  String? bank, error, key;
  int size = 1, seq = 0;
  bool loading = false, starting = false;
  List<Map> banks = [];
  int get available => banks
      .where((b) => bank == null || b['id'] == bank)
      .fold(0, (sum, b) => sum + (b['total'] as int));
  Map<String, dynamic> get filters => {
    'ids': widget.ids,
    'exam': exam,
    'pool': pool,
  };

  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh() async {
    final request = ++seq;
    setState(() {
      loading = true;
      key = error = bank = null;
      banks = [];
      size = 1;
    });
    try {
      final response = await widget.api.topicPractice({
        ...filters,
        'mode': 'counts',
      });
      if (!mounted || seq != request) return;
      setState(() {
        banks = (response['banks'] as List).cast<Map>();
        loading = false;
      });
    } catch (e) {
      if (mounted && seq == request)
        setState(() {
          loading = false;
          error = e is QynxApiException
              ? e.message
              : 'Connect to refresh your available questions.';
        });
    }
  }

  Future<void> start() async {
    if (starting || loading || available < size) return;
    setState(() {
      starting = true;
      error = null;
    });
    key ??= const Uuid().v4();
    try {
      final result = await widget.api.topicPractice({
        ...filters,
        'mode': mode,
        'size': size,
        'bank': bank,
        'key': key,
      });
      if (mounted) Navigator.pop(context, result['id'] as String);
    } catch (e) {
      if (mounted)
        setState(() {
          starting = false;
          error = e is QynxApiException
              ? e.message
              : 'Retry with the same settings to resume.';
        });
    }
  }

  Widget choices(
    Map<String, String> labels,
    String current,
    ValueChanged<String> select,
  ) => Wrap(
    spacing: 6,
    children: [
      for (final e in labels.entries)
        ChoiceChip(
          label: Text(e.value),
          selected: current == e.key,
          onSelected: starting
              ? null
              : (_) {
                  if (e.key != current) select(e.key);
                },
        ),
    ],
  );
  @override
  Widget build(BuildContext context) {
    final maxSize = min(available, 40);
    return PopScope(
      canPop: !starting,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.title ?? 'Practice this topic',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 10),
              choices(
                {
                  'all': 'All exams',
                  for (final e in QynxExam.values) e.name: e.label,
                },
                exam,
                (v) {
                  exam = v;
                  refresh();
                },
              ),
              choices(
                const {
                  'all': 'All',
                  'unused': 'Unused',
                  'incorrect': 'Incorrect',
                  'flagged': 'Flagged',
                },
                pool,
                (v) {
                  pool = v;
                  refresh();
                },
              ),
              const Divider(height: 26),
              if (loading) const LinearProgressIndicator(),
              if (error != null) ...[
                Text(error!),
                TextButton(
                  onPressed: refresh,
                  child: const Text('Refresh availability'),
                ),
              ],
              if (!loading && error == null && banks.isEmpty)
                const Text(
                  'No available questions for these filters. Active blocks reserve their questions.',
                ),
              if (banks.isNotEmpty) ...[
                Text(
                  'Question banks',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Wrap(
                  spacing: 6,
                  children: [
                    ChoiceChip(
                      selected: bank == null,
                      label: Text(
                        'All banks · ${banks.fold<int>(0, (n, b) => n + (b["total"] as int))}',
                      ),
                      onSelected: starting
                          ? null
                          : (_) => setState(() {
                              bank = null;
                              key = null;
                              size = 1;
                            }),
                    ),
                    for (final b in banks)
                      ChoiceChip(
                        selected: b['id'] == bank,
                        label: Text(
                          '${b["title"]} · ${QynxExam.fromId(b["exam"]).label} · ${b["total"]}',
                          maxLines: 3,
                        ),
                        onSelected: starting
                            ? null
                            : (_) => setState(() {
                                bank = b['id'] as String;
                                key = null;
                                size = 1;
                              }),
                      ),
                  ],
                ),
                const Divider(height: 26),
                choices(
                  const {'tutor': 'Tutor', 'exam': 'Exam'},
                  mode,
                  (v) => setState(() {
                    key = null;
                    mode = v;
                  }),
                ),
                const SizedBox(height: 8),
                Text('$available available · Active blocks excluded'),
                if (maxSize > 1)
                  Row(
                    children: [
                      Expanded(
                        child: Slider(
                          value: size.toDouble(),
                          min: 1,
                          max: maxSize.toDouble(),
                          divisions: maxSize - 1,
                          label: '$size',
                          onChanged: starting
                              ? null
                              : (v) => setState(() {
                                  size = v.round();
                                  key = null;
                                }),
                        ),
                      ),
                      TextButton(
                        onPressed: starting
                            ? null
                            : () => setState(() {
                                size = maxSize;
                                key = null;
                              }),
                        child: Text(available > 40 ? 'Max 40' : 'All $maxSize'),
                      ),
                    ],
                  ),
                FilledButton.icon(
                  onPressed: starting ? null : start,
                  icon: const Icon(Icons.play_arrow),
                  label: Text(
                    starting
                        ? 'Starting…'
                        : size == 1
                        ? 'Start 1 question'
                        : 'Start $size questions',
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class ReadingCardEditor extends StatefulWidget {
  const ReadingCardEditor({
    super.key,
    required this.api,
    required this.exam,
    required this.articleId,
    required this.section,
    required this.drafts,
    this.sourceId,
  });
  final QynxApi api;
  final QynxExam exam;
  final String articleId;
  final int section;
  final int? sourceId;
  final List<ReadingCard> drafts;
  @override
  State<ReadingCardEditor> createState() => _ReadingCardEditorState();
}

class _ReadingCardEditorState extends State<ReadingCardEditor> {
  late final front = TextEditingController(text: widget.drafts.first.front);
  late final back = TextEditingController(text: widget.drafts.first.back);
  late QynxExam exam = widget.exam;
  String draftId = const Uuid().v4();
  int index = 0;
  bool saving = false;
  String? error;
  @override
  void dispose() {
    front.dispose();
    back.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (saving) return;
    if (front.text.trim().isEmpty ||
        back.text.trim().isEmpty ||
        front.text.length > 500 ||
        back.text.length > 2000) {
      setState(() => error = 'Enter a prompt and an answer within the limits.');
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.api.changeFlashcard({
        'action': 'create',
        'exam': exam.name,
        'front': front.text.trim(),
        'back': back.text.trim(),
        'articleId': widget.articleId,
        'section': widget.section,
        if (widget.sourceId != null) 'sourceId': widget.sourceId,
        'draftId': draftId,
      });
      if (mounted) Navigator.pop(context, exam);
    } catch (e) {
      if (mounted)
        setState(() {
          saving = false;
          error = e is QynxApiException
              ? e.message
              : 'Unable to save. Retry when connected.';
        });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: AlertDialog(
      title: const Text('Flashcard from reading'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Drafted on this device. Review the wording before saving to your account.',
              ),
              IgnorePointer(
                ignoring: saving,
                child: StudyLibraryExamPicker(
                  selected: exam,
                  onChanged: (e) => setState(() => exam = e),
                ),
              ),
              if (widget.drafts.length > 1)
                TextButton.icon(
                  onPressed: saving
                      ? null
                      : () => setState(() {
                          index = (index + 1) % widget.drafts.length;
                          front.text = widget.drafts[index].front;
                          back.text = widget.drafts[index].back;
                          draftId = const Uuid().v4();
                          error = null;
                        }),
                  icon: const Icon(Icons.autorenew),
                  label: Text(
                    'Another draft · ${index + 1}/${widget.drafts.length}',
                  ),
                ),
              const SizedBox(height: 8),
              TextField(
                controller: front,
                enabled: !saving,
                minLines: 2,
                maxLines: 6,
                maxLength: 500,
                decoration: const InputDecoration(labelText: 'Prompt'),
              ),
              TextField(
                controller: back,
                enabled: !saving,
                minLines: 1,
                maxLines: 5,
                maxLength: 2000,
                decoration: const InputDecoration(labelText: 'Answer'),
              ),
              if (error != null) Text(error!),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: saving ? null : save,
          child: Text(saving ? 'Saving…' : 'Save card'),
        ),
      ],
    ),
  );
}

Future<void> choosePracticeTopic(
  BuildContext context,
  QynxApi api,
  BoardLibrary book,
  BoardTopic current,
) async {
  final linked = book.topics
      .where((t) => book.countFor(t.id)>0)
      .toList();
  final groups = <String, String>{};
  for (final topic in linked) {
    final group = sharedTopicGroup(current, topic);
    if (group != null) groups[topic.id] = group;
  }
  final suggestions = linked.where((t) => groups.containsKey(t.id)).toList()
    ..sort((a, b) {
      final rankA = groups[a.id] == 'Same title' ? 0 : 1;
      final rankB = groups[b.id] == 'Same title' ? 0 : 1;
      return rankA == rankB
          ? a.title.compareTo(b.title)
          : rankA.compareTo(rankB);
    });
  String query = '';
  final picked = await showModalBottomSheet<BoardTopic>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        final terms = query.toLowerCase().trim().split(RegExp(r'\s+'));
        final results = query.trim().isEmpty
            ? suggestions
            : linked.where((t) => t.matches(terms, null, null)).toList();
        return Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            0,
            16,
            MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * .7,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Practice another topic',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                const Text(
                  'No direct questions for this article. Choose a topic from the same category or search all linked topics.',
                ),
                const SizedBox(height: 10),
                TextField(
                  onChanged: (v) => update(() => query = v),
                  decoration: const InputDecoration(
                    labelText: 'Search linked topics',
                    prefixIcon: Icon(Icons.search),
                  ),
                ),
                Expanded(
                  child: results.isEmpty
                      ? const Center(
                          child: Text('Try a different title or specialty.'),
                        )
                      : ListView.builder(
                          key: ValueKey(query),
                          itemCount: results.length,
                          itemBuilder: (context, i) {
                            final topic = results[i];
                            final group = groups[topic.id];
                            return ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(topic.title),
                              subtitle: Text(
                                [
                                  topic.source,
                                  if (group != null) group,
                                  '${book.countFor(topic.id)} linked',
                                ].join(' · '),
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => Navigator.pop(context, topic),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
  if (context.mounted && picked != null) {
    List<int> ids;
    try {
      ids=await book.linkedIds(picked.id);
    } catch (_) {
      if(context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not load questions. Check your connection.')));
      return;
    }
    if(!context.mounted) return;
    await practiceTopic(
      context,
      api,
      ids,
      title: picked.title,
    );
  }
}
