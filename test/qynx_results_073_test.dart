import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/presentation/session_results.dart';
import 'package:qynx_qbank/src/presentation/progress_overview.dart';
import 'package:qynx_qbank/src/presentation/study_page.dart';
import 'package:qynx_qbank/src/presentation/theme.dart';
import 'package:qynx_qbank/src/presentation/qynx_appearance.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'qynx_feedback_clock_test.dart' as fixture;

final resultBlock=<String,dynamic>{'mode':'exam','size':4,'status':'finished','elapsedSeconds':240,
 'attempts':[{'position':0,'selectedAnswer':8},{'position':1,'selectedAnswer':4},{'position':3,'selectedAnswer':4}],
 'items':[
  for(var i=0;i<4;i++) {'position':i,'sourceId':100+i,'subject':'Pathology','system':'Cardiovascular','topic':'Clinical topic ${i+1}','answered':i!=2,'correct':i==2?null:i==0},
 ]};
class ResultsApi extends fixture.Api {
 final gate=Completer<void>();
 bool delay=false;
 @override Future<Map<String,dynamic>> block(String id) async=>resultBlock;
 @override Future<Map<String,dynamic>> solution(String id,int position) async=>{'correctAnswerId':8,'explanationHtml':'<p>Review explanation</p>'};
 @override Future<Map<String,dynamic>> saveClock(String id,int position,int elapsed,bool paused) async {
  if(delay) await gate.future;
  return super.saveClock(id,position,elapsed,paused);
 }
}
void main() {
 setUp(()=>SharedPreferencesAsyncPlatform.instance=InMemorySharedPreferencesAsync.empty());
 testWidgets('finished exam opens score, filter review skips correct and omitted questions, and returns to results',(tester) async {
  final api=ResultsApi();await fixture.open(tester,api);
  expect(find.text('Session performance'),findsOneWidget);expect(find.text('25%'),findsOneWidget);
  await tester.scrollUntilVisible(find.text('Review incorrect (2)'),180,scrollable:find.byType(Scrollable).first);
  await tester.tap(find.text('Review incorrect (2)'));await tester.pumpAndSettle();
  expect(find.text('Question 2 / 4'),findsOneWidget);
  await tester.tap(find.text('Next').last);await tester.pumpAndSettle();expect(find.text('Question 4 / 4'),findsOneWidget);
  await tester.tap(find.text('Back to results').last);await tester.pumpAndSettle();expect(find.text('Session performance'),findsOneWidget);
  expect(tester.takeException(),isNull);await tester.pumpWidget(const SizedBox.shrink());tester.view.resetPhysicalSize();tester.view.resetDevicePixelRatio();
 });
 testWidgets('rapid repeated Back during save removes only the study route',(tester) async {
  final api=ResultsApi()..delay=true;
  final appearance=QynxAppearance(SharedPreferencesAsync());
  await tester.pumpWidget(MaterialApp(builder:(c,child)=>QynxAppearanceScope(appearance:appearance,child:child!),
   home:Builder(builder:(context)=>Scaffold(body:TextButton(onPressed:()=>Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>StudyPage(blockId:'active',api:_ActiveApi(api)))),child:const Text('Open study'))))));
  await tester.tap(find.text('Open study'));await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('Save and leave'));await tester.pump();
  await tester.tap(find.byTooltip('Save and leave'));await tester.pump();
  api.gate.complete();await tester.pumpAndSettle();
  expect(find.text('Open study'),findsOneWidget);expect(find.byType(StudyPage),findsNothing);expect(tester.takeException(),isNull);
  await tester.pumpWidget(const SizedBox.shrink());
 });
 testWidgets('results and overall completion render in day and night at phone width',(tester) async {
  tester.view.physicalSize=const Size(390,844);tester.view.devicePixelRatio=1;
  for(final brightness in Brightness.values) {
   final key=GlobalKey();
   await tester.pumpWidget(MaterialApp(theme:buildNeoTheme(brightness,brightness==Brightness.dark?NeoPalette.toxicRain:NeoPalette.qynxCyber),
    home:RepaintBoundary(key:key,child:Scaffold(body:SessionResults(block:resultBlock,onReview:(_){},onRetry:(){})))));
   await tester.pumpAndSettle();expect(tester.takeException(),isNull);
   await tester.runAsync(() async {
    final image=await (key.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage();
    final bytes=await image.toByteData(format:ui.ImageByteFormat.png);
    final file=File('build/review/results-${brightness.name}.png');await file.parent.create(recursive:true);await file.writeAsBytes(bytes!.buffer.asUint8List());image.dispose();
   });
   await tester.pumpWidget(MaterialApp(theme:buildNeoTheme(brightness,NeoPalette.qynxCyber),home:const Scaffold(body:ProgressOverview(total:100,progress:{'uniqueAnswered':25,'correct':10,'incorrect':10})))));
   await tester.pumpAndSettle();expect(find.text('25%'),findsOneWidget);expect(find.text('Accuracy · 50%'),findsOneWidget);expect(tester.takeException(),isNull);
  }
  await tester.pumpWidget(const SizedBox.shrink());tester.view.resetPhysicalSize();tester.view.resetDevicePixelRatio();
 });
}
class _ActiveApi extends fixture.Api {
 _ActiveApi(this.parent);
 final ResultsApi parent;
 @override Future<Map<String,dynamic>> saveClock(String id,int position,int elapsed,bool paused)=>parent.saveClock(id,position,elapsed,paused);
}
