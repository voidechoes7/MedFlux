import 'dart:convert';
import 'package:qynx_qbank/src/data/app_lock_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:qynx_qbank/src/security/lock_password_verifier.dart';
void main(){
 TestWidgetsFlutterBinding.ensureInitialized();
 setUp((){SharedPreferencesAsyncPlatform.instance=InMemorySharedPreferencesAsync.empty();FlutterSecureStorage.setMockInitialValues({});});
 test('web lock preference survives a new store instance and disabling persists',()async{
  final first=AppLockPreferences(useWebStorage:true);await first.write(key:'owner.enabled',value:'true');
  expect(await AppLockPreferences(useWebStorage:true).read(key:'owner.enabled'),'true');
  await first.write(key:'owner.enabled',value:'false');
  expect(await AppLockPreferences(useWebStorage:true).read(key:'owner.enabled'),'false');
 });
 test('migrated manual lock cannot resurrect after successful unlock',()async{
  FlutterSecureStorage.setMockInitialValues({'owner.manual':'true'});
  final store=AppLockPreferences(useWebStorage:true);expect(await store.read(key:'owner.manual'),'true');
  await store.delete(key:'owner.manual');
  expect(await AppLockPreferences(useWebStorage:true).read(key:'owner.manual'),'false');
 });
 test('lock preference store refuses to persist secrets',()async{
  await expectLater(AppLockPreferences(useWebStorage:true).write(key:'owner',value:'password'),throwsArgumentError);
 });
 Future<bool> verify(http.Client client)=>verifyLockPassword(supabaseUrl:Uri.parse('https://fixture.invalid'),publishableKey:'public',userId:'owner',email:'owner@example.invalid',password:'fixture-password',primaryAccessToken:'primary-aal2',httpClient:client);
 test('password check only logs out its own temporary token, never primary AAL2',()async{
  final calls=<http.Request>[];
  final client=MockClient((r)async{calls.add(r);return r.url.path.endsWith('/token')?http.Response(jsonEncode({'access_token':'temporary-aal1','user':{'id':'owner'}}),200):http.Response('',204);});
  expect(await verify(client),true);
  expect(calls.length,2);expect(calls[0].url.queryParameters,{'grant_type':'password'});
  expect(calls[1].url.queryParameters,{'scope':'local'});
  expect(calls[1].headers['Authorization'],'Bearer temporary-aal1');
  expect(calls.any((r)=>r.headers['Authorization']=='Bearer primary-aal2'),false);
 });
 test('wrong password does not send any logout',()async{
  final calls=<String>[];final client=MockClient((r)async{calls.add(r.url.path);return http.Response('{}',400);});
  expect(await verify(client),false);expect(calls,['/auth/v1/token']);
 });
 test('account mismatch cannot unlock and still cleans up temporary session',()async{
  var logouts=0;final client=MockClient((r)async{if(r.url.path.endsWith('/logout')){logouts++;return http.Response('',204);}return http.Response(jsonEncode({'access_token':'temporary','user':{'id':'other'}}),200);});
  expect(await verify(client),false);expect(logouts,1);
 });
 test('unexpected primary token response never revokes primary session',()async{
  var calls=0;final client=MockClient((r)async{calls++;return http.Response(jsonEncode({'access_token':'primary-aal2','user':{'id':'owner'}}),200);});
  await expectLater(verify(client),throwsStateError);expect(calls,1);
 });
 test('cleanup service failure cannot silently unlock',()async{
  final client=MockClient((r)async=>r.url.path.endsWith('/token')?http.Response(jsonEncode({'access_token':'temporary','user':{'id':'owner'}}),200):http.Response('{}',503));
  await expectLater(verify(client),throwsStateError);
 });
}
