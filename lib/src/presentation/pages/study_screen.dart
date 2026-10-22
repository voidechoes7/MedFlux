import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qynx_qbank/src/application/app_controller.dart';
import 'package:qynx_qbank/src/domain/content_models.dart';
import 'package:qynx_qbank/src/domain/study_models.dart';
import 'package:qynx_qbank/src/presentation/widgets/exam_tools.dart';
import 'package:path/path.dart' as p;
import 'package:video_player/video_player.dart';

class StudyScreen extends ConsumerStatefulWidget {
  const StudyScreen({
    required this.sessionId,
    this.initialPosition,
    super.key,
  });
  final String sessionId;
  final int? initialPosition;

  @override
  ConsumerState<StudyScreen> createState() => _StudyScreenState();
}

class _StudyScreenState extends ConsumerState<StudyScreen>
    with WidgetsBindingObserver {
  late StudySession _session;
  var _position = 0;
  int? _selectedAnswer;
  final _stricken = <int>{};
  late final Stopwatch _sessionWatch;
  late Stopwatch _questionWatch;
  Timer? _ticker;
  late final int _baseElapsedSeconds;
  var _finishingForTime = false;
  var _toolOpen = false;
  var _timeoutDialogShown = false;
  var _isPaused = false;
  var _exitAllowed = false;
  var _exitPromptOpen = false;
  var _marked = false;
  var _textScaleDelta = 0.0;

  AppController get _controller => ref.read(appControllerProvider.notifier);
  Question get _question =>
      _controller.question(_session.questionIds[_position]);
  bool get _submitted => _session.submittedResults.containsKey(_question.id);
  bool get _showFeedback =>
      _session.isComplete || (_session.mode == StudyMode.tutor && _submitted);
  int get _elapsedSeconds =>
      _baseElapsedSeconds + _sessionWatch.elapsed.inSeconds;
  int get _remainingSeconds {
    final remaining = _session.examLimit.inSeconds - _elapsedSeconds;
    return remaining < 0 ? 0 : remaining;
  }
  bool get _timerWarning =>
      _session.mode == StudyMode.test && _remainingSeconds <= 300;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _session = _controller.session(widget.sessionId);
    _position = (widget.initialPosition ?? _session.currentPosition)
        .clamp(0, _session.questionIds.length - 1);
    _baseElapsedSeconds = _session.elapsedSeconds;
    _sessionWatch = Stopwatch()..start();
    _questionWatch = Stopwatch()..start();
    _loadPosition();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_isPaused) return;
      if (_session.mode == StudyMode.test &&
          !_session.isComplete &&
          _remainingSeconds == 0) {
        unawaited(_expireSession());
        return;
      }
      setState(() {});
    });
  }

  void _loadPosition() {
    _session = _controller.session(widget.sessionId);
    _selectedAnswer = _controller.selectedAnswer(widget.sessionId, _position);
    _marked = _controller.isMarked(_session.questionIds[_position]);
    _stricken.clear();
    _questionWatch = Stopwatch()..start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    _sessionWatch.stop();
    _questionWatch.stop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_session.isComplete &&
        (state == AppLifecycleState.inactive ||
            state == AppLifecycleState.paused ||
            state == AppLifecycleState.detached)) {
      _controller.updateSessionElapsed(widget.sessionId, _elapsedSeconds);
    }
  }

  Future<void> _openLabValues() async {
    _toolOpen = true;
    await showLabReferenceSheet(context);
    _toolOpen = false;
    if (_finishingForTime) await _showTimeUpAndExit();
  }

  Future<void> _openCalculator() async {
    _toolOpen = true;
    await showExamCalculator(context);
    _toolOpen = false;
    if (_finishingForTime) await _showTimeUpAndExit();
  }

  Future<void> _pauseExam() async {
    if (_session.mode != StudyMode.test ||
        _session.isComplete ||
        _finishingForTime ||
        _isPaused) {
      return;
    }
    _sessionWatch.stop();
    _questionWatch.stop();
    _controller.updateSessionElapsed(widget.sessionId, _elapsedSeconds);
    setState(() => _isPaused = true);
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => PopScope(
        canPop: false,
        child: AlertDialog(
          icon: const Icon(Icons.pause_circle_filled_rounded, size: 42),
          title: const Text('Block paused'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${_duration(Duration(seconds: _remainingSeconds))} remaining',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 10),
              const Text(
                'The block countdown and question timer are frozen. Resume when you are ready.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
          actionsAlignment: MainAxisAlignment.center,
          actions: [
            FilledButton.icon(
              onPressed: () => Navigator.pop(dialogContext),
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Resume block'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || _session.isComplete || _finishingForTime) return;
    _sessionWatch.start();
    _questionWatch.start();
    setState(() => _isPaused = false);
  }

  void _handleCompactTool(_ExamToolAction action) {
    switch (action) {
      case _ExamToolAction.labs:
        unawaited(_openLabValues());
        break;
      case _ExamToolAction.calculator:
        unawaited(_openCalculator());
        break;
      case _ExamToolAction.smallerText:
        setState(() => _textScaleDelta = (_textScaleDelta - .1).clamp(-.2, .4));
        break;
      case _ExamToolAction.largerText:
        setState(() => _textScaleDelta = (_textScaleDelta + .1).clamp(-.2, .4));
        break;
    }
  }

  Future<void> _expireSession() async {
    if (_finishingForTime || _session.isComplete) return;
    _finishingForTime = true;
    _sessionWatch.stop();
    _controller.finishSession(widget.sessionId, _elapsedSeconds);
    if (!mounted) return;
    setState(() => _session = _controller.session(widget.sessionId));
    if (!_toolOpen) await _showTimeUpAndExit();
  }

  Future<void> _showTimeUpAndExit() async {
    if (!mounted || _timeoutDialogShown) return;
    _timeoutDialogShown = true;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.timer_off_outlined),
        title: const Text('Time is up'),
        content: const Text(
          'The block has ended. Unanswered questions were recorded as omitted.',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('View results'),
          ),
        ],
      ),
    );
    if (mounted) _popSession(true);
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider);
    final classic = _controller.userDatabase.readSetting('question_layout') == 'classic';
    final scheme = Theme.of(context).colorScheme;
    final compact = MediaQuery.sizeOf(context).width < 650;
    final question = _question;
    final stemMedia = _stemMediaFor(question);
    final shortcuts = <ShortcutActivator, Intent>{
      const SingleActivator(LogicalKeyboardKey.arrowLeft):
          const _PreviousIntent(),
      const SingleActivator(LogicalKeyboardKey.arrowRight): const _NextIntent(),
      const SingleActivator(LogicalKeyboardKey.enter): const _PrimaryIntent(),
      const SingleActivator(LogicalKeyboardKey.keyM): const _MarkIntent(),
      for (var index = 0; index < question.answers.length && index < 9; index++)
        SingleActivator(LogicalKeyboardKey(0x00000031 + index)):
            _SelectIntent(question.answers[index].answerId),
    };
    return PopScope<Object?>(
      canPop: _exitAllowed,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_exitAllowed) unawaited(_confirmExit());
      },
      child: Shortcuts(
      shortcuts: shortcuts,
      child: Actions(
        actions: {
          _PreviousIntent: CallbackAction<_PreviousIntent>(onInvoke: (_) {
            _go(_position - 1);
            return null;
          }),
          _NextIntent: CallbackAction<_NextIntent>(onInvoke: (_) {
            _go(_position + 1);
            return null;
          }),
          _PrimaryIntent: CallbackAction<_PrimaryIntent>(onInvoke: (_) {
            _primaryAction();
            return null;
          }),
          _MarkIntent: CallbackAction<_MarkIntent>(onInvoke: (_) {
            _toggleMark();
            return null;
          }),
          _SelectIntent: CallbackAction<_SelectIntent>(onInvoke: (intent) {
            if (!_submitted) setState(() => _selectedAnswer = intent.answerId);
            return null;
          }),
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
            appBar: AppBar(
              backgroundColor: classic
                  ? const Color(0xFF203A5D)
                  : scheme.surfaceContainerLow.withValues(alpha: .96),
              foregroundColor: classic
                  ? Colors.white : scheme.onSurface,
              iconTheme:
                  IconThemeData(color: classic
                      ? Colors.white : scheme.onSurface),
              titleSpacing: compact ? 0 : null,
              leading: IconButton(
                tooltip: 'Exit session',
                onPressed: _confirmExit,
                icon: const Icon(Icons.close_rounded),
              ),
              title: compact
                  ? Text(
                      'Q ${_position + 1}/${_session.questionIds.length}',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${_session.mode.name.toUpperCase()} MODE'),
                        Text(
                          'Question ${_position + 1} of ${_session.questionIds.length}',
                          style: TextStyle(
                            fontSize: 12,
                            color: classic
                                ? Colors.white.withValues(alpha: .78)
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
              actions: [
                _SessionTimerBadge(
                  label: _duration(
                    _session.mode == StudyMode.test
                        ? Duration(seconds: _remainingSeconds)
                        : Duration(seconds: _elapsedSeconds),
                  ),
                  countdown: _session.mode == StudyMode.test,
                  warning: _timerWarning,
                  paused: _isPaused,
                  foregroundColor: classic ? Colors.white : scheme.onSurface,
                ),
                if (_session.mode == StudyMode.test && !_session.isComplete)
                  IconButton(
                    tooltip: 'Pause block',
                    onPressed: _pauseExam,
                    icon: const Icon(Icons.pause_circle_outline_rounded),
                  ),
                if (compact)
                  PopupMenuButton<_ExamToolAction>(
                    tooltip: 'Exam tools',
                    icon: const Icon(Icons.build_circle_outlined),
                    onSelected: _handleCompactTool,
                    itemBuilder: (context) => const [
                      PopupMenuItem(
                        value: _ExamToolAction.labs,
                        child: ListTile(
                          leading: Icon(Icons.science_outlined),
                          title: Text('Lab values'),
                        ),
                      ),
                      PopupMenuItem(
                        value: _ExamToolAction.calculator,
                        child: ListTile(
                          leading: Icon(Icons.calculate_outlined),
                          title: Text('Calculator'),
                        ),
                      ),
                      PopupMenuDivider(),
                      PopupMenuItem(
                        value: _ExamToolAction.smallerText,
                        child: ListTile(
                          leading: Icon(Icons.text_decrease_rounded),
                          title: Text('Smaller text'),
                        ),
                      ),
                      PopupMenuItem(
                        value: _ExamToolAction.largerText,
                        child: ListTile(
                          leading: Icon(Icons.text_increase_rounded),
                          title: Text('Larger text'),
                        ),
                      ),
                    ],
                  )
                else ...[
                  IconButton(
                    tooltip: 'Laboratory reference values',
                    onPressed: _openLabValues,
                    icon: const Icon(Icons.science_outlined),
                  ),
                  IconButton(
                    tooltip: 'Calculator',
                    onPressed: _openCalculator,
                    icon: const Icon(Icons.calculate_outlined),
                  ),
                ],
                if (!compact) ...[
                  IconButton(
                    tooltip: 'Decrease text size',
                    onPressed: _textScaleDelta <= -.2
                        ? null
                        : () => setState(() => _textScaleDelta -= .1),
                    icon: const Icon(Icons.text_decrease_rounded),
                  ),
                  IconButton(
                    tooltip: 'Increase text size',
                    onPressed: _textScaleDelta >= .4
                        ? null
                        : () => setState(() => _textScaleDelta += .1),
                    icon: const Icon(Icons.text_increase_rounded),
                  ),
                  IconButton(
                    tooltip: _marked ? 'Remove mark' : 'Mark question (M)',
                    onPressed: _toggleMark,
                    icon: Icon(_marked
                        ? Icons.bookmark_rounded
                        : Icons.bookmark_outline_rounded),
                  ),
                ],
                IconButton(
                  tooltip: 'Question navigator',
                  onPressed: _showNavigator,
                  icon: const Icon(Icons.grid_view_rounded),
                ),
                const SizedBox(width: 6),
              ],
            ),
            backgroundColor: classic ? const Color(0xFFF4F7FA) : scheme.surface,
            body: Column(
              children: [
                LinearProgressIndicator(
                    value: (_position + 1) / _session.questionIds.length),
                Expanded(
                  child: SelectionArea(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(18, 18, 18, 120),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 980),
                          child: MediaQuery(
                            data: MediaQuery.of(context).copyWith(
                              textScaler: TextScaler.linear(
                                (appState.textScale + _textScaleDelta)
                                    .clamp(.8, 1.6),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Container(
                                  padding: EdgeInsets.all(classic ? 0 : 14),
                                  decoration: classic ? null : BoxDecoration(
                                    gradient: LinearGradient(colors: [
                                      scheme.primary.withValues(alpha: .11),
                                      scheme.tertiary.withValues(alpha: .07),
                                    ]),
                                    borderRadius: BorderRadius.circular(22),
                                    border: Border.all(
                                      color: scheme.outlineVariant.withValues(alpha: .42),
                                    ),
                                  ),
                                  child: Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                    Chip(label: Text('ID ${_controller.displayQuestionId(question.id)}')),
                                    Chip(
                                        label: Text(
                                            _session.mode == StudyMode.tutor
                                                ? 'Tutor'
                                                : 'Assessment')),
                                    Chip(
                                      avatar: const Icon(Icons.timer_outlined,
                                          size: 17),
                                      label: Text(
                                          _duration(_questionWatch.elapsed)),
                                    ),
                                    ActionChip(
                                      tooltip: 'Switch question layout without leaving this block',
                                      avatar: Icon(classic
                                          ? Icons.article_outlined
                                          : Icons.auto_awesome_outlined, size: 17),
                                      label: Text(classic ? 'Classic NBME' : 'Neo Study'),
                                      onPressed: () => setState(() =>
                                          _controller.setQuestionLayout(classic
                                              ? 'modern' : 'classic')),
                                    ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Card(
                                  elevation: classic ? 0 : 2,
                                  shadowColor: scheme.primary.withValues(alpha: .14),
                                  color: classic ? Colors.white : scheme.surfaceContainerLowest,
                                  shape: classic ? RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(4),
                                    side: const BorderSide(color: Color(0xFFC8D3DF)),
                                  ) : RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(26),
                                    side: BorderSide(
                                      color: scheme.primary.withValues(alpha: .18),
                                    ),
                                  ),
                                  child: Padding(
                                    padding: EdgeInsets.all(classic ? 18 : 26),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        if (!classic) ...[
                                          Text('QUESTION STEM', style: TextStyle(
                                            color: scheme.primary,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 1.2,
                                            fontSize: 11,
                                          )),
                                          const SizedBox(height: 12),
                                        ],
                                        SafeQuestionHtml(
                                          html: question.stemHtml,
                                          onLocalLink: _openLocalReference,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                if (stemMedia.isNotEmpty) ...[
                                  const SizedBox(height: 14),
                                  QuestionMediaGallery(paths: stemMedia),
                                ],
                                const SizedBox(height: 18),
                                for (var index = 0;
                                    index < question.answers.length;
                                    index++) ...[
                                  _AnswerTile(
                                    classic: classic,
                                    index: index,
                                    answer: question.answers[index],
                                    selected: _selectedAnswer ==
                                        question.answers[index].answerId,
                                    stricken: _stricken.contains(
                                        question.answers[index].answerId),
                                    submitted: _submitted,
                                    showFeedback: _showFeedback,
                                    correctAnswerId: question.correctAnswerId,
                                    mediaPaths: _answerMediaFor(question.answers[index]),
                                    onLocalLink: _openLocalReference,
                                    onSelect: () {
                                      if (!_submitted) {
                                        setState(() => _selectedAnswer =
                                            question.answers[index].answerId);
                                      }
                                    },
                                    onStrike: () {
                                      if (_submitted) return;
                                      setState(() {
                                        final id =
                                            question.answers[index].answerId;
                                        _stricken.contains(id)
                                            ? _stricken.remove(id)
                                            : _stricken.add(id);
                                      });
                                    },
                                  ),
                                  const SizedBox(height: 10),
                                ],
                                if (_showFeedback) ...[
                                  const SizedBox(height: 12),
                                  _ExplanationCard(
                                    question: question,
                                    mediaPaths: _explanationMediaFor(question),
                                    onLocalLink: _openLocalReference,
                                    classic: classic,
                                    tinted: _controller.userDatabase.readSetting(
                                        'explanation_style') == 'tinted',
                                    onToggle: () {
                                      final tinted = _controller.userDatabase
                                          .readSetting('explanation_style') == 'tinted';
                                      _controller.setExplanationStyle(
                                          tinted ? 'clear' : 'tinted');
                                    },
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            bottomNavigationBar: _StudyBar(
              position: _position,
              total: _session.questionIds.length,
              submitted: _submitted,
              selected: _selectedAnswer != null,
              isComplete: _session.isComplete,
              marked: _marked,
              onPrevious: _position == 0 ? null : () => _go(_position - 1),
              onNote: _editNote,
              onMark: _toggleMark,
              onPrimary: _primaryAction,
              primaryLabel: _primaryLabel(),
            ),
          ),
        ),
      ),
      ),
    );
  }

  String _primaryLabel() {
    if (_session.isComplete) {
      return _position == _session.questionIds.length - 1
          ? 'Close review'
          : 'Next';
    }
    if (!_submitted) {
      return 'Submit answer';
    }
    if (_position == _session.questionIds.length - 1) {
      return 'Finish session';
    }
    return 'Next question';
  }

  void _primaryAction() {
    if (_session.isComplete) {
      if (_position == _session.questionIds.length - 1) {
        _popSession();
      } else {
        _go(_position + 1);
      }
      return;
    }
    if (!_submitted) {
      if (_selectedAnswer == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Select an answer first.')),
        );
        return;
      }
      _questionWatch.stop();
      _controller.submitAnswer(
        sessionId: widget.sessionId,
        position: _position,
        question: _question,
        answerId: _selectedAnswer!,
        timeSpentSeconds: _questionWatch.elapsed.inSeconds,
      );
      setState(() => _session = _controller.session(widget.sessionId));
      if (_session.mode == StudyMode.test &&
          _position < _session.questionIds.length - 1) {
        _go(_position + 1);
      }
      return;
    }
    if (_position == _session.questionIds.length - 1) {
      _finish();
    } else {
      _go(_position + 1);
    }
  }

  void _go(int position) {
    if (position < 0 || position >= _session.questionIds.length) return;
    _controller.setSessionPosition(widget.sessionId, position);
    setState(() {
      _position = position;
      _loadPosition();
    });
  }

  void _toggleMark() {
    setState(() => _marked = _controller.toggleMarked(_question.id));
  }

  Future<void> _finish() async {
    final unsubmitted =
        _session.questionIds.length - _session.submittedResults.length;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Finish this session?'),
        content: Text(
          unsubmitted == 0
              ? 'Your score and full explanations will be available immediately.'
              : '$unsubmitted unanswered item${unsubmitted == 1 ? '' : 's'} will be recorded as omitted.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep studying')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Finish')),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    _sessionWatch.stop();
    _controller.finishSession(
        widget.sessionId, _elapsedSeconds);
    setState(() => _session = _controller.session(widget.sessionId));
    if (mounted) _popSession(true);
  }

  Future<void> _editNote() async {
    final text = TextEditingController(text: _controller.noteFor(_question.id));
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Note · Question ${_controller.displayQuestionId(_question.id)}'),
        content: SizedBox(
          width: 520,
          child: TextField(
            controller: text,
            autofocus: true,
            minLines: 5,
            maxLines: 12,
            decoration:
                const InputDecoration(hintText: 'Write a private study note…'),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, text.text),
              child: const Text('Save note')),
        ],
      ),
    );
    text.dispose();
    if (result != null) _controller.saveNote(_question.id, result);
  }

  Future<void> _showNavigator() async {
    final unanswered = [
      for (var index = 0; index < _session.questionIds.length; index++)
        if (!_session.submittedResults.containsKey(_session.questionIds[index]))
          index,
    ];
    final selected = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .68,
          child: Column(
            children: [
              Text('Question navigator',
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 5),
              Text('${_session.questionIds.length - unanswered.length} answered · '
                '${unanswered.length} unanswered',
                style: Theme.of(context).textTheme.bodySmall),
              if (unanswered.isNotEmpty)
                TextButton.icon(
                  onPressed: () => Navigator.pop(context, unanswered.first),
                  icon: const Icon(Icons.skip_next_rounded),
                  label: const Text('Jump to first unanswered'),
                ),
              const SizedBox(height: 10),
              Expanded(
                child: GridView.builder(
                  padding: const EdgeInsets.all(18),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 72,
                    mainAxisSpacing: 9,
                    crossAxisSpacing: 9,
                  ),
                  itemCount: _session.questionIds.length,
                  itemBuilder: (context, index) {
                    final id = _session.questionIds[index];
                    final answered = _session.submittedResults.containsKey(id);
                    final marked = _controller.isMarked(id);
                    return Semantics(
                      label: 'Question ${index + 1}, ${answered ? 'answered' : 'unanswered'}'
                        '${marked ? ', marked' : ''}${index == _position ? ', current' : ''}',
                      child: FilledButton.tonal(
                      style: FilledButton.styleFrom(
                        backgroundColor: index == _position
                            ? Theme.of(context).colorScheme.primaryContainer
                            : answered
                                ? Theme.of(context)
                                    .colorScheme
                                    .secondaryContainer
                                : null,
                        padding: EdgeInsets.zero,
                      ),
                      onPressed: () => Navigator.pop(context, index),
                      child: ExcludeSemantics(child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('${index + 1}'),
                          if (marked) const Icon(Icons.bookmark_rounded, size: 12),
                        ],
                      )),
                    ));
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (selected != null) _go(selected);
  }

  Future<void> _confirmExit() async {
    if (_exitPromptOpen || _exitAllowed) return;
    if (_session.isComplete) {
      _popSession();
      return;
    }
    _exitPromptOpen = true;
    final exit = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Leave this session?'),
        content: const Text(
            'Saved answers remain local. You can resume this session later.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Stay')),
          FilledButton.tonal(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Leave')),
        ],
      ),
    );
    _exitPromptOpen = false;
    if (exit == true && mounted) {
      _sessionWatch.stop();
      _controller.updateSessionElapsed(widget.sessionId, _elapsedSeconds);
      _popSession();
    }
  }

  void _popSession([bool? result]) {
    if (_exitAllowed) return;
    setState(() => _exitAllowed = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop(result);
      }
    });
  }

  static final RegExp _mediaReferencePattern = RegExp(
    r'''(?:src|href)\s*=\s*["']([^"']+\.(?:png|jpe?g|gif|mp4|mp3))(?:\?[^"']*)?["']''',
    caseSensitive: false,
  );

  Iterable<String> _referencesIn(String html) =>
      _mediaReferencePattern.allMatches(html).map((match) => match.group(1)!);

  List<String> _resolvedMedia(Iterable<String> names) {
    final seen = <String>{};
    final paths = <String>[];
    for (final name in names) {
      final path = _controller.resolveMedia(name, questionId: _question.id);
      if (path != null && seen.add(path)) paths.add(path);
    }
    return paths;
  }

  List<String> _stemMediaFor(Question question) => _resolvedMedia({
        if (question.mediaName != null) question.mediaName!,
        ..._referencesIn(question.stemHtml),
      });

  List<String> _explanationMediaFor(Question question) => _resolvedMedia({
        ...question.otherMediaNames,
        ..._referencesIn(question.explanationHtml),
      });

  List<String> _answerMediaFor(AnswerChoice answer) =>
      _resolvedMedia(_referencesIn(answer.html));

  Future<void> _openLocalReference(String? reference) async {
    if (reference == null || reference.trim().isEmpty) return;
    final cleanReference = reference.trim().split('#').first.split('?').first;
    final resolved = _controller.resolveMedia(cleanReference,
        questionId: _question.id);
    if (resolved == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('This legacy reference is not included in the offline content package.'),
        ),
      );
      return;
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Exhibit'),
            leading: IconButton(
              icon: const Icon(Icons.close_rounded),
              onPressed: () => Navigator.pop(context),
            ),
          ),
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: LocalQuestionMedia(path: resolved, interactive: true),
            ),
          ),
        ),
      ),
    );
  }

  static String _duration(Duration value) {
    final minutes = value.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
    final hours = value.inHours;
    return hours > 0
        ? '${hours.toString().padLeft(2, '0')}:$minutes:$seconds'
        : '$minutes:$seconds';
  }
}

class _SessionTimerBadge extends StatelessWidget {
  const _SessionTimerBadge({
    required this.label,
    required this.countdown,
    required this.warning,
    required this.paused,
    required this.foregroundColor,
  });

  final String label;
  final bool countdown;
  final bool warning;
  final bool paused;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    final foreground = foregroundColor;
    return Semantics(
      label: paused
          ? 'Paused with $label remaining'
          : countdown
              ? 'Time remaining $label'
              : 'Elapsed time $label',
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 10, horizontal: 3),
        padding: const EdgeInsets.symmetric(horizontal: 9),
        decoration: BoxDecoration(
          color: warning
              ? Theme.of(context).colorScheme.error
              : foreground.withValues(alpha: .14),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: foreground.withValues(alpha: .18)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              paused
                  ? Icons.pause_rounded
                  : countdown
                      ? Icons.timer_outlined
                      : Icons.schedule_rounded,
              size: 16,
              color: foreground,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: foreground,
                fontWeight: FontWeight.w800,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AnswerTile extends StatelessWidget {
  const _AnswerTile({
    required this.classic,
    required this.index,
    required this.answer,
    required this.selected,
    required this.stricken,
    required this.submitted,
    required this.showFeedback,
    required this.correctAnswerId,
    required this.mediaPaths,
    required this.onLocalLink,
    required this.onSelect,
    required this.onStrike,
  });
  final bool classic;
  final int index;
  final AnswerChoice answer;
  final bool selected;
  final bool stricken;
  final bool submitted;
  final bool showFeedback;
  final int correctAnswerId;
  final List<String> mediaPaths;
  final Future<void> Function(String? reference) onLocalLink;
  final VoidCallback onSelect;
  final VoidCallback onStrike;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final correct = answer.answerId == correctAnswerId;
    Color? color;
    if (showFeedback && correct) color = const Color(0xFF059669);
    if (showFeedback && selected && !correct) color = scheme.error;
    if (!showFeedback && selected) color = scheme.primary;
    return Material(
      color: color?.withValues(alpha: .08) ??
          (classic ? Colors.white : scheme.surfaceContainerLow),
      elevation: classic ? 0 : (selected ? 3 : 1),
      shadowColor: (color ?? scheme.primary).withValues(alpha: .16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(classic ? 4 : 22),
        side: BorderSide(
            color: color ?? (classic
                ? const Color(0xFFB8C8D8) : scheme.outlineVariant),
            width: color == null ? 1 : 1.6),
      ),
      child: InkWell(
        onTap: onSelect,
        onLongPress: onStrike,
        borderRadius: BorderRadius.circular(classic ? 4 : 22),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(classic ? 17 : 12),
                  gradient: selected
                      ? LinearGradient(colors: [
                          color ?? scheme.primary,
                          scheme.tertiary,
                        ])
                      : null,
                  color: selected ? null : scheme.surfaceContainerHighest,
                ),
                child: Text(
                  String.fromCharCode(65 + index),
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: selected ? scheme.onPrimary : scheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Opacity(
                  opacity: stricken ? .48 : 1,
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SafeQuestionHtml(
                            html: answer.html,
                            onLocalLink: onLocalLink,
                          ),
                          if (mediaPaths.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            QuestionMediaGallery(
                              paths: mediaPaths,
                              compact: true,
                            ),
                          ],
                        ],
                      ),
                      if (stricken)
                        Container(height: 1.5, color: scheme.onSurface),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Strike through choice',
                onPressed: submitted ? null : onStrike,
                icon: Icon(stricken
                    ? Icons.format_strikethrough_rounded
                    : Icons.strikethrough_s_rounded),
              ),
              if (showFeedback && correct)
                const Padding(
                  padding: EdgeInsets.only(right: 8),
                  child: Icon(Icons.check_circle_rounded,
                      color: Color(0xFF059669)),
                )
              else if (showFeedback && selected)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Icon(Icons.cancel_rounded, color: scheme.error),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExplanationCard extends StatelessWidget {
  const _ExplanationCard({
    required this.question,
    required this.mediaPaths,
    required this.onLocalLink,
    required this.classic,
    required this.tinted,
    required this.onToggle,
  });
  final Question question;
  final List<String> mediaPaths;
  final Future<void> Function(String? reference) onLocalLink;
  final bool classic;
  final bool tinted;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: tinted
          ? scheme.secondaryContainer.withValues(alpha: .28)
          : classic && Theme.of(context).brightness == Brightness.light
              ? Colors.white
              : scheme.surfaceContainerLowest,
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.lightbulb_rounded,
                    color: scheme.primary),
                const SizedBox(width: 10),
                Expanded(child: Text('Explanation',
                    style: Theme.of(context).textTheme.titleLarge)),
                TextButton.icon(
                  onPressed: onToggle,
                  icon: Icon(tinted
                      ? Icons.format_color_reset_outlined
                      : Icons.palette_outlined),
                  label: Text(tinted ? 'Clear' : 'Tinted'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SafeQuestionHtml(
              html: question.explanationHtml,
              onLocalLink: onLocalLink,
            ),
            if (mediaPaths.isNotEmpty) ...[
              const SizedBox(height: 12),
              QuestionMediaGallery(paths: mediaPaths),
            ],
          ],
        ),
      ),
    );
  }
}

class SafeQuestionHtml extends StatelessWidget {
  const SafeQuestionHtml({required this.html, this.onLocalLink, super.key});
  final String html;
  final Future<void> Function(String? reference)? onLocalLink;

  @override
  Widget build(BuildContext context) {
    var safe = html;
    safe = safe.replaceAll(
      RegExp(r'<\s*(script|iframe|object|embed)[^>]*>.*?<\s*/\s*\1\s*>',
          caseSensitive: false, dotAll: true),
      '',
    );
    safe = safe.replaceAll(
      RegExp(r'''\s+on[a-z]+\s*=\s*(["']).*?\1''',
          caseSensitive: false, dotAll: true),
      '',
    );
    safe = safe.replaceAll(RegExp(r'<img\b[^>]*>', caseSensitive: false), '');
    return Html(
      data: safe,
      onLinkTap: onLocalLink == null
          ? null
          : (url, attributes, element) => onLocalLink!(url),
    );
  }
}

class QuestionMediaGallery extends StatelessWidget {
  const QuestionMediaGallery({
    required this.paths,
    this.compact = false,
    super.key,
  });
  final List<String> paths;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final path in paths) ...[
          LocalQuestionMedia(path: path, compact: compact),
          const SizedBox(height: 12),
        ],
      ],
    );
  }
}

class LocalQuestionMedia extends StatefulWidget {
  const LocalQuestionMedia({
    required this.path,
    this.compact = false,
    this.interactive = false,
    super.key,
  });
  final String path;
  final bool compact;
  final bool interactive;

  @override
  State<LocalQuestionMedia> createState() => _LocalMediaState();
}

class _LocalMediaState extends State<LocalQuestionMedia> {
  VideoPlayerController? _video;

  bool get _isImage => {'.jpg', '.jpeg', '.png', '.gif'}
      .contains(p.extension(widget.path).toLowerCase());

  @override
  void initState() {
    super.initState();
    if (!_isImage) {
      _video = VideoPlayerController.file(File(widget.path))
        ..initialize().then((_) {
          if (mounted) setState(() {});
        });
    }
  }

  @override
  void dispose() {
    _video?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isImage) {
      final image = Image.file(
        File(widget.path),
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => const QuestionMediaError(),
      );
      if (widget.interactive) {
        return InteractiveViewer(
          minScale: .6,
          maxScale: 5,
          child: Center(child: image),
        );
      }
      return ClipRRect(
        borderRadius: BorderRadius.circular(widget.compact ? 10 : 16),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: widget.compact ? 230 : 520),
          child: image,
        ),
      );
    }
    final controller = _video;
    if (controller == null || !controller.value.isInitialized) {
      return const Card(
          child: Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator())));
    }
    final audioOnly = p.extension(widget.path).toLowerCase() == '.mp3';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            if (!audioOnly)
              AspectRatio(
                  aspectRatio: controller.value.aspectRatio,
                  child: VideoPlayer(controller))
            else
              const Padding(
                padding: EdgeInsets.all(18),
                child: Icon(Icons.graphic_eq_rounded, size: 54),
              ),
            VideoProgressIndicator(controller,
                allowScrubbing: true,
                padding: const EdgeInsets.symmetric(vertical: 10)),
            FilledButton.tonalIcon(
              onPressed: () {
                controller.value.isPlaying
                    ? controller.pause()
                    : controller.play();
                setState(() {});
              },
              icon: Icon(controller.value.isPlaying
                  ? Icons.pause_rounded
                  : Icons.play_arrow_rounded),
              label: Text(controller.value.isPlaying ? 'Pause' : 'Play media'),
            ),
          ],
        ),
      ),
    );
  }
}

class QuestionMediaError extends StatelessWidget {
  const QuestionMediaError({super.key});
  @override
  Widget build(BuildContext context) {
    return const Card(
        child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('This local media file could not be displayed.')));
  }
}

class _StudyBar extends StatelessWidget {
  const _StudyBar({
    required this.position,
    required this.total,
    required this.submitted,
    required this.selected,
    required this.isComplete,
    required this.marked,
    required this.onPrevious,
    required this.onNote,
    required this.onMark,
    required this.onPrimary,
    required this.primaryLabel,
  });
  final int position;
  final int total;
  final bool submitted;
  final bool selected;
  final bool isComplete;
  final bool marked;
  final VoidCallback? onPrevious;
  final VoidCallback onNote;
  final VoidCallback onMark;
  final VoidCallback onPrimary;
  final String primaryLabel;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 560;
        return Material(
          elevation: 8,
          color: Theme.of(context).colorScheme.surfaceContainerLowest,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
              child: Row(
                children: [
                  if (compact)
                    IconButton.outlined(
                      tooltip: 'Previous',
                      onPressed: onPrevious,
                      icon: const Icon(Icons.arrow_back_rounded),
                    )
                  else
                    OutlinedButton.icon(
                      onPressed: onPrevious,
                      icon: const Icon(Icons.arrow_back_rounded),
                      label: const Text('Previous'),
                    ),
                  const SizedBox(width: 7),
                  IconButton.filledTonal(
                    tooltip: 'Add note',
                    onPressed: onNote,
                    icon: const Icon(Icons.note_add_outlined),
                  ),
                  const SizedBox(width: 7),
                  IconButton.filledTonal(
                    tooltip: marked ? 'Remove mark' : 'Mark question',
                    onPressed: onMark,
                    icon: Icon(marked
                        ? Icons.bookmark_rounded
                        : Icons.bookmark_outline_rounded),
                  ),
                  const Spacer(),
                  if (!compact) ...[
                    Text('${position + 1} / $total',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(width: 12),
                  ],
                  FilledButton.icon(
                    onPressed: !isComplete && !submitted && !selected
                        ? null
                        : onPrimary,
                    icon: Icon(submitted || isComplete
                        ? Icons.arrow_forward_rounded
                        : Icons.check_rounded),
                    label: Text(compact && primaryLabel.length > 10
                        ? 'Continue'
                        : primaryLabel),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

enum _ExamToolAction { labs, calculator, smallerText, largerText }

class _PreviousIntent extends Intent {
  const _PreviousIntent();
}

class _NextIntent extends Intent {
  const _NextIntent();
}

class _PrimaryIntent extends Intent {
  const _PrimaryIntent();
}

class _MarkIntent extends Intent {
  const _MarkIntent();
}

class _SelectIntent extends Intent {
  const _SelectIntent(this.answerId);
  final int answerId;
}
