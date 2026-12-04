import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/domain/qynx_catalog.dart';
import 'package:qynx_qbank/src/domain/study_schedule.dart';
import 'package:qynx_qbank/src/presentation/qynx_design.dart';
import 'package:qynx_qbank/src/presentation/widgets/study_library_sections.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef PlannedBlock = ({String collection, int size});

class StudyPlanPage extends StatefulWidget {
  const StudyPlanPage({
    super.key,
    required this.api,
    required this.accountId,
    required this.collections,
  });

  final QynxApi api;
  final String accountId;
  final List<Map<String, dynamic>> collections;

  @override
  State<StudyPlanPage> createState() => _StudyPlanPageState();
}

class _StudyPlanPageState extends State<StudyPlanPage> {
  final _preferences = SharedPreferencesAsync();
  late String _collection = widget.collections.first['id'] as String;
  late DateTime _deadline = _calendarDay(28);
  Set<int> _weekdays = {1, 2, 3, 4, 5, 6, 7};
  int? _remaining;
  var _revision = 0;
  var _restoring = true;
  var _loading = false;
  var _saving = false;
  String? _loadError;

  // Stores the date, collection ID and study weekdays only.
  String get _key => 'qynx.studyPlan.${widget.accountId}';

  DateTime _calendarDay([int ahead = 0]) {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day + ahead);
  }

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    try {
      final raw = await _preferences.getString(_key);
      if (!mounted) return;
      final saved = raw == null ? null : jsonDecode(raw);
      if (saved is Map) {
        if (widget.collections.any((row) => row['id'] == saved['collection'])) {
          _collection = saved['collection'] as String;
        }
        final date = DateTime.tryParse('${saved['deadline']}');
        if (date != null && !date.isAfter(_calendarDay(365))) _deadline = date;
        final savedDays = saved['weekdays'];
        if (savedDays is List) {
          final valid = savedDays.whereType<int>().where((day) => day >= 1 && day <= 7).toSet();
          if (valid.isNotEmpty) _weekdays = valid;
        }
      }
    } catch (_) {
      if (mounted) _message('Saved settings could not be read.');
    }
    if (!mounted) return;
    setState(() => _restoring = false);
    await _loadRemaining();
  }

  Future<void> _loadRemaining() async {
    final revision = ++_revision;
    final collection = _collection;
    setState(() {
      _remaining = null;
      _loadError = null;
      _loading = true;
    });
    try {
      final data = collection == 'step1-main'
          ? await widget.api.catalog()
          : await widget.api.personalCatalog(collection);
      final catalog = QynxCatalog(data, unusedOnly: true);
      if (!catalog.hasAvailability) {
        throw const QynxApiException('Unused question counts are unavailable.');
      }
      if (mounted && revision == _revision) {
        setState(() => _remaining = catalog.available({}, {}));
      }
    } catch (_) {
      if (mounted && revision == _revision) {
        setState(() => _loadError = 'The question count could not refresh.');
      }
    } finally {
      if (mounted && revision == _revision) setState(() => _loading = false);
    }
  }

  void _message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _save({int? blockSize}) async {
    if (_saving) return;
    setState(() => _saving = true);
    final collection = _collection;
    try {
      await _preferences.setString(_key, jsonEncode({
        'collection': collection,
        'deadline': _deadline.toIso8601String(),
        'weekdays': _weekdays.toList()..sort(),
      }));
      if (!mounted) return;
      if (blockSize == null) {
        _message('Study plan saved on this device.');
      } else {
        Navigator.pop(context, (collection: collection, size: blockSize));
      }
    } catch (_) {
      if (mounted) _message('The study plan could not be saved. Try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickDate() async {
    final today = _calendarDay();
    final chosen = await showDatePicker(
      context: context,
      initialDate: _deadline.isBefore(today) ? today : _deadline,
      firstDate: today,
      lastDate: _calendarDay(365),
      helpText: 'Finish by',
    );
    if (chosen != null && mounted) setState(() => _deadline = chosen);
  }

  @override
  Widget build(BuildContext context) {
    final dates = MaterialLocalizations.of(context);
    final today = _calendarDay();
    final schedule = _remaining == null ? <StudyDay>[] : studySchedule(
      today: today, deadline: _deadline, weekdays: _weekdays, remaining: _remaining!,
    );
    final target = schedule.isNotEmpty && schedule.first.date == today
        ? schedule.first.questions : 0;
    final valid = _weekdays.isNotEmpty && !_deadline.isBefore(today);
    return Scaffold(
      appBar: AppBar(title: const Text('Study planner')),
      body: QynxBackdrop(child: Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: _restoring ? const CircularProgressIndicator() : ListView(
          padding: const EdgeInsets.all(20),
          children: [
            QynxPanel(child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: _collection, isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Practice bank'),
                  items: [
                    for (final bank in widget.collections)
                      DropdownMenuItem(value: bank['id'] as String, child: Text(
                        '${QynxExam.fromId(bank['exam']).label} · ${bank['title']}',
                        maxLines: 1, overflow: TextOverflow.ellipsis,
                      )),
                  ],
                  onChanged: _saving ? null : (id) {
                    if (id == null || id == _collection) return;
                    setState(() => _collection = id);
                    _loadRemaining();
                  },
                ),
                const SizedBox(height: 12),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.event_outlined),
                  title: const Text('Finish by'),
                  subtitle: Text(dates.formatFullDate(_deadline)),
                  onTap: _saving ? null : _pickDate,
                ),
                const Text('Study days'),
                const SizedBox(height: 8),
                Wrap(spacing: 8, children: [
                  for (var day = 1; day <= 7; day++)
                    FilterChip(
                      label: Text(dates.narrowWeekdays[day % 7],
                        semanticsLabel: dates.formatFullDate(DateTime(2024, 1, day))),
                      selected: _weekdays.contains(day),
                      onSelected: _saving ? null : (selected) => setState(() {
                        if (selected) {
                          _weekdays.add(day);
                        } else {
                          _weekdays.remove(day);
                        }
                      }),
                    ),
                ]),
              ],
            )),
            const SizedBox(height: 12),
            QynxPanel(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_loading) const LinearProgressIndicator(),
                if (_loadError != null) ...[
                  Text(_loadError!),
                  TextButton(onPressed: _loadRemaining, child: const Text('Retry')),
                ],
                if (_remaining != null)
                  Text('$_remaining unused questions in this bank',
                    style: Theme.of(context).textTheme.titleMedium),
                if (!valid || (_remaining != null && schedule.isEmpty))
                  const Text('Choose study days between today and your finish date.'),
                if (schedule.isNotEmpty) ...[
                  const Text('Targets adjust to the current unused question pool.'),
                  for (final day in schedule.take(7))
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(day.date == today ? 'Today' : dates.formatShortDate(day.date)),
                      trailing: Text('${day.questions} questions'),
                    ),
                  if (target > 40)
                    const Text('Today’s target takes multiple blocks of up to 40 questions.'),
                ],
              ],
            )),
            const SizedBox(height: 12),
            Wrap(spacing: 12, runSpacing: 8, children: [
              OutlinedButton(
                onPressed: _saving || !valid ? null : () => _save(),
                child: const Text('Save plan'),
              ),
              FilledButton.icon(
                onPressed: _saving || target == 0 ? null :
                  () => _save(blockSize: target.clamp(1, 40).toInt()),
                icon: const Icon(Icons.play_arrow),
                label: const Text('Prepare today’s block'),
              ),
            ]),
          ],
        ),
      ))),
    );
  }
}
