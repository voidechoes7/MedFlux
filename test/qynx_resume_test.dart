import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/presentation/qynx_home.dart';
class ResumeApi extends QynxApi {
  ResumeApi():super(SupabaseClient('https://example.supabase.co','test-anon',authOptions: const AuthClientOptions(autoRefreshToken:false)));
  int accounts=0,catalogs=0,blocksCalls=0;
  Completer<Map<String,dynamic>>? pending;
  @override Future<Map<String,dynamic>> me() {accounts++;return pending?.future ?? Future.value({'access':'owner'});}
  @override Future<Map<String,dynamic>> catalog() async {catalogs++;return {};}
  @override Future<Map<String,dynamic>> blocks() async {blocksCalls++;return {'blocks':[]};}
  @override Future<Map<String,dynamic>> profile() async => {};
  @override Future<Map<String,dynamic>> progress() async => {};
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
}
