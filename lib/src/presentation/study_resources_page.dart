import 'dart:async';
import 'package:qynx_qbank/src/data/recall.dart';
import 'package:qynx_qbank/src/presentation/error_card.dart';
import 'package:flutter/material.dart';
import 'package:qynx_qbank/src/data/anki_export.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/presentation/offline_library_page.dart';
import 'package:qynx_qbank/src/presentation/qynx_design.dart';
import 'package:qynx_qbank/src/presentation/widgets/study_library_sections.dart';
import 'package:url_launcher/url_launcher.dart';

class StudyResourcesPage extends StatefulWidget {
  const StudyResourcesPage({super.key, required this.api, required this.exam, this.accountId});

  final QynxApi api;
  final QynxExam exam;
  final String? accountId;

  @override
  State<StudyResourcesPage> createState() => _StudyResourcesPageState();
}

class _StudyResourcesPageState extends State<StudyResourcesPage> {
  late QynxExam _exam = widget.exam;
  List<Map<String, dynamic>> _deck = const [];
  bool _loading = true;
  bool _working = false;
  bool _showAll = false;
  String? _error;
  String? _revealed;
  Timer? _clock;

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted && !_working && _revealed == null && _deck.isNotEmpty) {
        setState(() {});
      }
    });
    _reload();
  }

  Future<void> _reload() async {
    try {
      final result = await widget.api.flashcards();
      if (!mounted) return;
      setState(() {
        _deck = (result['cards'] as List).whereType<Map<String, dynamic>>().toList();
        _error = null;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error is QynxApiException
        ? error.message : 'The deck could not refresh. Try again.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _change(Map<String, dynamic> payload) async {
    if (_working) return;
    setState(() { _working = true; _error = null; });
    try {
      await widget.api.changeFlashcard(payload);
      if (!mounted) return;
      setState(() => _revealed = null);
      await _reload();
    } catch (error) {
      if (mounted) setState(() => _error = error is QynxApiException
        ? error.message : 'That change could not be saved. Refresh and try again.');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Map<String, dynamic> _cardAction(String action, Map<String, dynamic> card) =>
    {'action': action, 'id': card['id'], 'revision': card['revision']};

  Future<void> _edit([Map<String, dynamic>? card]) async {
    final input = await showDialog<Map<String, dynamic>>(context: context,
      builder: (_) => _FlashcardEditor(exam: _exam, card: card));
    if (input == null || !mounted) return;
    await _change({
      if (card == null) 'action': 'create' else ..._cardAction('edit', card),
      ...input,
    });
  }

  Future<void> _remove(Map<String, dynamic> card) async {
    final confirmed = await showDialog<bool>(context: context, builder: (context) =>
      AlertDialog(title: const Text('Delete this flashcard?'), actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
      ]));
    if (mounted && confirmed == true) await _change(_cardAction('delete', card));
  }

  DateTime _due(Map<String, dynamic> card) =>
    DateTime.tryParse('${card['due_at']}') ?? DateTime.now();

  Future<void> _exportAnki(List<Map<String, dynamic>> cards) async {
    final exam = _exam;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Export ${exam.label} flashcards?'),
        content: Text(
          '${cards.length} personal cards will be exported as a readable TSV '
          'for Anki. Only the front and back text are included.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true),
            child: const Text('Export')),
        ],
      ),
    );
    if (!mounted || confirmed != true || _working) return;
    setState(() => _working = true);
    try {
      final saved = await saveAnkiFlashcards(exam.name, cards);
      if (!mounted || !saved) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Flashcards exported. Import the TSV in Anki.')),
      );
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not export the deck. Try again.');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  void _onCard(QynxExam exam){
    if(!mounted)return;
    setState((){_exam=exam;_revealed=null;});
    _reload();
  }

  Widget _source(Map<String,dynamic> card)=>TextButton.icon(
    onPressed:()=>openCardSource(context,widget.api,widget.accountId,card,_onCard),
    icon:const Icon(Icons.menu_book_outlined),
    label:Text(card['source_id']==null?'Read source':'Read source · Q${card["source_id"]}'));

  String _topic = 'All topics';
  Widget _flashcards() {
    final cards = _deck.where((card) => card['exam'] == _exam.name && (_topic=='All topics'||topicOf(card['back'])==_topic)).toList()..sort((a,b)=>_due(a).compareTo(_due(b)));
    final now = DateTime.now();
    final due = cards.where((card) => !_due(card).isAfter(now)).toList();
    final upcoming = cards.where((card) {
      final time = _due(card);
      return time.isAfter(now) && time.isBefore(now.add(const Duration(days: 7)));
    }).length;
    final review = due.firstOrNull;
    final next = cards.isEmpty ? null : _due(cards.first).toLocal();
    return ListView(padding: const EdgeInsets.all(18), children: [
      StudyLibraryExamPicker(selected: _exam, onChanged: (exam) => setState(() {
        _exam = exam;
        _topic = 'All topics';
        _revealed = null;
      })),
      const SizedBox(height: 14),
      DropdownButton<String>(isExpanded:true,value:_topic,
        items:[for(final t in ['All topics',...topics.keys])
          DropdownMenuItem(value:t,child:Text(t))],
        onChanged:(v)=>setState((){_topic=v!;_revealed=null;})),
      Wrap(spacing: 12, runSpacing: 8, children: [
        FilledButton.icon(onPressed: _working ? null : () => _edit(),
          icon: const Icon(Icons.add), label: const Text('New flashcard')),
        OutlinedButton.icon(onPressed: _working ? null : _reload,
          icon: const Icon(Icons.sync), label: const Text('Refresh deck')),
        OutlinedButton.icon(
          onPressed: _loading || _working || cards.isEmpty ? null :
            () => _exportAnki(cards),
          icon: const Icon(Icons.download_outlined),
          label: const Text('Export to Anki'),
        ),
      ]),
      const SizedBox(height: 12),
      if (_loading || _working) const LinearProgressIndicator(),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 12),
        child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
      const SizedBox(height: 12),
      QynxPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Review schedule', style: Theme.of(context).textTheme.titleMedium),
        Text('${due.length} due now · $upcoming due in the next 7 days'),
        if (next != null && review == null)
          Text('Next review · ${MaterialLocalizations.of(context).formatMediumDate(next)} · ${TimeOfDay.fromDateTime(next).format(context)}'),
        Text('${_deck.length} / 250 cards in your account', style: Theme.of(context).textTheme.bodySmall),
      ])),
      if (review != null) ...[
        const SizedBox(height: 12),
        QynxPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${review['front']}', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          if (_revealed == review['id']) ...[
            SelectableText('${review['back']}'),
            if(review['article_id']!=null)_source(review),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final (grade, label) in [
                ('again', 'Again'), ('hard', 'Hard'), ('good', 'Good'), ('easy', 'Easy'),
              ])
                OutlinedButton(onPressed: _working ? null :
                  () => _change({..._cardAction('review', review), 'grade': grade}),
                  child: Text('$label · ${nextReview((review['days'] as int?) ?? 0, grade)}')),
            ]),
          ] else
            FilledButton.tonal(onPressed: () => setState(() => _revealed = review['id'] as String),
              child: const Text('Show answer')),
        ])),
      ] else if (!_loading && _error == null)
        Padding(padding: const EdgeInsets.symmetric(vertical: 14),
          child: Text(cards.isEmpty ? 'Create a card to start your deck.' : 'Your reviews are up to date.')),
      SwitchListTile(value: _showAll,
        onChanged: (value) => setState(() => _showAll = value),
        title: Text('All ${_exam.label} cards (${cards.length})')),
      if (_showAll)
        for (final card in cards)
          ListTile(title: Text('${card['front']}', maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle:card['article_id']!=null?_source(card):null,
            onTap: _working ? null : () => _edit(card),
            trailing: IconButton(tooltip: 'Delete flashcard',
              icon: const Icon(Icons.delete_outline), onPressed: _working ? null : () => _remove(card))),
    ]);
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(length: 4, child: Scaffold(
    appBar: AppBar(title: const Text('Study tools'), bottom: const TabBar(
      isScrollable: true, tabs: [
      Tab(text: 'Library'), Tab(text: 'Flashcards'), Tab(text: 'Anatomy 3D'), Tab(text: 'References'),
    ])),
    body: QynxBackdrop(child: TabBarView(children: [
      OfflineLibraryPage(accountId: widget.accountId, initialExam: widget.exam, api:widget.api,onCard:_onCard),
      _flashcards(), const _ResourceList(entries: _anatomy), const _ResourceList(entries: _library),
    ])),
  ));
}

class _FlashcardEditor extends StatefulWidget {
  const _FlashcardEditor({required this.exam, this.card});
  final QynxExam exam;
  final Map<String, dynamic>? card;

  @override
  State<_FlashcardEditor> createState() => _FlashcardEditorState();
}

class _FlashcardEditorState extends State<_FlashcardEditor> {
  final _form = GlobalKey<FormState>();
  late final _front = TextEditingController(text: widget.card?['front'] as String?);
  late final _back = TextEditingController(text: widget.card?['back'] as String?);
  late QynxExam _exam = widget.card == null ? widget.exam : QynxExam.fromId(widget.card?['exam']);

  @override
  void dispose() { _front.dispose(); _back.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.card == null ? 'New flashcard' : 'Edit flashcard'),
    content: SizedBox(width: 420, child: SingleChildScrollView(child: Form(key: _form,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        StudyLibraryExamPicker(selected: _exam, onChanged: (exam) => setState(() => _exam = exam)),
        const SizedBox(height: 12),
        TextFormField(controller: _front, minLines: 2, maxLines: 4, maxLength: 500,
          decoration: const InputDecoration(labelText: 'Prompt'),
          validator: (value) => value?.trim().isNotEmpty == true ? null : 'Enter a prompt.'),
        TextFormField(controller: _back, minLines: 2, maxLines: 6, maxLength: 2000,
          decoration: const InputDecoration(labelText: 'Answer'),
          validator: (value) => value?.trim().isNotEmpty == true ? null : 'Enter an answer.'),
      ]),
    ))),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: () {
        if (_form.currentState!.validate()) Navigator.pop(context, {
          'exam': _exam.name, 'front': _front.text.trim(), 'back': _back.text.trim(),
        });
      }, child: const Text('Save card')),
    ],
  );
}

typedef _Resource = (String title, String category, String url);

const _library = <_Resource>[
  ('Step 1 content outline', 'USMLE · Step 1',
    'https://www.usmle.org/exam-resources/step-1-materials/step-1-content-outline-and-specifications'),
  ('Step 2 CK content outline', 'USMLE · Step 2 CK',
    'https://www.usmle.org/exam-resources/step-2-ck-materials/step-2-ck-content-outline-specifications'),
  ('Step 3 materials and CCS practice', 'USMLE · Step 3',
    'https://www.usmle.org/step-exams/step-3'),
];

const _anatomy = <_Resource>[
  ('Heart reconstructed from CT', 'NIH 3D · Cardiovascular',
    'https://3d.nih.gov/entries/900'),
  ('Visible Human skull', 'NIH 3D · Head and neck',
    'https://3d.nih.gov/entries/3dpx-012260'),
  ('Explore the full biomedical model catalog', 'NIH 3D · All systems',
    'https://3d.nih.gov/'),
];

class _ResourceList extends StatefulWidget {
  const _ResourceList({required this.entries});
  final List<_Resource> entries;
  @override
  State<_ResourceList> createState() => _ResourceListState();
}

class _ResourceListState extends State<_ResourceList> {
  String _search = '';

  Future<void> _open(String url) async {
    try {
      if (await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication,
        webOnlyWindowName: '_blank')) return;
    } catch (_) { /* Report a platform launch failure below. */ }
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('The resource could not open.')));
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.entries.where((entry) =>
      '${entry.$1} ${entry.$2}'.toLowerCase().contains(_search)).toList();
    return ListView(padding: const EdgeInsets.all(18), children: [
      TextField(onChanged: (text) => setState(() => _search = text.trim().toLowerCase()),
        decoration: const InputDecoration(labelText: 'Search resources',
          prefixIcon: Icon(Icons.search))),
      const SizedBox(height: 12),
      if (entries.isEmpty) const Text('No resources match your search.'),
      for (final (title, category, url) in entries)
        Padding(padding: const EdgeInsets.only(bottom: 8), child: QynxPanel(
          child: ListTile(title: Text(title), subtitle: Text(category),
            trailing: const Icon(Icons.open_in_new), onTap: () => _open(url)),
        )),
    ]);
  }
}
