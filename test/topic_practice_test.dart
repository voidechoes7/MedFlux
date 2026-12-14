import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/data/clinical_reference.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/data/reading_cards.dart';
import 'package:qynx_qbank/src/presentation/topic_tools.dart';
import 'package:qynx_qbank/src/presentation/widgets/study_library_sections.dart';

class Fake implements QynxApi {
  final requests = <Map<String, dynamic>>[];
  @override
  Future<Map<String, dynamic>> topicPractice(
    Map<String, dynamic> filters,
  ) async {
    requests.add(filters);
    return filters['mode'] == 'counts'
        ? {
            'banks': [
              {'id': 'a', 'title': 'Alpha', 'exam': 'step1', 'total': 9},
              {'id': 'b', 'title': 'Beta', 'exam': 'step3', 'total': 56},
            ],
          }
        : {'id': 'created'};
  }

  @override
  Future<Map<String, dynamic>> changeFlashcard(
    Map<String, dynamic> action,
  ) async {
    requests.add(action);
    return {'card': action};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
    'alternate topics use an exact title or a shared category, never a provider alone',
    () {
      final a = BoardTopic('1', 'Ear', 'A', ['A', 'A > Anatomy'], 1);
      expect(
        sharedTopicGroup(a, BoardTopic('2', 'EAR', 'B', [], 2)),
        'Same title',
      );
      expect(
        sharedTopicGroup(a, BoardTopic('3', 'Eye', 'A', ['A > Anatomy'], 1)),
        'A > Anatomy',
      );
      expect(
        sharedTopicGroup(
          a,
          BoardTopic('4', 'Sleep', 'A', ['A', 'A > Other'], 1),
        ),
        isNull,
      );
    },
  );
  test('all topic memberships are reversed once', () {
    expect(
      reverseItems({
        '11': [
          1,
          2,
          ['a', 'a', 'b'],
        ],
        '42': [
          1,
          2,
          ['a'],
        ],
        '36': [0, 0, []],
      }),
      {
        'a': [11, 42],
        'b': [11],
      },
    );
  });
  test('drafts prefer emphasized terms and respect the selection', () {
    const markup =
        '<p>The <strong>library</strong> keeps the library together.</p><script>ignored()</script><p>Testing a different sentence here.</p>';
    final d = readingCards(markup, '', 'Example');
    expect(d.first.back, 'library');
    expect(d.first.front, 'The […] keeps the […] together.');
    expect(d.length, 2);
    expect(readingCards(markup, 'library', 'Title').first.back, 'library');
    expect(
      readingCards(markup, 'Manual excerpt', 'Title').single.back,
      'Manual excerpt',
    );
    expect(
      readingCards(
        markup,
        'Only this selection should be tested.',
        'Title',
      ).single.front,
      isNot(contains('library')),
    );
  });
  testWidgets('practice defaults to one and filters a single bank', (
    tester,
  ) async {
    final api = Fake();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TopicPicker(api: api, ids: const [11, 42]),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('All banks · 65'), findsOneWidget);
    expect(find.text('Start 1 question'), findsOneWidget);
    for (final txt in [
      'Incorrect',
      'Alpha · Step 1 · 9',
      'Exam',
      'All 9',
      'Start 9 questions',
    ]) {
      await tester.ensureVisible(find.text(txt));
      await tester.pumpAndSettle();
      await tester.tap(find.text(txt));
      await tester.pumpAndSettle();
    }
    final sent = api.requests.last;
    expect(sent['size'], 9);
    expect(sent['mode'], 'exam');
    expect(sent['pool'], 'incorrect');
    expect(sent['bank'], 'a');
    expect(sent['ids'], [11, 42]);
  });
  testWidgets('only explicit saves send a card and its source', (tester) async {
    final api = Fake();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReadingCardEditor(
            api: api,
            exam: QynxExam.step3,
            articleId: '456',
            section: 2,
            sourceId: 111,
            drafts: const [
              (front: 'one', back: 'two'),
              (front: 'three', back: 'four'),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Another draft'));
    await tester.pumpAndSettle();
    expect(api.requests, isEmpty);
    await tester.tap(find.text('Save card'));
    await tester.pumpAndSettle();
    final saved = api.requests.single;
    expect(saved['front'], 'three');
    expect(saved['articleId'], '456');
    expect(saved['sourceId'], 111);
    expect(saved['section'], 2);
    expect(saved['exam'], 'step3');
  });
}
