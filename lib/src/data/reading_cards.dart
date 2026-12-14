import 'package:html/parser.dart' as html;

typedef ReadingCard = ({String front, String back});

/// Extractive drafts only. Keep whole sentences and avoid inventing claims.
List<ReadingCard> readingCards(String markup, String selection, String title) {
  String clean(String value) => value.replaceAll(RegExp(r'\s+'), ' ').trim();
  final doc = html.parseFragment(markup);
  for (final node in doc.querySelectorAll('script,style,svg')) {
    node.remove();
  }
  final terms = doc
      .querySelectorAll('b,strong,em,mark')
      .map((node) => clean(node.text))
      .where((s) => s.length >= 2 && s.length <= 65)
      .toSet();
  for (final node in doc.querySelectorAll('p,li,td,th,br,tr,div,h2,h3,h4')) {
    node.append(html.parseFragment('\n'));
  }
  final selected = clean(selection);
  final raw = doc.text ?? '';
  // A short selection can itself be the answer. Preserve its surrounding sentence.
  if (selected.isNotEmpty && selected.length <= 90) {
    final answers = <ReadingCard>[];
    for (final line in raw.split(RegExp(r'\n+|(?<=[.!?])\s+'))) {
      final sentence = clean(line);
      if (!sentence.contains(selected) ||
          sentence.length > 500 ||
          sentence.length - selected.length < 15)
        continue;
      final masked = sentence.replaceAll(
        RegExp(RegExp.escape(selected), caseSensitive: false),
        '[…]',
      );
      if (masked.length <= 500) answers.add((front: masked, back: selected));
      if (answers.length >= 5) break;
    }
    if (answers.isNotEmpty) return answers;
  }
  final text = selected.isEmpty ? raw : selected;
  final cards = <ReadingCard>[];
  final used = <String>{};
  final stop = RegExp(
    r'^(?:typically|frequently|including|patients?|usually|associated|following|without|because|therefore|increased|decreased|commonly|important|however|between|although|through|during|another|causing|resulting|sometimes|present|features?|clinical|causes?|include|treatment|diagnosis|commonly|history|characterized)$',
    caseSensitive: false,
  );
  for (final line in text.split(RegExp(r'\n+|(?<=[.!?])\s+'))) {
    final sentence = clean(line);
    if (sentence.length < 22 || sentence.length > 500) continue;
    final candidates = <String>{
      ...terms.where(sentence.contains),
      for (final m in RegExp(
        r'\b[A-Z][A-Z0-9-]{1,10}\b|\b\d+(?:\.\d+)?(?:%| mmHg| mg/dL| mEq/L| days| weeks| years)?',
      ).allMatches(sentence))
        m[0]!,
      ...(RegExp(
          r'\b[A-Za-z][a-z-]{5,}\b',
        ).allMatches(sentence).map((m) => m[0]!).toList()
        ..sort((a, b) => b.length.compareTo(a.length))),
    };
    for (final answer in candidates) {
      if (used.contains(answer.toLowerCase()) ||
          stop.hasMatch(answer) ||
          sentence.length - answer.length < 15)
        continue;
      final match = RegExp(
        '(^|[^a-z0-9])(' + RegExp.escape(answer) + r')(?=$|[^a-z0-9])',
        caseSensitive: false,
      );
      if (!match.hasMatch(sentence)) continue;
      final front = sentence.replaceAllMapped(match, (m) => '${m[1]}[…]');
      if (front.length > 500 || front.length < 17) continue;
      cards.add((front: front, back: answer));
      used.add(answer.toLowerCase());
      break;
    }
    if (cards.length >= 20) break;
  }
  if (cards.isEmpty) {
    final excerpt = clean(text);
    cards.add((
      front:
          'Recall the key point from ${String.fromCharCodes(title.runes.take(180))}',
      back: excerpt.length <= 2000 ? excerpt : '',
    ));
  }
  return cards;
}
