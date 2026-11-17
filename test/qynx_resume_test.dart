import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/presentation/qynx_home.dart';
class ResumeApi extends QynxApi {
  ResumeApi():super(SupabaseClient('https://example.supabase.co','test-anon',authOptions: const AuthClientOptions(autoRefreshToken:false)));
  int accounts=0,catalogs=0,blocksCalls=0;
  Completer<Map<String,dynamic>>? pendingProfile, pendingProgress;
  Completer<Map<String,dynamic>>? pending;
  @override Future<Map<String,dynamic>> me() {accounts++;return pending?.future ?? Future.value({'access':'owner'});}
  @override Future<Map<String,dynamic>> catalog() async {catalogs++;return {};}
  @override Future<Map<String,dynamic>> blocks() async {blocksCalls++;return {'blocks':[]};}
  @override Future<Map<String,dynamic>> profile() => pendingProfile?.future ?? Future.value({});
  @override Future<Map<String,dynamic>> progress() => pendingProgress?.future ?? Future.value({});
}
void main(){
 testWidgets('transient inactive overlay does not reload dashboard', (tester) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  final api=ResumeApi();await tester.pumpWidget(MaterialApp(home:QynxHome(api:api)));await tester.pumpAndSettle();
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);await tester.pumpAndSettle();
  expect(api.accounts,1);expect(api.catalogs,1);expect(api.blocksCalls,1);
  await tester.pumpWidget(const SizedBox());
 });
 testWidgets('background resume validates access without blocking navigation or reloading catalog', (tester) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  final api=ResumeApi();await tester.pumpWidget(MaterialApp(home:QynxHome(api:api)));await tester.pumpAndSettle();
  api.pending=Completer<Map<String,dynamic>>();
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);await tester.pump();
  expect(api.accounts,2);expect(api.catalogs,1);expect(api.blocksCalls,1);
  final refresh=tester.widget<IconButton>(find.byWidgetPredicate((w)=>w is IconButton && w.tooltip=='Refresh'));
  expect(refresh.onPressed,isNotNull);
  // Repeated resume events coalesce while the access request is pending.
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);await tester.pump();expect(api.accounts,2);
  api.pending!.complete({'access':'expired'});await tester.pumpAndSettle();
  expect(find.text('Subscription required'),findsWidgets);
  await tester.pumpWidget(const SizedBox());
 });
 testWidgets('slow profile and progress never disable loaded dashboard navigation', (tester) async {
  final api=ResumeApi();
  await tester.pumpWidget(MaterialApp(home:QynxHome(api:api)));
  await tester.pumpAndSettle();
  api.pendingProfile=Completer<Map<String,dynamic>>();
  api.pendingProgress=Completer<Map<String,dynamic>>();
  await tester.tap(find.byTooltip('Refresh'));
  await tester.pump();await tester.pump(const Duration(milliseconds:100));
  for(final label in ['Find question','Start session','Refresh']) {
    final button=tester.widget<IconButton>(find.byWidgetPredicate((w)=>w is IconButton&&w.tooltip==label));
    expect(button.onPressed,isNotNull,reason:label);
  }
  // A repeated refresh reuses the pending request rather than starting five more.
  await tester.tap(find.byTooltip('Refresh'));await tester.pump();
  expect(api.accounts,2);expect(api.catalogs,2);expect(api.blocksCalls,2);
  await tester.tap(find.byTooltip('Start session'));await tester.pump();
  expect(find.text('Study mode'),findsOneWidget);
  api.pendingProgress!.complete({});api.pendingProfile!.complete({});
  await tester.pumpAndSettle();
  expect(tester.takeException(),isNull);
  await tester.pumpWidget(const SizedBox());
 });
 testWidgets('access revocation is applied while profile and progress are still pending', (tester) async {
  final api=ResumeApi();
  await tester.pumpWidget(MaterialApp(home:QynxHome(api:api)));await tester.pumpAndSettle();
  api.pending=Completer<Map<String,dynamic>>();
  api.pendingProfile=Completer<Map<String,dynamic>>();api.pendingProgress=Completer<Map<String,dynamic>>();
  await tester.tap(find.byTooltip('Refresh'));await tester.pump();
  api.pending!.complete({'access':'expired'});await tester.pump();await tester.pump(const Duration(milliseconds:100));
  expect(find.text('Subscription required'),findsWidgets);
  api.pendingProfile!.complete({});api.pendingProgress!.complete({});await tester.pumpAndSettle();
  expect(find.text('Subscription required'),findsWidgets);
  await tester.pumpWidget(const SizedBox());
 });
}
