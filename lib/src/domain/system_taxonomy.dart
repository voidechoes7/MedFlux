import 'package:qynx_qbank/src/domain/content_models.dart';

class SystemTaxonomyGroup {
  const SystemTaxonomyGroup({required this.label, required this.topics});

  final String label;
  final List<SystemTaxonomyTopic> topics;

  int get count => topics.fold(0, (total, topic) => total + topic.item.count);
  Set<int> get ids => topics.map((topic) => topic.item.id).toSet();
}

class SystemTaxonomyTopic {
  const SystemTaxonomyTopic({required this.label, required this.item});

  final String label;
  final TaxonomyItem item;
}

List<SystemTaxonomyGroup> groupSystemTaxonomy(List<TaxonomyItem> systems) {
  final grouped = <String, List<SystemTaxonomyTopic>>{};
  for (final system in systems) {
    final parsed = _parseSystemLabel(system.label);
    grouped.putIfAbsent(parsed.$1, () => []).add(
          SystemTaxonomyTopic(label: parsed.$2, item: system),
        );
  }
  return [
    for (final entry in grouped.entries)
      SystemTaxonomyGroup(
        label: entry.key,
        topics: [...entry.value]
          ..sort((a, b) => a.label.compareTo(b.label)),
      ),
  ]..sort((a, b) => a.label.compareTo(b.label));
}

(String, String) _parseSystemLabel(String source) {
  final label = source.trim();
  final open = label.indexOf('(');
  if (open <= 0 || !label.endsWith(')')) return (label, 'All questions');
  final group = label.substring(0, open).trim();
  final topic = label.substring(open + 1, label.length - 1).trim();
  if (group.isEmpty || topic.isEmpty) return (label, 'All questions');
  return (group, topic);
}
