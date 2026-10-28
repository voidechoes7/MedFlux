import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/presentation/owner_signup_notices.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
class NoticeApi implements QynxApi {
 String access='owner';int lists=0;
 @override Future<Map<String,dynamic>> me() async=>{'access':access};
 @override Future<Map<String,dynamic>> trialRequests() async {lists++;return {'requests':[{'userId':'student-1','status':'pending','email':'private@example.invalid'}]};}
 @override dynamic noSuchMethod(Invocation i)=>super.noSuchMethod(i);
}
void main(){
 setUp(()=>SharedPreferencesAsyncPlatform.instance=InMemorySharedPreferencesAsync.empty());
 testWidgets('owner sees generic signup notice, can dismiss without approving',(tester) async {
  final api=NoticeApi();
  await tester.pumpWidget(MaterialApp(home:OwnerSignupNotices(api:api,userId:'owner',child:const Scaffold(body:Text('Home')))));
  await tester.pumpAndSettle();
  expect(find.text('1 registration(s) awaiting your approval'),findsOneWidget);
  expect(find.textContaining('private@example'),findsNothing);
  await tester.tap(find.byTooltip('Dismiss notice'));await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds:16));await tester.pumpAndSettle();
  expect(find.text('1 registration(s) awaiting your approval'),findsNothing);
  await tester.pumpWidget(const SizedBox());
 });
 testWidgets('student never queries owner inbox',(tester) async {
  final api=NoticeApi()..access='paid';
  await tester.pumpWidget(MaterialApp(home:OwnerSignupNotices(api:api,userId:'student',child:const Scaffold())));
  await tester.pumpAndSettle();expect(api.lists,0);
  expect(find.textContaining('awaiting your approval'),findsNothing);
  await tester.pumpWidget(const SizedBox());
 });
}
