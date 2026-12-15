import 'package:qynx_qbank/src/data/reading_cards.dart';

/// Mirror qynx_flashcard_action for display only. The server schedules reviews.
String nextReview(int previous, String grade) {
  final days = switch (grade) {
    'hard' => previous + 1,
    'good' => (previous * 2).clamp(2, 180),
    'easy' => (previous * 3).clamp(4, 180),
    _ => 0,
  };
  return days == 0 ? '10 min' : '${days.clamp(1, 180)} d';
}

/// Extractive TextRank on a bounded set of sentences, with an answer prior.
/// Use only explanation text, never the stem or distractors.
List<ReadingCard> errorDrafts(String content, String answer, String item) {
  final raw = String.fromCharCodes(content.runes.take(8000));
  final lines = raw.split(RegExp(r'(?<=[.!?])\s+|\n+'))
      .map((s) => s.trim())
      .where((s) => s.length >= 22 && s.length <= 500 &&
          !RegExp(r'^(?:\(?choice\s+[A-H]\b|incorrect\b)', caseSensitive: false).hasMatch(s))
      .toSet().take(36).toList();
  if (lines.isEmpty) {
    return readingCards('', answer, 'item $item');
  }
  final tokens = RegExp(r'[a-z0-9-]{3,}');
  const stop = {'and','the','for','are','has','this','that','which','from','with',
    'have','when','can','may','more','also','than','most','patients','patient'};
  Set<String> words(String s) => tokens.allMatches(s.toLowerCase())
      .map((m) => m[0]!).where((w) => !stop.contains(w)).toSet();
  final terms = lines.map(words).toList();
  final target = words(answer);
  final prior = [for (final row in terms) 1.0 + row.intersection(target).length * 3.0];
  final edges = [for (final a in terms) [
    for (final b in terms) identical(a,b) ? 0.0 :
        a.intersection(b).length / (1 + a.length + b.length)
  ]];
  final totals = [for (final row in edges) row.reduce((a,b) => a+b)];
  var rank = prior;
  for (var i=0; i<12; i++) {
    final next = [for (final p in prior) 0.15*p];
    for (var j=0; j<lines.length; j++) {
      if (totals[j] == 0) { continue; }
      for (var k=0; k<lines.length; k++) {
        next[k] += 0.85 * rank[j] * edges[j][k] / totals[j];
      }
    }
    rank = next;
  }
  final order = List.generate(lines.length,(i)=>i)..sort((a,b) {
    final diff = rank[b].compareTo(rank[a]);
    return diff == 0 ? a.compareTo(b) : diff;
  });
  String escape(String s) => s.replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;');
  final body = order.map((i)=>'<p>${escape(lines[i])}</p>').join();
  final result = <ReadingCard>[];
  final seen = <String>{};
  for (final card in [
    if (answer.isNotEmpty) ...readingCards(body,answer,'item $item'),
    ...readingCards(body,'','item $item'),
  ]) {
    if (card.front.contains('[…]') && seen.add(card.front)) {
      result.add(card);
    }
    if (result.length == 5) { break; }
  }
  return result.isNotEmpty ? result : readingCards('',answer,'item $item');
}
