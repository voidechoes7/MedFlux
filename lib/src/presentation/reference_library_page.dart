import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qynx_qbank/src/data/clinical_reference.dart';
import 'package:qynx_qbank/src/data/offline_study_library.dart';
import 'package:qynx_qbank/src/presentation/qynx_design.dart';

enum _ReferenceShelf { browse, saved, recent }

class ReferenceLibraryPage extends StatefulWidget {
  const ReferenceLibraryPage({
    this.initialSearch = '',
    required this.onRead,
    required this.progressFor,
    super.key,
  });

  final String initialSearch;
  final Future<void> Function(StudyArticle) onRead;
  final LibraryProgress? Function(String) progressFor;

  @override
  State<ReferenceLibraryPage> createState() => _ReferenceLibraryPageState();
}

class _ReferenceLibraryPageState extends State<ReferenceLibraryPage> {
  final _library = ClinicalReference();
  late final TextEditingController _search;
  final _focus = FocusNode();
  late Future<ReferenceIndex> _index = _library.loadIndex();
  String? _system, _initial;
  String? _language = 'en';
  ReferenceCollection? _collection;
  _ReferenceShelf _shelf = _ReferenceShelf.browse;
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    _search = TextEditingController(text: widget.initialSearch);
    if (widget.initialSearch.isNotEmpty) _language = null;
  }

  @override
  void dispose() {
    _search.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _open(ReferenceEntry entry) async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      final article = await _library.article(entry);
      if (mounted) await widget.onRead(article);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('The article could not open. Try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Widget _filter<T>({
    required String label,
    required T? value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> change,
  }) => DropdownButtonFormField<T>(
    key: ValueKey((label, value)),
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    hint: items.first.child,
    items: items,
    onChanged: change,
  );

  Widget _controls(ReferenceIndex index, int total) {
    final systems = index.systems;
    final initials = index.initials;
    return QynxPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _search,
            focusNode: _focus,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Search topics and alternate names',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear search',
                      onPressed: () => setState(_search.clear),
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
                (_ReferenceShelf.browse, 'Browse'),
                (_ReferenceShelf.saved, 'Saved'),
                (_ReferenceShelf.recent, 'Recent'),
              ])
                ChoiceChip(
                  label: Text(label),
                  selected: _shelf == value,
                  onSelected: (_) => setState(() {
                    _shelf = value;
                    _language = value == _ReferenceShelf.browse ? 'en' : null;
                    _system = null;
                    _initial = null;
                    _collection = null;
                    _search.clear();
                  }),
                ),
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth >= 480
                  ? (constraints.maxWidth - 12) / 2
                  : constraints.maxWidth;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  SizedBox(
                    width: width,
                    child: _filter<String>(
                      label: 'Language',
                      value: _language,
                      items: const [
                        DropdownMenuItem(child: Text('All languages')),
                        DropdownMenuItem(value: 'en', child: Text('English')),
                        DropdownMenuItem(value: 'es', child: Text('Español')),
                      ],
                      change: (value) => setState(() => _language = value),
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: _filter<String>(
                      label: 'System',
                      value: _system,
                      items: [
                        const DropdownMenuItem(child: Text('All systems')),
                        for (final system in systems)
                          DropdownMenuItem(
                            value: system,
                            child: Text(
                              system,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      change: (value) => setState(() => _system = value),
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: _filter<ReferenceCollection>(
                      label: 'Collection',
                      value: _collection,
                      items: [
                        const DropdownMenuItem(child: Text('All collections')),
                        for (final collection in ReferenceCollection.values)
                          DropdownMenuItem(
                            value: collection,
                            child: Text(collection.label),
                          ),
                      ],
                      change: (value) => setState(() => _collection = value),
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: _filter<String>(
                      label: 'Title starts with',
                      value: _initial,
                      items: [
                        const DropdownMenuItem(child: Text('All titles')),
                        for (final initial in initials)
                          DropdownMenuItem(
                            value: initial,
                            child: Text(initial),
                          ),
                      ],
                      change: (value) => setState(() => _initial = value),
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            child: Text('$total ${total == 1 ? 'reference' : 'references'}'),
          ),
          const SizedBox(height: 4),
          Text(
            ClinicalReference.attribution,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          Text(
            'Health topics snapshot · ${index.date}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (_opening)
            const LinearProgressIndicator(semanticsLabel: 'Opening article'),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Clinical reference')),
    body: QynxBackdrop(
      child: FutureBuilder<ReferenceIndex>(
        future: _index,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: FilledButton.icon(
                icon: const Icon(Icons.refresh),
                onPressed: () => setState(() => _index = _library.loadIndex()),
                label: const Text('Retry reference library'),
              ),
            );
          }
          final index = snapshot.data;
          if (index == null) {
            return const Center(
              child: CircularProgressIndicator(
                semanticsLabel: 'Loading reference index',
              ),
            );
          }
          final listed = index.search(
            query: _search.text,
            language: _language,
            system: _system,
            collection: _collection,
            initial: _initial,
          );
          final results = switch (_shelf) {
            _ReferenceShelf.browse => listed,
            _ReferenceShelf.saved =>
              listed
                  .where((entry) => widget.progressFor(entry.id)?.saved == true)
                  .toList(),
            _ReferenceShelf.recent =>
              listed
                  .where(
                    (entry) =>
                        (widget.progressFor(entry.id)?.lastOpened ?? 0) > 0,
                  )
                  .toList()
                ..sort(
                  (a, b) => widget
                      .progressFor(b.id)!
                      .lastOpened
                      .compareTo(widget.progressFor(a.id)!.lastOpened),
                ),
          };
          return CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.keyF, control: true):
                  _focus.requestFocus,
              const SingleActivator(LogicalKeyboardKey.keyF, meta: true):
                  _focus.requestFocus,
            },
            child: Focus(
              autofocus: true,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1050),
                  child: CustomScrollView(
                    slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.all(16),
                        sliver: SliverToBoxAdapter(
                          child: _controls(index, results.length),
                        ),
                      ),
                      if (results.isEmpty)
                        const SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.all(16),
                            child: Text(
                              'No references match the selected filters.',
                            ),
                          ),
                        ),
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
                        sliver: SliverList.builder(
                          itemCount: results.length,
                          itemBuilder: (context, position) {
                            final entry = results[position];
                            final translation = index.byId[entry.translation];
                            return Card(
                              child: ListTile(
                                leading: Icon(
                                  widget.progressFor(entry.id)?.saved == true
                                      ? Icons.bookmark
                                      : Icons.article_outlined,
                                ),
                                title: Text(entry.title),
                                subtitle: Text(
                                  '${entry.collection.label} · ${entry.language == 'es' ? 'Español' : 'English'}\n${entry.systems.join(', ')}',
                                ),
                                onTap: _opening ? null : () => _open(entry),
                                trailing: translation == null
                                    ? const Icon(Icons.chevron_right)
                                    : IconButton(
                                        tooltip: translation.language == 'es'
                                            ? 'Leer en español'
                                            : 'Read in English',
                                        icon: const Icon(Icons.translate),
                                        onPressed: _opening
                                            ? null
                                            : () => _open(translation),
                                      ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}
