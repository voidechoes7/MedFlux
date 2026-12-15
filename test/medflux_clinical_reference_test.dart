import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/data/clinical_reference.dart';
import 'package:qynx_qbank/src/presentation/block_difficulty.dart';

void main() {
  test('title, subject, provider and exam filters operate together', () {
    final topic = BoardTopic('123', 'Respiratory physiology', 'Book A',
        ['Basic sciences > Pulmonary'], 5);
    expect(topic.matches(['respiratory', 'pulmonary'], 0, 'Book A'), isTrue);
    expect(topic.matches([], 1, null), isFalse);
    expect(topic.matches([], 2, 'Book B'), isFalse);
    expect(topic.matches([], 2, null), isTrue);
  });

  test('unknown rates stay missing and zero is valid', () {
    for (final p in [-1, 101]) {
      final data = ItemContext.fromList([p, 0, ['10']]);
      expect(data.percentage, isNull);
      expect(data.level, isNull);
      expect(data.links.single, '10');
    }
    expect(ItemContext.fromList([0, 0, []]).percentage, 0);
  });

  testWidgets('source statistics are read only and absent when unavailable', (tester) async {
    for (final rate in [80, -1]) {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: PeerSummary(
        item: ItemContext.fromList([rate, rate < 0 ? 0 : 2, []]),
      ))));
      expect(find.text('80% answered correctly'), rate < 0 ? findsNothing : findsOneWidget);
      expect(find.text('Difficulty · Easy'), rate < 0 ? findsNothing : findsOneWidget);
      expect(find.byType(ChoiceChip), findsNothing);
    }
  });
}
