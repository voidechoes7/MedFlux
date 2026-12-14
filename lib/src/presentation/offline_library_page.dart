import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/data/reading_cards.dart';
import 'package:qynx_qbank/src/presentation/topic_tools.dart';

import 'package:qynx_qbank/src/data/clinical_reference.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qynx_qbank/src/data/offline_study_library.dart';
import 'package:qynx_qbank/src/presentation/qynx_design.dart';
import 'package:qynx_qbank/src/presentation/reference_library_page.dart';
import 'package:qynx_qbank/src/presentation/widgets/study_library_sections.dart';
import 'package:url_launcher/url_launcher.dart';

Future<void> openOfflineStudyLibrary(BuildContext context, {String? accountId, Object? itemId, QynxApi? api}) async =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: const _LibraryAppBar(),
          body: QynxBackdrop(child: OfflineLibraryPage(accountId: accountId, itemId: itemId, api:api)),
        ),
      ),
    );

class _LibraryAppBar extends StatelessWidget implements PreferredSizeWidget {
  const _LibraryAppBar();
  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);
  @override
  Widget build(BuildContext context) =>
      AppBar(title: const Text('Study library'));
}

enum _Shelf { all, linked, saved, recent, personal }

class OfflineLibraryPage extends StatefulWidget {
  const OfflineLibraryPage({this.accountId, this.initialExam, this.itemId, this.api, this.onCard,super.key});
  final QynxApi? api;
  final ValueChanged<QynxExam>? onCard;
  final String? accountId;
  final QynxExam? initialExam;
  final Object? itemId;
  @override
  State<OfflineLibraryPage> createState() => _OfflineLibraryPageState();
}

class _OfflineLibraryPageState extends State<OfflineLibraryPage> {
  late final _store = OfflineLibraryStore(widget.accountId);
  final _query = TextEditingController();
  final _searchFocus = FocusNode();
  late QynxExam? _exam = widget.initialExam;
  late Future<BoardLibrary?> _book = BoardLibrary.open(widget.accountId,widget.api,widget.itemId);
  BoardLibrary? _active;
  List<StudyArticle> _personal = [];
  Map<String, LibraryProgress> _progress = {};
  late _Shelf _shelf = widget.itemId == null ? _Shelf.all : _Shelf.linked;
  String? _category;
  String? _path;

  Future<void> _cache(BoardLibrary book) async {
    final account=widget.accountId;
    if(account==null || _editing) return;
    if(book.kept){
      final remove=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
        title:const Text('Remove the local copy?'),
        content:const Text('Your original file, reading progress and flashcards are kept.'),
        actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),
          FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Remove copy'))]));
      if(remove!=true || !mounted)return;
    }
    setState(()=>_editing=true);
    try{
      if(book.kept){
        await BoardLibrary.forget(account);
        if(mounted)setState((){_book=Future.value(null);_active=null;_path=null;_category=null;});
      }else{
        await book.keep(account);
        if(mounted)_message('Encrypted library saved on this device.');
      }
    }catch(_){
      if(mounted)_message('Local storage unavailable. Check free space or reopen your file.');
    }finally{
      if(mounted)setState(()=>_editing=false);
    }
  }
  String? _storageWarning;
  bool _loadingLocal = true;
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    _loadLocal();
  }

  Future<void> _loadLocal() async {
    try {
      final data = await Future.wait<Object>([
        _store.personalArticles(),
        _store.progress(),
      ]);
      if (mounted) {
        setState(() {
          _personal = data[0] as List<StudyArticle>;
          _progress = data[1] as Map<String, LibraryProgress>;
          _storageWarning = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _storageWarning = 'Local reading data is unavailable. You can still read the library.',
        );
      }
    } finally {
      if (mounted) setState(() => _loadingLocal = false);
    }
  }

  void _message(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  Future<void> _importNote() async {
    if (_editing || _loadingLocal || _storageWarning != null) return;
    setState(() => _editing = true);
    try {
      if (_personal.length >= OfflineLibraryStore.maxImports) {
        _message('Remove a note before importing another.');
        return;
      }
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'UTF-8 text',
            extensions: ['txt', 'md'],
            uniformTypeIdentifiers: [
              'public.plain-text',
              'net.daringfireball.markdown',
            ],
          ),
        ],
      );
      if (file == null || !mounted) return;
      if (await file.length() > OfflineLibraryStore.maxImportBytes) {
        throw const FormatException('Each note can be up to 24 KB.');
      }
      final bytes = await file.readAsBytes();
      if (bytes.length > OfflineLibraryStore.maxImportBytes) {
        throw const FormatException('Each note can be up to 24 KB.');
      }
      final article = StudyArticle.fromText(
        file.name,
        utf8.decode(bytes),
        _exam?.name,
      );
      final next = [..._personal, article];
      await _store.saveArticles(next);
      if (mounted) {
        setState(() {
          _personal = next;
          _shelf = _Shelf.personal;
          _category = null;
          _query.clear();
        });
      }
    } on FormatException catch (error) {
      if (mounted) _message(error.message);
    } catch (_) {
      if (mounted) _message('Could not save this note on the device.');
    } finally {
      if (mounted) setState(() => _editing = false);
    }
  }

  Future<void> _removeNote(StudyArticle article) async {
    if (_editing || _storageWarning != null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove this local note?'),
        content: Text(article.title),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _editing) return;
    setState(() => _editing = true);
    try {
      final next = _personal.where((a) => a.id != article.id).toList();
      await _store.saveArticles(next);
      if (!mounted) return;
      setState(() {
        _personal = next;
        _progress.remove(article.id);
      });
      await _store.saveProgress(_progress);
    } catch (_) {
      if (mounted) _message('Could not finish removing this note.');
    } finally {
      if (mounted) setState(() => _editing = false);
    }
  }

  Future<void> _read(StudyArticle article) async {
    if (_loadingLocal || _editing) return;
    final progress = _progress[article.id] ?? LibraryProgress();
    progress.lastOpened = DateTime.now().millisecondsSinceEpoch;
    _progress[article.id] = progress;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _ArticleReader(
          book: article.personal ? null : _active,
          api:widget.api,exam:_exam ?? widget.initialExam ?? QynxExam.step1,
          onCard:widget.onCard,
          sourceId:_shelf==_Shelf.linked?int.tryParse('${widget.itemId}'):null,
          article: article,
          progress: progress,
          onSave: _storageWarning == null
              ? () => _store.saveProgress(_progress)
              : null,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _query.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _attach() async {
    final account = widget.accountId;
    if (_editing || account == null) return;
    setState(() => _editing = true);
    try {
      final file = await openFile();
      if (file == null || !mounted) return;
      final book = await BoardLibrary.attach(file, account);
      if (mounted) setState(() => _book = Future.value(book));
    } catch (_) {
      if (mounted) _message('Select the original MedFlux-Board-Library.mfl file.');
    } finally {
      if (mounted) setState(() => _editing = false);
    }
  }

  Future<void> _open(BoardLibrary book, BoardTopic topic) async {
    if (_editing || _loadingLocal) return;
    setState(() => _editing = true);
    try {
      final article = await book.article(topic);
      if (!mounted) return;
      _active = book;
      setState(() => _editing = false);
      await _read(article);
    } catch (_) {
      if (mounted) {
        setState(() => _editing = false);
        _message('Could not open this article. Check your access and connection or reopen the local file.');
      }
    }
  }

  bool _include(String id) => switch (_shelf) {
    _Shelf.saved => _progress[id]?.saved == true,
    _Shelf.recent => (_progress[id]?.lastOpened ?? 0) > 0,
    _ => true,
  };

  @override
  Widget build(BuildContext context) => FutureBuilder<BoardLibrary?>(
    future: _book,
    builder: (context, snapshot) {
      final book = snapshot.data;
      final links = book?.forItem(widget.itemId)?.links ?? const <String>[];
      final terms = _query.text.toLowerCase().trim().split(RegExp(r'\s+'));
      final related = _shelf == _Shelf.linked;
      final personal = _shelf == _Shelf.personal;
      final browse = _shelf == _Shelf.all;
      final raw = related
          ? links.map((id) => book?.byId[id]).whereType<BoardTopic>()
          : (book?.topics ?? const <BoardTopic>[]);
      final topics = personal ? <BoardTopic>[] : raw.where((topic) =>
        _include(topic.progressKey) &&
        topic.matches(terms, browse ? _exam?.index : null, _category)).toList();
      final groups=<String,int>{};
      if (browse && book!=null) {
        final path=_path;
        if(path!=null) topics.removeWhere((t)=>!t.paths.any((p)=>p==path||p.startsWith('$path > ')));
        for(final topic in topics){
          final children=<String>{};
          for(final p in topic.paths){
            if(path!=null && !p.startsWith('$path > ')) continue;
            final next=path==null ? p.split(' > ').take(2).join(' > ') :
              '$path > ${p.substring(path.length+3).split(' > ').first}';
            children.add(next);
          }
          for(final group in children){groups[group]=(groups[group]??0)+1;}
        }
      }
      if (_shelf == _Shelf.recent) {
        topics.sort((a,b) => _progress[b.progressKey]!.lastOpened
            .compareTo(_progress[a.progressKey]!.lastOpened));
      }
      final notes = _personal.where((n) => !browse && !related &&
          _include(n.id) && n.matches(_query.text)).toList();
      final theme = Theme.of(context);
      final waiting = _loadingLocal || _editing;
      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyF, control: true): _searchFocus.requestFocus,
          const SingleActivator(LogicalKeyboardKey.keyF, meta: true): _searchFocus.requestFocus,
        },
        child: Focus(autofocus: true, child: Center(child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1080),
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
            itemCount: 1 + notes.length + topics.length,
            itemBuilder: (context, i) {
              if (i == 0) {
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  QynxPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Study library', style: theme.textTheme.headlineSmall),
                    if (book != null)
                      Text('Q-Arena · ${book.topics.length} articles · ${book.date}',
                          style: theme.textTheme.bodySmall),
                    const SizedBox(height: 12),
                    TextField(controller: _query, focusNode: _searchFocus,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        labelText: personal ? 'Search notes' : 'Search by title, system or topic',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: _query.text.isEmpty ? null : IconButton(
                          tooltip: 'Clear search', icon: const Icon(Icons.clear),
                          onPressed: () => setState(_query.clear)),
                      )),
                    const SizedBox(height: 10),
                    Wrap(spacing: 6, runSpacing: 4, children: [
                      for (final (value, name) in [
                        if (widget.itemId != null) (_Shelf.linked, 'Related'),
                        (_Shelf.all, 'Browse'), (_Shelf.saved, 'Saved'),
                        (_Shelf.recent, 'Recent'),
                        if (_store.canImport) (_Shelf.personal, 'My notes'),
                      ])
                        ChoiceChip(label: Text(name), selected: value == _shelf,
                          onSelected: (_) => setState(() {
                            _shelf = value; _path=null;
                            _category = null;
                            _query.clear();
                          })),
                    ]),
                    if (personal)
                      OutlinedButton.icon(onPressed: waiting || _storageWarning != null ? null : _importNote,
                        icon: const Icon(Icons.note_add_outlined), label: const Text('Import TXT or Markdown')),
                    if (book != null && !personal) ...[
                      const Divider(),
                      if (browse)
                        Wrap(spacing: 5, children: [
                          ChoiceChip(label: const Text('All exams'), selected: _exam == null,
                              onSelected: (_) => setState(() => _exam = null)),
                          for (final exam in QynxExam.values)
                            ChoiceChip(label: Text(exam.label), selected: _exam == exam,
                              onSelected: (_) => setState(() => _exam = exam)),
                        ]),
                      Wrap(spacing: 6, children: [
                        for (final provider in book.providers)
                          FilterChip(label: Text(provider), selected: _category == provider,
                            onSelected: (v) => setState(() {_path=null;_category = v ? provider : null;})),
                      ]),
                    ],
                    if (browse && book!=null)...[
                      if(_path!=null)ListTile(contentPadding:EdgeInsets.zero,
                        leading:const Icon(Icons.arrow_back),title:Text(_path!),
                        onTap:()=>setState((){
                          final up=_path!.split(' > ')..removeLast();
                          _path=up.length<2?null:up.join(' > ');
                        })),
                      if(groups.isNotEmpty) PopupMenuButton<String>(
                        tooltip:'Browse by specialty',onSelected:(v)=>setState(()=>_path=v),
                        itemBuilder:(_)=>[for(final group in groups.keys.toList()..sort())
                          PopupMenuItem(value:group,child:Text('${_path==null?group:group.split(" > ").last} · ${groups[group]}'))],
                        child:const ListTile(contentPadding:EdgeInsets.zero,leading:Icon(Icons.account_tree_outlined),
                          title:Text('Browse by specialty'),trailing:Icon(Icons.expand_more))),
                    ],
                    if(book!=null && book.online && !personal)
                      const ListTile(contentPadding:EdgeInsets.zero,leading:Icon(Icons.cloud_done_outlined),title:Text('Online library'),subtitle:Text('Articles open on demand during your active access.')),
                    if(book!=null && !book.online && !personal && kIsWeb && widget.accountId!=null)
                      TextButton.icon(onPressed:waiting?null:()=>_cache(book),
                        icon:Icon(book.kept?Icons.lock_outline:Icons.download_outlined),
                        label:Text(book.kept?'Encrypted on device · Remove copy':'Keep on this device · 258 MB')),
                    if(snapshot.hasError && !personal)
                      TextButton.icon(onPressed:()=>setState(()=>_book=BoardLibrary.open(widget.accountId,widget.api,widget.itemId)),icon:const Icon(Icons.refresh),label:const Text('Retry online library')),
                    if ((book == null || book.online) && !personal && snapshot.connectionState == ConnectionState.done) ...[
                      const SizedBox(height: 10),
                      const Text('Optional · Open your own library file for local reading.'),
                      FilledButton.icon(onPressed: waiting || widget.accountId == null ? null : _attach,
                        icon: const Icon(Icons.folder_open), label: const Text('Open library file')),
                    ],
                    if (waiting || snapshot.connectionState == ConnectionState.waiting)
                      const LinearProgressIndicator(),
                    if (_storageWarning != null) Text(_storageWarning!),
                  ])),
                  const SizedBox(height: 12),
                  if (book != null || personal)
                    Text(related && links.isEmpty
                        ? 'No linked articles for this item. Use Browse to search.'
                        : '${topics.length + notes.length} results',
                      style: theme.textTheme.labelLarge),
                ]);
              }
              if (i <= notes.length) {
                final note = notes[i - 1];
                return ListTile(title: Text(note.title), subtitle: const Text('Personal note'),
                  onTap: waiting ? null : () => _read(note),
                  trailing: IconButton(tooltip: 'Remove note', icon: const Icon(Icons.delete_outline),
                    onPressed: waiting || _storageWarning != null ? null : () => _removeNote(note)));
              }
              final topic = topics[i - notes.length - 1];
              final progress = _progress[topic.progressKey];
              return ListTile(
                key: ValueKey(topic.progressKey),
                contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                title: Text(topic.title),
                subtitle: Text(topic.paths.isEmpty ? topic.source : topic.paths.first,
                    maxLines: 2, overflow: TextOverflow.ellipsis),
                trailing: Icon(progress?.saved == true ? Icons.bookmark : Icons.chevron_right),
                onTap: waiting ? null : () => _open(book!, topic),
              );
            },
          ),
        ))),
      );
    },
  );
}

class _ArticleReader extends StatefulWidget {
  const _ArticleReader({
    required this.article,
    required this.book,
    required this.progress,
    required this.onSave,
    required this.api, required this.exam, this.sourceId, this.onCard,
  });
  final QynxApi? api;
  final QynxExam exam;
  final ValueChanged<QynxExam>? onCard;
  final int? sourceId;
  final StudyArticle article;
  final BoardLibrary? book;
  final LibraryProgress progress;
  final Future<void> Function()? onSave;
  @override
  State<_ArticleReader> createState() => _ArticleReaderState();
}

class _ArticleReaderState extends State<_ArticleReader> {
  late int _index = widget.progress.section
      .clamp(0, widget.article.sections.length - 1)
      .toInt();
  final _scroll = ScrollController();
  Future<void> _pending = Future.value();
  String _selected = '';
  double _size = 1;
  bool _wideSpacing = false;
  bool? _highContrast;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _save();
  }

  void _save() {
    final save = widget.onSave;
    if (save == null) return;
    _pending = _pending.then((_) async {
      try {
        await save();
        if (mounted && _failed) setState(() => _failed = false);
      } catch (_) {
        if (mounted && !_failed) setState(() => _failed = true);
      }
    });
  }

  Future<void> _card([String? excerpt]) async {
    final section=widget.article.sections[_index];
    final drafts=readingCards(section.text,excerpt ?? _selected,section.title);
    final exam=await showDialog<QynxExam>(context:context,barrierDismissible:false,
      builder:(_)=>ReadingCardEditor(api:widget.api!,exam:widget.exam,
        articleId:widget.article.id.substring(6),section:_index,sourceId:widget.sourceId,drafts:drafts));
    if(mounted && exam!=null){
      widget.onCard?.call(exam);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Saved to ${exam.label} flashcards.')));
    }
  }

  void _jump(int index) {
    if (index < 0 || index >= widget.article.sections.length) return;
    setState(() {
      _index = index;
      _selected = '';
      widget.progress.section = index;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _save();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final article = widget.article;
    final section = article.sections[_index];
    final ids=widget.book?.forTopic(article.id.substring(6)) ?? const <int>[];
    final color = Theme.of(context).colorScheme;
    final highContrast = _highContrast ?? MediaQuery.highContrastOf(context);
    final marked = widget.progress.marks[_index];
    final selection = _selected;
    final paper = highContrast
        ? Theme.of(context).brightness == Brightness.dark
              ? Colors.black
              : Colors.white
        : color.surface;
    final ink = highContrast
        ? Theme.of(context).brightness == Brightness.dark
              ? Colors.white
              : Colors.black
        : color.onSurface;
    return Scaffold(
      bottomNavigationBar:widget.book==null || widget.api==null ? null : SafeArea(top:false,
        child:Padding(padding:const EdgeInsets.symmetric(horizontal:10,vertical:6),
          child:Wrap(spacing:8,alignment:WrapAlignment.center,children:[
            FilledButton.tonalIcon(onPressed:ids.isEmpty
                ? ()=>choosePracticeTopic(context,widget.api!,widget.book!,widget.book!.byId[article.id.substring(6)]!)
                : ()=>practiceTopic(context,widget.api!,ids,title:article.title),
              icon:const Icon(Icons.quiz_outlined,size:18),
              label:Text(ids.isEmpty?'Find practice topics':'Practice · ${ids.length} linked')),
            OutlinedButton.icon(onPressed:()=>_card(selection),icon:const Icon(Icons.style_outlined,size:18),
              label:Text(_selected.isEmpty?'Flashcard':'From selection')),
          ]))),
      appBar: AppBar(
        title: Text(article.title),
        actions: [
          IconButton(
            tooltip: widget.progress.saved
                ? 'Remove saved article'
                : 'Save article',
            isSelected: widget.progress.saved,
            icon: const Icon(Icons.bookmark_border),
            selectedIcon: const Icon(Icons.bookmark),
            onPressed: () {
              setState(() => widget.progress.saved = !widget.progress.saved);
              _save();
            },
          ),
          PopupMenuButton<int>(
            tooltip: 'Jump to section',
            onSelected: _jump,
            itemBuilder: (_) => [
              for (final (index, item) in article.sections.indexed)
                PopupMenuItem(value: index, child: Text(item.title)),
            ],
            icon: const Icon(Icons.toc),
          ),
        ],
      ),
      body: QynxBackdrop(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 770),
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.all(16),
              children: [
                Semantics(
                  liveRegion: true,
                  child: Text(
                    'Section ${_index + 1} of ${article.sections.length}',
                  ),
                ),
                const SizedBox(height: 10),
                if (article.sourceCredit != null) ...[
                  Text(
                    article.sourceCredit!,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 10),
                ],
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    IconButton.outlined(
                      tooltip: 'Smaller reading text',
                      onPressed: _size <= 1
                          ? null
                          : () => setState(
                              () =>
                                  _size = (_size - .25).clamp(1, 2).toDouble(),
                            ),
                      icon: const Icon(Icons.text_decrease),
                    ),
                    IconButton.outlined(
                      tooltip: 'Larger reading text',
                      onPressed: _size >= 2
                          ? null
                          : () => setState(
                              () =>
                                  _size = (_size + .25).clamp(1, 2).toDouble(),
                            ),
                      icon: const Icon(Icons.text_increase),
                    ),
                    FilterChip(
                      label: const Text('High contrast'),
                      selected: highContrast,
                      onSelected: (value) =>
                          setState(() => _highContrast = value),
                    ),
                    FilterChip(
                      label: const Text('Wide spacing'),
                      selected: _wideSpacing,
                      onSelected: (value) =>
                          setState(() => _wideSpacing = value),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (_failed)
                  Semantics(
                    liveRegion: true,
                    child: const Text('Reading progress could not save.'),
                  ),
                Card(
                  color: paper,
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            section.title,
                            style: TextStyle(
                              fontSize: 22 * _size,
                              fontWeight: FontWeight.w700,
                              color: ink,
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        SelectionArea(
                          key: ValueKey(_index),
                          onSelectionChanged: (selection) {
                            final quote = selection?.plainText.trim() ?? '';
                            if (quote != _selected) {
                              setState(() => _selected = quote);
                            }
                          },
                          child: widget.book != null
                              ? BoardSection(book: widget.book!, markup: section.text,
                                  size: _size, spacing: _wideSpacing ? 1.85 : 1.5, ink: ink)
                              : Text(
                            section.text,
                            style: TextStyle(
                              fontSize: 17 * _size,
                              height: _wideSpacing ? 1.85 : 1.5,
                              color: ink,
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              icon: const Icon(Icons.border_color_outlined),
                              onPressed: () {
                                final excerpt = String.fromCharCodes(
                                  _selected.runes.take(300),
                                );
                                setState(
                                  () => widget.progress.marks[_index] =
                                      excerpt.isEmpty ? section.title : excerpt,
                                );
                                _save();
                              },
                              label: Text(
                                _selected.isEmpty
                                    ? 'Mark section'
                                    : 'Save selected text',
                              ),
                            ),
                            if(marked!=null && widget.book!=null && widget.api!=null)
                              TextButton(onPressed:()=>_card(marked),child:const Text('Card from mark')),
                            if (marked != null)
                              TextButton(
                                onPressed: () {
                                  setState(
                                    () => widget.progress.marks.remove(_index),
                                  );
                                  _save();
                                },
                                child: const Text('Remove mark'),
                              ),
                          ],
                        ),
                        if (marked != null)
                          Container(
                            margin: const EdgeInsets.only(top: 10),
                            padding: const EdgeInsets.all(10),
                            color: color.secondaryContainer,
                            child: Text(
                              'Marked: $marked',
                              style: TextStyle(
                                color: color.onSecondaryContainer,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _index == 0 ? null : () => _jump(_index - 1),
                      icon: const Icon(Icons.chevron_left),
                      label: const Text('Previous section'),
                    ),
                    FilledButton.icon(
                      onPressed: _index == article.sections.length - 1
                          ? null
                          : () => _jump(_index + 1),
                      icon: const Icon(Icons.chevron_right),
                      label: const Text('Next section'),
                    ),
                    if (article.source != null)
                      TextButton.icon(
                        icon: const Icon(Icons.open_in_new),
                        onPressed: () async {
                          var opened = false;
                          try {
                            opened = await launchUrl(
                              Uri.parse(article.source!),
                              mode: LaunchMode.externalApplication,
                            );
                          } catch (_) {
                            /* The network link can be retried later. */
                          }
                          if (!opened && context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'The online source could not open.',
                                ),
                              ),
                            );
                          }
                        },
                        label: const Text('View source online'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}


Future<void> openCardSource(BuildContext context, QynxApi api, String? account,
    Map<String,dynamic> card, ValueChanged<QynxExam> onCard) async {
  try {
    final book=await BoardLibrary.open(account,api);
    final topic=book?.byId[card['article_id']];
    if(book==null || topic==null) throw const FormatException();
    final article=await book.article(topic);
    final store=OfflineLibraryStore(account);
    final all=await store.progress();
    final progress=all.putIfAbsent(article.id,()=>LibraryProgress());
    progress.section=card['section_index'] as int? ?? 0;
    progress.lastOpened=DateTime.now().millisecondsSinceEpoch;
    if(!context.mounted)return;
    await Navigator.push(context,MaterialPageRoute<void>(builder:(_)=>_ArticleReader(
      article:article,book:book,api:api,progress:progress,exam:QynxExam.fromId(card['exam']),
      sourceId:card['source_id'] as int?,onCard:onCard,onSave:()=>store.saveProgress(all))));
  }catch(_){
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Check your access and connection, or reopen your local library file.')));
    }
  }
}
