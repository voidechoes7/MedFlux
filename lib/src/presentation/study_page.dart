import 'package:qynx_qbank/src/presentation/error_card.dart';
import 'package:qynx_qbank/src/presentation/widgets/study_library_sections.dart';
import 'package:qynx_qbank/src/presentation/app_lock_gate.dart';
import 'package:qynx_qbank/src/presentation/widgets/study_table_viewport.dart';
import 'package:flutter/foundation.dart';
import 'package:qynx_qbank/src/data/media_blob_stub.dart' if (dart.library.js_interop) 'package:qynx_qbank/src/data/media_blob_web.dart' as media_blob;
import 'package:qynx_qbank/src/presentation/windows_study_media.dart';
import 'dart:async';
import 'package:qynx_qbank/src/presentation/offline_library_page.dart';
import 'package:qynx_qbank/src/data/related_reading.dart';
import 'package:qynx_qbank/src/presentation/session_results.dart';
import 'dart:convert';
import 'package:qynx_qbank/src/presentation/widgets/study_glass_bar.dart';
import 'package:qynx_qbank/src/presentation/widgets/study_surface.dart';
import 'dart:math' as math;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:qynx_qbank/src/domain/explanation_parts.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_html_table/flutter_html_table.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/presentation/qynx_appearance.dart';
import 'package:qynx_qbank/src/presentation/study_tools.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:video_player/video_player.dart';

/// Displays only the current server-authorized question. No persistent
/// question cache, local SQLite import, or R2 object URL is used.
class StudyPage extends StatefulWidget {
  const StudyPage({required this.blockId, this.initialPosition, this.api, this.stopwatch, super.key});
  final QynxApi? api;
  final Stopwatch? stopwatch;
  final String blockId;
  final int? initialPosition;

  @override
  State<StudyPage> createState() => _StudyPageState();
}

class _StudyPageState extends State<StudyPage> with WidgetsBindingObserver {
  late final QynxApi _api = widget.api ?? QynxApi(Supabase.instance.client);
  final ScrollController _scroll = ScrollController();
  Map<String, dynamic>? _block;
  Map<String, dynamic>? _question;
  Map<String, dynamic>? _feedback;
  final _attempts = <int, int>{};
  final _revisit = <int>{};
  int _position = 0;
  int? _selected;
  final Set<int> _struck = {};
  bool _strikeMode = false;
  bool _bookmarked = false;
  String _note = '';
  bool _busy = false;
  bool _foreground = true;
  int _epoch = 0;
  String? _error;
  String? _cursorWarning;
  String? _solutionError;
  String? _explanationSource;
  ExplanationParts? _explanationParts;
  DialogRoute<void>? _exhibitRoute;
  final _imageLoads=<String,Future<Uint8List>>{};
  int _displayImageBytes=0;
  void _clearDisplayMedia() { _imageLoads.clear(); _displayImageBytes=0; }
  Future<Uint8List> _displayImage(String id) {
    final epoch=_epoch;
    return _imageLoads.putIfAbsent(id,()=>_api.media(widget.blockId,_position,id).then((bytes) {
      if(epoch==_epoch) {
        _displayImageBytes+=bytes.length;
        if(_displayImageBytes>30000000) _clearDisplayMedia();
      }
      return bytes;
    },onError:(Object error,StackTrace stack) {
      if(epoch==_epoch) _imageLoads.remove(id);
      Error.throwWithStackTrace(error,stack);
    }));
  }
  Future<void> _cursorQueue = Future<void>.value();
  Timer? _ticker;
  int _elapsedSeconds = 0;
  int _accumulatedMilliseconds=0;
  late final Stopwatch _activeWatch=widget.stopwatch ?? Stopwatch();
  final SharedPreferencesAsync _progressStore=SharedPreferencesAsync();
  bool _paused=false;
  bool _canLeave=false;
  bool _leaving=false;
  bool _showResults=false;
  List<int>? _reviewPositions;
  bool _timeExpired=false;
  bool _warming=false;
  int _lastClockSave=-1;
  int _ticks=0;
  bool _leaseBusy=false;
  bool _finishing=false;
  bool _prefetched=false;
  int get _budget => (_block?['size'] as int? ?? 0)*90;
  bool get _exam => _block?['mode']=='exam';
  String get _clockKey => 'qynx.elapsed.${widget.blockId}';
  String get _cursorKey => 'qynx.cursor.${widget.blockId}';

  void _updateClock() {
    if(!mounted) return;
    final running=mounted && !_openingReading && _foreground && !_paused && !_busy && _question!=null && _block?['status']!='finished' && !_timeExpired;
    if(!running && _activeWatch.isRunning) {
      _activeWatch.stop(); _accumulatedMilliseconds+=_activeWatch.elapsedMilliseconds; _activeWatch.reset();
    } else if(running && !_activeWatch.isRunning) { _activeWatch.start(); }
    _elapsedSeconds=(_accumulatedMilliseconds+_activeWatch.elapsedMilliseconds)~/1000;
    _clock.value=_exam ? math.max(0,_budget-_elapsedSeconds) : _elapsedSeconds;
  }
  Future<void> _persistClock() async {
    _updateClock();
    try {
      final snapshot=jsonEncode({'position':_position,'elapsed':_elapsedSeconds,'updatedAt':DateTime.now().toUtc().toIso8601String()});
      await _progressStore.setInt(_clockKey,_elapsedSeconds);
      if(_block?['status']=='active') await _progressStore.setString(_cursorKey,snapshot);
    } catch (_) { /* Server metadata remains authoritative. */ }
  }
  Future<void> _warmQuestions() async {
    if(_warming || !_foreground || !mounted || _block?['prefetchAllowed'] == false) return;
    _warming=true;
    final epoch=_epoch;
    try { await _api.warmBlock(widget.blockId);
      if(!mounted || !_foreground || epoch!=_epoch) return;
      _prefetched=true;
      if(mounted && _foreground) {
        unawaited(_api.preloadImages(widget.blockId,_position));
        if(_position+1<(_block?['size'] as int? ?? 0)) unawaited(_api.preloadImages(widget.blockId,_position+1));
      }
    } catch (_) { /* Individual authorized reads remain available. */ }
    finally { _warming=false; }
  }
  Future<void> _renewLease() async {
    if(_leaseBusy || !_foreground) return;
    _leaseBusy=true;
    try { await _api.renewStudyLease(); }
    catch (_) {
      _clearDisplayMedia(); _api.clearStudyMemory(); _prefetched=false;
      if(mounted) { setState(() { _paused=true; _question=null; _feedback=null;
        _error='Access could not be verified. Reconnect and retry to continue.'; }); }
      _updateClock();
    } finally { _leaseBusy=false; }
  }
  Future<void> _pauseAndSave() async {
    _paused = true;
    _updateClock();
    await _persistClock();
    if (_block?['status'] != 'active') return;
    final position = _position;
    final epoch = _epoch;
    final elapsed = _elapsedSeconds;
    _cursorQueue = _cursorQueue.then((_) async {
      try {
        await _api.saveClock(widget.blockId, position, elapsed, true);
        if (mounted && epoch == _epoch && _cursorWarning != null) {
          setState(() => _cursorWarning = null);
        }
      } catch (_) {
        _warnPendingPause(epoch);
      }
    });
    await _cursorQueue.timeout(
      const Duration(seconds: 5),
      onTimeout: () => _warnPendingPause(epoch),
    );
  }

  void _warnPendingPause(int epoch) {
    if (!mounted || epoch != _epoch || _block?['status'] != 'active') return;
    setState(() => _cursorWarning =
        'Cloud save unconfirmed. Retry before switching devices.');
  }

  Future<void> _leave() async {
    if(_canLeave || _leaving) return;
    if(_block?['status']=='finished' && !_showResults) {
      setState(()=>_showResults=true);
      return;
    }
    // Set synchronously, before any I/O: repeated Android Back must pop once.
    _leaving=true;
    await _pauseAndSave();
    if (!mounted) return;
    if (_cursorWarning != null && _block?['status'] == 'active') {
      final leave = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Cloud save unconfirmed'),
          content: const Text(
            'Your position and time may differ on another device. '
            'Stay to retry, or exit without confirmation.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Exit anyway'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Stay'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (leave != true) {
        setState(() => _leaving = false);
        return;
      }
    }
    _clearDisplayMedia(); _api.clearStudyMemory();
    if(!mounted) { return; }
    setState(()=>_canLeave=true);
    WidgetsBinding.instance.addPostFrameCallback((_) { if(mounted) Navigator.of(context).pop(); });
  }
  void _togglePause() {
    if(_paused) {
      setState(()=>_paused=false); _updateClock();
      if(_question==null) _loadQuestion(_position);
    } else {
      setState(()=>_paused=true); unawaited(_pauseAndSave());
    }
  }
  final ValueNotifier<int> _clock = ValueNotifier(0);
  String? _readerAccount;
  bool _openingReading = false;

  Future<void> _related() async {
    if (_openingReading || _feedback == null || (_exam && _block?['status'] != 'finished')) return;
    setState(() => _openingReading = true);
    _updateClock();
    try {
      await openOfflineStudyLibrary(context, api: _api, accountId: _readerAccount,
          itemId: _question?['sourceId']);
    } finally {
      if (mounted) {
        setState(() => _openingReading = false);
        _updateClock();
      }
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.api == null) {
      final id = Supabase.instance.client.auth.currentUser?.id;
      if (id != null) {
        _readerAccount = id;
      }
    }
    WidgetsBinding.instance.addObserver(this);
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if(!mounted) return;
      _updateClock();
      if(_foreground && !_paused && !_busy && !_finishing && _block?['status']=='active' && _elapsedSeconds>=_lastClockSave+10) {
        _lastClockSave=_elapsedSeconds;
        unawaited(_persistClock());
        final position=_position, epoch=_epoch;
        _cursorQueue=_cursorQueue.then((_)=>_saveCursor(position,epoch));
      }
      final expiry=_api.accessExpiresAt;
      if(_foreground && _question!=null && expiry!=null && !DateTime.now().isBefore(expiry)) {
        _closeExhibit(); _clearDisplayMedia(); _api.clearStudyMemory(); _prefetched=false;
        setState(() { _paused=true; _question=null; _feedback=null; _error='Your study access has expired. Contact the owner to continue.'; });
        _updateClock();
      }
      if(_foreground && _block!=null && ++_ticks%45==0) unawaited(_renewLease());
      if(_exam && _budget>0 && _elapsedSeconds>=_budget && !_timeExpired && _block?['status']=='active') {
        setState(() { _timeExpired=true; _paused=true; }); _updateClock();
        unawaited(_finish());
      }
    });
    _loadBlock();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (AppLockScope.maybeOf(context)?.notifier?.locked == true) {
      unawaited(_pauseAndSave());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _closeExhibit();
      _foreground = false;
      unawaited(_pauseAndSave());
      _clearDisplayMedia(); _api.clearStudyMemory(); _prefetched=false;
      _epoch++;
      if (mounted) {
        setState(() { _question = null; _feedback = null; });
      }
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
    } else if (state == AppLifecycleState.resumed) {
      _foreground = true;
      if(_block!=null && _question==null && !_showResults) {
        // Only active sessions require explicit resume; review has no clock.
        if(mounted) setState(()=>_paused=_block?['status']!='finished');
        _busy=false;
        _loadQuestion(_position);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    _activeWatch.stop();
    _clearDisplayMedia(); _api.clearStudyMemory();
    if(widget.api==null) _api.close();
    _clock.dispose();
    _scroll.dispose();
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    super.dispose();
  }

  Future<void> _loadBlock() async {
    setState(() { _busy = true; _error = null; });
    try {
      final block = await _api.block(widget.blockId);
      final attempts = (block['attempts'] as List?) ?? const [];
      _attempts.clear();
      for (final entry in attempts) {
        if (entry is Map &&
            entry['position'] is int && entry['selectedAnswer'] is int) {
          _attempts[entry['position'] as int] =
              entry['selectedAnswer'] as int;
        }
      }
      if (!mounted) return;
      final localElapsed=await _progressStore.getInt(_clockKey) ?? 0;
      int? localPosition;
      try {
        final raw=await _progressStore.getString(_cursorKey);
        final saved=raw==null?null:jsonDecode(raw);
        final localDate=DateTime.tryParse('${saved?['updatedAt'] ?? ''}');
        final serverDate=DateTime.tryParse('${block['clockUpdatedAt'] ?? ''}');
        if(saved is Map && saved['position'] is int && localDate!=null && (serverDate==null || localDate.isAfter(serverDate))) localPosition=saved['position'] as int;
      } catch (_) { /* A malformed cosmetic/position preference cannot replace server history. */ }
      if(!mounted) return;
      setState(() {
        _block = block;
        _showResults=block['status']=='finished' && widget.initialPosition==null;
        _position = (widget.initialPosition ?? (block['status']=='active'?localPosition:null) ?? block['currentPosition'] as int? ?? 0).clamp(
          0, ((block['size'] as int? ?? 1) - 1).clamp(0, 39)).toInt();
        _elapsedSeconds=math.max(block['elapsedSeconds'] as int? ?? 0,localElapsed).clamp(0,604800).toInt();
        _accumulatedMilliseconds=_elapsedSeconds*1000;
        _clock.value=_exam?math.max(0,_budget-_elapsedSeconds):_elapsedSeconds;
      });
      if(!_showResults) {
        await _loadQuestion(_position);
        unawaited(_warmQuestions());
      }
    } on QynxApiException catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Unable to load this block.');
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _loadQuestion(int position) async {
    _clearDisplayMedia();
    _closeExhibit();
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (!mounted || _leaving || position<0 || position>=(_block?['size'] as int? ?? 0)) return;
    if (_busy && _block == null) return;
    unawaited(_persistClock());
    setState(() {
      _busy = true;
      _error = null;
      _question = null;
      _feedback = null;
     
      _solutionError = null;
      _cursorWarning = null;
      _selected = _attempts[position];
      _bookmarked = false;
      _note = '';
      _struck.clear();
      _position = position;
    });
    final requestEpoch = ++_epoch;
    try {
      _updateClock();
      final question = await _api.question(widget.blockId, position);
      if (!mounted || requestEpoch != _epoch || !_foreground) return;
      setState(() {
        _question = question;
        _bookmarked = question['bookmarked'] == true;
        _note = question['note'] as String? ?? '';
      });
      if(!_prefetched) unawaited(_warmQuestions());
      if(_prefetched && position+1<(_block?['size'] as int? ?? 0)) unawaited(_api.preloadImages(widget.blockId,position+1));
      if (_block?['status'] != 'finished') {
        _cursorQueue = _cursorQueue.then((_) => _saveCursor(position, requestEpoch));
      }
      if ((_block?['mode'] == 'tutor' && _attempts.containsKey(position)) ||
          _block?['status'] == 'finished') {
        await _loadSolution(position, requestEpoch);
      }
    } on QynxApiException catch (error) {
      if (mounted && _foreground && requestEpoch==_epoch) {
        setState(() => _error = error.message);
      }
    } catch (_) {
      if (mounted && _foreground && requestEpoch==_epoch) {
        setState(() => _error = 'Connection lost. Retry this item.');
      }
    } finally {
      if (mounted && requestEpoch==_epoch) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _saveCursor(int position, int epoch) async {
    if(_block?['status']!='active' || _finishing) return;
    try {
      await _persistClock();
      await _api.saveClock(widget.blockId,position,_elapsedSeconds,_paused || !_foreground);
      if (mounted && epoch == _epoch && _position == position && _cursorWarning != null) {
        setState(() => _cursorWarning = null);
      }
    } catch (_) {
      if (mounted && epoch == _epoch && _position == position && _block?['status']=='active' && !_finishing) {
        setState(() => _cursorWarning = 'Cloud saving is pending. You can keep studying. '
          'We will retry automatically; keep the app open to save across devices.');
      }
    }
  }

  Future<void> _loadSolution(int position, int epoch) async {
    try {
      final solution = await _api.solution(widget.blockId, position);
      if (mounted && epoch == _epoch && _position == position && _foreground) {
        setState(() { _feedback = solution; _solutionError = null; });
      }
    } catch (_) {
      if (mounted && epoch == _epoch && _position == position && _foreground) {
        setState(() => _solutionError = 'Your answer is saved. '
          'Tap Retry explanation to load the feedback.');
      }
    }
  }

  Future<void> _submit() async {
    final selected = _selected;
    if (selected == null || _busy) return;
    final position=_position, epoch=_epoch;
    var advance=false;
    setState(() { _busy = true; _error = null; });
    try {
      final answer = await _api.answer(widget.blockId, position, selected);
      if (!mounted) return;
      setState(() {
        _attempts[position] = selected;
        if (!_exam && epoch==_epoch && answer.containsKey('correctAnswerId')) _feedback = answer;
      });
      advance=_exam && epoch==_epoch && _foreground && !_paused;
    } on QynxApiException catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Could not confirm your answer. Retry with the same selection.');
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
    if(advance && mounted) {
      if(position+1<(_block?['size'] as int? ?? 0)) {
        await _loadQuestion(position+1);
      } else {
        await _finish();
      }
    }
  }

  Future<void> _finish() async {
    if (_busy || _finishing || _block?['status']=='finished') return;
    _finishing=true;
    setState(() { _busy = true; _error = null; });
    try {
      await _persistClock();
      await _cursorQueue;
      await _api.saveClock(widget.blockId,_position,_elapsedSeconds,true);
      await _api.finish(widget.blockId);
      _clearDisplayMedia(); _api.clearStudyMemory();
      await _progressStore.remove(_clockKey);
      await _progressStore.remove(_cursorKey);
      if (mounted) {
        setState(() { _block = { ...?_block, 'status': 'finished' }; _cursorWarning=null; });
        await _loadBlock();
        if(mounted) setState(()=>_showResults=true);
      }
    } on QynxApiException catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Unable to finish. Retry.');
      }
    } finally {
      _finishing=false;
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _toggleBookmark() async {
    if (_question == null || _busy) return;
    final desired = !_bookmarked;
    setState(() { _busy = true; _error = null; });
    try {
      await _api.setBookmark(widget.blockId, _position, desired);
      if (mounted) setState(() => _bookmarked = desired);
    } on QynxApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not update the marker.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editNote() async {
    if (_question == null || _busy) return;
    var draft = _note;
    final note = await showDialog<String>(context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Question note'),
        content: TextFormField(initialValue: _note, autofocus: true,
          minLines: 4, maxLines: 8, maxLength: 4000,
          onChanged: (value) => draft = value,
          decoration: const InputDecoration(
            hintText: 'Write a private note for this question.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialog, draft),
            child: const Text('Save')),
        ],
      ));
    if (note == null || !mounted) return;
    setState(() { _busy = true; _error = null; });
    try {
      final saved = await _api.saveNote(widget.blockId, _position, note);
      if (mounted) setState(() => _note = saved['note'] as String? ?? '');
    } on QynxApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not sync the note.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _closeExhibit() {
    final route=_exhibitRoute; _exhibitRoute=null;
    if(route!=null && route.isActive) route.navigator?.removeRoute(route);
  }
  Future<void> _showExhibit(String? link) async {
    if(link==null || !link.startsWith('qynx-media:') || !_foreground || _paused) return;
    final id=link.substring('qynx-media:'.length);
    final metadata=[...(_question?['media'] as List? ?? const []),...(_feedback?['media'] as List? ?? const [])];
    final entry=metadata.whereType<Map>().where((m)=>m['id']==id).firstOrNull;
    if(entry==null) return;
    _closeExhibit();
    final position=_position;
    final route=DialogRoute<void>(context:context,builder:(dialog)=>Scaffold(
      backgroundColor:Theme.of(dialog).colorScheme.surfaceContainerLowest,
      appBar:AppBar(automaticallyImplyLeading:false,title:const Text('Exhibit'),actions:[
        IconButton(tooltip:'Close exhibit',onPressed:()=>Navigator.of(dialog).pop(),icon:const Icon(Icons.close_rounded)),
      ]),
      body:SafeArea(child:Column(children:[
        const Padding(padding:EdgeInsets.all(10),child:Text('Pinch to zoom · Drag to inspect')),
        Expanded(child:'${entry['mime']}'.startsWith('image/')
          ? InteractiveViewer(minScale:1,maxScale:6,boundaryMargin:const EdgeInsets.all(40),
              child:Center(child:_QuestionMedia(api:_api,blockId:widget.blockId,position:position,mediaId:id,load:()=>_displayImage(id))))
          : _StreamMedia(api:_api,blockId:widget.blockId,position:position,mediaId:id,audioOnly:entry['mime']=='audio/mpeg')),
      ])),
    ));
    _exhibitRoute=route;
    await Navigator.of(context).push(route);
    if(identical(_exhibitRoute,route)) _exhibitRoute=null;
  }

  Widget _html(String value) => Html(
    data: normalizeStudyTables(value),
    onLinkTap:(url,attributes,element)=>_showExhibit(url),
    style:{'body':Style(fontSize:FontSize(16),lineHeight:LineHeight(1.48),color:Theme.of(context).colorScheme.onSurface),
      'a':Style(color:Theme.of(context).colorScheme.primary,textDecoration:TextDecoration.underline),
      '.case-history':Style(backgroundColor:Theme.of(context).colorScheme.surfaceContainerLow,padding:HtmlPaddings.all(12),border:Border(left:BorderSide(color:Theme.of(context).colorScheme.primary,width:3))),
      'h3':Style(fontSize:FontSize(18),fontWeight:FontWeight.w700)},
    extensions: [
      TagWrapExtension(tagsToWrap:{'table'},builder:(child)=>StudyTableViewport(child:child)),
      TableHtmlExtension(),
      TagExtension(tagsToExtend: {'img'}, builder: (context) {
        final src = context.attributes['src'] ?? '';
        if (!src.startsWith('qynx-media:')) return const SizedBox.shrink();
        return _QuestionMedia(
          key: ValueKey('${widget.blockId}-$_position-$src'),
          api: _api, blockId: widget.blockId, position: _position,
          mediaId: src.substring('qynx-media:'.length),
          load:()=>_displayImage(src.substring('qynx-media:'.length)),
          onOpen:()=>_showExhibit(src),
        );
      }),
    ],
  );

  String _clockText(int secondsTotal) {
    final minutes = secondsTotal ~/ 60;
    final seconds = secondsTotal % 60;
    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }

  String _answerLetter(List<dynamic> choices, int? answerId) {
    final index = choices.indexWhere(
      (choice) => choice is Map && choice['id'] == answerId);
    return index < 0 ? '—' : String.fromCharCode(65 + index);
  }

  void _showPace(int size) {
    final unanswered = (size - _attempts.length).clamp(0, size);
    showModalBottomSheet<void>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 24),
          child: ValueListenableBuilder<int>(
            valueListenable: _clock,
            builder: (context, elapsed, _) {
              final remaining = math.max(0, _budget - elapsed);
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Study pace', style: Theme.of(sheet).textTheme.titleLarge),
                  const SizedBox(height: 12),
                  Text('${_attempts.length} of $size answered'),
                  Text('Active time · ${_clockText(elapsed)}'),
                  if (_attempts.isNotEmpty)
                    Text('Average per answer · ${_clockText(elapsed ~/ _attempts.length)}'),
                  if (_exam && _budget > 0) ...[
                    Text('Time remaining · ${_clockText(remaining)}'),
                    if (unanswered > 0)
                      Text('Time per remaining question · ${_clockText(remaining ~/ unanswered)}'),
                  ],
                  if (kIsWeb || defaultTargetPlatform == TargetPlatform.windows) ...[
                    const SizedBox(height: 12),
                    const Text('Shift + ← / → to navigate · Shift + R to toggle Revisit'),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  void _toggleRevisit() {
    if (_busy || _paused || _question == null) return;
    setState(() {
      if (!_revisit.add(_position)) _revisit.remove(_position);
    });
  }

  void _shortcutMove(int? position) {
    if (_busy || _paused || position == null ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    unawaited(_loadQuestion(position));
  }

  void _showNavigator(int size) {
    showModalBottomSheet<void>(context: context, isScrollControlled: true,
      builder: (sheet) => SafeArea(child: SingleChildScrollView(child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 28),
        child: Column(mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Questions', style: Theme.of(sheet).textTheme.headlineSmall),
          const SizedBox(height: 5),
          const Text('Filled buttons have a saved answer. The flag marks questions to revisit.'),
          const SizedBox(height: 18),
          Wrap(spacing: 9, runSpacing: 9, children: [
            for (var i = 0; i < size; i++)
              SizedBox(width: 52, height: 52,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    backgroundColor: _position == i
                      ? Theme.of(sheet).colorScheme.primaryContainer
                      : _attempts.containsKey(i)
                        ? Theme.of(sheet).colorScheme.tertiaryContainer : null,
                    padding: EdgeInsets.zero),
                  onPressed: () {
                    Navigator.pop(sheet);
                    _loadQuestion(i);
                  },
                  child: _revisit.contains(i)
                    ? Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Text('${i + 1}'),
                        const Icon(Icons.flag_outlined, size: 14, semanticLabel: 'Revisit'),
                      ])
                    : Text('${i + 1}'),
                )),
          ]),
        ]),
      ))));
  }

  Widget _attachments(Map<String, dynamic> question) {
    final ids = (question['attachedMediaIds'] as List?) ?? const [];
    final entries = (question['media'] as List?) ?? const [];
    final inline = '${question['explanationHtml'] ?? ''} ${question['stemHtml'] ?? ''} '
        '${(question['choices'] as List? ?? const []).map((choice) =>
          choice is Map ? choice['html'] ?? '' : '').join(' ')}';
    final visible = entries.where((entry) => entry is Map &&
      ids.contains(entry['id']) && entry['id'] is String).toList();
    if (visible.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final entry in visible)
        if (entry is Map) ...[
          if (entry['mime'] == 'video/mp4' || entry['mime'] == 'audio/mpeg')
            _StreamMedia(
              key: ValueKey('${widget.blockId}-$_position-${entry['id']}'),
              api: _api, blockId: widget.blockId, position: _position,
              mediaId: entry['id'] as String,
              audioOnly: entry['mime'] == 'audio/mpeg',
            )
          else if (!inline.contains('qynx-media:${entry['id']}'))
            _QuestionMedia(
              load:()=>_displayImage(entry['id'] as String),
              onOpen:()=>_showExhibit('qynx-media:${entry['id']}'),
              key: ValueKey('${widget.blockId}-$_position-${entry['id']}'),
              api: _api, blockId: widget.blockId, position: _position,
              mediaId: entry['id'] as String,
            ),
        ],
    ]);
  }


  void _strike(int answerId) {
    setState(() {
      _struck.contains(answerId) ? _struck.remove(answerId) : _struck.add(answerId);
      if (_struck.contains(answerId) && _selected == answerId &&
          !_attempts.containsKey(_position)) {
        _selected = null;
      }
    });
  }

  TextScaler _questionTextScaler(BuildContext context, double userScale) =>
    TextScaler.linear(MediaQuery.textScalerOf(context).scale(16) / 16 * userScale);

  void _selectShortcut(List<dynamic> choices, int index) {
    if (ModalRoute.of(context)?.isCurrent != true || _busy || _paused ||
        _timeExpired || _block?['status'] == 'finished' || _attempts.containsKey(_position) ||
        index >= choices.length) {
      return;
    }
    final choice = choices[index];
    if (choice is! Map || choice['id'] is! int) return;
    final id = choice['id'] as int;
    if (_strikeMode) { _strike(id); return; }
    setState(() { _struck.remove(id); _selected = id; });
  }

  void _showKeyboardHelp() => showDialog<void>(context: context, builder: (context) => AlertDialog(
    title: const Text('Study keyboard shortcuts'),
    content: const SingleChildScrollView(child: Text(
      '1–9: select an answer or strike it out in strikeout mode.\n\n'
      'Ctrl or Command + Enter: submit the selected answer.\n\n'
      'Shift + Left or Right: move between questions.\n\n'
      'Shift + R: toggle the revisit flag.')),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
  ));

  Widget _option(Map choice, int index, bool finished) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final style=QynxAppearanceScope.of(context).studyStyle;
    final radius=style==StudyStyle.classic?6.0:style==StudyStyle.cockpit?10.0:style==StudyStyle.focus?12.0:22.0;
    final answerId = choice['id'] as int;
    final correct = _feedback != null && answerId == _feedback!['correctAnswerId'];
    final wrong = _feedback != null && _selected == answerId && !correct;
    final selected = _selected == answerId;
    final color = correct ? (dark ? const Color(0xFF163F31) : const Color(0xFFE5F4EA))
      : wrong ? (dark ? const Color(0xFF542A2E) : const Color(0xFFFCE8E6))
      : selected ? Color.alphaBlend(scheme.primary.withValues(alpha:.14),scheme.surfaceContainerLowest) : scheme.surfaceContainerLow;
    final border = correct ? const Color(0xFF2D8A57)
      : wrong ? const Color(0xFFC74440)
      : selected ? scheme.primary : scheme.outlineVariant;
    final locked = _attempts.containsKey(_position) || finished || _paused || _timeExpired;
    final letter = String.fromCharCode(65 + index);
    final html = '${choice['html'] ?? ''}';
    return Padding(key:ValueKey('option-$_position-$answerId'),padding: const EdgeInsets.only(bottom: 9),
      child: Semantics(container: true, selected: selected,
        label: [if (correct) 'Correct answer', if (wrong) 'Incorrect answer',
          if (_struck.contains(answerId)) 'Struck out'].join(', '),
      child: Material(color: color,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius),
          side: BorderSide(color: border, width: selected || correct || wrong ? 1.5 : 1)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onLongPress: () => _strike(answerId),
          onTap: locked || _busy ? null : () {
            if (_strikeMode) { _strike(answerId); return; }
            setState(() { _struck.remove(answerId); _selected = answerId; });
          },
          child: Padding(padding: const EdgeInsets.fromLTRB(14, 13, 6, 13),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(width: 32, height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(shape: BoxShape.circle,
                  border: Border.all(color: border),
                  color: selected || correct || wrong
                    ? border.withValues(alpha: .12) : null),
                child: Text(letter, style: TextStyle(
                  fontWeight: FontWeight.w700, color: scheme.onSurface))),
              const SizedBox(width: 12),
              Expanded(child: Opacity(
                opacity: _struck.contains(answerId) ? .48 : 1,
                child: MediaQuery(data: MediaQuery.of(context).copyWith(
                  textScaler: _questionTextScaler(context, QynxAppearanceScope.of(context).textScale)),
                  child: html.trim().isEmpty
                    ? const Text('Answer content unavailable. Retry this item.')
                    : _html(_struck.contains(answerId) ? '<s>$html</s>' : html)))),
              if (correct || wrong) Padding(padding: const EdgeInsets.only(top: 5),
                child: Icon(correct ? Icons.check_circle : Icons.cancel,
                  size: 22, color: border)),
              IconButton(tooltip: 'Strike out option $letter',
                visualDensity: VisualDensity.compact,
                onPressed: () => _strike(answerId),
                icon: Icon(Icons.format_strikethrough_rounded,
                  size: 19, color: _struck.contains(answerId)
                    ? scheme.primary : scheme.onSurfaceVariant)),
            ]))))));
  }

  @override
  Widget build(BuildContext context) {
    final size = _block?['size'] as int? ?? 0;
    final choices = (_question?['choices'] as List?) ?? const [];
    final finished = _block?['status'] == 'finished';
    if(finished && _showResults) {
      return PopScope(canPop:_canLeave,onPopInvokedWithResult:(didPop,result){if(!didPop) unawaited(_leave());},
        child:Scaffold(appBar:AppBar(title:const Text('Test results'),
          leading:IconButton(tooltip:'Back to sessions',onPressed:_leave,icon:const Icon(Icons.arrow_back))),
          body:_busy?const Center(child:CircularProgressIndicator()):SessionResults(block:_block!,
            onRetry:()=>unawaited(_loadBlock()),
            onReview:(positions) {
              setState(() { _showResults=false; _reviewPositions=positions; _paused=false; });
              unawaited(_loadQuestion(positions.first));
            })));
    }
    final review=finished?_reviewPositions:null;
    final reviewIndex=review?.indexOf(_position) ?? -1;
    final previous=review!=null ? (reviewIndex>0?review[reviewIndex-1]:null) : (_position>0?_position-1:null);
    final next=review!=null ? (reviewIndex>=0 && reviewIndex+1<review.length?review[reviewIndex+1]:null) : (_position+1<size?_position+1:null);
    final scheme = Theme.of(context).colorScheme;
    final appearance = QynxAppearanceScope.of(context);
    final style=appearance.studyStyle;
    final recorded = _attempts.containsKey(_position);
    final canSubmit = !finished && !recorded && _selected != null && !_timeExpired && !_paused;
    final last = next==null;
    final correct = _feedback != null && _selected == _feedback!['correctAnswerId'];
    final primaryLabel = canSubmit ? (_exam ? (last?'Submit & finish':'Submit & next'):'Submit answer')
      : last ? (finished ? 'Back to results' : 'Finish test') : 'Next';
    final source='${_feedback?['explanationHtml'] ?? ''}';
    if(source!=_explanationSource) { _explanationSource=source; _explanationParts=ExplanationParts.parse(source); }
    final explanation=_explanationParts!;
    return CallbackShortcuts(
      bindings: {
        for (final (index, key) in const [LogicalKeyboardKey.digit1, LogicalKeyboardKey.digit2,
          LogicalKeyboardKey.digit3, LogicalKeyboardKey.digit4, LogicalKeyboardKey.digit5,
          LogicalKeyboardKey.digit6, LogicalKeyboardKey.digit7, LogicalKeyboardKey.digit8,
          LogicalKeyboardKey.digit9].indexed)
          SingleActivator(key): () => _selectShortcut(choices, index),
        if (canSubmit && !_busy) ...{
          const SingleActivator(LogicalKeyboardKey.enter, control: true): () {
            if (ModalRoute.of(context)?.isCurrent == true) _submit();
          },
          const SingleActivator(LogicalKeyboardKey.enter, meta: true): () {
            if (ModalRoute.of(context)?.isCurrent == true) _submit();
          },
        },
        const SingleActivator(LogicalKeyboardKey.arrowLeft, shift: true): () => _shortcutMove(previous),
        const SingleActivator(LogicalKeyboardKey.arrowRight, shift: true): () => _shortcutMove(next),
        const SingleActivator(LogicalKeyboardKey.keyR, shift: true): () {
          if (ModalRoute.of(context)?.isCurrent == true) _toggleRevisit();
        },
      },
      child: Focus(autofocus: true,
      child: PopScope(canPop:_canLeave, onPopInvokedWithResult:(didPop,result) { if(!didPop) unawaited(_leave()); },child:Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      appBar: AppBar(
        leading:IconButton(tooltip:finished?'Back to results':'Save and leave',onPressed:_leave,icon:const Icon(Icons.arrow_back)),
        titleSpacing: 0,
        title: FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerLeft,child:Text('Question ${_position + 1} / $size',
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
        actions: [
          if(finished) IconButton(tooltip:'Show test results',onPressed:()=>setState(()=>_showResults=true),icon:const Icon(Icons.assessment_outlined)),
          IconButton(tooltip:_paused?'Resume session':'Pause session',onPressed:finished?null:_togglePause,icon:Icon(_paused?Icons.play_arrow_rounded:Icons.pause_rounded)),
          ValueListenableBuilder<int>(valueListenable: _clock,
            builder: (context, seconds, child) => Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Row(children: [
                const Icon(Icons.timer_outlined, size: 17),
                const SizedBox(width: 4),
                Text(_clockText(seconds), style: const TextStyle(fontSize: 13)),
              ]))),
          IconButton(tooltip: 'Question navigator',
            onPressed: size > 0 && !_busy ? () => _showNavigator(size) : null,
            icon: const Icon(Icons.grid_view_rounded)),
          PopupMenuButton<String>(tooltip: 'Reading settings',
            onSelected: (value) {
              if (value == 'keys') {
                _showKeyboardHelp();
              } else if(value.startsWith('style:')) {
                appearance.setStudyStyle(StudyStyle.values.byName(value.substring(6)));
              } else if (value == 'theme') {
                appearance.setMode(Theme.of(context).brightness == Brightness.dark
                  ? ThemeMode.light : ThemeMode.dark);
              } else {
                final delta = value == 'larger' ? .05 : -.05;
                appearance.setTextScale((appearance.textScale + delta).clamp(.85, 1.4).toDouble());
              }
            },
            itemBuilder: (_) => [
              for(final s in StudyStyle.values) PopupMenuItem(value:'style:${s.name}',child:Text('Layout · ${s.label}')),
              const PopupMenuItem(value: 'theme', child: Text('Switch day / night')),
              const PopupMenuItem(value: 'larger', child: Text('Larger text')),
              const PopupMenuItem(value: 'smaller', child: Text('Smaller text')),
              const PopupMenuItem(value: 'keys', child: Text('Keyboard shortcuts')),
            ]),
        ],
        bottom: PreferredSize(preferredSize: const Size.fromHeight(52),
          child: Column(children: [
            Container(height: 49, width: double.infinity,
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: .06),
                border: Border(top: BorderSide(color: scheme.outlineVariant))),
              child: SingleChildScrollView(scrollDirection: Axis.horizontal,
                child: Row(children: [
                  TextButton.icon(onPressed: () => showStudyTools(context),
                    icon: const Icon(Icons.biotech_outlined, size: 19),
                    label: const Text('Lab values')),
                  TextButton.icon(onPressed: () => showStudyTools(context, calculator: true),
                    icon: const Icon(Icons.calculate_outlined, size: 19),
                    label: const Text('Calculator')),
                  TextButton.icon(
                    onPressed: size > 0 ? () => _showPace(size) : null,
                    icon: const Icon(Icons.speed_outlined, size: 19),
                    label: const Text('Pace')),
                  TextButton.icon(
                    onPressed: _question != null && !_busy && !_paused ? _toggleRevisit : null,
                    icon: Icon(_revisit.contains(_position) ? Icons.flag : Icons.flag_outlined, size: 19),
                    label: Text(_revisit.contains(_position) ? 'Revisit flagged' : 'Revisit')),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      backgroundColor: _strikeMode ? scheme.primaryContainer : null),
                    onPressed: () => setState(() => _strikeMode = !_strikeMode),
                    icon: const Icon(Icons.format_strikethrough_rounded, size: 19),
                    label: const Text('Strikeout')),
                ]))),
            LinearProgressIndicator(value: size == 0 ? 0 :
              (_position + 1) / size, minHeight: 3),
          ]))),
      extendBody:true,
      bottomNavigationBar: StudyGlassBar(
        onPrevious:_busy || _paused || previous==null?null:()=>_loadQuestion(previous),
        onNext:_busy || _paused || next==null?null:()=>_loadQuestion(next),
        child: Row(children: [
              IconButton(tooltip: 'Previous question',
                onPressed: _busy || previous==null ? null :
                  () => _loadQuestion(previous),
                icon: const Icon(Icons.chevron_left_rounded)),
              IconButton(tooltip: 'Write note',
                onPressed: _question == null || _busy ? null : _editNote,
                icon: Icon(_note.isEmpty ? Icons.note_add_outlined
                  : Icons.sticky_note_2_rounded)),
              IconButton(tooltip: _bookmarked ? 'Remove marker' : 'Mark question',
                onPressed: _question == null || _busy ? null : _toggleBookmark,
                icon: Icon(_bookmarked ? Icons.bookmark_rounded
                  : Icons.bookmark_border_rounded)),
              const SizedBox(width: 6),
              Expanded(child: FilledButton(
                onPressed: _busy || _question == null || _paused && !_timeExpired ? null : canSubmit ? _submit
                  : last ? (finished ? _leave : _finish)
                  : () => _loadQuestion(next),
                child: Text(primaryLabel))),
            ])),
      body: StudyBackground(style:style,child:Align(alignment: Alignment.topCenter,
        child: ConstrainedBox(constraints: BoxConstraints(maxWidth:style==StudyStyle.focus?720:980),
          child: ListView(controller: _scroll,
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 140),
            children: [
              if(_paused && !finished) Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(children:[
                Text(_timeExpired?'Time is up':'Session paused',style:Theme.of(context).textTheme.titleLarge),
                Text(_timeExpired?'Finish the block to review confirmed answers.':'Resume to continue from this question.'),
                FilledButton(onPressed:_timeExpired?_finish:_togglePause,child:Text(_timeExpired?'Finish and review':'Resume session')),
              ]))),
              if (_busy) const LinearProgressIndicator(),
              if (_error != null) Card(child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_error!, style: TextStyle(color: scheme.error)),
                    TextButton(onPressed: _busy ? null : _block == null
                      ? _loadBlock : () => _loadQuestion(_position),
                      child: const Text('Retry question')),
                  ]))),
              if (_cursorWarning != null && !finished) Card(child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_cursorWarning!, style: const TextStyle(fontSize: 13)),
                    TextButton(onPressed: () {
                      _cursorQueue = _cursorQueue.then((_) => _saveCursor(_position, _epoch));
                    }, child: const Text('Save progress now')),
                  ]))),
              if (_question != null && (!_paused || finished)) ...[
                Padding(padding: const EdgeInsets.only(bottom: 18),
                  child: Row(children: [
                    Text('ITEM ID ${_question!['sourceId'] ?? '—'}',
                      style: TextStyle(fontSize: 12, letterSpacing: .7,
                        color: scheme.onSurfaceVariant, fontWeight: FontWeight.w600)),
                    const Spacer(),
                    Text(finished ? 'Review' : _block?['mode'] == 'exam'
                      ? 'Exam mode' : 'Tutor mode',
                      style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                  ])),
                StudySurface(style:style,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                  MediaQuery(key:ValueKey('stem-$_position'),data: MediaQuery.of(context).copyWith(
                    textScaler: _questionTextScaler(context, appearance.textScale)),
                    child: _html('${_question!['stemHtml'] ?? ''}')),
                  _attachments(_question!),
                ])),
                const SizedBox(height: 22),
                Text('Select the best answer',
                  style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
                const SizedBox(height: 10),
                for (var index = 0; index < choices.length; index++)
                  if (choices[index] is Map && choices[index]['id'] is int)
                    _option(choices[index] as Map, index, finished),
                if (choices.isEmpty) const Text(
                  'Answer choices could not load. Please retry this question.'),
                if (recorded && _block?['mode'] == 'exam' && !finished)
                  const Padding(padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('Answer saved. Feedback is shown after you finish.')),
                if (_solutionError != null) Card(child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(children: [
                    Text(_solutionError!),
                    TextButton(onPressed: () => _loadSolution(_position, _epoch),
                      child: const Text('Retry explanation')),
                  ]))),
                if (_feedback != null) ...[
                  const Divider(height: 36),
                  Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(
                    color:(correct?const Color(0xFF2D8A57):const Color(0xFFC74440)).withValues(alpha:.09),
                    borderRadius:BorderRadius.circular(14)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                    Row(children:[Icon(correct?Icons.check_circle:Icons.cancel,color:correct?const Color(0xFF2D8A57):const Color(0xFFC74440)),
                      const SizedBox(width:9),Expanded(child:Text(_selected==null?'Not answered':correct?'Correct answer':'Incorrect answer',style:Theme.of(context).textTheme.titleMedium)),
                      TextButton(onPressed:()=>appearance.setTint(!appearance.tintedExplanation),child:Text(appearance.tintedExplanation?'Tinted':'Clear'))]),
                    if ((!_exam || finished) && !correct && _selected!=null && _feedback?['correctAnswerId']!=null)
                      OutlinedButton.icon(
                        icon:const Icon(Icons.style_outlined),
                        label:const Text('Create flashcard from error'),
                        onPressed:() async {
                          final option=choices.whereType<Map>().where((o)=>o['id']==_feedback?['correctAnswerId']).firstOrNull;
                          final saved=await showDialog<bool>(context:context,barrierDismissible:false,
                            builder:(_)=>ErrorCard(api:_api,
                              exam:QynxExam.fromId(_block?['exam']),
                              source:'${_question?['sourceId']??_position+1}',
                              markup:explanation.objective??source,
                              answer:'${option?['html']??''}'));
                          if(context.mounted&&saved==true){ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content:Text('Saved to Flashcards.')));}
                        }),
                    if ((!_exam || finished) && _readerAccount != null)
                      BoardFeedback(accountId: _readerAccount!, itemId: _question?['sourceId']),
                    if(!correct && _selected!=null) Text('Your answer: ${_answerLetter(choices,_selected)}',style:const TextStyle(fontWeight:FontWeight.w600)),
                    const SizedBox(height:10),
                    Text('Correct answer: ${_answerLetter(choices,_feedback!['correctAnswerId'] as int?)}',style:const TextStyle(fontWeight:FontWeight.w800)),
                    for(final option in choices)
                      if(option is Map && option['id']==_feedback!['correctAnswerId']) _html('${option['html'] ?? ''}'),
                  ])),
                  const SizedBox(height: 9),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: appearance.tintedExplanation
                        ? scheme.primary.withValues(alpha: .05) : scheme.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: scheme.outlineVariant)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Explanation', style: Theme.of(context).textTheme.titleLarge),
                        const SizedBox(height: 12),
                        MediaQuery(data: MediaQuery.of(context).copyWith(
                          textScaler: _questionTextScaler(context, appearance.textScale)),
                          child: _html(explanation.body)),
                        _attachments(_feedback!),
                      ])),
                  if(explanation.objective!=null) Container(
                    margin:const EdgeInsets.only(top:16),padding:const EdgeInsets.all(18),
                    decoration:BoxDecoration(color:scheme.tertiaryContainer.withValues(alpha:.55),
                      borderRadius:BorderRadius.circular(14),border:Border.all(color:scheme.tertiary.withValues(alpha:.4))),
                    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                      Row(children:[Icon(Icons.school_outlined,color:scheme.tertiary),const SizedBox(width:10),
                        Expanded(child:Text('Educational objective',style:Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight:FontWeight.w800)))]),
                      const SizedBox(height:10),_html(explanation.objective!),
                    ])),
                  if (!_exam || finished) ...[
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      onPressed: _openingReading || _busy ? null : _related,
                      icon: const Icon(Icons.menu_book_outlined),
                      label: const Text('Related reading'),
                    ),

                  ],
                ],
              ],
            ])))),
    ))));
  }
}

/// ExoPlayer requests small byte ranges from the Worker with the current
/// bearer token; no full media object is downloaded into app storage.
class _StreamMedia extends StatefulWidget {
  const _StreamMedia({required this.api, required this.blockId,
    required this.position, required this.mediaId,
    required this.audioOnly, super.key});
  final QynxApi api;
  final String blockId;
  final int position;
  final String mediaId;
  final bool audioOnly;

  @override
  State<_StreamMedia> createState() => _StreamMediaState();
}

class _StreamMediaState extends State<_StreamMedia> {
  VideoPlayerController? _player;
  bool _ready = false;
  String? _blobUrl;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    if((!kIsWeb && defaultTargetPlatform == TargetPlatform.windows))return;
    if (kIsWeb) { unawaited(_loadWebMedia()); return; }
    try {
      final player = VideoPlayerController.networkUrl(
        widget.api.mediaUri(widget.blockId, widget.position, widget.mediaId),
        httpHeaders: widget.api.mediaHeaders(),
      );
      _player = player;
      player.addListener(_changed);
      player.initialize().then((_) {
        if (mounted) setState(() => _ready = true);
      }, onError: (Object _) {
        if (mounted) setState(() => _failed = true);
      });
    } catch (_) {
      _failed = true;
    }
  }

  Future<void> _loadWebMedia() async {
    try {
      final headers = widget.api.mediaHeaders();
      final url = await media_blob.authenticated(
        widget.api.mediaUri(widget.blockId, widget.position, widget.mediaId).toString(),
        headers['Authorization']!.substring(7));
      if (!mounted) { media_blob.closeAuthenticated(url); return; }
      _blobUrl = url;
      final player = VideoPlayerController.networkUrl(Uri.parse(url));
      _player = player;
      player.addListener(_changed);
      await player.initialize();
      if (mounted) setState(() => _ready = true);
    } catch (_) { if (mounted) setState(() => _failed = true); }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (AppLockScope.maybeOf(context)?.notifier?.locked == true) {
      unawaited(_player?.pause());
    }
  }

  void _changed() {
    if (mounted && _ready) setState(() {});
  }

  @override
  void dispose() {
    _player?.removeListener(_changed);
    if (_blobUrl != null) media_blob.closeAuthenticated(_blobUrl!);
    _player?.pause();
    _player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if((!kIsWeb && defaultTargetPlatform == TargetPlatform.windows))return WindowsStudyMedia(uri:widget.api.mediaUri(widget.blockId,widget.position,widget.mediaId),headers:widget.api.mediaHeaders(),audioOnly:widget.audioOnly);
    if (_failed) return const Text('Media playback unavailable.');
    final player = _player;
    if (!_ready || player == null) return const LinearProgressIndicator();
    final value = player.value;
    final duration = value.duration.inMilliseconds;
    final position = value.position.inMilliseconds;
    return Column(children: [
      if (!widget.audioOnly)
        AspectRatio(
          aspectRatio: value.aspectRatio > 0 ? value.aspectRatio : 16 / 9,
          child: VideoPlayer(player),
        ),
      Row(children: [
        IconButton(
          tooltip: value.isPlaying ? 'Pause' : 'Play',
          icon: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow),
          onPressed: () => value.isPlaying ? player.pause() : player.play(),
        ),
        Expanded(child: Slider(
          value: position.clamp(0, duration).toDouble(),
          max: duration > 0 ? duration.toDouble() : 1,
          onChanged: duration <= 0 ? null : (milliseconds) =>
            player.seekTo(Duration(milliseconds: milliseconds.toInt())),
        )),
      ]),
    ]);
  }
}

class _QuestionMedia extends StatefulWidget {
  const _QuestionMedia({
    this.load,this.onOpen,required this.api, required this.blockId,
    required this.position, required this.mediaId, super.key,
  });
  final Future<Uint8List> Function()? load;
  final VoidCallback? onOpen;
  final QynxApi api;
  final String blockId;
  final int position;
  final String mediaId;

  @override
  State<_QuestionMedia> createState() => _QuestionMediaState();
}

class _QuestionMediaState extends State<_QuestionMedia> with AutomaticKeepAliveClientMixin {
  @override bool get wantKeepAlive=>true;
  late Future<Uint8List> _bytes = _load();

  Future<Uint8List> _load() => widget.load?.call() ?? widget.api.media(
    widget.blockId, widget.position, widget.mediaId);

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return FutureBuilder<Uint8List>(
    future: _bytes,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return TextButton.icon(
          onPressed: () => setState(() => _bytes = _load()),
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Image unavailable · Retry'));
      }
      if (!snapshot.hasData) {
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: LinearProgressIndicator());
      }
      return GestureDetector(onTap:widget.onOpen,child:RepaintBoundary(child: Image.memory(snapshot.data!, fit: BoxFit.contain,
        cacheWidth: (MediaQuery.sizeOf(context).width*MediaQuery.devicePixelRatioOf(context)).round().clamp(320,1800),
        gaplessPlayback:true,
        errorBuilder: (context, error, stack) =>
          const Text('Unsupported media.'),
      )));
    },
  );
  }
}



