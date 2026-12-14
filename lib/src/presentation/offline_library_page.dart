import 'dart:convert';

import 'package:qynx_qbank/src/data/clinical_reference.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qynx_qbank/src/data/offline_study_library.dart';
import 'package:qynx_qbank/src/presentation/qynx_design.dart';
import 'package:qynx_qbank/src/presentation/reference_library_page.dart';
import 'package:qynx_qbank/src/presentation/widgets/study_library_sections.dart';
import 'package:url_launcher/url_launcher.dart';

Future<void> openOfflineStudyLibrary(BuildContext context, {String? accountId, Object? itemId}) async =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: const _LibraryAppBar(),
          body: QynxBackdrop(child: OfflineLibraryPage(accountId: accountId, itemId: itemId)),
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
  const OfflineLibraryPage({this.accountId, this.initialExam, this.itemId, super.key});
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
  late Future<BoardLibrary?> _book = BoardLibrary.load(widget.accountId);
  BoardLibrary? _active;
  List<StudyArticle> _personal = [];
  Map<String, LibraryProgress> _progress = {};
  late _Shelf _shelf = widget.itemId == null ? _Shelf.all : _Shelf.linked;
  String? _category;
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
        _message('This article could not be read. Reopen the library.');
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
                            _shelf = value;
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
                            onSelected: (v) => setState(() => _category = v ? provider : null)),
                      ]),
                    ],
                    if (book == null && !personal && snapshot.connectionState == ConnectionState.done) ...[
                      const SizedBox(height: 10),
                      const Text('Choose MedFlux-Board-Library.mfl to read locally. Reopen the file after restarting this app.'),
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
  });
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
    final color = Theme.of(context).colorScheme;
    final highContrast = _highContrast ?? MediaQuery.highContrastOf(context);
    final marked = widget.progress.marks[_index];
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
