import 'dart:convert';
import 'package:qynx_qbank/src/data/clinical_reference.dart';
import 'package:qynx_qbank/src/data/related_reading.dart';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qynx_qbank/src/data/offline_study_library.dart';
import 'package:qynx_qbank/src/presentation/qynx_design.dart';
import 'package:qynx_qbank/src/presentation/reference_library_page.dart';
import 'package:qynx_qbank/src/presentation/widgets/study_library_sections.dart';
import 'package:url_launcher/url_launcher.dart';

Future<void> openOfflineStudyLibrary(BuildContext context, {String? accountId, ReadingMatches? related}) async {
  await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: const _LibraryAppBar(),
          body: QynxBackdrop(child: OfflineLibraryPage(accountId: accountId, related: related)),
        ),
      ),
    );
}

class _LibraryAppBar extends StatelessWidget implements PreferredSizeWidget {
  const _LibraryAppBar();
  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);
  @override
  Widget build(BuildContext context) =>
      AppBar(title: const Text('Study library'));
}

enum _Shelf { all, mechanisms, saved, recent, personal }

class OfflineLibraryPage extends StatefulWidget {
  const OfflineLibraryPage({this.accountId, this.initialExam, this.related, super.key});
  final String? accountId;
  final QynxExam? initialExam;
  final ReadingMatches? related;
  @override
  State<OfflineLibraryPage> createState() => _OfflineLibraryPageState();
}

class _OfflineLibraryPageState extends State<OfflineLibraryPage> {
  late final _store = OfflineLibraryStore(widget.accountId);
  final _query = TextEditingController();
  final _searchFocus = FocusNode();
  late QynxExam? _exam = widget.initialExam;
  late final Future<List<StudyArticle>> _guide = StudyArticle.bundled();
  List<StudyArticle> _personal = [];
  Map<String, LibraryProgress> _progress = {};
  _Shelf _shelf = _Shelf.all;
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
          () => _storageWarning = 'Local reading data is unavailable. You can still open the guides.',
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

  Future<void> _openMatch(ReferenceEntry item) async {
    if (_editing || _loadingLocal) return;
    setState(() => _editing = true);
    try {
      final article = await ClinicalReference().article(item);
      if (!mounted) return;
      setState(() => _editing = false);
      await _read(article);
    } catch (_) {
      if (mounted) {
        setState(() => _editing = false);
        _message('Unable to open this reference.');
      }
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

  List<StudyArticle> _filter(List<StudyArticle> articles) {
    final result = articles.where((article) {
      if (_shelf == _Shelf.mechanisms && !article.id.startsWith('s1-')) {
        return false;
      }
      if (_shelf == _Shelf.saved && _progress[article.id]?.saved != true) {
        return false;
      }
      if (_shelf == _Shelf.recent &&
          (_progress[article.id]?.lastOpened ?? 0) == 0) {
        return false;
      }
      if (_shelf == _Shelf.personal && !article.personal) return false;
      if (_shelf == _Shelf.all &&
          _exam != null &&
          article.exams.isNotEmpty &&
          !article.exams.contains(_exam!.name)) {
        return false;
      }
      return (_category == null || article.category == _category) &&
          article.matches(_query.text);
    }).toList();
    if (_shelf == _Shelf.recent) {
      result.sort(
        (a, b) =>
            _progress[b.id]!.lastOpened.compareTo(_progress[a.id]!.lastOpened),
      );
    }
    return result;
  }

  @override
  void dispose() {
    _query.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<StudyArticle>>(
    future: _guide,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return const Center(child: Text('The bundled guides could not open.'));
      }
      if (!snapshot.hasData) {
        return const Center(
          child: CircularProgressIndicator(
            semanticsLabel: 'Loading study library',
          ),
        );
      }
      final all = [...snapshot.data!, ..._personal];
      final categories = all
          .where((a) =>
              !a.personal &&
              (_shelf != _Shelf.mechanisms || a.id.startsWith('s1-')))
          .map((a) => a.category)
          .toSet()
          .toList()
        ..sort();
      final matches = _filter(all);
      final theme = Theme.of(context);
      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyF, control: true):
              _searchFocus.requestFocus,
          const SingleActivator(LogicalKeyboardKey.keyF, meta: true):
              _searchFocus.requestFocus,
        },
        child: Focus(
          autofocus: true,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1080),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 36),
                children: [
                  if (widget.related case final ReadingMatches related)
                    if (_shelf == _Shelf.all && _query.text.isEmpty &&
                        _category == null && _exam == null) ...[
                      QynxPanel(child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Related reading', style: theme.textTheme.titleLarge),
                          const Text('Local keyword matches from this explanation.'),
                          if (related.guides.isEmpty && related.references.isEmpty)
                            const Text('No matching titles. Try a topic below.'),
                          for (final guide in related.guides)
                            ListTile(contentPadding: EdgeInsets.zero,
                              title: Text(guide.title), subtitle: Text(guide.category),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: _loadingLocal || _editing ? null : () => _read(guide)),
                          for (final item in related.references)
                            ListTile(contentPadding: EdgeInsets.zero,
                              title: Text(item.title), subtitle: const Text('MedlinePlus'),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: _loadingLocal || _editing ? null : () => _openMatch(item)),
                        ],
                      )),
                      const SizedBox(height: 12),
                    ],
                  QynxPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            'Study library',
                            style: theme.textTheme.headlineSmall,
                          ),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _loadingLocal
                              ? null
                              : () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => ReferenceLibraryPage(
                                      initialSearch: _query.text.trim(),
                                      onRead: _read,
                                      progressFor: (id) => _progress[id],
                                    ),
                                  ),
                                ),
                          icon: const Icon(Icons.menu_book_outlined),
                          label: Text(
                            _query.text.trim().isEmpty
                                ? 'Open clinical reference'
                                : 'Search clinical reference too',
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Read offline. Saved sections and library notes stay on this device.',
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: _query,
                          focusNode: _searchFocus,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            labelText: 'Search articles and text',
                            prefixIcon: const Icon(Icons.search),
                            suffixIcon: _query.text.isEmpty
                                ? null
                                : IconButton(
                                    tooltip: 'Clear search',
                                    onPressed: () => setState(_query.clear),
                                    icon: const Icon(Icons.clear),
                                  ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final (value, label) in [
                              (_Shelf.all, 'Browse'),
                              (_Shelf.mechanisms, 'Step 1 cases'),
                              (_Shelf.saved, 'Saved'),
                              (_Shelf.recent, 'Recent'),
                              if (_store.canImport)
                                (_Shelf.personal, 'My notes'),
                            ])
                              ChoiceChip(
                                label: Text(label),
                                selected: _shelf == value,
                                onSelected: (_) => setState(() {
                                  _shelf = value;
                                  _category = null;
                                }),
                              ),
                            if (_store.canImport)
                              OutlinedButton.icon(
                                onPressed:
                                    _loadingLocal ||
                                        _editing ||
                                        _storageWarning != null
                                    ? null
                                    : _importNote,
                                icon: const Icon(Icons.note_add_outlined),
                                label: const Text('Import TXT or Markdown'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (_storageWarning != null)
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(_storageWarning!),
                      ),
                    ),
                  if (_shelf == _Shelf.all) ...[
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('All exams'),
                          selected: _exam == null,
                          onSelected: (_) => setState(() => _exam = null),
                        ),
                        for (final exam in QynxExam.values)
                          ChoiceChip(
                            label: Text(exam.label),
                            selected: _exam == exam,
                            onSelected: (_) => setState(() => _exam = exam),
                          ),
                      ],
                    ),
                  ],
                  if (_shelf == _Shelf.all || _shelf == _Shelf.mechanisms) ...[
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      key: ValueKey(_category),
                      initialValue: _category,
                      decoration: const InputDecoration(labelText: 'Topic'),
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text('All topics'),
                        ),
                        for (final category in categories)
                          DropdownMenuItem(
                            value: category,
                            child: Text(category),
                          ),
                      ],
                      hint: const Text('All topics'),
                      isExpanded: true,
                      onChanged: (value) => setState(
                        () => _category = value == '' ? null : value,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  if (_loadingLocal)
                    const LinearProgressIndicator(
                      semanticsLabel: 'Restoring reading progress',
                    ),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      '${matches.length} ${matches.length == 1 ? 'article' : 'articles'}',
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (matches.isEmpty)
                    const Text('No articles match this view.'),
                  for (final article in matches)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Card(
                        child: ListTile(
                          title: Text(article.title),
                          subtitle: Text(
                            '${article.category}  ·  ${article.summary}',
                          ),
                          leading: Icon(
                            _progress[article.id]?.saved == true
                                ? Icons.bookmark
                                : Icons.article_outlined,
                          ),
                          onTap: _loadingLocal || _editing
                              ? null
                              : () => _read(article),
                          trailing: article.personal
                              ? IconButton(
                                  tooltip: 'Remove ${article.title}',
                                  onPressed: _editing
                                      ? null
                                      : () => _removeNote(article),
                                  icon: const Icon(Icons.delete_outline),
                                )
                              : const Icon(Icons.chevron_right),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _ArticleReader extends StatefulWidget {
  const _ArticleReader({
    required this.article,
    required this.progress,
    required this.onSave,
  });
  final StudyArticle article;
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
                          child: Text(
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
