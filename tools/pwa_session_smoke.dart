// Isolated QA only. No production URL, credentials or QYNX API are used.
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:qynx_qbank/src/data/app_lock_preferences.dart';
import 'package:qynx_qbank/src/security/lock_password_verifier.dart';
import 'package:qynx_qbank/src/presentation/web_lock_form_web.dart';
const fixtureId='11111111-1111-4111-8111-111111111111';
const fixtureUrl='https://qynx-session-fixture.invalid';
String token(String aal)=>'${base64Url.encode(utf8.encode('{"alg":"HS256"}')).replaceAll('=','')}.${base64Url.encode(utf8.encode(jsonEncode({'sub':fixtureId,'exp':4102444800,'aal':aal,'session_id':aal=='aal2'?'primary-session':'temporary-session'}))).replaceAll('=','')}.fixture';
Map<String,dynamic> session(String aal)=>{'access_token':token(aal),'refresh_token':'fixture-refresh-$aal','token_type':'bearer','expires_in':3600,'user':{'id':fixtureId,'aud':'authenticated','email':'owner@example.invalid','created_at':'2026-10-28T00:00:00Z'}};
void main()=>runApp(const MaterialApp(home:SessionSmoke()));
class SessionSmoke extends StatefulWidget{const SessionSmoke({super.key});@override State<SessionSmoke> createState()=>_SessionSmokeState();}
class _SessionSmokeState extends State<SessionSmoke>{
 late final GoTrueClient primary;
 StreamSubscription<AuthState>? changes;
 final preferences=AppLockPreferences(useWebStorage:true);
 bool ready=false,locked=true,busy=false,enabled=false;String status='Starting isolated session';
 String get assurance=>primary.currentSession?.accessToken==token('aal2')?'MFA aal2 retained':'MFA missing';
 @override void initState(){super.initState();primary=GoTrueClient(url:'$fixtureUrl/auth/v1',autoRefreshToken:false,httpClient:MockClient((r)async=>r.url.path.endsWith('/logout')?http.Response('',204):http.Response(jsonEncode(session('aal2')),200)));changes=primary.onAuthStateChange.listen((_){if(mounted)setState((){});});unawaited(start());}
 Future<void> start()async{await primary.signInWithPassword(email:'owner@example.invalid',password:'fixture');final on=await preferences.read(key:'fixture.auto')=='true';if(mounted)setState((){enabled=on;ready=true;locked=true;status='Primary owner session ready';});}
 Future<void> legacy()async{
  final client=GoTrueClient(url:'$fixtureUrl/auth/v1',autoRefreshToken:false,httpClient:MockClient((r)async=>r.url.path.endsWith('/logout')?http.Response('',204):http.Response(jsonEncode(session('aal1')),200)));
  await client.signInWithPassword(email:'owner@example.invalid',password:'fixture');
  await Future<void>.delayed(const Duration(milliseconds:150));
  await client.signOut(scope:SignOutScope.local);client.dispose();
  await Future<void>.delayed(const Duration(milliseconds:150));
  if(mounted)setState(()=>status=primary.currentSession==null?'Legacy verifier lost primary session':'Legacy session changed');
 }
 Future<void> unlock(String password)async{
  final before=primary.currentSession;if(before==null){setState(()=>status='Reset the fixture first');return;}
  setState(()=>busy=true);
  try{
   final ok=await verifyLockPassword(supabaseUrl:Uri.parse(fixtureUrl),publishableKey:'public-fixture',userId:fixtureId,email:'owner@example.invalid',password:password,primaryAccessToken:before.accessToken,httpClient:MockClient((r)async{
    if(r.url.path.endsWith('/logout')){if(r.headers['Authorization']=='Bearer ${before.accessToken}')throw StateError('Primary session revoked');return http.Response('',204);}
    if(jsonDecode(r.body)['password']!='test-pass-085')return http.Response('{}',400);
    return http.Response(jsonEncode(session('aal1')),200);
   }));
   await Future<void>.delayed(const Duration(milliseconds:200));
   final kept=primary.currentSession?.accessToken==before.accessToken&&assurance=='MFA aal2 retained';
   if(mounted)setState((){locked=!(ok&&kept);status=ok&&kept?'Original session and MFA preserved':!ok&&kept?'Wrong password; original MFA retained':'SESSION REGRESSION';});
  }catch(_){if(mounted)setState(()=>status='Verification failed safely');}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> toggle()async{await preferences.write(key:'fixture.auto',value:(!enabled).toString());if(mounted)setState(()=>enabled=!enabled);}
 @override void dispose(){changes?.cancel();primary.dispose();super.dispose();}
 @override Widget build(BuildContext context)=>Scaffold(body:Center(child:SizedBox(width:420,child:Column(mainAxisSize:MainAxisSize.min,children:[
  const Text('QYNX isolated session regression QA'),
  if(ready)...[
   Text(assurance),Text(enabled?'Persistent lock ON':'Persistent lock OFF'),Text(status),
   if(locked)WebLockForm(email:'owner@example.invalid',busy:busy,onUnlock:unlock)else const Text('Saved study session'),
   TextButton(onPressed:busy?null:toggle,child:Text(enabled?'Disable persistent lock':'Enable persistent lock')),
   TextButton(onPressed:busy?null:legacy,child:const Text('Reproduce legacy verifier')),
   TextButton(onPressed:busy?null:start,child:const Text('Reset fixture')),
  ]else const CircularProgressIndicator(),
 ]))));
}
