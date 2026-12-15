import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/domain/access_summary.dart';
import 'package:qynx_qbank/src/presentation/access_session_guard.dart';
import 'package:qynx_qbank/src/presentation/profile_page.dart';
import 'package:qynx_qbank/src/presentation/qynx_home.dart';
import 'package:qynx_qbank/src/presentation/qynx_appearance.dart';
import 'package:qynx_qbank/src/presentation/device_sessions_page.dart';
import 'package:qynx_qbank/src/presentation/owner_recovery_page.dart';
import 'package:qynx_qbank/src/presentation/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'qynx_cyber_flow_test.dart' as fixture;
import 'qynx_access_ui_074_test.dart' show loadReviewFonts;

class ProfileApi extends fixture.DashboardApi {
 @override void clearStudyMemory(){}
 Map<String,dynamic>? stored;String? action;String? target;bool revoked=false,progressFailed=false;String? restoreId;int progressRequests=0;
 @override Future<Map<String,dynamic>> progress() async{progressRequests++;if(progressFailed)throw const QynxApiException('Temporary outage');return super.progress();}
 @override Future<Map<String,dynamic>> profile() async=>{'profile':stored};
 @override Future<Map<String,dynamic>> saveProfile(String name,String exam) async{stored={'displayName':name,'examGoal':exam};return {'profile':stored};}
 @override Future<Map<String,dynamic>> me() async{
  if(revoked)throw const QynxApiException('Signed out',sessionEnded:true);
  return {'access':'trial','serverTime':'2070-01-01T00:00:00Z','expiresAt':'2070-01-04T00:00:00Z'};
 }
 @override Future<Map<String,dynamic>> sessions() async=>{'sessions':[
  {'id':'current','platform':'android','current':true,'createdAt':'2070-01-01'},
  if(action!='revoke'){'id':'other','platform':'windows','current':false,'createdAt':'2070-01-01'},
 ]};
 @override Future<Map<String,dynamic>> closeSessions(String kind,{String? sessionId}) async{action=kind;target=sessionId;return {'ok':true,'currentClosed':kind=='all'||sessionId=='current'};}
 @override Future<Map<String,dynamic>> recovery(String userId,String kind,{String? checkpointId,String? passphrase,Map<String,dynamic>? backup}) async{
  if(kind=='restore'){restoreId=checkpointId;return {'ok':true,'sessionsRestored':1,'answersRestored':22};}
  return {'totalQuestions':3659,'progress':{'uniqueAnswered':22,'blocks':2,'finishedBlocks':1,'tutorSessions':1,'examSessions':1,'correct':3,'incorrect':19,'subjects':[],'systems':[]},
   'checkpoints':[{'id':'point1','createdAt':'2070-01-01','reason':'before_reset','uniqueAnswered':22,'sessions':2}]};
 }
}
void main(){
 TestWidgetsFlutterBinding.ensureInitialized();setUpAll(loadReviewFonts);
 setUp(()=>SharedPreferencesAsyncPlatform.instance=InMemorySharedPreferencesAsync.empty());
 test('trial summaries use server time and persist the fixed deadline across sign-ins',(){
  final data={'access':'trial','serverTime':'2070-01-01T00:00:00Z','expiresAt':'2070-01-04T00:00:00Z'};
  expect(accessSummary(data),'Free trial · 3 days left');data['serverTime']='2070-01-02T00:00:00Z';expect(accessSummary(data),'Free trial · 2 days left');
  data['serverTime']='2070-01-03T12:00:00Z';expect(accessSummary(data),'Free trial · Less than 1 day left');
  data['serverTime']='2070-01-04T00:00:00Z';expect(accessSummary(data),'Free trial expired');
 });
 testWidgets('onboarding requests only a nickname and exam goal, then keeps them on a new gate',(tester) async{
  final api=ProfileApi();
  await tester.pumpWidget(MaterialApp(home:ProfileGate(api:api,child:const Text('Dashboard ready'))));await tester.pumpAndSettle();
  expect(find.byType(TextFormField),findsOneWidget);expect(find.text('Name or nickname'),findsOneWidget);
  await tester.enterText(find.byType(TextFormField),'Isaías');await tester.tap(find.text('Start studying'));await tester.pumpAndSettle();
  expect(find.text('Dashboard ready'),findsOneWidget);expect(api.stored?['displayName'],'Isaías');
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(MaterialApp(home:ProfileGate(api:api,child:const Text('Dashboard ready'))));await tester.pumpAndSettle();
  expect(find.text('Dashboard ready'),findsOneWidget);expect(find.text('Name or nickname'),findsNothing);await tester.pumpWidget(const SizedBox.shrink());
 });
 testWidgets('remote session revocation signs out without calling progress reset',(tester) async{
  final api=ProfileApi();String? reason;
  await tester.pumpWidget(MaterialApp(home:AccessSessionGuard(api:api,onExpired:()async{},onEnded:(r)async{reason=r;},child:const Text('Private content'))));await tester.pumpAndSettle();
  api.revoked=true;await tester.pump(const Duration(seconds:16));await tester.pumpAndSettle();
  expect(reason,'session_closed');expect(find.text('Private content'),findsNothing);await tester.pumpWidget(const SizedBox.shrink());
 });
 testWidgets('Android and Windows sessions can be closed independently',(tester) async{
  final api=ProfileApi();
  await tester.pumpWidget(MaterialApp(home:DeviceSessionsPage(api:api,onLocalSignOut:(_)async{})));await tester.pumpAndSettle();
  expect(find.textContaining('Windows'),findsOneWidget);
  await tester.tap(find.text('Sign out session'));await tester.pumpAndSettle();await tester.tap(find.text('Sign out').last);await tester.pumpAndSettle();
  expect(api.action,'revoke');expect(api.target,'other');expect(find.textContaining('This device'),findsOneWidget);expect(find.textContaining('Windows'),findsNothing);
  await tester.pumpWidget(const SizedBox.shrink());
 });
 testWidgets('temporary progress outage preserves last confirmed totals instead of showing zero',(tester) async{
  final api=ProfileApi()..stored={'displayName':'Isaías','examGoal':'step1'};final appearance=QynxAppearance(SharedPreferencesAsync());
  await tester.pumpWidget(MaterialApp(builder:(c,child)=>QynxAppearanceScope(appearance:appearance,child:child!),home:QynxHome(api:api)));await tester.pumpAndSettle();
  await tester.scrollUntilVisible(find.textContaining('12 / 42 unique questions'),100,scrollable:find.byType(Scrollable).first);
  expect(find.textContaining('12 / 42 unique questions'),findsOneWidget);
  api.progressFailed=true;await tester.tap(find.byTooltip('Refresh'));await tester.pumpAndSettle();
  expect(api.progressRequests,2);
  expect(find.textContaining('12 / 42 unique questions'),findsOneWidget);
  // The dashboard builds cards lazily; reveal the warning before asserting it.
  final warning=find.textContaining('Progress could not refresh');
  await tester.scrollUntilVisible(warning,160,scrollable:find.byType(Scrollable).first);
  await tester.pumpAndSettle();
  expect(warning,findsOneWidget);
  api.progressFailed=false;
  await tester.tap(find.byTooltip('Refresh'));await tester.pumpAndSettle();
  expect(api.progressRequests,3);
  expect(warning,findsNothing);
  expect(tester.takeException(),isNull);
  await tester.pumpWidget(const SizedBox.shrink());
 });
 testWidgets('owner sees per-user progress and restores only after confirmation',(tester) async{
  final api=ProfileApi();await tester.pumpWidget(MaterialApp(home:OwnerRecoveryPage(api:api,userId:'subject',label:'Study account')));await tester.pumpAndSettle();
  expect(find.textContaining('22 / 3659 unique answered'),findsOneWidget);
  await tester.scrollUntilVisible(find.text('Restore missing history'),150,scrollable:find.byType(Scrollable).first);
  await tester.ensureVisible(find.widgetWithText(OutlinedButton,'Restore missing history'));await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(OutlinedButton,'Restore missing history'));await tester.pumpAndSettle();expect(api.restoreId,isNull);
  expect(find.byType(AlertDialog),findsOneWidget);
  await tester.tap(find.widgetWithText(FilledButton,'Restore missing history'));await tester.pumpAndSettle();expect(api.restoreId,'point1');
  await tester.pumpWidget(const SizedBox.shrink());
 });
 testWidgets('personal welcome and trial summary render in day and night',(tester) async{
  tester.view.physicalSize=const Size(390,844);tester.view.devicePixelRatio=1;
  for(final brightness in Brightness.values){
   final api=ProfileApi()..stored={'displayName':'Isaías','examGoal':'step1'};final key=GlobalKey();final appearance=QynxAppearance(SharedPreferencesAsync());
   await tester.pumpWidget(MaterialApp(theme:buildNeoTheme(brightness,NeoPalette.qynxCyber),builder:(c,child)=>QynxAppearanceScope(appearance:appearance,child:child!),home:RepaintBoundary(key:key,child:QynxHome(api:api))));await tester.pumpAndSettle();
   expect(find.text('Welcome, Isaías'),findsOneWidget);expect(find.text('Free trial · 3 days left'),findsWidgets);expect(tester.takeException(),isNull);
   await tester.runAsync(()async{final image=await(key.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage();final data=await image.toByteData(format:ui.ImageByteFormat.png);final path=File('build/review/076-welcome-${brightness.name}.png');await path.parent.create(recursive:true);await path.writeAsBytes(data!.buffer.asUint8List());image.dispose();});
   await tester.pumpWidget(const SizedBox.shrink());
  }
  tester.view.resetPhysicalSize();tester.view.resetDevicePixelRatio();
 });
}
