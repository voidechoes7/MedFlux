import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/data/anki_export.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/domain/study_schedule.dart';
import 'package:qynx_qbank/src/presentation/qynx_home.dart';
import 'package:qynx_qbank/src/presentation/widgets/study_library_sections.dart';

class _Step1Api implements QynxApi {
  @override
  Future<Map<String, dynamic>> me() async => {'access': 'paid'};

  @override
  Future<Map<String, dynamic>> catalog() async => {
    'subjects': [
      {'id': 1, 'name': 'Microbiology', 'questionCount': 42},
    ],
  };

  @override
  Future<Map<String, dynamic>> blocks() async => {'blocks': []};

  @override
  Future<Map<String, dynamic>> profile() async => {'profile': {}};

  @override
  Future<Map<String, dynamic>> progress() async => {};

  @override
  void close() {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

void main() {
  test('the planner spreads the unused pool across selected days', () {
    final monday = DateTime(2026, 12, 7);
    final friday = DateTime(2026, 12, 11);
    final plan = studySchedule(today: monday, deadline: friday,
      weekdays: {1, 3, 5}, remaining: 41);
    expect(plan.map((day) => day.date.weekday), [1, 3, 5]);
    expect(plan.map((day) => day.questions), [14, 14, 13]);
    expect(studySchedule(today: friday, deadline: monday,
      weekdays: {1, 2, 3, 4, 5}, remaining: 12), isEmpty);
    expect(studySchedule(today: monday, deadline: monday,
      weekdays: {1}, remaining: 0).single.questions, 0);
  });

  test('daily capacity accounts for off days and partial last days', () {
    final monday = DateTime(2026, 12, 7);
    DateTime? finish(int questions, {Set<int> days = const {1, 4}}) =>
        earliestStudyFinish(
          today: monday,
          weekdays: days,
          remaining: questions,
          dailyLimit: 20,
        );
    expect(finish(20), monday);
    expect(finish(40), DateTime(2026, 12, 10));
    expect(finish(41), DateTime(2026, 12, 14));
    expect(finish(20, days: {7}), DateTime(2026, 12, 13));
    expect(finish(20, days: {}), isNull);
    expect(finish(0), isNull);
  });

  test('Anki export writes two safe, UTF-8 text fields per card', () {
    final result = encodeAnkiFlashcards([
      {
        'front': '=Dose\t(in mg)',
        'back': 'Niño & adulto\r\n<script>alert(1)</script>',
        'id': 'private-card-id',
        'due_at': '2030-12-05T12:00:00Z',
      },
      {'front': '#Second card', 'back': 'Answer with "quotes"'},
    ]);
    final rows = result.trimRight().split('\n');
    expect(rows.take(3), ['#separator:tab', '#html:true', '#columns:Front\tBack']);
    expect(rows[3], '<span>=Dose (in mg)</span>\t'
      '<span>Niño &amp; adulto<br>&lt;script&gt;alert(1)&lt;&#47;script&gt;</span>');
    expect(rows[4].split('\t'), hasLength(2));
    expect(result, isNot(contains('private-card-id')));
    expect(result, isNot(contains('2030-12-05')));
    expect(() => encodeAnkiFlashcards([{'front': 'Missing answer'}]),
      throwsFormatException);
  });

  test('assessments and specialty banks are grouped under their provider', () {
    expect(QynxBank.fromCollection({'title':'UWorld Self-Assessment 2'}), QynxBank.uworld);
    expect(QynxBank.fromCollection({'title':'Mehlman Pediatrics'}), QynxBank.mehlman);
    expect(QynxBank.fromCollection({'title':'Amboss'}), QynxBank.amboss);
    expect(QynxBank.fromCollection({'title':'NBME 12'}), QynxBank.nbme);
    expect(QynxExam.fromId('step2ck'), QynxExam.step2ck);
  });

  testWidgets('pending exams never display or start the Step 1 bank', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: QynxHome(api: _Step1Api())));
    await tester.pumpAndSettle();

    tester.state<ScaffoldState>(find.byType(Scaffold).first).openDrawer();
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Medical QBank'));
    await tester.pumpAndSettle();

    expect(find.text('Step 1 QBank'), findsOneWidget);
    expect(find.text('UWorld'), findsOneWidget);
    expect(find.byTooltip('Start session'), findsOneWidget);

    for (final exam in ['Step 2 CK', 'Step 3']) {
      await tester.tap(find.widgetWithText(ChoiceChip, exam));
      await tester.pumpAndSettle();
      expect(find.text('$exam QBank'), findsOneWidget);
      expect(find.text('No collections are available for this Step on your account.'), findsOneWidget);
      expect(find.text('42'), findsNothing);
      expect(find.widgetWithText(FilledButton, 'Create test'), findsNothing);
      expect(find.byTooltip('Start session'), findsNothing);
    }

    await tester.tap(find.widgetWithText(ChoiceChip, 'Step 1'));
    await tester.pumpAndSettle();
    expect(find.text('UWorld'), findsOneWidget);
    await tester.tap(find.widgetWithText(ListTile, 'UWorld'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Microbiology'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Microbiology'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

