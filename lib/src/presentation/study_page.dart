import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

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

  @override
  Widget build(BuildContext context) {
    final size = _block?['size'] as int? ?? 0;
    final choices = (_question?['choices'] as List?) ?? const [];
    final finished = _block?['status'] == 'finished';
    return Scaffold(
      appBar: AppBar(title: Text(
        '${_block?['mode'] == 'exam' ? 'Exam' : 'Tutor'} · '
        'Question ${_position + 1}/$size')),
      body: SafeArea(child: ListView(padding: const EdgeInsets.all(16),
        children: [
          if (_busy) const LinearProgressIndicator(),
          if (_error != null) ...[
            Text(_error!, style: const TextStyle(color: Colors.orangeAccent)),
            TextButton(onPressed: () => _loadQuestion(_position),
              child: const Text('Retry question')),
          ],
          if (_question != null) ...[
            Text('${_question!['title'] ?? ''}',
              style: Theme.of(context).textTheme.titleLarge),
            _html('${_question!['stemHtml'] ?? ''}'),
            const Divider(),
            for (final choice in choices)
              if (choice is Map && choice['id'] is int)
                ListTile(
                  leading: Icon(_selected == choice['id']
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked),
                  onTap: _attempts.containsKey(_position) || finished
                      ? null : () => setState(
                          () => _selected = choice['id'] as int),
                  title: _html('${choice['html'] ?? ''}'),
                ),
            if (!_attempts.containsKey(_position) && !finished)
              FilledButton(onPressed: _selected == null || _busy
                  ? null : _submit, child: const Text('Submit answer')),
            if (_feedback != null) ...[
              const Divider(),
              Text('Correct answer: ${_feedback!['correctAnswerId']}',
                style: Theme.of(context).textTheme.titleMedium),
              _html('${_feedback!['explanationHtml'] ?? ''}'),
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
      )),
    );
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
