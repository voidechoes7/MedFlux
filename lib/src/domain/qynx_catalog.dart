/// Aggregate metadata only. No question content is stored in this model.
class QynxCatalog {
  QynxCatalog(this.data, {this.unusedOnly = false});
  final Map<String, dynamic> data;
  final bool unusedOnly;
  bool get hasAvailability => data['availability'] is Map &&
    (data['availability'] as Map)['version'] == 1 &&
    (data['availability'] as Map)['subjectSystemCounts'] is List;
  int poolCount(Set<int> subjects, Set<int> systems, String field) {
    if (!hasAvailability) return 0;
    return ((data['availability'] as Map)['subjectSystemCounts'] as List)
      .whereType<Map>().where((row) =>
        (subjects.isEmpty || subjects.contains(row['subjectId'])) &&
        (systems.isEmpty || systems.contains(row['systemId'])))
      .fold<int>(0, (sum, row) => sum + (row[field] as int? ?? 0));
  }
  bool get hasSubjectMappings => data['subjectSystemCounts'] is List;

  Map<int, int> systemCounts(Set<int> subjects) {
    final counts = <int, int>{};
    if (unusedOnly) {
      if (!hasAvailability) return counts;
      for (final row in (data['availability'] as Map)['subjectSystemCounts'] as List) {
        if (row is Map && row['systemId'] is int &&
            (subjects.isEmpty || subjects.contains(row['subjectId']))) {
          final id=row['systemId'] as int;
          counts[id]=(counts[id] ?? 0)+(row['available'] as int? ?? 0);
        }
      }
      return counts;
    }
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
      if (count == 0 && (!unusedOnly || poolCount(subjects, {row['id'] as int}, 'total') == 0)) continue;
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

