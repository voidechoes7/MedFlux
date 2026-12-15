import "error_card_test.dart" as recall_tests;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/domain/lab_reference.dart';
import 'package:qynx_qbank/src/presentation/study_tools.dart';

void main() {
  recall_tests.main();
  test('full reference includes previously missing steroid and blood volume rows', () {
    expect(labReferenceValues.length, 90);
    for (final term in ['17-Hydroxycorticosteroids', '17-Ketosteroids',
      'Plasma volume', 'Red cell volume', 'CD4+', 'Opening pressure']) {
      expect(searchLabReferenceValues(query: term), isNotEmpty);
    }
    expect(labReferenceValues.every((row) =>
      row.conventional.isNotEmpty && row.si.isNotEmpty), true);
  });
  testWidgets('lab tools expose six sections and calculator without overflow',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) =>
        Scaffold(body: TextButton(onPressed: () => showStudyTools(context),
          child: const Text('Open tools'))))));
      await tester.tap(find.text('Open tools'));
      await tester.pumpAndSettle();
      expect(find.text('90 reference entries'), findsOneWidget);
      expect(find.text('Serum'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '17-Hydroxycorticosteroids');
      await tester.pumpAndSettle();
      expect(find.byWidgetPredicate((widget) => widget is Text &&
        widget.data == '17-Hydroxycorticosteroids'), findsOneWidget);
      await tester.tap(find.text('Calculator'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('7'));
      await tester.tap(find.text('×'));
      await tester.tap(find.text('8'));
      await tester.tap(find.text('='));
      await tester.pump();
      expect(find.text('56'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
}
