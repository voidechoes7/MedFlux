import 'dart:io';
import 'package:qynx_qbank/src/presentation/widgets/account_navigation.dart';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:qynx_qbank/src/presentation/study_page.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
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
 testWidgets('session reset removes a private exam even when its back navigation is guarded',(tester) async {
  var privateDisposed=false;
  await tester.pumpWidget(MaterialApp(home:Builder(builder:(context)=>Scaffold(body:TextButton(onPressed:()=>Navigator.of(context).push(MaterialPageRoute<void>(
   builder:(_)=>_GuardedPrivateScreen(onDispose:()=>privateDisposed=true))),child:const Text('Open private exam'))))));
  await tester.tap(find.text('Open private exam'));await tester.pumpAndSettle();
  final context=tester.element(find.text('Private exam'));
  replacePrivateAccountRoutes(context,const Scaffold(body:Text('Sign in')));
  await tester.pumpAndSettle();
  expect(find.text('Private exam'),findsNothing);expect(find.text('Sign in'),findsOneWidget);
  expect(privateDisposed,true);expect(tester.takeException(),isNull);
  expect(Navigator.of(tester.element(find.text('Sign in'))).canPop(),false);
  await tester.pumpWidget(const SizedBox.shrink());
 });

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
  expect(api.answers,1);expect(api.finishes,1);expect(find.text('Session performance'),findsOneWidget);
  final saves=api.clocks.length;await tester.pump(const Duration(seconds:32));await tester.pumpAndSettle();
  expect(api.clocks.length,saves);expect(find.text('Save progress now'),findsNothing);
  expect(find.text('Test results'),findsOneWidget);expect(tester.takeException(),isNull);await clean(tester);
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
 testWidgets('all four reading layouts render in day and night without overflow',(tester) async {
  tester.view.physicalSize=const Size(390,844);tester.view.devicePixelRatio=1;
  SharedPreferencesAsyncPlatform.instance=InMemorySharedPreferencesAsync.empty();
  final appearance=QynxAppearance(SharedPreferencesAsync());
  for(final brightness in Brightness.values) {
   for(final style in StudyStyle.values) {
    appearance.studyStyle=style;
    final key=GlobalKey();
    await tester.pumpWidget(MaterialApp(theme:buildNeoTheme(brightness,brightness==Brightness.dark?NeoPalette.toxicRain:NeoPalette.qynxCyber),
     builder:(c,child)=>QynxAppearanceScope(appearance:appearance,child:child!),
     home:RepaintBoundary(key:key,child:StudyPage(key:ValueKey('${brightness.name}-${style.name}'),blockId:'preview-${style.name}',api:ExamApi()))));
    await tester.pumpAndSettle();expect(tester.takeException(),isNull);
    final boundary=key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    await tester.runAsync(() async {
     final image=await boundary.toImage(pixelRatio:1);
     final bytes=await image.toByteData(format:ui.ImageByteFormat.png);
     final file=File('build/review/study-${style.name}-${brightness.name}.png');
     await file.parent.create(recursive:true);await file.writeAsBytes(bytes!.buffer.asUint8List());image.dispose();
    });
   }
  }
  await clean(tester);
 });

}

class _GuardedPrivateScreen extends StatefulWidget {
 const _GuardedPrivateScreen({required this.onDispose});
 final VoidCallback onDispose;
 @override State<_GuardedPrivateScreen> createState()=>_GuardedPrivateScreenState();
}
class _GuardedPrivateScreenState extends State<_GuardedPrivateScreen> {
 @override void dispose(){widget.onDispose();super.dispose();}
 @override Widget build(BuildContext context)=>const PopScope(canPop:false,child:Scaffold(body:Text('Private exam')));
}
