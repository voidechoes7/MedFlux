import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qynx_qbank/src/application/app_controller.dart';
import 'package:qynx_qbank/src/domain/content_models.dart';
import 'package:qynx_qbank/src/domain/library_catalog.dart';
import 'package:qynx_qbank/src/domain/study_models.dart';
import 'package:qynx_qbank/src/domain/system_taxonomy.dart';
import 'package:qynx_qbank/src/presentation/pages/session_results_page.dart';
import 'package:qynx_qbank/src/presentation/pages/study_screen.dart';
import 'package:qynx_qbank/src/presentation/widgets/page_frame.dart';

class CreateTestPage extends ConsumerStatefulWidget {
  const CreateTestPage({this.initialConfiguration = const TestConfiguration(), super.key});

  final TestConfiguration initialConfiguration;

  @override
  ConsumerState<CreateTestPage> createState() => _CreateTestPageState();
}

class _CreateTestPageState extends ConsumerState<CreateTestPage> {
  late TestConfiguration _configuration;

  @override
  void initState() {
    super.initState();
    _configuration = widget.initialConfiguration;
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);
    final packages = controller.installedPackages();
    final selectedSlot = _configuration.packageSlot ?? state.activeSlot;
    final subjects = controller.subjectsForSlot(selectedSlot);
    final systems = controller.systemsForSlot(
      selectedSlot,
      subjectId: _configuration.subjectId,
    );
    final systemGroups = groupSystemTaxonomy(systems);
    final available = controller.availableQuestionCount(_configuration);
    return PageFrame(
      title: 'Create a study block',
      subtitle: 'Build a focused session from your local question bank.',
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 820;
            final mode = _ModeSelector(
              selected: _configuration.mode,
              onChanged: (value) => setState(() {
                _configuration = _configuration.copyWith(mode: value);
              }),
            );
            final setup = _SetupCard(
              configuration: _configuration,
              packages: packages,
              selectedSlot: selectedSlot,
              subjects: subjects,
              systemGroups: systemGroups,
              available: available,
              onChanged: (value) => setState(() => _configuration = value),
              onStart: () => _start(controller),
            );
            if (wide) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 310, child: mode),
                  const SizedBox(width: 18),
                  Expanded(child: setup),
                ],
              );
            }
            return Column(children: [mode, const SizedBox(height: 18), setup]);
          },
        ),
      ],
    );
  }

  Future<void> _start(AppController controller) async {
    try {
      final id = controller.createTest(_configuration);
      final completed = await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) => StudyScreen(sessionId: id),
          fullscreenDialog: true,
        ),
      );
      if (completed == true && mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => SessionResultsPage(sessionId: id),
          ),
        );
      }
    } on StateError catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      );
    }
  }
}

class _ModeSelector extends StatelessWidget {
  const _ModeSelector({required this.selected, required this.onChanged});
  final StudyMode selected;
  final ValueChanged<StudyMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Study mode', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(
              'Choose when feedback appears.',
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 18),
            _ModeOption(
              icon: Icons.school_rounded,
              title: 'Tutor',
              description: 'See the answer and explanation immediately.',
              selected: selected == StudyMode.tutor,
              onTap: () => onChanged(StudyMode.tutor),
            ),
            const SizedBox(height: 10),
            _ModeOption(
              icon: Icons.timer_outlined,
              title: 'Timed test',
              description: 'Countdown timer; feedback stays hidden.',
              selected: selected == StudyMode.test,
              onTap: () => onChanged(StudyMode.test),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeOption extends StatelessWidget {
  const _ModeOption({
    required this.icon,
    required this.title,
    required this.description,
    required this.selected,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String description;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected
          ? scheme.primaryContainer.withValues(alpha: .58)
          : scheme.surfaceContainer,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(15),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon,
                  color: selected ? scheme.primary : scheme.onSurfaceVariant),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 3),
                    Text(description,
                        style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
              ),
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                color: selected ? scheme.primary : scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SetupCard extends StatelessWidget {
  const _SetupCard({
    required this.configuration,
    required this.packages,
    required this.selectedSlot,
    required this.subjects,
    required this.systemGroups,
    required this.available,
    required this.onChanged,
    required this.onStart,
  });

  final TestConfiguration configuration;
  final List<LibraryPackage> packages;
  final int selectedSlot;
  final List<TaxonomyItem> subjects;
  final List<SystemTaxonomyGroup> systemGroups;
  final int available;
  final ValueChanged<TestConfiguration> onChanged;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final timedQuestionCount = available < configuration.questionCount
        ? available
        : configuration.questionCount;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Question source',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(
              'Choose any imported QBank or assessment. Filters below apply only to that package.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<int>(
              initialValue: selectedSlot,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'QBank / assessment',
                prefixIcon: Icon(Icons.library_books_outlined),
              ),
              items: [
                for (final package in packages)
                  DropdownMenuItem<int>(
                    value: package.slot,
                    child: Text(package.displayName, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (value) {
                if (value == null) return;
                onChanged(configuration.copyWith(
                  packageSlot: value,
                  clearSubject: true,
                  clearSystem: true,
                  clearSystems: true,
                ));
              },
            ),
            const SizedBox(height: 22),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SegmentedButton<QuestionPool>(
                segments: const [
                  ButtonSegment(
                      value: QuestionPool.unused,
                      label: Text('Unused'),
                      icon: Icon(Icons.fiber_new_rounded)),
                  ButtonSegment(
                      value: QuestionPool.all,
                      label: Text('All'),
                      icon: Icon(Icons.all_inclusive_rounded)),
                  ButtonSegment(
                      value: QuestionPool.incorrect,
                      label: Text('Incorrect'),
                      icon: Icon(Icons.error_outline_rounded)),
                  ButtonSegment(
                      value: QuestionPool.marked,
                      label: Text('Marked'),
                      icon: Icon(Icons.bookmark_outline_rounded)),
                  ButtonSegment(
                      value: QuestionPool.answered,
                      label: Text('Answered'),
                      icon: Icon(Icons.done_all_rounded)),
                ],
                selected: {configuration.pool},
                onSelectionChanged: (values) =>
                    onChanged(configuration.copyWith(pool: values.single)),
                showSelectedIcon: false,
                style: const ButtonStyle(visualDensity: VisualDensity.compact),
              ),
            ),
            const SizedBox(height: 24),
            LayoutBuilder(
              builder: (context, constraints) {
                final fields = [
                  DropdownButtonFormField<int?>(
                    isExpanded: true,
                    initialValue: configuration.subjectId,
                    decoration: const InputDecoration(labelText: 'Subject'),
                    items: [
                      const DropdownMenuItem(
                          value: null, child: Text('All subjects')),
                      for (final subject in subjects)
                        DropdownMenuItem(
                            value: subject.id,
                            child: Text('${subject.label} (${subject.count})')),
                    ],
                    onChanged: (value) => onChanged(
                      configuration.copyWith(
                        subjectId: value,
                        clearSubject: value == null,
                        clearSystem: true,
                        clearSystems: true,
                      ),
                    ),
                  ),
                  _SystemSelectorTile(
                    groups: systemGroups,
                    selectedIds: {
                      ...configuration.systemIds,
                      if (configuration.systemId != null)
                        configuration.systemId!,
                    },
                    onChanged: (ids) => onChanged(
                      configuration.copyWith(
                        systemIds: ids.toList(growable: false),
                        clearSystem: true,
                        clearSystems: ids.isEmpty,
                      ),
                    ),
                  ),
                ];
                return constraints.maxWidth > 650
                    ? Row(children: [
                        Expanded(child: fields[0]),
                        const SizedBox(width: 14),
                        Expanded(child: fields[1])
                      ])
                    : Column(children: [
                        fields[0],
                        const SizedBox(height: 14),
                        fields[1]
                      ]);
              },
            ),
            const SizedBox(height: 24),
            Text('Questions in this test',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final size in [10, 20, 40, 80])
                  ChoiceChip(
                    label: Text('$size'),
                    selected: configuration.questionCount == size,
                    onSelected: (_) =>
                        onChanged(configuration.copyWith(questionCount: size)),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('Randomize question order'),
              subtitle:
                  const Text('Uses a new local shuffle for each session.'),
              value: configuration.randomize,
              onChanged: (value) =>
                  onChanged(configuration.copyWith(randomize: value)),
            ),
            if (configuration.mode == StudyMode.test) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                  color: Theme.of(context)
                      .colorScheme
                      .primaryContainer
                      .withValues(alpha: .5),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.timer_outlined,
                        color: Theme.of(context).colorScheme.primary),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${_formatLimit(examTimeLimit(timedQuestionCount))} timed block',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Uses 1 minute 30 seconds per question. At zero, unanswered items are submitted as omitted. You can pause for an interruption.',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const Divider(height: 32),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('$available available',
                          style: Theme.of(context).textTheme.titleMedium),
                      Text(
                        available < configuration.questionCount
                            ? 'The test will use all matching questions.'
                            : '${configuration.questionCount} will be selected.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                FilledButton.icon(
                  onPressed: available == 0 ? null : onStart,
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text('Start ${configuration.mode.name}'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static String _formatLimit(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    if (hours == 0) return '$minutes minutes';
    if (minutes == 0) return '$hours ${hours == 1 ? 'hour' : 'hours'}';
    return '$hours h $minutes min';
  }
}

class _SystemSelectorTile extends StatelessWidget {
  const _SystemSelectorTile({
    required this.groups,
    required this.selectedIds,
    required this.onChanged,
  });

  final List<SystemTaxonomyGroup> groups;
  final Set<int> selectedIds;
  final ValueChanged<Set<int>> onChanged;

  String get _summary {
    if (selectedIds.isEmpty) return 'All systems';
    final complete = groups
        .where((group) =>
            group.ids.length == selectedIds.length &&
            selectedIds.containsAll(group.ids))
        .toList(growable: false);
    if (complete.length == 1) return complete.single.label;
    final broadCount = groups
        .where((group) =>
            group.ids.isNotEmpty && selectedIds.containsAll(group.ids))
        .length;
    if (broadCount > 0 &&
        groups
                .where((group) => selectedIds.containsAll(group.ids))
                .fold<int>(0, (total, group) => total + group.ids.length) ==
            selectedIds.length) {
      return '$broadCount major system${broadCount == 1 ? '' : 's'}';
    }
    return '${selectedIds.length} detailed topic${selectedIds.length == 1 ? '' : 's'}';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHighest.withValues(alpha: .55),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () async {
          final selected = await showModalBottomSheet<Set<int>>(
            context: context,
            isScrollControlled: true,
            showDragHandle: true,
            useSafeArea: true,
            builder: (context) => _SystemPickerSheet(
              groups: groups,
              initialSelection: selectedIds,
            ),
          );
          if (selected != null) onChanged(selected);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Row(
            children: [
              Icon(Icons.account_tree_outlined, color: scheme.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Systems',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(_summary,
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              const Icon(Icons.expand_more_rounded),
            ],
          ),
        ),
      ),
    );
  }
}

class _SystemPickerSheet extends StatefulWidget {
  const _SystemPickerSheet({
    required this.groups,
    required this.initialSelection,
  });

  final List<SystemTaxonomyGroup> groups;
  final Set<int> initialSelection;

  @override
  State<_SystemPickerSheet> createState() => _SystemPickerSheetState();
}

class _SystemPickerSheetState extends State<_SystemPickerSheet> {
  late final Set<int> _selected = {...widget.initialSelection};
  var _query = '';

  List<SystemTaxonomyGroup> get _visibleGroups {
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) return widget.groups;
    return [
      for (final group in widget.groups)
        if (group.label.toLowerCase().contains(query))
          group
        else
          SystemTaxonomyGroup(
            label: group.label,
            topics: group.topics
                .where((topic) => topic.label.toLowerCase().contains(query))
                .toList(growable: false),
          ),
    ].where((group) => group.topics.isNotEmpty).toList(growable: false);
  }

  void _toggleGroup(SystemTaxonomyGroup group) {
    setState(() {
      if (_selected.containsAll(group.ids)) {
        _selected.removeAll(group.ids);
      } else {
        _selected.addAll(group.ids);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final groups = _visibleGroups;
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .9,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(Icons.account_tree_rounded,
                          color: scheme.onPrimaryContainer),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Choose systems',
                              style: Theme.of(context).textTheme.titleLarge),
                          Text(
                            'Select a major system, or expand it for specific topics.',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                TextField(
                  onChanged: (value) => setState(() => _query = value),
                  decoration: const InputDecoration(
                    hintText: 'Search systems or topics',
                    prefixIcon: Icon(Icons.search_rounded),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              children: [
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  selected: _selected.isEmpty,
                  leading: Icon(
                    _selected.isEmpty
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_off_rounded,
                    color: _selected.isEmpty ? scheme.primary : null,
                  ),
                  title: const Text('All systems',
                      style: TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: const Text('Use every major system and topic'),
                  onTap: () => setState(_selected.clear),
                ),
                const Divider(height: 18),
                if (groups.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(28),
                    child: Center(child: Text('No matching systems found.')),
                  ),
                for (final group in groups)
                  Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ExpansionTile(
                      key: PageStorageKey(group.label),
                      initiallyExpanded: _query.isNotEmpty,
                      leading: Checkbox(
                        tristate: true,
                        value: _selected.containsAll(group.ids)
                            ? true
                            : _selected.any(group.ids.contains)
                                ? null
                                : false,
                        onChanged: (_) => _toggleGroup(group),
                      ),
                      title: Text(group.label,
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                      subtitle: Text(
                        '${group.count} questions · ${group.topics.length} topic${group.topics.length == 1 ? '' : 's'}',
                      ),
                      children: [
                        for (final topic in group.topics)
                          CheckboxListTile(
                            contentPadding:
                                const EdgeInsets.only(left: 28, right: 16),
                            value: _selected.contains(topic.item.id),
                            title: Text(topic.label),
                            subtitle: Text('${topic.item.count} questions'),
                            onChanged: (selected) => setState(() {
                              selected == true
                                  ? _selected.add(topic.item.id)
                                  : _selected.remove(topic.item.id);
                            }),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            decoration: BoxDecoration(
              color: scheme.surface,
              border: Border(top: BorderSide(color: scheme.outlineVariant)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _selected.isEmpty
                        ? 'All systems selected'
                        : '${_selected.length} topics selected',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                FilledButton.icon(
                  onPressed: () => Navigator.pop(context, _selected),
                  icon: const Icon(Icons.check_rounded),
                  label: const Text('Apply'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
