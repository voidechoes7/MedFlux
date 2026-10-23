/// Aggregate metadata only. No question content is stored in this model.
class QynxCatalog {
  QynxCatalog(this.data);
  final Map<String, dynamic> data;
  bool get hasSubjectMappings => data['subjectSystemCounts'] is List;

  Map<int, int> systemCounts(Set<int> subjects) {
    final counts = <int, int>{};
    if (subjects.isEmpty) {
      for (final row in data['systems'] as List? ?? const []) {
        if (row is Map && row['id'] is int) {
          counts[row['id'] as int] = row['questionCount'] as int? ?? 0;
        }
      }
    } else {
      for (final row in data['subjectSystemCounts'] as List? ?? const []) {
        if (row is Map && row['systemId'] is int &&
            subjects.contains(row['subjectId'])) {
          final id = row['systemId'] as int;
          counts[id] = (counts[id] ?? 0) + (row['questionCount'] as int? ?? 0);
        }
      }
    }
    return counts;
  }

  Map<String, List<Map<String, dynamic>>> groups(Set<int> subjects) {
    final result = <String, List<Map<String, dynamic>>>{};
    final counts = systemCounts(subjects);
    for (final row in data['systems'] as List? ?? const []) {
      if (row is! Map || row['id'] is! int) continue;
      final count = counts[row['id'] as int] ?? 0;
      if (count == 0) continue;
      final name = '${row['name'] ?? ''}'.split(' (').first.trim();
      if (name.isNotEmpty) {
        result.putIfAbsent(name, () => []).add({
          'id': row['id'], 'name': row['name'], 'questionCount': count,
        });
      }
    }
    return result;
  }

  int available(Set<int> subjects, Set<int> systems) => systemCounts(subjects)
    .entries.where((row) => systems.isEmpty || systems.contains(row.key))
    .fold(0, (total, row) => total + row.value);
}
