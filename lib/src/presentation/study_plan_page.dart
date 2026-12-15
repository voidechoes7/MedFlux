import 'package:qynx_qbank/src/presentation/prep_calendar.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/domain/qynx_catalog.dart';
import 'package:qynx_qbank/src/domain/study_schedule.dart';
import 'package:qynx_qbank/src/presentation/qynx_design.dart';
import 'package:qynx_qbank/src/presentation/widgets/study_library_sections.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef PlannedBlock = ({String collection, int size, PrepChoice? guided});

class StudyPlanPage extends StatefulWidget {
  const StudyPlanPage({
    super.key,
    required this.api,
    required this.accountId,
    required this.collections,
    this.selectedBank,
  });

  final QynxApi api;
  final String accountId;
  final String? selectedBank;
  final List<Map<String, dynamic>> collections;

  @override
  State<StudyPlanPage> createState() => _StudyPlanPageState();
}

class _StudyPlanPageState extends State<StudyPlanPage> {
  final _preferences = SharedPreferencesAsync();
  final _dailyLimitInput = TextEditingController();
  late String _collection = widget.collections.first['id'] as String;
  late DateTime _deadline = _calendarDay(28);
  Set<int> _weekdays = {1, 2, 3, 4, 5, 6, 7};
  int? _remaining;
  var _revision = 0;
  var _restoring = true;
  var _loading = false;
  var _saving = false;
  String? _loadError;

  // Stores study preferences on this device.
  String get _key => 'qynx.studyPlan.${widget.accountId}';

  int? get _dailyLimit => int.tryParse(_dailyLimitInput.text);

  DateTime _calendarDay([int ahead = 0]) {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day + ahead);
  }

  @override
  void initState() {
    super.initState();
    _restore();
  }

  @override
  void dispose() {
    _dailyLimitInput.dispose();
    super.dispose();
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
        final savedLimit = saved['dailyLimit'];
        if (savedLimit is int && savedLimit >= 1 && savedLimit <= 999) {
          _dailyLimitInput.text = '$savedLimit';
        }
      }
    } catch (_) {
      if (mounted) _message('Saved settings could not be read.');
    }
    if (!mounted) return;
    if (widget.collections.any((row) => row['id'] == widget.selectedBank)) {
      _collection = widget.selectedBank!;
    }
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

  Future<void> _export(List<StudyDay> schedule) async {
    const name='MedFlux-plan.ics';
    final data = calendarPlan(schedule, _collection, DateTime.now().toUtc());
    try {
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        final ok = await const MethodChannel('qynx/recovery_file').invokeMethod<bool>(
          'saveCalendar', {'filename':name,'data':data});
        if (ok != true) return;
      } else {
        final file = XFile.fromData(utf8.encode(data),name:name,mimeType:'text/calendar');
        final path = kIsWeb ? name : (await getSaveLocation(suggestedName:name))?.path;
        if (path == null) return;
        await file.saveTo(path);
      }
      if (mounted) _message('Open the .ics file in your calendar. Export again after changes.');
    } catch (_) {
      if (mounted) _message('Calendar export failed. Check the download settings.');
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
        'dailyLimit': _dailyLimit,
      }));
      if (!mounted) return;
      if (blockSize == null) {
        _message('Study plan saved on this device.');
      } else {
        Navigator.pop(context, (collection: collection, size: blockSize, guided: null));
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
    final capacity = _dailyLimit;
    final invalidCapacity = _dailyLimitInput.text.isNotEmpty &&
        (capacity == null || capacity < 1);
    final earliestFinish = capacity == null || _remaining == null
        ? null
        : earliestStudyFinish(
            today: today,
            weekdays: _weekdays,
            remaining: _remaining!,
            dailyLimit: capacity,
          );
    final validCalendar = _weekdays.isNotEmpty && !_deadline.isBefore(today);
    final valid = validCalendar && !invalidCapacity;
    final blockSize = target.clamp(0, (capacity ?? 40).clamp(1, 40)).toInt();
    return Scaffold(
      appBar: AppBar(title: const Text('Study planner')),
      body: QynxBackdrop(child: Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: _restoring ? const CircularProgressIndicator() : ListView(
          padding: const EdgeInsets.all(20),
          children: [
            PrepCalendar(account:widget.accountId,prepare:(choice) {
              Navigator.pop<PlannedBlock>(context,(collection:'step1-main',size:choice.task.size,guided:choice));
            }),
            const SizedBox(height:18),
            Text('Flexible study targets',style:Theme.of(context).textTheme.titleLarge),
            const Text('Optional estimate, independent of the imported daily plan.'),
            const SizedBox(height:10),
            QynxPanel(child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: _collection, isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Practice bank'),
                  items: [
                    for (final bank in widget.collections)
                      DropdownMenuItem(value: bank['id'] as String, child: Text(
                        bank['id']=='step1-main' ? 'UWorld Step 1' : '${QynxExam.fromId(bank['exam']).label} · ${bank['title']}',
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
                const SizedBox(height: 12),
                TextField(
                  controller: _dailyLimitInput,
                  enabled: !_saving,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(3),
                  ],
                  decoration: InputDecoration(
                    labelText: 'Daily question capacity (optional)',
                    errorText: invalidCapacity ? 'Enter a number from 1 to 999.' : null,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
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
                if (!validCalendar || (_remaining != null && schedule.isEmpty))
                  const Text('Choose study days between today and your finish date.'),
                if (earliestFinish != null && earliestFinish.isAfter(_deadline)) ...[
                  Text(
                    'At $capacity questions per study day, the earliest finish is '
                    '${dates.formatFullDate(earliestFinish)}.',
                  ),
                  if (!earliestFinish.isAfter(_calendarDay(365)))
                    TextButton(
                      onPressed: _saving ? null :
                        () => setState(() => _deadline = earliestFinish),
                      child: const Text('Use earliest finish date'),
                    ),
                ],
                if (schedule.isNotEmpty) ...[
                  if (schedule.any((d)=>d.questions>0) && valid) ...[
                    OutlinedButton.icon(onPressed:()=>_export(schedule),
                      icon:const Icon(Icons.calendar_month),label:const Text('Export calendar (.ics)')),
                    const Text('One-time copy of study days and question targets. No scores or account details.'),
                  ],
                  const Text('Targets adjust to the current unused question pool.'),
                  for (final day in schedule.take(7))
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(day.date == today ? 'Today' : dates.formatShortDate(day.date)),
                      trailing: Text('${day.questions} questions'),
                    ),
                  if (target > blockSize && !invalidCapacity)
                    Text('Today’s first block will contain $blockSize questions.'),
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
                onPressed: _saving || !valid || blockSize == 0 ? null :
                  () => _save(blockSize: blockSize),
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
