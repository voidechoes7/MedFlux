import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/presentation/qynx_appearance.dart';
import 'package:qynx_qbank/src/presentation/qynx_design.dart';
import 'package:qynx_qbank/src/presentation/study_tools.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:video_player/video_player.dart';

/// Displays only the current server-authorized question. No persistent
/// question cache, local SQLite import, or R2 object URL is used.
class StudyPage extends StatefulWidget {
  const StudyPage({required this.blockId, this.initialPosition, super.key});
  final String blockId;
  final int? initialPosition;

  @override
  State<StudyPage> createState() => _StudyPageState();
}

class _StudyPageState extends State<StudyPage> with WidgetsBindingObserver {
  late final QynxApi _api = QynxApi(Supabase.instance.client);
  Map<String, dynamic>? _block;
  Map<String, dynamic>? _question;
  Map<String, dynamic>? _feedback;
  final _attempts = <int, int>{};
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
  Timer? _ticker;
  int _elapsedSeconds = 0;
  final ValueNotifier<int> _clock = ValueNotifier(0);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _foreground && _block != null) {
        _clock.value = ++_elapsedSeconds;
      }
    });
    _loadBlock();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _foreground = false;
      _epoch++;
      if (mounted) {
        setState(() { _question = null; _feedback = null; });
      }
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
    } else if (state == AppLifecycleState.resumed && _block != null &&
        _question == null) {
      _foreground = true;
      if (!_busy) {
        _loadQuestion(_position);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    _clock.dispose();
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
      final started = DateTime.tryParse('${block['createdAt'] ?? ''}');
      setState(() {
        _block = block;
        _position = (widget.initialPosition ?? block['currentPosition'] as int? ?? 0).clamp(
          0, ((block['size'] as int? ?? 1) - 1).clamp(0, 39)).toInt();
        _elapsedSeconds = started == null ? 0 :
          DateTime.now().difference(started).inSeconds.clamp(0, 864000).toInt();
        _clock.value = _elapsedSeconds;
      });
      await _loadQuestion(_position);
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
    if (_busy && _block == null) return;
    setState(() {
      _busy = true;
      _error = null;
      _question = null;
      _feedback = null;
      _selected = _attempts[position];
      _bookmarked = false;
      _note = '';
      _struck.clear();
      _position = position;
    });
    final requestEpoch = _epoch;
    try {
      final question = await _api.question(widget.blockId, position);
      if (!mounted || requestEpoch != _epoch || !_foreground) return;
      if (_block?['status'] != 'finished') {
        await _api.savePosition(widget.blockId, position);
      }
      if (!mounted || requestEpoch != _epoch || !_foreground) return;
      setState(() {
        _question = question;
        _bookmarked = question['bookmarked'] == true;
        _note = question['note'] as String? ?? '';
      });
      if ((_block?['mode'] == 'tutor' && _attempts.containsKey(position)) ||
          _block?['status'] == 'finished') {
        final solution = await _api.solution(widget.blockId, position);
        if (mounted && requestEpoch == _epoch && _foreground) {
          setState(() => _feedback = solution);
        }
      }
    } on QynxApiException catch (error) {
      if (mounted && _foreground) {
        setState(() => _error = error.message);
      }
    } catch (_) {
      if (mounted && _foreground) {
        setState(() => _error = 'Connection lost. Retry this item.');
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (_foreground && requestEpoch != _epoch && _question == null) {
          _loadQuestion(_position);
        }
      }
    }
  }

  Future<void> _submit() async {
    final selected = _selected;
    if (selected == null || _busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final answer = await _api.answer(widget.blockId, _position, selected);
      if (!mounted) return;
      setState(() {
        _attempts[_position] = selected;
        if (answer.containsKey('correctAnswerId')) _feedback = answer;
      });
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
  }

  Future<void> _finish() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      await _api.finish(widget.blockId);
      if (mounted) {
        setState(() => _block = { ...?_block, 'status': 'finished' });
        await _loadQuestion(_position);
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

  Widget _html(String value) => Html(
    data: value,
    extensions: [
      TagExtension(tagsToExtend: {'img'}, builder: (context) {
        final src = context.attributes['src'] ?? '';
        if (!src.startsWith('qynx-media:')) {
          return const SizedBox.shrink();
        }
        return _QuestionMedia(
          key: ValueKey('${widget.blockId}-$_position-$src'),
          api: _api, blockId: widget.blockId, position: _position,
          mediaId: src.substring('qynx-media:'.length),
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

  void _showNavigator(int size) {
    showModalBottomSheet<void>(context: context, isScrollControlled: true,
      builder: (sheet) => SafeArea(child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 28),
        child: Column(mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Questions', style: Theme.of(sheet).textTheme.headlineSmall),
          const SizedBox(height: 5),
          const Text('Filled circles have a recorded answer.'),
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
                  child: Text('${i + 1}'),
                )),
          ]),
        ]),
      )));
  }

  Widget _attachments(Map<String, dynamic> question) {
    final ids = (question['attachedMediaIds'] as List?) ?? const [];
    final entries = (question['media'] as List?) ?? const [];
    final inline = '${question['stemHtml'] ?? ''} '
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
              key: ValueKey('${widget.blockId}-$_position-${entry['id']}'),
              api: _api, blockId: widget.blockId, position: _position,
              mediaId: entry['id'] as String,
            ),
        ],
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final size = _block?['size'] as int? ?? 0;
    final choices = (_question?['choices'] as List?) ?? const [];
    final finished = _block?['status'] == 'finished';
    final scheme = Theme.of(context).colorScheme;
    final appearance = QynxAppearanceScope.of(context);
    final id = '${_question?['id'] ?? ''}';
    return Scaffold(
      appBar: AppBar(
        title: Text('Q ${_position + 1}/$size'),
        actions: [
          ValueListenableBuilder<int>(valueListenable: _clock,
            builder: (context, seconds, child) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Chip(label: Text(_clockText(seconds)),
                avatar: const Icon(Icons.timer_outlined, size: 18)))),
          IconButton(tooltip: 'Study tools',
            onPressed: () => showStudyTools(context),
            icon: const Icon(Icons.calculate_outlined)),
          IconButton(tooltip: _strikeMode ? 'Disable strikeout' : 'Strikeout choices',
            onPressed: () => setState(() => _strikeMode = !_strikeMode),
            icon: Icon(Icons.format_strikethrough_rounded,
              color: _strikeMode ? scheme.primary : null)),
          IconButton(tooltip: 'Day or night',
            onPressed: () => appearance.setMode(
              Theme.of(context).brightness == Brightness.dark
                ? ThemeMode.light : ThemeMode.dark),
            icon: Icon(Theme.of(context).brightness == Brightness.dark
              ? Icons.light_mode_outlined : Icons.dark_mode_outlined)),
          IconButton(tooltip: 'Question navigator',
            onPressed: size > 0 && !_busy ? () => _showNavigator(size) : null,
            icon: const Icon(Icons.grid_view_rounded)),
        ],
        bottom: PreferredSize(preferredSize: const Size.fromHeight(3),
          child: LinearProgressIndicator(value: size == 0 ? 0 :
            (_position + 1) / size, minHeight: 3))),
      bottomNavigationBar: SafeArea(top: false,
        child: Padding(padding: const EdgeInsets.fromLTRB(14, 7, 14, 9),
          child: Row(children: [
            IconButton.filledTonal(
              tooltip: 'Previous question',
              onPressed: _busy || _position == 0 ? null :
                () => _loadQuestion(_position - 1),
              icon: const Icon(Icons.arrow_back_rounded)),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              tooltip: 'Question note',
              onPressed: _question == null ? null : _editNote,
              icon: Icon(_note.isEmpty ? Icons.note_add_outlined
                : Icons.sticky_note_2_rounded)),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              tooltip: _bookmarked ? 'Remove marker' : 'Mark question',
              onPressed: _question == null ? null : _toggleBookmark,
              icon: Icon(_bookmarked ? Icons.bookmark_rounded
                : Icons.bookmark_border_rounded)),
            const Spacer(),
            if (!finished && _position + 1 == size)
              TextButton(onPressed: _busy ? null : _finish,
                child: const Text('Finish test')),
            FilledButton.icon(
              onPressed: _busy || _position + 1 >= size ? null :
                () => _loadQuestion(_position + 1),
              icon: const Icon(Icons.arrow_forward_rounded),
              label: const Text('Continue')),
          ]))),
      body: QynxBackdrop(child: SafeArea(child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          if (_busy) const LinearProgressIndicator(),
          if (_error != null) ...[
            Text(_error!, style: TextStyle(color: scheme.error)),
            TextButton(onPressed: () => _loadQuestion(_position),
              child: const Text('Retry question')),
          ],
          if (_question != null) ...[
            QynxPanel(child: Wrap(spacing: 9, runSpacing: 7,
              children: [
                Chip(label: Text(_question?['sourceId'] is int
                  ? 'ID ${_question!['sourceId']}'
                  : 'ID ${id.length >= 8
                    ? id.substring(0, 8).toUpperCase() : id}')),
                Chip(label: Text(_block?['mode'] == 'exam' ? 'Exam' : 'Tutor')),
                ValueListenableBuilder<int>(valueListenable: _clock,
                  builder: (context, seconds, child) => Chip(
                    avatar: const Icon(Icons.timer_outlined, size: 18),
                    label: Text(_clockText(seconds)))),
              ])),
            const SizedBox(height: 14),
            QynxPanel(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('QUESTION STEM', style: TextStyle(
                  color: scheme.primary, letterSpacing: 1.2)),
                const SizedBox(height: 14),
                MediaQuery(data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(appearance.textScale)),
                  child: _html('${_question!['stemHtml'] ?? ''}')),
                _attachments(_question!),
              ])),
            const SizedBox(height: 14),
            QynxPanel(child: Column(children: [
              for (var index = 0; index < choices.length; index++)
                if (choices[index] is Map && choices[index]['id'] is int)
                  Card(
                    color: _feedback != null &&
                        choices[index]['id'] == _feedback!['correctAnswerId']
                      ? (Theme.of(context).brightness == Brightness.dark
                          ? const Color(0xFF194B39) : const Color(0xFFD9F4E7))
                      : _feedback != null &&
                          _selected == choices[index]['id']
                        ? (Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xFF613337) : const Color(0xFFFFE1E1))
                        : _selected == choices[index]['id']
                          ? scheme.primaryContainer : scheme.surface,
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: scheme.primaryContainer,
                        child: Text(String.fromCharCode(65 + index),
                          style: TextStyle(color: scheme.onPrimaryContainer,
                            fontWeight: FontWeight.w700))),
                      trailing: IconButton(
                        tooltip: 'Strike out option ${String.fromCharCode(65 + index)}',
                        icon: Icon(_struck.contains(choices[index]['id'])
                          ? Icons.format_strikethrough_rounded
                          : Icons.horizontal_rule_rounded),
                        onPressed: () => setState(() {
                          final answerId = choices[index]['id'] as int;
                          _struck.contains(answerId) ? _struck.remove(answerId)
                            : _struck.add(answerId);
                          if (_struck.contains(answerId) && _selected == answerId &&
                              !_attempts.containsKey(_position)) {
                            _selected = null;
                          }
                        })),
                      onTap: _attempts.containsKey(_position) || finished
                          ? null : () => setState(() {
                            final answerId = choices[index]['id'] as int;
                            if (_strikeMode) {
                              _struck.contains(answerId) ? _struck.remove(answerId)
                                : _struck.add(answerId);
                            } else {
                              _struck.remove(answerId);
                              _selected = answerId;
                            }
                          }),
                      title: Opacity(opacity: _struck.contains(choices[index]['id'])
                        ? .55 : 1, child: MediaQuery(
                          data: MediaQuery.of(context).copyWith(
                            textScaler: TextScaler.linear(appearance.textScale)),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if ('${choices[index]['html'] ?? ''}'.trim().isEmpty)
                                const Text('Image or text unavailable'),
                              if (RegExp(r'<img\b', caseSensitive: false)
                                  .hasMatch('${choices[index]['html'] ?? ''}'))
                                Text('Image answer', style: TextStyle(
                                  color: scheme.onSurfaceVariant, fontSize: 12)),
                              _html('${choices[index]['html'] ?? ''}'),
                            ]))),
                    ),
                  ),
            ])),
            if (!_attempts.containsKey(_position) && !finished)
              Padding(padding: const EdgeInsets.only(top: 14),
                child: FilledButton(onPressed: _selected == null || _busy
                    ? null : _submit, child: const Text('Submit answer'))),
            if (_feedback != null) ...[
              const SizedBox(height: 15),
              Card(color: appearance.tintedExplanation
                ? scheme.tertiaryContainer.withValues(alpha: .45)
                : scheme.surface,
                child: Padding(padding: const EdgeInsets.all(20),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        const Icon(Icons.lightbulb_outline_rounded),
                        const SizedBox(width: 10),
                        Expanded(child: Text('Explanation',
                          style: Theme.of(context).textTheme.headlineSmall)),
                        TextButton(onPressed: () => appearance.setTint(
                          !appearance.tintedExplanation),
                          child: Text(appearance.tintedExplanation
                            ? 'Tinted' : 'Clear')),
                      ]),
                      const SizedBox(height: 12),
                      Text('Correct answer: ${_answerLetter(choices,
                        _feedback!['correctAnswerId'] as int?)}',
                        style: Theme.of(context).textTheme.titleMedium),
                      MediaQuery(data: MediaQuery.of(context).copyWith(
                        textScaler: TextScaler.linear(appearance.textScale)),
                        child: _html('${_feedback!['explanationHtml'] ?? ''}')),
                    ]))),
            ],
          ],
        ],
      ))),
    );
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
  bool _failed = false;

  @override
  void initState() {
    super.initState();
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

  void _changed() {
    if (mounted && _ready) setState(() {});
  }

  @override
  void dispose() {
    _player?.removeListener(_changed);
    _player?.pause();
    _player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
    required this.api, required this.blockId,
    required this.position, required this.mediaId, super.key,
  });
  final QynxApi api;
  final String blockId;
  final int position;
  final String mediaId;

  @override
  State<_QuestionMedia> createState() => _QuestionMediaState();
}

class _QuestionMediaState extends State<_QuestionMedia> {
  late Future<Uint8List> _bytes = _load();
  Uint8List? _held;

  Future<Uint8List> _load() => widget.api.media(
    widget.blockId, widget.position, widget.mediaId);

  @override
  void dispose() {
    if (_held != null) MemoryImage(_held!).evict();
    _held = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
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
      _held = snapshot.data;
      return Image.memory(snapshot.data!, fit: BoxFit.contain,
        errorBuilder: (context, error, stack) =>
          const Text('Unsupported media.'),
      );
    },
  );
}
