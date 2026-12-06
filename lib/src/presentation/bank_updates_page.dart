import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/presentation/qynx_design.dart';

typedef _BankCount = ({String title, String exam, int count});

class BankUpdatesPage extends StatefulWidget {
  const BankUpdatesPage({
    required this.api,
    required this.accountId,
    super.key,
  });
  final QynxApi api;
  final String accountId;
  @override
  State<BankUpdatesPage> createState() => _BankUpdatesPageState();
}

class _BankUpdatesPageState extends State<BankUpdatesPage> {
  final _storage = const FlutterSecureStorage();
  String get _key => 'medflux.catalog.snapshot.v1.${widget.accountId}';
  bool _checking = false;
  bool _restoring = true;
  String? _error;
  DateTime? _checkedAt;
  Map<String, _BankCount> _counts = {};
  List<({String title, String exam, int change})> _changes = [];

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    try {
      final raw = await _storage.read(key: _key);
      if (raw == null || !mounted) return;
      final saved = jsonDecode(raw) as Map<String, dynamic>;
      final counts = (saved['counts'] as Map<String, dynamic>).map(
        (id, row) => MapEntry(id, (
          title: row['title'] as String,
          exam: row['exam'] as String,
          count: row['count'] as int,
        )),
      );
      setState(() {
        _counts = counts;
        _checkedAt = DateTime.parse(saved['checkedAt'] as String);
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'The last saved comparison could not open.');
      }
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  Future<void> _check() async {
    if (_checking || _restoring) return;
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      final data = await Future.wait([
        widget.api.catalog(),
        widget.api.personalCollections(),
      ]);
      final base = data.first['availability']?['total'];
      final rows = data.last['collections'];
      if (base is! int || base < 0 || rows is! List) {
        throw const FormatException('Invalid catalog counts');
      }
      final next = <String, _BankCount>{
        'main': (title: 'Main question bank', exam: 'step1', count: base),
      };
      for (final row in rows) {
        final id = row['id'];
        final count = row['questionCount'];
        final title = row['title'];
        final exam = row['exam'];
        if (id is! String ||
            count is! int ||
            count < 0 ||
            title is! String ||
            exam is! String ||
            next.containsKey('extra:$id')) {
          throw const FormatException('Invalid collection');
        }
        next['extra:$id'] = (title: title, exam: exam, count: count);
      }
      final changes = <({String title, String exam, int change})>[];
      if (_checkedAt != null) {
        for (final id in {..._counts.keys, ...next.keys}) {
          final before = _counts[id];
          final after = next[id];
          final difference = (after?.count ?? 0) - (before?.count ?? 0);
          if (difference != 0) {
            final entry = (after ?? before)!;
            changes.add((
              title: entry.title,
              exam: entry.exam,
              change: difference,
            ));
          }
        }
      }
      final now = DateTime.now();
      await _storage.write(
        key: _key,
        value: jsonEncode({
          'checkedAt': now.toIso8601String(),
          'counts': next.map(
            (id, a) => MapEntry(id, {
              'title': a.title,
              'exam': a.exam,
              'count': a.count,
            }),
          ),
        }),
      );
      if (mounted) {
        setState(() {
          _counts = next;
          _checkedAt = now;
          _changes = changes;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Could not check the live catalog. Your previous comparison is still saved.',
        );
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  String _label(String exam) => switch (exam) {
    'step1' => 'Step 1',
    'step2ck' || 'step2' => 'Step 2 CK',
    'step3' => 'Step 3',
    _ => 'Other collections',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final locales = MaterialLocalizations.of(context);
    final checked = _checkedAt;
    final totals = <String, int>{};
    for (final row in _counts.values) {
      totals.update(
        _label(row.exam),
        (count) => count + row.count,
        ifAbsent: () => row.count,
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Bank updates')),
      body: QynxBackdrop(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                QynxPanel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          'Live question catalog',
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Compare counts in your available collections. Published questions appear in MedFlux through the server.',
                      ),
                      const SizedBox(height: 10),
                      FilledButton.icon(
                        onPressed: _checking || _restoring ? null : _check,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Check live catalog'),
                      ),
                      if (_checking || _restoring)
                        const LinearProgressIndicator(
                          semanticsLabel: 'Checking question catalog',
                        ),
                      if (checked != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            'Last checked ${locales.formatShortDate(checked)} · ${locales.formatTimeOfDay(TimeOfDay.fromDateTime(checked))}',
                          ),
                        ),
                      if (_error != null)
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            _error!,
                            style: TextStyle(color: theme.colorScheme.error),
                          ),
                        ),
                    ],
                  ),
                ),
                if (totals.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  QynxPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            'Available questions',
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        for (final entry in totals.entries)
                          ListTile(
                            title: Text(entry.key),
                            trailing: Text('${entry.value}'),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  QynxPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            'Count changes since last check',
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        if (_changes.isEmpty)
                          const Text('No count changes in this comparison.'),
                        for (final item in _changes)
                          ListTile(
                            title: Text(item.title),
                            subtitle: Text(_label(item.exam)),
                            trailing: Text(
                              item.change > 0
                                  ? '+${item.change}'
                                  : '${item.change}',
                            ),
                          ),
                        const Text(
                          'Revisions that leave a collection count unchanged require a release receipt.',
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
