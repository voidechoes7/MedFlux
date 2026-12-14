import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// A personal memory aid, independent of scoring and of server progress.
class BlockDifficulty extends ChangeNotifier {
  BlockDifficulty(String account, String block, {FlutterSecureStorage? storage})
      : _key = 'medflux.effort.v1.${base64Url.encode(utf8.encode(jsonEncode([account, block])))}',
        _storage = storage ?? const FlutterSecureStorage();

  final String _key;
  final FlutterSecureStorage _storage;
  Map<int, int> _ratings = {};
  bool ready = false, saving = false, _disposed = false;
  String? warning;

  int? at(int position) => _ratings[position];

  List<int> difficult(Iterable<int> positions) =>
      positions.where((p) => (at(p) ?? 0) >= 4).toList();

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> load() async {
    if (saving || _disposed) return;
    saving = true;
    _changed();
    try {
      final data = await _storage.read(key: _key);
      final rows = data == null ? <String, dynamic>{} : jsonDecode(data) as Map<String, dynamic>;
      final valid = <int, int>{};
      for (final entry in rows.entries) {
        final pos = int.parse(entry.key);
        final rating = entry.value as int;
        if (pos < 0 || rating < 1 || rating > 5) throw const FormatException();
        valid[pos] = rating;
      }
      _ratings = valid;
      ready = true;
      warning = null;
    } catch (_) {
      ready = false;
      warning = 'Cannot read local ratings. Your answers are separate.';
    } finally {
      saving = false;
      _changed();
    }
  }

  Future<void> rate(int position, int? value) async {
    if (!ready || saving || _disposed || position < 0 ||
        (value != null && (value < 1 || value > 5))) return;
    final next = {..._ratings};
    if (value == null) {
      next.remove(position);
    } else {
      next[position] = value;
    }
    saving = true;
    _changed();
    try {
      if (next.isEmpty) {
        await _storage.delete(key: _key);
      } else {
        await _storage.write(key: _key, value: jsonEncode({
          for (final entry in next.entries) entry.key.toString(): entry.value,
        }));
      }
      _ratings = next;
      warning = null;
    } catch (_) {
      warning = 'Rating not saved. Try again.';
    } finally {
      saving = false;
      _changed();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class DifficultyPicker extends StatelessWidget {
  const DifficultyPicker({required this.ratings, required this.position, super.key});
  final BlockDifficulty ratings;
  final int position;
  static const labels = ['Very easy', 'Easy', 'Moderate', 'Hard', 'Very hard'];

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: ratings,
    builder: (context, _) {
      final value = ratings.at(position);
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('My difficulty${value == null ? '' : ' · ${labels[value - 1]}'}',
          style: Theme.of(context).textTheme.titleMedium),
        Wrap(spacing: 6, children: [
          for (int i = 1; i <= 5; i++)
            ChoiceChip(
              tooltip: labels[i - 1],
              label: Text('$i', semanticsLabel: '$i · ${labels[i - 1]}'),
              selected: value == i,
              showCheckmark: false,
              onSelected: ratings.ready && !ratings.saving
                  ? (on) => ratings.rate(position, on ? i : null)
                  : null,
            ),
        ]),
        Text('1 easy · 5 very hard. Stored on this device for this block. Review 4–5 from results.',
          style: Theme.of(context).textTheme.bodySmall),
        if (ratings.warning != null)
          Semantics(liveRegion: true, child: Text(ratings.warning!)),
        if (!ratings.ready && !ratings.saving)
          TextButton(onPressed: ratings.load, child: const Text('Retry ratings')),
      ]);
    },
  );
}
