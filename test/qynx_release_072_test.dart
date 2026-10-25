import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/presentation/qynx_appearance.dart';
import 'package:qynx_qbank/src/presentation/qynx_settings.dart';
import 'package:qynx_qbank/src/presentation/theme.dart';
import 'package:qynx_qbank/src/presentation/widgets/study_surface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'qynx_feedback_clock_test.dart' as fixture;

class ExamApi extends fixture.Api {
  int answers=0,finishes=0;
  bool fail=false,finished=false;
  int cursor=2;
  @override Future<Map<String,dynamic>> block(String id) async=>{'id':id,'mode':mode,'size':20,'status':finished?'finished':'active','currentPosition':cursor,'attempts':[]};
  @override Future<Map<String,dynamic>> answer(String id,int position,int selected) async {
    answers++;
    if(fail) throw StateError('offline');
    return mode=='tutor'?super.answer(id,position,selected):{'selectedAnswer':selected};
  }
  @override Future<Map<String,dynamic>> finish(String id) async {finishes++;finished=true;return {};}
  @override Future<Map<String,dynamic>> solution(String id,int position) async=>{'correctAnswerId':8,'explanationHtml':'<p>Review explanation</p>'};
}
Future<void> clean(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());tester.view.resetPhysicalSize();tester.view.resetDevicePixelRatio();
}
void main(){
 testWidgets('one exam submission advances without feedback and failed save stays on current item',(tester) async {
  final api=ExamApi();await fixture.open(tester,api);
  await tester.tap(find.text('A'));await tester.pump();
  await tester.tap(find.text('Submit & next'));await tester.pumpAndSettle();
  expect(api.answers,1);expect(find.text('Question 4 / 20'),findsOneWidget);
  expect(find.text('Explanation'),findsNothing);
  api.fail=true;await tester.tap(find.text('B'));await tester.pump();
  await tester.tap(find.text('Submit & next'));await tester.pumpAndSettle();
  expect(find.text('Question 4 / 20'),findsOneWidget);expect(api.answers,2);
  expect(find.text('Submit & next'),findsOneWidget);expect(tester.takeException(),isNull);await clean(tester);
 });
 testWidgets('last exam submission finishes once and review never writes a running clock',(tester) async {
  final api=ExamApi()..cursor=19;await fixture.open(tester,api);
  await tester.tap(find.text('A'));await tester.pump();await tester.tap(find.text('Submit & finish'));await tester.pumpAndSettle();
  expect(api.answers,1);expect(api.finishes,1);expect(find.text('Review'),findsOneWidget);
  final saves=api.clocks.length;await tester.pump(const Duration(seconds:32));await tester.pumpAndSettle();
  expect(api.clocks.length,saves);expect(find.text('Save progress now'),findsNothing);
  expect(find.text('Done'),findsOneWidget);expect(tester.takeException(),isNull);await clean(tester);
 });
 testWidgets('tutor submission stays on same question and reveals explanation',(tester) async {
  final api=ExamApi()..mode='tutor';await fixture.open(tester,api);
  await tester.tap(find.text('A'));await tester.pump();await tester.tap(find.text('Submit answer'));await tester.pumpAndSettle();
  expect(find.text('Question 3 / 20'),findsOneWidget);expect(api.finishes,0);
  await tester.scrollUntilVisible(find.text('Incorrect answer'),180,scrollable:find.byType(Scrollable).first);
  expect(find.text('Correct answer: B'),findsOneWidget);await clean(tester);
 });
 testWidgets('day and night palettes persist independently and reading layouts are selectable',(tester) async {
  final api=ExamApi();await fixture.open(tester,api);
  final context=tester.element(find.byType(StudySurface));final appearance=QynxAppearanceScope.of(context);
  await appearance.setPaletteFor(NeoPalette.clinician,night:false);
  await appearance.setPaletteFor(NeoPalette.toxicRain,night:true);
  await appearance.setMode(ThemeMode.light);
  expect(appearance.palette,NeoPalette.clinician);
  final restored=QynxAppearance(SharedPreferencesAsync());await restored.load();
  expect(restored.dayPalette,NeoPalette.clinician);expect(restored.nightPalette,NeoPalette.toxicRain);
  for(final style in StudyStyle.values) {
    await appearance.setStudyStyle(style);await tester.pumpAndSettle();
    expect(find.byType(StudyBackground),findsOneWidget);expect(tester.takeException(),isNull);
  }
  final navigator=Navigator.of(context);navigator.push(MaterialPageRoute<void>(builder:(_)=>const QynxSettings()));await tester.pumpAndSettle();
  expect(find.text('Day themes'),findsOneWidget);
  await tester.scrollUntilVisible(find.text('Night themes'),220,scrollable:find.byType(Scrollable).first);
  expect(find.text('Night themes'),findsOneWidget);await clean(tester);
 });
}
