import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/domain/explanation_parts.dart';
import 'package:qynx_qbank/src/presentation/qynx_appearance.dart';
import 'package:qynx_qbank/src/presentation/study_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class Api implements QynxApi {
  @override DateTime? get accessExpiresAt=>null;

  String mode='exam';
  final clocks=<List<Object>>[];
  @override Future<Map<String,dynamic>> block(String id) async => {'id':id,'mode':mode,'size':20,'status':'active','elapsedSeconds':120,'currentPosition':2,'attempts':[]};
  @override Future<Map<String,dynamic>> question(String id,int position) async => {'position':position,'sourceId':55,'stemHtml':'<p>A clinical stem</p>','choices':[{'id':4,'html':'<table><tbody><tr><td>Respiratory rate increased</td><td>Tidal volume decreased</td></tr></tbody></table>'},{'id':8,'html':'<p>Option two</p>'}]};
  @override Future<Map<String,dynamic>> saveClock(String id,int position,int elapsed,bool paused) async {clocks.add([position,elapsed,paused]); return {};}
  @override Future<Map<String,dynamic>> answer(String id,int position,int selected) async => {'correctAnswerId':8,'explanationHtml':'<p>Clinical explanation</p><p><b>Educational objective:</b> The key learning point.</p>'};
  @override void clearStudyMemory() {}
  @override Future<void> warmBlock(String id) async {}
  @override Future<void> preloadImages(String id,int position) async {}
  @override Future<void> renewStudyLease() async {}
  @override dynamic noSuchMethod(Invocation i)=>super.noSuchMethod(i);
}
class MediaApi extends Api {
  final reads=<String,int>{};
  static const stem='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
  static const choice='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
  static const explanation='cccccccc-cccc-4ccc-8ccc-cccccccccccc';
  static const gallery='dddddddd-dddd-4ddd-8ddd-dddddddddddd';
  @override Future<Map<String,dynamic>> question(String id,int position) async=>{
    'position':position,'sourceId':13911,'stemHtml':'<p>Unlabelled clinical image</p><img src="qynx-media:$stem"><p>${List.filled(8,'Clinical information.').join(' ')}</p>',
    'choices':[{'id':4,'html':'<p>Image choice</p><img src="qynx-media:$choice">'},{'id':8,'html':'<p>Another choice</p>'}],
    'attachedMediaIds':[],'media':[for(final i in [stem,choice]) {'id':i,'mime':'image/png'}]};
  @override Future<Map<String,dynamic>> answer(String id,int position,int selected) async=>{
    'correctAnswerId':8,'explanationHtml':'<p>Clinical explanation</p><img src="qynx-media:$explanation"><p><b>Educational objective:</b> The key learning point.</p>',
    'attachedMediaIds':[gallery],'media':[{'id':gallery,'mime':'image/png'}]};
  @override Future<Uint8List> media(String id,int position,String mediaId,{int? start}) async {
    reads.update(mediaId,(n)=>n+1,ifAbsent:()=>1);
    return base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAFElEQVR4nGNkyFvAgA0wYRUdtBIA1zwBHsCMcm4AAAAASUVORK5CYII=');
  }
}
class ExpiredApi extends Api {
  @override DateTime? get accessExpiresAt=>DateTime.now().subtract(const Duration(seconds:1));
}
class TestStopwatch implements Stopwatch {
  int ms=0;
  @override bool isRunning=false;
  void advance(int value){if(isRunning) ms+=value;}
  @override int get elapsedMilliseconds=>ms;
  @override void start(){isRunning=true;}
  @override void stop(){isRunning=false;}
  @override void reset(){ms=0;}
  @override dynamic noSuchMethod(Invocation i)=>super.noSuchMethod(i);
}
Future<void> open(WidgetTester tester,Api api,{Stopwatch? stopwatch}) async {
  tester.view.physicalSize=const Size(390,844); tester.view.devicePixelRatio=1;
  SharedPreferencesAsyncPlatform.instance=InMemorySharedPreferencesAsync.empty();
  final appearance=QynxAppearance(SharedPreferencesAsync());
  await tester.pumpWidget(MaterialApp(builder:(c,child)=>QynxAppearanceScope(appearance:appearance,child:child!),home:StudyPage(blockId:'clock-test',api:api,stopwatch:stopwatch)));
  await tester.pumpAndSettle();
}
void main(){
  test('objective is highlighted separately without losing explanation',(){
    final parts=ExplanationParts.parse('<p>Main explanation</p><p><b>Educational objective:</b> Learn this.</p>');
    expect(parts.body,contains('Main explanation')); expect(parts.body, isNot(contains('Learn this')));
    expect(parts.objective,contains('Learn this'));
  });
  testWidgets('exam restores a 28 minute countdown and pauses without consuming time',(tester) async {
    final api=Api(); final clock=TestStopwatch(); await open(tester,api,stopwatch:clock);
    expect(find.text('28:00'),findsOneWidget); expect(find.text('Question 3 / 20'),findsOneWidget);
    await tester.tap(find.byTooltip('Pause session')); await tester.pumpAndSettle();
    clock.advance(12000);
    await tester.pump(const Duration(seconds:12));
    expect(find.text('28:00'),findsOneWidget); expect(find.text('Session paused'),findsOneWidget);
    expect(api.clocks.last[2],true);
    await tester.tap(find.text('Resume session')); await tester.pumpAndSettle();
    clock.advance(3000);
    await tester.pump(const Duration(seconds:3)); await tester.pump();
    expect(find.text('27:57'),findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    tester.view.resetPhysicalSize(); tester.view.resetDevicePixelRatio();
  });
  testWidgets('wrong choice names the student answer and the distinct correct answer',(tester) async {
    final api=Api()..mode='tutor'; await open(tester,api);
    expect(find.textContaining('Respiratory rate increased',findRichText:true),findsOneWidget);
    expect(find.textContaining('Tidal volume decreased',findRichText:true),findsOneWidget);
    await tester.tap(find.text('A')); await tester.pump();
    await tester.tap(find.text('Submit answer')); await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Incorrect answer'),200,scrollable:find.byType(Scrollable).first);
    expect(find.text('Your answer: A'),findsOneWidget); expect(find.text('Correct answer: B'),findsOneWidget);
    await tester.scrollUntilVisible(find.text('Educational objective'),200,scrollable:find.byType(Scrollable).first);
    expect(find.text('Educational objective'),findsOneWidget); expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink()); tester.view.resetPhysicalSize(); tester.view.resetDevicePixelRatio();
  });
  testWidgets('only clinical and choice images load before answering; feedback media stays stable when scrolling',(tester) async {
    final api=MediaApi()..mode='tutor';await open(tester,api);
    await tester.scrollUntilVisible(find.text('A'),200,scrollable:find.byType(Scrollable).first);
    // The floating glass bar intentionally overlaps the reading viewport.
    // Bring the option above that bar before tapping its actual touch target.
    await tester.drag(find.byType(Scrollable).first,const Offset(0,-180));
    await tester.pumpAndSettle();
    expect(api.reads.containsKey(MediaApi.stem),true);expect(api.reads.containsKey(MediaApi.choice),true);
    expect(api.reads.containsKey(MediaApi.explanation),false);expect(api.reads.containsKey(MediaApi.gallery),false);
    await tester.tap(find.text('A'));await tester.pump();
    await tester.tap(find.text('Submit answer'));await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Educational objective'),200,scrollable:find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(api.reads.containsKey(MediaApi.explanation),true);expect(api.reads.containsKey(MediaApi.gallery),true);
    await tester.scrollUntilVisible(find.text('Unlabelled clinical image'),-250,scrollable:find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(api.reads[MediaApi.stem],1);expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());tester.view.resetPhysicalSize();tester.view.resetDevicePixelRatio();
  });
  testWidgets('an open cached question is hidden at the access deadline',(tester) async {
    await open(tester,ExpiredApi());await tester.pump(const Duration(seconds:1));await tester.pump();
    expect(find.textContaining('Your study access has expired.'),findsOneWidget);
    expect(find.textContaining('A clinical stem'),findsNothing);expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());tester.view.resetPhysicalSize();tester.view.resetDevicePixelRatio();
  });

}
