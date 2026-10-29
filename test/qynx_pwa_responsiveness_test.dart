import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/presentation/enrollment_gate.dart';
import 'package:qynx_qbank/src/presentation/qynx_home.dart';
import 'package:qynx_qbank/src/presentation/qynx_appearance.dart';

class SlowDetailsApi implements QynxApi {
  final name=Completer<Map<String,dynamic>>(),stats=Completer<Map<String,dynamic>>();
  @override Future<Map<String,dynamic>> me()async=>{'access':'owner'};
  @override Future<Map<String,dynamic>> catalog()async=>{'subjects':[],'systems':[],'availability':{'version':1,'subjectSystemCounts':[]}};
  @override Future<Map<String,dynamic>> blocks()async=>{'blocks':[]};
  @override Future<Map<String,dynamic>> profile()=>name.future;
  @override Future<Map<String,dynamic>> progress()=>stats.future;
  @override void close(){}
  @override dynamic noSuchMethod(Invocation i)=>super.noSuchMethod(i);
}
class ParallelEnrollmentApi implements QynxApi {
  final access=Completer<Map<String,dynamic>>(),recovery=Completer<Map<String,dynamic>>();
  bool recoveryStarted=false;
  @override Future<Map<String,dynamic>> me()=>access.future;
  @override Future<Map<String,dynamic>> recoveryKeyStatus(){recoveryStarted=true;return recovery.future;}
  @override dynamic noSuchMethod(Invocation i)=>super.noSuchMethod(i);
}
class HungClient extends http.BaseClient {
  bool aborted=false;int calls=0;
  @override Future<http.StreamedResponse> send(http.BaseRequest request) async {
    calls++;
    expect(request,isA<http.AbortableRequest>());
    (request as http.AbortableRequest).abortTrigger!.then((_){aborted=true;});
    return Completer<http.StreamedResponse>().future;
  }
}
Future<SupabaseClient> account()async{
 final client=SupabaseClient('https://perf-fixture.invalid','sb_publishable_test',authOptions:const AuthClientOptions(autoRefreshToken:false),
  httpClient:MockClient((_)async=>http.Response(jsonEncode({'access_token':'eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiJzdHVkZW50IiwiZXhwIjo0MTAyNDQ0ODAwfQ.test-signature','refresh_token':'fixture-refresh','token_type':'bearer','expires_in':3600,'user':{'id':'student','aud':'authenticated','email':'student@example.invalid','created_at':'2026-10-29T00:00:00Z'}}),200)));
 await client.auth.signInWithPassword(email:'student@example.invalid',password:'fixture-only-password');return client;
}
void main(){
 testWidgets('dashboard controls respond while profile and progress stay pending for a minute',(tester)async{
  SharedPreferencesAsyncPlatform.instance=InMemorySharedPreferencesAsync.empty();
  final api=SlowDetailsApi(),appearance=QynxAppearance(SharedPreferencesAsync());
  await tester.pumpWidget(MaterialApp(builder:(c,child)=>QynxAppearanceScope(appearance:appearance,child:child!),home:QynxHome(api:api)));
  await tester.pump();await tester.pump(const Duration(milliseconds:100));
  expect(tester.widget<IconButton>(find.byTooltip('Start session')).onPressed,isNotNull);
  expect(tester.widget<IconButton>(find.byTooltip('Find question')).onPressed,isNotNull);
  await tester.pump(const Duration(seconds:61));
  expect(tester.widget<IconButton>(find.byTooltip('Start session')).onPressed,isNotNull);
  api.name.complete({'profile':{'displayName':'Fast owner','examGoal':'step1'}});api.stats.complete({'correct':0,'incorrect':0,'subjects':[],'systems':[]});
  await tester.pumpAndSettle();expect(find.text('Welcome, Fast owner'),findsOneWidget);
  expect(tester.takeException(),isNull);await tester.pumpWidget(const SizedBox.shrink());
 });
 testWidgets('enrollment checks run together and still require BOTH successful results',(tester)async{
  final api=ParallelEnrollmentApi();
  await tester.pumpWidget(MaterialApp(home:EnrollmentGate(api:api,email:'student@example.invalid',onSignOut:()async{},child:const Text('Verified private app'))));
  expect(api.recoveryStarted,true);expect(find.text('Verified private app'),findsNothing);
  api.access.complete({'access':'trial'});await tester.pump();expect(find.text('Verified private app'),findsNothing);
  api.recovery.complete({'ready':true});await tester.pumpAndSettle();expect(find.text('Verified private app'),findsOneWidget);
  await tester.pumpWidget(const SizedBox.shrink());
 });
 test('identical simultaneous reads share one request but completed reads are revalidated',()async{
  final client=await account();var calls=0;var response=Completer<http.Response>();
  final api=QynxApi(client,httpClient:MockClient((_) {calls++;return response.future;}),readTimeout:const Duration(seconds:2));
  final first=api.me(),second=api.me();await Future<void>.delayed(Duration.zero);
  expect(calls,1);response.complete(http.Response('{"access":"owner"}',200));
  await Future.wait([first,second]);response=Completer<http.Response>();final fresh=api.me();await Future<void>.delayed(Duration.zero);
  expect(calls,2);response.complete(http.Response('{"access":"none"}',200));expect((await fresh)['access'],'none');
  api.close();unawaited(client.dispose());
 });
 test('a stalled web read aborts within its total budget without signing out or repeated retries',()async{
  final client=await account(),transport=HungClient();final token=client.auth.currentSession!.accessToken;
  final api=QynxApi(client,httpClient:transport,readTimeout:const Duration(milliseconds:25));
  await expectLater(api.me(),throwsA(isA<QynxApiException>().having((e)=>e.retryable,'retryable',true)));
  await Future<void>.delayed(Duration.zero);expect(transport.aborted,true);expect(transport.calls,1);
  expect(client.auth.currentSession!.accessToken,token);api.close();unawaited(client.dispose());
 });
}
