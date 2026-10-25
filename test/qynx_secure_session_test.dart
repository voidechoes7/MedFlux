import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/data/secure_session_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class Legacy extends LocalStorage {
  String? value='existing-session';
  @override Future<void> initialize() async {}
  @override Future<bool> hasAccessToken() async=>value!=null;
  @override Future<String?> accessToken() async=>value;
  @override Future<void> persistSession(String text) async{value=text;}
  @override Future<void> removePersistedSession() async{value=null;}
}
void main(){
 TestWidgetsFlutterBinding.ensureInitialized();
 const channel=MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
 final values=<String,String>{};var fail=false;
 setUp((){
  values.clear();fail=false;
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel,(call) async {
   final args=call.arguments as Map;final key=args['key'] as String?;
   if(call.method=='read') return values[key];
   if(call.method=='write') {if(fail) throw PlatformException(code:'storage-unavailable');values[key!]=args['value'] as String;}
   if(call.method=='delete') values.remove(key);
   return null;
  });
 });
 tearDown(()=>TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel,null));
 test('existing login migrates once to secure storage and sign-out removes both copies',() async {
  final old=Legacy();final storage=QynxSessionStorage(projectRef:'test',legacy:old);
  await storage.initialize();expect(old.value,isNull);expect(await storage.accessToken(),'existing-session');
  await storage.persistSession('refreshed-session');await storage.initialize();
  expect(await storage.accessToken(),'refreshed-session');
  await storage.removePersistedSession();expect(await storage.hasAccessToken(),false);expect(old.value,isNull);
 });
 test('a failed encrypted write keeps the previous login for a safe retry',() async {
  final old=Legacy();final storage=QynxSessionStorage(projectRef:'test',legacy:old);fail=true;
  await expectLater(storage.initialize(),throwsA(isA<PlatformException>()));
  expect(old.value,'existing-session');expect(values,isEmpty);
 });
}
