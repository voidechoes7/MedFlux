import 'package:qynx_qbank/src/presentation/widgets/desktop_workspace.dart';
import 'package:qynx_qbank/src/presentation/widgets/study_library_sections.dart';
import 'package:qynx_qbank/src/presentation/bank_updates_page.dart';
import 'package:flutter/foundation.dart';
import 'package:qynx_qbank/src/presentation/app_lock_gate.dart';
import 'dart:convert';
import 'package:qynx_qbank/src/domain/access_summary.dart';
import 'package:qynx_qbank/src/presentation/profile_page.dart';
import 'package:qynx_qbank/src/presentation/review_sessions.dart';
import 'package:qynx_qbank/src/presentation/progress_overview.dart';
import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:qynx_qbank/src/domain/qynx_catalog.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/presentation/admin_page.dart';
import 'package:qynx_qbank/src/presentation/account_panel.dart';
import 'package:qynx_qbank/src/presentation/qynx_design.dart';
import 'package:qynx_qbank/src/presentation/qynx_settings.dart';
import 'package:qynx_qbank/src/presentation/study_page.dart';
import 'package:qynx_qbank/src/presentation/study_resources_page.dart';
import 'package:qynx_qbank/src/presentation/study_plan_page.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class QynxHome extends StatefulWidget {
  const QynxHome({this.api,super.key});
  final QynxApi? api;

  @override
  State<QynxHome> createState() => _QynxHomeState();
}

class _QynxHomeState extends State<QynxHome> with WidgetsBindingObserver {
  late final QynxApi _api = widget.api ?? QynxApi(Supabase.instance.client);
  Map<String, dynamic>? _account;
  Map<String, dynamic>? _catalog;
  Map<String, dynamic>? _progress;
  Map<String, dynamic>? _profile;
  bool _progressUnavailable=false;
  List<dynamic> _blocks = const [];
  List<dynamic> _reviewItems = const [];
  String _reviewKind = 'marked';
  Set<int> _subjects = {};
  Set<int> _systems = {};
  int _tab = 0;
  QynxExam _libraryExam = QynxExam.step1;
  QynxBank? _libraryBank;
  bool _examChosen = false;
  List<Map<String, dynamic>> _personalCollections = const [];
  Map<String, dynamic>? _personalCollection;
  Map<String, dynamic>? _personalCatalog;

  bool get _isAssessment => _personalCollection?['kind'] == 'assessment';
  String get _testSource => _personalCollection == null
      ? 'Step 1 · Original MedFlux bank'
      : '${QynxExam.fromId(_personalCollection?['exam']).label} · ${_personalCollection?['title']}';
  Map<String, dynamic>? get _testCatalog => _personalCollection == null ? _catalog : _personalCatalog;
  int _size = 20;
  int get _blockSize => _pool == 'unused' ? _size.clamp(0, _availableQuestions).toInt() : _size;
  String _mode = 'tutor';
  String _pool = 'unused';
  final Set<String> _difficulties = {};
  String? _linkCode;
  String? _pendingKey;
  String? _pendingFingerprint;
  String? _error;
  bool _busy = false;
  bool _refreshingDashboard = false;
  bool _availabilityCurrent = false;
  Timer? _heartbeat;
  bool _visible=true;
  bool _wasBackgrounded=false;
  bool _checkingAccess=false;
  final ScrollController _pageScroll=ScrollController();

  List<dynamic> get _subjectRows =>
    (_catalog?['subjects'] as List?) ?? const [];
  QynxCatalog get _scopedCatalog => QynxCatalog(_testCatalog ?? {}, unusedOnly: true);
  Map<int, int> get _subjectSystemCounts =>
      _scopedCatalog.systemCounts(_subjects);
  int get _availableQuestions => _availabilityCurrent ? _scopedCatalog.available(_subjects, _systems) : 0;
  Map<String, List<Map<String, dynamic>>> get _systemGroups =>
      _scopedCatalog.groups(_subjects);
  String get _access => _account?['access'] as String? ?? 'unknown';
  bool get _canStudy => ['owner', 'paid', 'trial'].contains(_access);
  bool get _hasMultipleBanks => _access == 'owner' && _personalCollections.isNotEmpty;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
    _heartbeat=Timer.periodic(const Duration(seconds:60),(_) async {
      if(!_visible) return;
      await _checkAccess();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state){
    _visible=state==AppLifecycleState.resumed;
    if(state==AppLifecycleState.hidden || state==AppLifecycleState.paused) _wasBackgrounded=true;
    if(_visible && _wasBackgrounded) {
      _wasBackgrounded=false;
      unawaited(_checkAccess());
    }
  }

  // Resume validates access without blocking controls or downloading every
  // dashboard resource after a transient OS overlay.
  Future<void> _checkAccess() async {
    if(_checkingAccess || _busy) return;
    _checkingAccess=true;
    try {
      final account=await _api.me();
      if(mounted) setState(()=>_account=account);
    } catch (_) { /* Explicit refresh can retry without discarding saved UI. */ }
    finally { _checkingAccess=false; }
  }

  @override
  void dispose(){ WidgetsBinding.instance.removeObserver(this); _heartbeat?.cancel(); _pageScroll.dispose(); _api.close(); super.dispose(); }

  Future<void> _refresh() async {
    if (_refreshingDashboard) return;
    setState(() { _refreshingDashboard = true; _error = null; _availabilityCurrent = false; });
    Future<Map<String, dynamic>?> optional(Future<Map<String, dynamic>> Function() task) async {
      try { return await task(); } catch (_) { return null; }
    }
    // Start independent services together. Slow profile/progress responses must
    // not hold account/catalog updates or disable navigation and other actions.
    final profileTask = optional(_api.profile);
    final progressTask = optional(_api.progress);
    try {
      final results = await Future.wait([_api.me(), _api.catalog(), _api.blocks()]);
      if (!mounted) return;
      setState(() {
        _account = results[0];
        _catalog = results[1];
        _availabilityCurrent = _scopedCatalog.hasAvailability;
        _blocks = (results[2]['blocks'] as List?) ?? const [];
      });
      final collection = _personalCollection?['id'] as String?;
      final customs = collection != null && _access == 'owner'
        ? optional(() => _api.personalCatalog(collection))
        : Future<Map<String, dynamic>?>.value();
      final personal = await optional(() => _access == 'owner'
        ? _api.personalCollections() : Future.value(<String, dynamic>{}));
      if (!mounted) return;
      if (personal != null) {
        setState(() {
          _personalCollections = (personal['collections'] as List? ?? const [])
            .whereType<Map<String, dynamic>>().toList();
        });
      }
      final extra = await Future.wait([
        profileTask, progressTask, customs,
      ]);
      if (!mounted) return;
      final rawProfile = extra[0]?['profile'];
      setState(() {
        _progressUnavailable = extra[1] == null;
        _progress = extra[1] ?? _progress;
        if (rawProfile is Map) {
          _profile = Map<String, dynamic>.from(rawProfile);
          if (!_examChosen) _libraryExam = QynxExam.fromId(_profile?['examGoal']);
        }
        if (collection != null && _personalCollection?['id'] == collection) {
          _personalCatalog = extra[2];
        }
        _availabilityCurrent = _scopedCatalog.hasAvailability;
      });
    } on QynxApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Unable to connect. Pull down to retry.');
    } finally {
      if (mounted) setState(() => _refreshingDashboard = false);
    }
  }

  Future<void> _requestCode() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final response = await _api.linkCode();
      if (mounted) setState(() => _linkCode = response['code'] as String?);
    } on QynxApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Unable to issue a code. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openBlock(String id, {int? position}) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => StudyPage(blockId: id, initialPosition: position)));
    if (mounted) {
      await _refresh();
      if (_tab == 6) await _openReview(_reviewKind);
    }
  }

  Future<void> _openReview(String kind) async {
    if(_pageScroll.hasClients) _pageScroll.jumpTo(0);
    setState(() {
      _reviewKind = kind;
      _reviewItems = const [];
      _tab = 6;
      _busy = true;
      _error = null;
    });
    try {
      final response = await _api.review(kind);
      if (mounted) {
        setState(() =>
          _reviewItems = (response['items'] as List?) ?? const []);
      }
    } on QynxApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Unable to load your review list.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _createBlock() async {
    if (!_canStudy || _busy) return;
    final count = _blockSize;
    if(count<1) return;
    final selectedSubjects = _subjects.toList()..sort();
    final selectedSystems = _systems.toList()..sort();
    final selectedDifficulties = _difficulties.toList()..sort();
    final collection = _personalCollection?['id'] as String?;
    final fingerprint = jsonEncode([collection, _mode, count, selectedSubjects,
      selectedSystems, _pool, selectedDifficulties]);
    if (_pendingKey == null || _pendingFingerprint != fingerprint) {
      final random = Random.secure();
      _pendingKey = base64Url.encode(List<int>.generate(
        18, (_) => random.nextInt(256))).replaceAll('=', '');
      _pendingFingerprint = fingerprint;
    }
    setState(() { _busy = true; _error = null; });
    try {
      final block = collection == null ? await _api.createBlock(
        mode: _mode, size: count, idempotencyKey: _pendingKey!,
        subjectIds: selectedSubjects.isEmpty ? null : selectedSubjects,
        systemIds: selectedSystems.isEmpty ? null : selectedSystems,
        pool: _pool,
        difficulties: selectedDifficulties.isEmpty ? null : selectedDifficulties)
          : await _api.createPersonalBlock(
              collectionId: collection, mode: _mode, size: count,
              idempotencyKey: _pendingKey!,
              subjectIds: selectedSubjects.isEmpty ? null : selectedSubjects,
              systemIds: selectedSystems.isEmpty ? null : selectedSystems,
              pool: _pool,
              difficulties: selectedDifficulties.isEmpty ? null : selectedDifficulties);
      _pendingKey = null;
      _pendingFingerprint = null;
      final id = block['id'] as String;
      if (!mounted) return;
      setState(() => _busy = false);
      await _openBlock(id);
    } on QynxApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
      try {
        final catalog = collection == null
            ? await _api.catalog() : await _api.personalCatalog(collection);
        if(mounted && _personalCollection?['id'] == collection) {
          setState(() {
          if (collection == null) {
            _catalog = catalog;
          } else {
            _personalCatalog = catalog;
          }
          _availabilityCurrent=_scopedCatalog.hasAvailability;
          });
        }
      } catch (_) {
        if(mounted) setState(()=>_availabilityCurrent=false);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error =
          'Unable to confirm this block. Retry with the same selection.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _chooseSubjects() async {
    if (!_scopedCatalog.hasSubjectMappings) {
      setState(() => _error = 'The server catalog needs an update before subject filters can be used.');
      return;
    }
    final choice = Set<int>.of(_subjects);
    final selected = await showModalBottomSheet<Set<int>>(
      context: context, isScrollControlled: true,
      builder: (context) => FractionallySizedBox(heightFactor: .78,
        child: StatefulBuilder(builder: (context, update) =>
          SafeArea(child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Choose subjects',
                  style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 8),
                const Text('Select none to include every subject.'),
                const SizedBox(height: 16),
                Expanded(child: ListView(children: [
                  for (final item in (_testCatalog?["subjects"] as List? ?? const []))
                    if (item is Map && item['id'] is int)
                      CheckboxListTile(
                        value: choice.contains(item['id']),
                        title: Text('${item['name']}'),
                        subtitle: Text('${_scopedCatalog.poolCount({item['id'] as int}, {}, 'available')} unused / ${item['questionCount']} total'),
                        onChanged: (_) => update(() {
                          final id = item['id'] as int;
                          choice.contains(id) ? choice.remove(id) : choice.add(id);
                        }),
                      ),
                ])),
                Row(children: [
                  TextButton(onPressed: () => update(choice.clear),
                    child: const Text('All subjects')),
                  const Spacer(),
                  FilledButton(onPressed: () => Navigator.pop(context, choice),
                    child: const Text('Apply')),
                ]),
              ]),
          )),
        )),
    );
    if (selected != null && mounted) {
      setState(() {
        _subjects = selected;
        final relevant = _subjectSystemCounts.keys.toSet();
        _systems.removeWhere((id) => !relevant.contains(id));
      });
    }
  }

  Future<void> _chooseSystems() async {
    final choice = Set<int>.of(_systems);
    var search = '';
    final groups = _systemGroups;
    final selected = await showModalBottomSheet<Set<int>>(
      context: context, isScrollControlled: true,
      builder: (context) => FractionallySizedBox(heightFactor: .86,
        child: StatefulBuilder(builder: (context, update) {
          final needle = search.trim().toLowerCase();
          final visible = groups.entries.where((entry) =>
            entry.key.toLowerCase().contains(needle) ||
            entry.value.any((row) => '${row['name']}'.toLowerCase()
              .contains(needle)));
          return SafeArea(child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Choose systems',
                  style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 8),
                const Text('Select none to include every system.'),
                const SizedBox(height: 15),
                TextField(onChanged: (value) => update(() => search = value),
                  decoration: const InputDecoration(
                    hintText: 'Search systems',
                    prefixIcon: Icon(Icons.search_rounded))),
                const SizedBox(height: 10),
                Expanded(child: ListView(children: [
                  for (final group in visible)
                    if (group.value.length <= 1)
                      CheckboxListTile(
                        value: group.value.every((item) =>
                          choice.contains(item['id'] as int)),
                        title: Text(group.key),
                        subtitle: Text('${group.value.fold<int>(0,
                          (sum, item) => sum +
                            (item['questionCount'] as int? ?? 0))} unused questions'),
                        onChanged: (selected) => update(() {
                          for (final item in group.value) {
                            final id = item['id'] as int;
                            selected == true ? choice.add(id) : choice.remove(id);
                          }
                        }),
                      )
                    else
                      ExpansionTile(
                        leading: Checkbox(
                          tristate: true,
                          value: group.value.every((item) => choice.contains(item['id'] as int))
                              ? true
                              : group.value.any((item) => choice.contains(item['id'] as int))
                                  ? null
                                  : false,
                          onChanged: (selected) => update(() {
                            final selectAll = selected == true;
                            for (final item in group.value) {
                              final id = item['id'] as int;
                              selectAll ? choice.add(id) : choice.remove(id);
                            }
                          }),
                        ),
                        title: Text(group.key),
                        subtitle: Text('${group.value.fold<int>(0,
                          (sum, item) => sum +
                            (item['questionCount'] as int? ?? 0))} unused · ${group.value.length} topics'),
                        children: [
                          for (final item in group.value)
                            CheckboxListTile(
                              contentPadding: const EdgeInsets.only(left: 56, right: 16),
                              value: choice.contains(item['id'] as int),
                              title: Text('${item['name']}'.contains(' (')
                                  ? '${item['name']}'.substring('${item['name']}'.indexOf(' (') + 2).replaceFirst(RegExp(r'\)$'), '')
                                  : '${item['name']}'),
                              subtitle: Text('${item['questionCount'] ?? 0} unused'),
                              onChanged: (selected) => update(() {
                                final id = item['id'] as int;
                                selected == true ? choice.add(id) : choice.remove(id);
                              }),
                            ),
                        ],
                      ),
                ])),
                Row(children: [
                  TextButton(onPressed: () => update(choice.clear),
                    child: const Text('All systems')),
                  const Spacer(),
                  FilledButton(onPressed: () => Navigator.pop(context, choice),
                    child: const Text('Apply')),
                ]),
              ]),
          ));
        })),
    );
    if (selected != null && mounted) setState(() => _systems = selected);
  }

  void _choosePersonalCollection(Map<String, dynamic> collection, {int? subject, int? initialSize}) {
    if (_busy) return;
    setState(() {
      _error = null;
      _personalCollection = collection['id'] == 'step1-main' ? null : collection;
      _personalCatalog = null;
      _subjects = {if (subject != null) subject};
      _systems = {};
      _availabilityCurrent = _personalCollection == null && _scopedCatalog.hasAvailability;
      _mode = collection['kind'] == 'assessment' ? 'exam' : 'tutor';
      _size = initialSize ?? (collection['kind'] == 'assessment' ? 40 : 20);
    });
    _select(2, keepCollection: true);
    if (_personalCollection != null) {
      unawaited(_loadPersonalCatalog(collection['id'] as String));
    } else {
      unawaited(_refresh());
    }
  }

  Future<void> _loadPersonalCatalog(String id) async {
    try {
      final catalog = await _api.personalCatalog(id);
      if (!mounted || _personalCollection?['id'] != id) return;
      setState(() {
        _personalCatalog = catalog;
        _availabilityCurrent = _scopedCatalog.hasAvailability;
      });
    } on QynxApiException catch (error) {
      if (mounted && _personalCollection?['id'] == id) {
        setState(() => _error = error.message);
      }
    } catch (_) {
      if (mounted && _personalCollection?['id'] == id) {
        setState(() => _error = 'Unable to load the collection. Refresh to retry.');
      }
    }
  }

  void _select(int tab, {bool keepCollection = false}) {
    final next = tab == 2 && !keepCollection && _hasMultipleBanks ? 1 : tab;
    if (_tab == next) return;
    setState(() {
      _tab = next;
      _error = null;
      if (!keepCollection && _personalCollection != null) {
        _personalCollection = null;
        _personalCatalog = null;
        _subjects = {};
        _systems = {};
        _size = 20;
        _mode = 'tutor';
        _availabilityCurrent = _scopedCatalog.hasAvailability;
      }
    });
    if(_pageScroll.hasClients) _pageScroll.jumpTo(0);
    if(next==2 && !keepCollection) unawaited(_refresh());
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => QynxSettings(onResetProgress: () async {
        await _api.resetProgress();
        if (!mounted) return;
        setState(() {
          _blocks = const [];
          _reviewItems = const [];
          _progress = null;
          _pendingKey = null;
          _pendingFingerprint = null;
        });
      })));
    if (mounted) await _refresh();
  }

  Future<void> _deleteSession(Map entry) async {
    if (_busy || entry['id'] is! String) return;
    final confirmed = await showDialog<bool>(context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Delete this session?'),
        content: const Text('This removes this session and its recorded answers '
          'from your study history on all devices. Notes and markers are kept. '
          'Your account access is unchanged.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Delete session')),
        ]));
    if (confirmed != true || !mounted) return;
    setState(() { _busy = true; _error = null; });
    try {
      await _api.deleteBlock(entry['id'] as String);
    } on QynxApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not delete this session. Retry.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted && _error == null) await _refresh();
  }

  Future<void> _findQuestion() async {
    var field = '';
    final raw = await showDialog<String>(context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Find question'),
        content: Column(mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Enter the numeric ID shown in a question. '
              'Lookup is limited to your existing blocks.'),
            const SizedBox(height: 16),
            TextField(autofocus: true,
              keyboardType: TextInputType.number,
              onChanged: (value) => field = value,
              decoration: const InputDecoration(labelText: 'Question ID'),
              onSubmitted: (value) => Navigator.pop(dialog, value)),
          ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialog, field),
            child: const Text('Find')),
        ],
      ));
    if (raw == null || !mounted) return;
    final sourceId = int.tryParse(raw.trim());
    if (sourceId == null || sourceId < 1 || sourceId > 999999) {
      setState(() => _error = 'Enter a valid numeric question ID.');
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      final match = await _api.findQuestion(sourceId);
      if (!mounted) return;
      setState(() => _busy = false);
      await _openBlock(match['blockId'] as String,
        position: match['position'] as int);
    } on QynxApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Question lookup unavailable.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _intro(String title, String subtitle) =>
    QynxIntro(title: title, subtitle: subtitle);

  Widget _statusCard() {
    final expiration = _account?['expiresAt'] as String?;
    final expiryText = expiration == null ? null
      : DateTime.tryParse(expiration)?.toLocal().toString();
    final label = switch (_access) {
      'owner' => 'Owner workspace',
      'paid' => 'Full QBank access',
      'trial' => accessSummary(_account??{}),
      _ => 'Access awaiting approval',
    };
    return Container(
      padding: const EdgeInsets.all(23),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(27),
        gradient: const LinearGradient(colors: [
          Color(0xFF065E8A), Color(0xFF303B8B), Color(0xFF6430A0)])),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Icon(Icons.shield_outlined, color: Colors.white, size: 33),
        const SizedBox(height: 12),
        Text(label, style: const TextStyle(color: Colors.white,
          fontSize: 23, fontWeight: FontWeight.w600)),
        const SizedBox(height: 7),
        Text(expiryText == null
          ? _canStudy ? 'Your access is verified by the MedFlux server.'
              : 'You can explore the full catalog while access is pending.'
          : 'Expires: $expiryText',
          style: const TextStyle(color: Color(0xFFF1FAFF), height: 1.35)),
        const SizedBox(height: 17),
        if (_canStudy)
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              side: const BorderSide(color: Colors.white70)),
            onPressed: () => _select(2),
            icon: const Icon(Icons.add_circle_outline),
            label: const Text('Create a test'))
        else
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              side: const BorderSide(color: Colors.white70)),
            onPressed: _busy ? null : _requestCode,
            icon: const Icon(Icons.key_outlined),
            label: const Text('Get account code')),
      ]),
    );
  }

  IconData _subjectIcon(String name) {
    final n=name.toLowerCase();
    if(n.contains('anatom') || n.contains('histolog')) return Icons.accessibility_new_rounded;
    if(n.contains('physiol')) return Icons.monitor_heart_outlined;
    if(n.contains('patholog')) return Icons.biotech_rounded;
    if(n.contains('pharmacol')) return Icons.medication_outlined;
    if(n.contains('microbiol') || n.contains('immunol')) return Icons.coronavirus_outlined;
    if(n.contains('biochem') || n.contains('genetic')) return Icons.hub_outlined;
    if(n.contains('statistic')) return Icons.query_stats_rounded;
    if(n.contains('behavior')) return Icons.psychology_outlined;
    return Icons.science_outlined;
  }

  Widget _subjectCard(Map item) {
    final s=Theme.of(context).colorScheme;
    final rows=_progress?['subjects'] as List? ?? const [];
    final performance=rows.whereType<Map>().where((r)=>r['id']==item['id']).firstOrNull;
    final answered=performance?['scored'] as int? ?? performance?['answered'] as int? ?? 0;
    final correct=performance?['correct'] as int? ?? 0;
    return Padding(padding:const EdgeInsets.only(bottom:10),child:InkWell(
      borderRadius:BorderRadius.circular(22),
      onTap:()=>_choosePersonalCollection(_originalCollection, subject:item['id'] as int),
      child:QynxPanel(padding:const EdgeInsets.all(16),child:Row(children:[
        Container(width:46,height:46,decoration:BoxDecoration(
          gradient:LinearGradient(colors:[s.primary.withValues(alpha:.2),s.tertiary.withValues(alpha:.12)]),
          borderRadius:BorderRadius.circular(15),border:Border.all(color:s.primary.withValues(alpha:.2))),
          child:Icon(_subjectIcon('${item['name']}'),color:s.primary)),
        const SizedBox(width:14),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text('${item['name']}',style:Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight:FontWeight.w700)),
          const SizedBox(height:5),Text('${item['questionCount']} questions',style:Theme.of(context).textTheme.labelMedium?.copyWith(color:s.onSurfaceVariant)),
          if(answered>0) Text('Accuracy · $answered scored',style:Theme.of(context).textTheme.labelSmall),
          if(answered>0) ...[const SizedBox(height:8),ClipRRect(borderRadius:BorderRadius.circular(5),
            child:LinearProgressIndicator(value:correct/answered,minHeight:4,color:s.primary,backgroundColor:s.primary.withValues(alpha:.1)))],
        ])),const SizedBox(width:10),
        if(answered>0) Text('${(100*correct/answered).round()}%',style:TextStyle(color:s.primary,fontWeight:FontWeight.w700)),
        const SizedBox(width:5),Icon(Icons.chevron_right_rounded,color:s.onSurfaceVariant),
      ]))));
  }

  void _openStudyResources() {
    final accountId = _account?['userId'];
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) =>
      StudyResourcesPage(api: _api, exam: _libraryExam,
        accountId: accountId is String ? accountId : null)));
  }

  Future<void> _openStudyPlan() async {
    final accountId = _account?['userId'];
    if (accountId is! String || !_canStudy) return;
    final collections = [
      _originalCollection,
      if (_hasMultipleBanks)
        ..._personalCollections.where((row) => row['kind'] == 'practice'),
    ];
    final choice = await Navigator.of(context).push(MaterialPageRoute<PlannedBlock>(
      builder: (_) => StudyPlanPage(api: _api, accountId: accountId,
        collections: collections),
    ));
    if (!mounted || !_canStudy || choice == null) return;
    final collection = collections.firstWhere((row) => row['id'] == choice.collection);
    _choosePersonalCollection(collection, initialSize: choice.size);
  }

  Widget _homePage() {
    final originalTotal=_subjectRows.fold<int>(0,(sum,item)=>sum+(item is Map?(item['questionCount'] as int? ?? 0):0));
    final total=originalTotal+_personalCollections.fold<int>(0,(sum,item)=>sum+(item['questionCount'] as int? ?? 0));
    final answered=(_progress?['correct'] as int? ?? 0)+(_progress?['incorrect'] as int? ?? 0);
    final correct=_progress?['correct'] as int? ?? 0;
    final unique=_progress?['uniqueAnswered'] as int? ?? 0;
    final s=Theme.of(context).colorScheme;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Padding(padding:const EdgeInsets.symmetric(vertical:16),child:Row(children:[
        Expanded(child: FittedBox(
          fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
          child: ShaderMask(
            shaderCallback: (bounds) => LinearGradient(colors: [s.primary, s.tertiary]).createShader(bounds),
            child: const Text('MedFlux', style: TextStyle(color: Colors.white,
              fontSize: 32, letterSpacing: 4, fontWeight: FontWeight.w900)),
          ),
        )),
        const SizedBox(width: 12),Container(padding:const EdgeInsets.symmetric(horizontal:14,vertical:9),
          decoration:BoxDecoration(color:s.primary.withValues(alpha:.08),borderRadius:BorderRadius.circular(13),border:Border.all(color:s.primary.withValues(alpha:.2))),
          child:Text('MEDICAL QBANK',style:TextStyle(color:s.primary,fontSize:11,letterSpacing:1.4,fontWeight:FontWeight.w700))),
      ])),
      if(_profile!=null) ...[
        Text('Welcome, ${_profile!['displayName']}',maxLines:2,overflow:TextOverflow.ellipsis,style:Theme.of(context).textTheme.titleLarge),
        const SizedBox(height:5),Text('Your goal: ${examLabel(_profile!['examGoal'] as String?)}',style:Theme.of(context).textTheme.bodySmall),
        const SizedBox(height:10),
      ],
      Align(alignment:Alignment.centerLeft,child:Chip(avatar:const Icon(Icons.verified_user_outlined,size:16),label:Text(accessSummary(_account??{})))),
      const SizedBox(height:12),
      Row(children:[
        Expanded(child:QynxMetric(icon:Icons.quiz_outlined,value:'$total',label:'Accessible questions')),const SizedBox(width:8),
        Expanded(child:QynxMetric(icon:Icons.track_changes_rounded,value:answered==0?'—':'${(100*correct/answered).round()}%',label:'Correct')),const SizedBox(width:8),
        Expanded(child:QynxMetric(icon:Icons.donut_large_rounded,value:_progress==null?'—':total==0?'0%':'${(100*unique/total).round()}%',label:'Completed')),
      ]),
      const SizedBox(height:18),
      DecoratedBox(decoration:BoxDecoration(borderRadius:BorderRadius.circular(17),
        gradient:const LinearGradient(colors:[Color(0xFF007BAA),Color(0xFF3254CB),Color(0xFF7535CD)]),
        boxShadow:[BoxShadow(color:s.primary.withValues(alpha:.17),blurRadius:20,offset:const Offset(0,6))]),
        child:FilledButton.icon(style:FilledButton.styleFrom(backgroundColor:Colors.transparent,foregroundColor:Colors.white,shadowColor:Colors.transparent),
          onPressed:()=>_select(2),icon:const Icon(Icons.play_arrow_rounded),label:Text(_hasMultipleBanks ? 'Choose a question bank' : 'Start session  →'))),
      const SizedBox(height: 10),
      OutlinedButton.icon(onPressed: _openStudyResources,
        icon: const Icon(Icons.auto_stories_outlined),
        label: const Text('Study library and tools')),
      if (_canStudy) ...[
        const SizedBox(height: 8),
        OutlinedButton.icon(onPressed: _openStudyPlan,
          icon: const Icon(Icons.event_note_outlined),
          label: const Text('Study planner')),
        if (_account?['userId'] case final String accountId) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(icon: const Icon(Icons.update_outlined), label: const Text('Bank updates'),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) =>
              BankUpdatesPage(api: _api, accountId: accountId)))),
        ],
      ],
      const SizedBox(height:18),
      if(_progress!=null) ProgressOverview(progress:_progress!,total:total),
      if(_progressUnavailable) const Padding(padding:EdgeInsets.only(top:10),child:Text('Progress could not refresh. Your saved history remains in your account. Pull down to retry.')),
      const SizedBox(height:22),
      Row(children:[Expanded(child:Text('Continue studying',style:Theme.of(context).textTheme.titleLarge)),
        TextButton(onPressed:()=>_select(4),child:const Text('All sessions'))]),
      if(_blocks.isEmpty) const QynxPanel(child:Text('Start a block to build your study history.')) else _blockTile(_blocks.first),
      const SizedBox(height:22),
      Row(children:[Expanded(child:Text('Original Step 1 subjects',style:Theme.of(context).textTheme.titleLarge)),
        TextButton(onPressed:()=>_select(1),child:const Text('See all'))]),
      for(final item in _subjectRows.take(6)) if(item is Map) _subjectCard(item),
      const SizedBox(height:12),_statusCard(),
      if(_linkCode!=null) Padding(padding:const EdgeInsets.only(top:12),child:QynxPanel(child:SelectableText('Your account code: $_linkCode'))),
    ]);
  }

  static const _originalCollection = {
    'id': 'step1-main', 'title': 'Original MedFlux bank',
    'kind': 'practice', 'exam': 'step1',
  };

  Widget _libraryPage() {
    final total = _subjectRows.fold<int>(0, (sum, item) =>
      sum + (item is Map ? (item['questionCount'] as int? ?? 0) : 0));
    final exam = _libraryExam;
    final banks = <QynxBank, List<Map<String, dynamic>>>{};
    for (final collection in [
      if (exam == QynxExam.step1 && _catalog != null)
        {..._originalCollection, 'questionCount': total},
      ..._personalCollections.where((row) => row['exam'] == exam.name),
    ]) {
      (banks[QynxBank.fromCollection(collection)] ??= []).add(collection);
    }
    final selected = _libraryBank;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      StudyLibraryExamPicker(
        selected: exam,
        onChanged: (value) => setState(() {
          _examChosen = true;
          _libraryExam = value;
          _libraryBank = null;
        }),
      ),
      const SizedBox(height: 18),
      _intro('${exam.label} QBank', exam.focus),
      Align(alignment: Alignment.centerLeft, child: TextButton.icon(
        onPressed: _openStudyResources, icon: const Icon(Icons.auto_stories_outlined),
        label: const Text('Study tools'),
      )),
      if (selected != null && banks.containsKey(selected)) ...[
        Align(alignment: Alignment.centerLeft, child: TextButton.icon(
          onPressed: () => setState(() => _libraryBank = null),
          icon: const Icon(Icons.arrow_back),
          label: const Text('All sources'),
        )),
        Text(selected.label, style: Theme.of(context).textTheme.titleLarge),
        for (final kind in ['practice', 'assessment'])
          if (banks[selected]!.any((row) => row['kind'] == kind)) ...[
            const SizedBox(height: 12),
            Text(kind == 'practice' ? 'Question banks' : 'Self-assessments'),
            for (final collection in banks[selected]!.where((row) => row['kind'] == kind))
              Padding(padding: const EdgeInsets.only(top: 8), child: QynxPanel(
                child: ListTile(
                  leading: Icon(kind == 'assessment'
                      ? Icons.timer_outlined : Icons.menu_book_outlined),
                  title: Text('${collection['title']}'),
                  subtitle: Text('${collection['questionCount']} questions'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _busy ? null : () => _choosePersonalCollection(collection),
                ),
              )),
          ],
        if (exam == QynxExam.step1 && selected == QynxBank.uworld &&
            _subjectRows.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text('Original MedFlux bank by subject',
            style: Theme.of(context).textTheme.titleMedium),
          for (final item in _subjectRows) if (item is Map) _subjectCard(item),
        ],
      ] else if (banks.isNotEmpty) ...[
        for (final bank in QynxBank.values)
          if (banks.containsKey(bank))
            Padding(padding: const EdgeInsets.only(bottom: 8), child: QynxPanel(
              child: ListTile(
                leading: Icon(bank.icon),
                title: Text(bank.label),
                subtitle: Text('${banks[bank]!.length} collections'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => setState(() => _libraryBank = bank),
              ),
            )),
      ] else if (_refreshingDashboard) ...[
        const LinearProgressIndicator(),
      ] else
        QynxPanel(child: Text(_access == 'owner'
          ? 'Collections could not load. Pull down to retry.'
          : 'No collections are available for this Step on your account.')),
    ]);
  }

  Widget _choice(String mode, IconData icon, String title, String detail) {
    final selected = _mode == mode;
    final colors = Theme.of(context).colorScheme;
    return InkWell(
      onTap: () => setState(() => _mode = mode),
      borderRadius: BorderRadius.circular(20),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.all(17),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: selected ? colors.primaryContainer : Colors.transparent,
          border: Border.all(color: selected
            ? colors.primary : colors.outlineVariant)),
        child: Row(children: [
          Icon(icon, color: colors.primary, size: 26),
          const SizedBox(width: 14),
          Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(detail, style: TextStyle(color: colors.onSurfaceVariant)),
            ])),
          Icon(selected ? Icons.radio_button_checked : Icons.radio_button_off,
            color: colors.primary),
        ]),
      ),
    );
  }

  Widget _testPage() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _intro('Create a study block', _testSource),
      if (!_isAssessment) QynxPanel(child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Study mode', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 5),
          const Text('Choose when feedback appears.'),
          const SizedBox(height: 16),
          _choice('tutor', Icons.school_rounded, 'Tutor',
            'See the explanation after you submit each answer.'),
          const SizedBox(height: 9),
          _choice('exam', Icons.timer_outlined, 'Exam',
            'Answers stay hidden until you finish the block.'),
        ])),
      const SizedBox(height: 15),
      QynxPanel(child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Question source', style: Theme.of(context).textTheme.titleLarge),
          if (_access == 'owner') Align(alignment: Alignment.centerLeft,
            child: TextButton(onPressed: _busy ? null : () => _select(1),
              child: const Text('Change source'))),
          const SizedBox(height: 9),
          Text(_testSource,
            style: TextStyle(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w600)),
          const SizedBox(height:12),
          const Divider(height: 27),
          if (!_isAssessment) ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.category_outlined, color: Theme.of(context).colorScheme.primary),
            title: const Text('Subjects'),
            subtitle: Text(_subjects.isEmpty ? 'All subjects'
              : '${_subjects.length} selected'),
            trailing: const Icon(Icons.chevron_right),
            onTap: _chooseSubjects,
          ),
          if (!_isAssessment) ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.account_tree_outlined, color: Theme.of(context).colorScheme.primary),
            title: const Text('Systems'),
            subtitle: Text(_systems.isEmpty ? 'All systems & topics'
              : '${_systems.length} selected'),
            trailing: const Icon(Icons.chevron_right),
            onTap: _chooseSystems,
          ),
          if (!_isAssessment) ...[
            const SizedBox(height: 10),
            Text('Question pool', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final entry in const [
                ('unused', 'Unused'),
                ('incorrect', 'Incorrect'),
                ('marked', 'Marked'),
                ('omitted', 'Omitted'),
                ('correct', 'Correct'),
                ('all', 'All'),
              ])
                ChoiceChip(
                  label: Text(entry.$2),
                  selected: _pool == entry.$1,
                  onSelected: (_) => setState(() => _pool = entry.$1),
                ),
            ]),
            const SizedBox(height: 12),
            Text('Difficulty (optional)', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final entry in const [
                ('easy', 'Easy'),
                ('medium', 'Medium'),
                ('hard', 'Hard'),
                ('unclassified', 'Unclassified'),
              ])
                FilterChip(
                  label: Text(entry.$2),
                  selected: _difficulties.contains(entry.$1),
                  onSelected: (selected) => setState(() {
                    selected ? _difficulties.add(entry.$1) : _difficulties.remove(entry.$1);
                  }),
                ),
            ]),
            const SizedBox(height: 10),
          ],
          Text(_availabilityCurrent ? '$_availableQuestions unused questions available for these filters'
            : _refreshingDashboard ? 'Refreshing unused questions…' : 'Unused question counts are unavailable. Refresh to retry.',
            style: TextStyle(color: Theme.of(context).colorScheme.primary)),
          if(_availabilityCurrent) ...[
            const SizedBox(height:6),
            Text('${_scopedCatalog.poolCount(_subjects, _systems, 'answered')} answered · '
              '${_scopedCatalog.poolCount(_subjects, _systems, 'reserved')} reserved in active sessions · '
              '${_scopedCatalog.poolCount(_subjects, _systems, 'total')} total'),
            const SizedBox(height:6),
            const Text('New sessions exclude answered questions and pending items in open sessions. Reset progress starts a new pass.'),
          ],
          if(_availabilityCurrent && _pool == 'unused' && _availableQuestions==0) const Padding(
            padding:EdgeInsets.only(top:8),child:Text('No unused questions match these filters. Resume an open session, choose more categories, or reset progress when you want a new pass.')),
          const Divider(height: 23),
          Text('Questions in this test',
            style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          if (!_isAssessment) Wrap(spacing: 8, children: [
            for (final count in [10,20,40])
              ChoiceChip(label:Text('$count'),selected:_size==count,
                onSelected:(_) => setState(() => _size=count)),
          ]),
          if(_blockSize>0 && _blockSize<_size) Padding(
            padding:const EdgeInsets.only(top:10),
            child:Text('This selection contains $_blockSize questions. Your block will use all $_blockSize.')),
          if(_mode=='exam' && _blockSize>0) Padding(
            padding:const EdgeInsets.only(top:10),
            child:Text('Exam time: ${(_blockSize*90)~/60} min ${(_blockSize*90)%60} sec · pauses when you leave.')),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _canStudy && !_busy &&
              _blockSize>0
                ? _createBlock : null,
            icon: const Icon(Icons.play_arrow_rounded),
            label: Text(_busy ? 'Please wait…' : 'Start ${_mode == 'exam'
              ? 'exam' : 'tutor'} block'),
          ),
          if (!_canStudy) ...[
            const SizedBox(height: 12),
            Text(_account?['trialPolicyReady']==true?'Your three-day trial has ended or access is inactive. Contact the owner for a plan.':'Study access is inactive. Contact the owner; the new trial policy is awaiting activation.'),
          ],
        ])),
    ],
  );

  Widget _progressPage() {
    final progress = _progress;
    final unique = progress?['uniqueAnswered'] as int? ?? 0;
    final correct = progress?['correct'] as int? ?? 0;
    final incorrect = progress?['incorrect'] as int? ?? 0;
    final baseTotal = _subjectRows.fold<int>(0, (sum, item) =>
      sum + (item is Map ? (item['questionCount'] as int? ?? 0) : 0));
    final personalTotal = _personalCollections.fold<int>(0, (sum, item) =>
      sum + (item['questionCount'] as int? ?? 0));
    final total = baseTotal + personalTotal;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _intro('My progress',
        'Your answers and finished blocks sync through your MedFlux account.'),
      if (progress == null)
        const QynxPanel(child: Text(
          'Progress is temporarily unavailable. Pull down to retry.'))
      else ...[
        Row(children: [
          Expanded(child: QynxMetric(icon: Icons.task_alt_rounded,
            value: '$unique', label: 'Unique answered')),
          const SizedBox(width: 12),
          Expanded(child: QynxMetric(icon: Icons.history_rounded,
            value: '${progress['finishedBlocks'] ?? 0}',
            label: 'Finished blocks')),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: QynxMetric(icon: Icons.check_circle_outline,
            value: '$correct', label: 'Correct attempts')),
          const SizedBox(width: 12),
          Expanded(child: QynxMetric(icon: Icons.highlight_off,
            value: '$incorrect', label: 'Incorrect attempts')),
        ]),
        const SizedBox(height: 12),
        ProgressOverview(progress:progress,total:total),
        const SizedBox(height: 22),
        for (final category in ['subjects', 'systems'])
          Padding(padding: const EdgeInsets.only(bottom: 12),
            child: QynxPanel(padding: EdgeInsets.zero,
              child: ExpansionTile(
                leading: Icon(category == 'subjects'
                  ? Icons.category_outlined : Icons.account_tree_outlined),
                title: Text(category == 'subjects'
                  ? 'Performance by discipline' : 'Performance by system'),
                subtitle: Text('${(progress[category] as List? ?? const [])
                  .where((item) => item is Map &&
                    (item['answered'] as int? ?? 0) > 0).length} attempted'),
                children: [
                  for (final item in (progress[category] as List? ?? const []))
                    if(item is Map) DisciplineProgress(row:item),
                ]))),
      ],
      const SizedBox(height: 10),
      OutlinedButton.icon(onPressed: () => _select(4),
        icon: const Icon(Icons.history),
        label: const Text('Previous tests')),
    ]);
  }

  Widget _blockTile(dynamic entry) {
    if (entry is! Map) return const SizedBox.shrink();
    return Padding(padding: const EdgeInsets.only(bottom: 10),
      child: QynxPanel(
        padding: EdgeInsets.zero,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 20, vertical: 9),
          leading: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: const Color(0xFFDBEFF5),
              borderRadius: BorderRadius.circular(14)),
            child: Icon(entry['mode'] == 'exam'
              ? Icons.timer_outlined : Icons.school_outlined,
              color: qynxBlue)),
          title: Text('${entry['mode'] == 'exam' ? 'Exam' : 'Tutor'} · '
            '${entry['size'] ?? 0} questions'),
          subtitle: Text(entry['status'] == 'finished'
            ? 'Finished · review available'
            : 'In progress · question ${(entry['currentPosition'] as int? ?? 0) + 1}'),
          trailing: IconButton(tooltip: 'Delete session',
            onPressed: _busy ? null : () => _deleteSession(entry),
            icon: const Icon(Icons.delete_outline_rounded)),
          onTap: entry['id'] is String
            ? () => _openBlock(entry['id'] as String) : null,
        ),
      ),
    );
  }

  Widget _historyPage() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _intro('Previous tests', 'Resume or review your question blocks.'),
      if (_blocks.isEmpty)
        const QynxPanel(child: Text('No blocks yet. Create a test to start.')),
      for (final block in _blocks) _blockTile(block),
    ],
  );

  Widget _reviewPage() {
    final title = switch (_reviewKind) {
      'incorrect' => 'Incorrect',
      'unused' => 'Unused',
      'notes' => 'Notes',
      _ => 'Marked',
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _intro(title, _reviewKind == 'unused'
        ? 'Questions not answered in your existing blocks.'
        : 'Your saved study history follows your MedFlux account.'),
      if (_reviewItems.isEmpty && !_busy && _error == null)
        QynxPanel(child: Text('No ${title.toLowerCase()} questions yet.')),
      ReviewSessions(items:_reviewItems,blocks:_blocks,onOpen:(id,position)=>unawaited(_openBlock(id,position:position))),
    ]);
  }

  Widget _accountPage() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _intro('Your account', 'Manage access and sign-in on this device.'),
      if(widget.api==null) AccountIdentityPanel(api:_api),
      if(_profile!=null) QynxPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text('${_profile!['displayName']}',style:Theme.of(context).textTheme.titleLarge),Text(examLabel(_profile!['examGoal'] as String?)),
        TextButton.icon(onPressed:() async {await Navigator.of(context).push(MaterialPageRoute<bool>(builder:(_)=>ProfilePage(api:_api,profile:_profile)));if(mounted)await _refresh();},icon:const Icon(Icons.edit_outlined),label:const Text('Edit study profile')),
      ])),
      const SizedBox(height:15),
      _statusCard(),
      const SizedBox(height: 15),
      if (_access != 'owner') QynxPanel(child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Account link code'),
          const SizedBox(height: 7),
          const Text('Share a new code privately with the MedFlux owner '
            'when requesting trial or plan access.'),
          const SizedBox(height: 16),
          OutlinedButton.icon(onPressed: _busy ? null : _requestCode,
            icon: const Icon(Icons.key_outlined),
            label: const Text('Generate code')),
          if (_linkCode != null) ...[
            const SizedBox(height: 13),
            SelectableText('Your code: $_linkCode'),
          ],
        ])),
      if (_access == 'owner') ...[
        const QynxPanel(child: Text(
          'Manage registered users, three-day trials, manual plans and revocation in Users. '
          'Your owner account has full study access.')),
        const SizedBox(height: 15),
        FilledButton.icon(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const AdminPage())),
          icon: const Icon(Icons.admin_panel_settings_outlined),
          label: const Text('Users · Owner workspace'),
        ),
      ],
      const SizedBox(height: 20),
      OutlinedButton.icon(
        onPressed: () => Supabase.instance.client.auth.signOut(),
        icon: const Icon(Icons.logout), label: const Text('Sign out')),
    ],
  );

  Widget _subscriptionRequired()=>QynxPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Icon(Icons.lock_clock_outlined,size:42,color:Theme.of(context).colorScheme.primary),const SizedBox(height:18),
    Text('Subscription required',style:Theme.of(context).textTheme.headlineSmall),const SizedBox(height:12),
    const Text('Your trial has ended or your access is inactive. Contact the MedFlux owner to activate a 1, 3 or 6 month subscription. Your saved progress is kept.'),
    const SizedBox(height:18),FilledButton.icon(onPressed:_refresh,icon:const Icon(Icons.refresh),label:const Text('Check access')),
    TextButton(onPressed:()=>_select(5),child:const Text('Account & access')),
  ]));

  @override
  Widget build(BuildContext context) {
    const titles = ['Dashboard', 'Medical QBank', 'Create test',
      'Progress', 'Previous tests', 'Account', 'Review'];
    final showStudyActions = _tab != 1 || _hasMultipleBanks || _libraryExam == QynxExam.step1;
    final content = !_canStudy && _account!=null && _tab!=5 ? _subscriptionRequired() : switch (_tab) {
      1 => _libraryPage(),
      2 => _testPage(),
      3 => _progressPage(),
      4 => _historyPage(),
      5 => _accountPage(),
      6 => _reviewPage(),
      _ => _homePage(),
    };
    // Flatten section columns so the scroll viewport lays out visible cards,
    // rather than one oversized child containing every card on the page.
    final pageChildren = <Widget>[
      if (_busy || (_refreshingDashboard && _account == null)) const LinearProgressIndicator(),
      if (_error != null) ...[
        const SizedBox(height: 10),
        QynxPanel(child: Text(_error!, style: const TextStyle(color: Color(0xFF9A3F36)))),
      ],
      if (content is Column) ...content.children else content,
    ];
    final desktop = !kIsWeb && defaultTargetPlatform == TargetPlatform.windows && MediaQuery.sizeOf(context).width >= 900;
    final scrollBody = QynxBackdrop(child: RefreshIndicator(
      onRefresh: () => _tab == 6 ? _openReview(_reviewKind) : _refresh(),
      child: RepaintBoundary(child: ListView.builder(controller: _pageScroll,
        padding: EdgeInsets.fromLTRB(desktop ? 36 : 19, desktop ? 16 : 0, desktop ? 36 : 19, desktop ? 36 : kIsWeb ? 24 : 102),
        itemCount: pageChildren.length, itemBuilder: (context, index) => pageChildren[index]))));
    return Scaffold(
      extendBody: !desktop && !kIsWeb,
      appBar: AppBar(
        title: Text(titles[_tab]),
        actions: [
          IconButton(tooltip: 'Lock app', onPressed: AppLockScope.maybeOf(context)?.lock,
            icon: const Icon(Icons.lock_outline_rounded)),
          if (showStudyActions) ...[
            IconButton(tooltip: 'Find question',
              onPressed: _busy ? null : _findQuestion,
              icon: const Icon(Icons.manage_search_rounded)),
            IconButton(tooltip: 'Start session', onPressed: _busy ? null : () => _select(2),
              icon: const Icon(Icons.add_circle_outline_rounded)),
          ],
          IconButton(tooltip: 'Refresh',
            onPressed: _busy ? null : _refresh,
            icon: const Icon(Icons.refresh_rounded)),
          IconButton(tooltip: 'Account',
            onPressed: () => _select(5),
            icon: const Icon(Icons.account_circle_outlined)),
        ],
      ),
      drawer: desktop ? null : Drawer(child: SafeArea(child: ListView(children: [
        Padding(padding: const EdgeInsets.all(19),
          child: Container(padding: const EdgeInsets.all(17),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(22)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  ClipRRect(borderRadius: BorderRadius.circular(14),
                    child: Image.asset('assets/branding/medflux_icon.jpg',
                      width: 49, height: 49)),
                  const SizedBox(width: 12),
                  Expanded(child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('MedFlux', style: Theme.of(context)
                        .textTheme.titleMedium),
                      Text('USMLE STEPS 1–3', style: TextStyle(
                        fontSize: 11, letterSpacing: 1,
                        color: Theme.of(context).colorScheme.primary)),
                    ])),
                ]),
              ]),
          )),
        const Padding(padding: EdgeInsets.fromLTRB(22, 17, 0, 9),
          child: Text('STUDY', style: TextStyle(letterSpacing: 1.5))),
        _drawerItem(0, Icons.dashboard_outlined, 'Dashboard'),
        _drawerItem(1, Icons.menu_book_outlined, 'Medical QBank'),
        _drawerItem(2, Icons.add_circle_outline, 'Create test'),
        _drawerItem(3, Icons.insights_outlined, 'Progress'),
        _drawerItem(4, Icons.history, 'Previous tests'),
        const Padding(padding: EdgeInsets.fromLTRB(22, 18, 0, 9),
          child: Text('REVIEW', style: TextStyle(letterSpacing: 1.5))),
        _reviewDrawerItem('marked', Icons.bookmark_outlined, 'Marked'),
        _reviewDrawerItem('incorrect', Icons.error_outline, 'Incorrect'),
        _reviewDrawerItem('unused', Icons.fiber_new_outlined, 'Unused'),
        _reviewDrawerItem('notes', Icons.sticky_note_2_outlined, 'Notes'),
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 28),
          leading: const Icon(Icons.manage_search_rounded),
          title: const Text('Find questions'),
          onTap: () {
            Navigator.pop(context);
            _findQuestion();
          }),
        const Padding(padding: EdgeInsets.fromLTRB(22, 18, 0, 9),
          child: Text('ACCOUNT & SETTINGS',
            style: TextStyle(letterSpacing: 1.5))),
        _drawerItem(5, Icons.manage_accounts_outlined, 'Account & access'),
        if(_access=='owner') ListTile(
          contentPadding:const EdgeInsets.symmetric(horizontal:28),
          leading:const Icon(Icons.group_outlined),title:const Text('Users'),
          onTap:(){ Navigator.pop(context); Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>const AdminPage())); }),
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 28),
          leading: const Icon(Icons.tune_rounded),
          title: const Text('Settings'),
          onTap: () {
            Navigator.pop(context);
            _openSettings();
          }),
        const SizedBox(height: 25),
      ]))),
      bottomNavigationBar: desktop ? null : QynxDock(
        selected: _tab <= 3 ? _tab : null, onSelect: _select),
      body: desktop ? QynxDesktopWorkspace(selected: _tab,
        reviewKind: _reviewKind, onSelect: _select,
        onReview: (kind) => unawaited(_openReview(kind)),
        onSettings: () => unawaited(_openSettings()),
        onFind: () => unawaited(_findQuestion()), child: scrollBody) : scrollBody,
    );
  }

  Widget _drawerItem(int tab, IconData icon, String label) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 2),
    child: ListTile(
      selected: _tab == tab,
      selectedTileColor: Theme.of(context).colorScheme.primaryContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(25)),
      leading: Icon(icon), title: Text(label),
      onTap: () {
        Navigator.pop(context);
        _select(tab);
      },
    ),
  );

  Widget _reviewDrawerItem(String kind, IconData icon, String label) =>
    Padding(padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 2),
      child: ListTile(
        selected: _tab == 6 && _reviewKind == kind,
        selectedTileColor: Theme.of(context).colorScheme.primaryContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(25)),
        leading: Icon(icon), title: Text(label),
        onTap: () {
          Navigator.pop(context);
          _openReview(kind);
        },
      ));
}





