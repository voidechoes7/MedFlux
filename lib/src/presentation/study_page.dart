import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/presentation/qynx_design.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:video_player/video_player.dart';

/// Displays only the current server-authorized question. No persistent
/// question cache, local SQLite import, or R2 object URL is used.
class StudyPage extends StatefulWidget {
  const StudyPage({required this.blockId, super.key});
  final String blockId;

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
  bool _busy = false;
  bool _foreground = true;
  int _epoch = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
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
      setState(() => _block = block);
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
      _position = position;
    });
    final requestEpoch = _epoch;
    try {
      final question = await _api.question(widget.blockId, position);
      if (!mounted || requestEpoch != _epoch || !_foreground) return;
      setState(() => _question = question);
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
    return Scaffold(
      appBar: AppBar(title: Text(
        '${_block?['mode'] == 'exam' ? 'Exam' : 'Tutor'} · '
        'Question ${_position + 1}/$size')),
      body: QynxBackdrop(child: SafeArea(child: ListView(
        padding: const EdgeInsets.fromLTRB(17, 13, 17, 28),
        children: [
          if (_busy) const LinearProgressIndicator(),
          if (_error != null) ...[
            QynxPanel(child: Text(_error!,
              style: const TextStyle(color: Color(0xFF9A3F36)))),
            TextButton(onPressed: () => _loadQuestion(_position),
              child: const Text('Retry question')),
          ],
          if (_question != null) ...[
            QynxIntro(title: '${_question!['title'] ?? 'Question ${_position + 1}'}',
              subtitle: '${_block?['mode'] == 'exam' ? 'Exam' : 'Tutor'} mode · '
                '${_position + 1} of $size'),
            QynxPanel(child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _html('${_question!['stemHtml'] ?? ''}'),
                _attachments(_question!),
              ])),
            const SizedBox(height: 17),
            for (final choice in choices)
              if (choice is Map && choice['id'] is int)
                Padding(padding: const EdgeInsets.only(bottom: 10),
                  child: QynxPanel(padding: EdgeInsets.zero,
                    child: ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(25)),
                      selected: _selected == choice['id'],
                      selectedTileColor: const Color(0xFFCBE6F5),
                      leading: Icon(_selected == choice['id']
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                        color: qynxBlue),
                      onTap: _attempts.containsKey(_position) || finished
                        ? null : () => setState(
                            () => _selected = choice['id'] as int),
                      title: _html('${choice['html'] ?? ''}'),
                    ),
                  ),
                ),
            if (!_attempts.containsKey(_position) && !finished)
              FilledButton(onPressed: _selected == null || _busy
                  ? null : _submit, child: const Text('Submit answer')),
            if (_feedback != null) ...[
              const SizedBox(height: 15),
              QynxPanel(child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Answer & explanation',
                    style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 7),
                  Text('Correct answer: ${_feedback!['correctAnswerId']}',
                    style: const TextStyle(color: qynxBlue,
                      fontWeight: FontWeight.w700)),
                  _html('${_feedback!['explanationHtml'] ?? ''}'),
                ])),
            ],
            const SizedBox(height: 14),
            Row(children: [
              OutlinedButton(onPressed: _busy || _position == 0 ? null :
                () => _loadQuestion(_position - 1),
                child: const Text('Previous')),
              const Spacer(),
              OutlinedButton(onPressed: _busy || _position + 1 >= size ? null :
                () => _loadQuestion(_position + 1),
                child: const Text('Next')),
            ]),
            if (!finished)
              TextButton(onPressed: _busy ? null : _finish,
                child: const Text('Finish block')),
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
  late final Future<Uint8List> _bytes = widget.api.media(
    widget.blockId, widget.position, widget.mediaId);
  Uint8List? _held;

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
      if (snapshot.hasError) return const Text('Media unavailable.');
      if (!snapshot.hasData) return const LinearProgressIndicator();
      _held = snapshot.data;
      return Image.memory(snapshot.data!, fit: BoxFit.contain,
        errorBuilder: (context, error, stack) =>
          const Text('Unsupported media.'),
      );
    },
  );
}
