import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/domain/access_deadline.dart';
import 'package:qynx_qbank/src/presentation/access_session_guard.dart';
import 'package:qynx_qbank/src/presentation/qynx_home.dart';
import 'package:qynx_qbank/src/presentation/qynx_appearance.dart';
import 'package:qynx_qbank/src/presentation/review_sessions.dart';
import 'package:qynx_qbank/src/presentation/theme.dart';
import 'package:qynx_qbank/src/presentation/qynx_design.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'qynx_cyber_flow_test.dart' as fixture;

Future<void> loadReviewFonts() async {
 final root=Platform.environment['FLUTTER_ROOT'];
 if(root==null) return;
 final dir=Directory('$root/bin/cache/artifacts/material_fonts');
 if(!dir.existsSync()) return;
 final files=dir.listSync(recursive:true).whereType<File>().toList();
 final roboto=files.where((f)=>f.path.contains('Roboto-Regular')&&f.path.endsWith('.ttf')).firstOrNull;
 final icons=files.where((f)=>f.path.endsWith('MaterialIcons-Regular.otf')).firstOrNull;
 for(final entry in [(roboto,'Roboto'),(icons,'MaterialIcons')]) {
  if(entry.$1==null) continue;
  final loader=FontLoader(entry.$2)..addFont(Future.value(ByteData.sublistView(entry.$1!.readAsBytesSync())));
  await loader.load();
 }
}
class AccessApi implements QynxApi {
 String access='paid';int resets=0;final bool short;
 AccessApi({this.short=false});
 @override Future<Map<String,dynamic>> me() async=>{'access':access,'serverTime':'2070-01-01T00:00:00Z','expiresAt':short?'2070-01-01T00:00:02Z':'2070-01-02T00:00:00Z'};
 @override void clearStudyMemory(){}
 @override Future<Map<String,dynamic>> resetProgress() async {resets++;return {};}
 @override dynamic noSuchMethod(Invocation i)=>super.noSuchMethod(i);
}
void main(){
 TestWidgetsFlutterBinding.ensureInitialized();
 setUpAll(loadReviewFonts);
 setUp(()=>SharedPreferencesAsyncPlatform.instance=InMemorySharedPreferencesAsync.empty());
 test('custom owner access supports half-hour, one-hour, day and calendar-month replacement',(){
  expect(parseOwnerDuration('30','minutes'),{'seconds':1800});expect(parseOwnerDuration('1','hours'),{'seconds':3600});
  expect(parseOwnerDuration('1','days'),{'seconds':86400});expect(parseOwnerDuration('12','months'),{'months':12});
  for(final input in ['0','-1','abc','1.5']) expect(parseOwnerDuration(input,'minutes'),isNull);
  expect(parseOwnerDuration('121','months'),isNull);
 });
 test('remaining access follows server time and owner access has no deadline',(){
  final clock=AccessClock(ticking:false);clock.sync('2070-01-01T00:00:00Z');
  expect(clock.remaining('2070-01-01T01:00:00Z').inMinutes,inInclusiveRange(59,60));
  expect(accessRemaining({'access':'owner'},clock),'Owner · unlimited');
  expect(accessRemaining({'access':'paid','expiresAt':'2069-01-01T00:00:00Z'},clock),contains('Expired'));
  clock.dispose();
 });
 testWidgets('expiry blocks content and invokes logout once without resetting progress',(tester) async {
  final api=AccessApi(short:true);var ended=0;
  await tester.pumpWidget(MaterialApp(home:AccessSessionGuard(api:api,onExpired:() async {ended++;},child:const Scaffold(body:Text('Private study')))));
  await tester.pumpAndSettle();expect(find.text('Private study'),findsOneWidget);
  await tester.pump(const Duration(seconds:3));await tester.pumpAndSettle();
  expect(ended,1);expect(find.text('Private study'),findsNothing);expect(find.textContaining('Approval needed'),findsOneWidget);expect(api.resets,0);
  await tester.pumpWidget(const SizedBox.shrink());
 });
 testWidgets('remote revocation is enforced on the next access refresh',(tester) async {
  final api=AccessApi();var ended=0;
  await tester.pumpWidget(MaterialApp(home:AccessSessionGuard(api:api,onExpired:() async {ended++;},child:const Text('Private study'))));
  await tester.pumpAndSettle();api.access='none';await tester.pump(const Duration(seconds:16));await tester.pumpAndSettle();
  expect(ended,1);expect(api.resets,0);expect(find.text('Private study'),findsNothing);await tester.pumpWidget(const SizedBox.shrink());
 });
 testWidgets('both Start session entry points open the existing test builder',(tester) async {
  final appearance=QynxAppearance(SharedPreferencesAsync());
  await tester.pumpWidget(MaterialApp(builder:(c,child)=>QynxAppearanceScope(appearance:appearance,child:child!),home:QynxHome(api:fixture.DashboardApi())));
  await tester.pumpAndSettle();expect(find.text('Start session  →'),findsOneWidget);
  await tester.drag(find.byType(ListView).first,const Offset(0,-260));await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('Start session'));await tester.pumpAndSettle();expect(find.text('Study mode'),findsOneWidget);
  await tester.pumpWidget(const SizedBox.shrink());
 });
 testWidgets('review groups sessions by date and orders questions inside a session',(tester) async {
  String? selected;int? position;
  await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:ReviewSessions(
   items:[{'blockId':'old','position':1,'sourceId':44,'correct':false},{'blockId':'new','position':2,'sourceId':33,'correct':false},{'blockId':'new','position':0,'sourceId':11,'correct':false}],
   blocks:[{'id':'old','mode':'tutor','size':10,'createdAt':'2026-01-01T00:00:00Z'},{'id':'new','mode':'exam','size':20,'status':'finished','createdAt':'2026-02-01T00:00:00Z'}],
   onOpen:(id,pos){selected=id;position=pos;})))));
  await tester.pumpAndSettle();
  expect(tester.getTopLeft(find.textContaining('Exam session')).dy,lessThan(tester.getTopLeft(find.textContaining('Tutor session')).dy));
  await tester.tap(find.textContaining('Exam session'));await tester.pumpAndSettle();
  expect(tester.getTopLeft(find.text('QID 11')).dy,lessThan(tester.getTopLeft(find.text('QID 33')).dy));
  await tester.tap(find.text('QID 33'));expect(selected,'new');expect(position,2);expect(tester.takeException(),isNull);
  await tester.pumpWidget(const SizedBox.shrink());
 });
 testWidgets('compact dock and session groups render at phone width in both modes',(tester) async {
  tester.view.physicalSize=const Size(390,844);tester.view.devicePixelRatio=1;
  for(final brightness in Brightness.values){
   final key=GlobalKey();
   await tester.pumpWidget(MaterialApp(theme:buildNeoTheme(brightness,NeoPalette.qynxCyber),home:RepaintBoundary(key:key,child:Scaffold(
    appBar:AppBar(title:const Text('Review')),bottomNavigationBar:QynxDock(selected:null,onSelect:(_){}),
    body:ReviewSessions(items:[{'blockId':'one','position':0,'sourceId':1498,'correct':false,'createdAt':'2026-10-25T14:00:00Z','blockMode':'exam','blockSize':40,'blockStatus':'finished'}],blocks:const [],onOpen:(_ ,__ ){})))));
   await tester.pumpAndSettle();expect(tester.takeException(),isNull);
   await tester.runAsync(() async {
    final image=await (key.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage();final bytes=await image.toByteData(format:ui.ImageByteFormat.png);
    final file=File('build/review/074-review-${brightness.name}.png');await file.parent.create(recursive:true);await file.writeAsBytes(bytes!.buffer.asUint8List());image.dispose();
   });
  }
  await tester.pumpWidget(const SizedBox.shrink());tester.view.resetPhysicalSize();tester.view.resetDevicePixelRatio();
 });
}
