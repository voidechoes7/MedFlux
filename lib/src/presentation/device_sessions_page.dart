import 'package:flutter/material.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/presentation/qynx_design.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class DeviceSessionsPage extends StatefulWidget {
 const DeviceSessionsPage({required this.api,this.onLocalSignOut,super.key});
 final QynxApi api;final Future<void> Function(String action)? onLocalSignOut;
 @override State<DeviceSessionsPage> createState()=>_DeviceSessionsPageState();
}
class _DeviceSessionsPageState extends State<DeviceSessionsPage>{
 List<Map> _sessions=[];bool _busy=false;String? _error;
 @override void initState(){super.initState();_load();}
 Future<void> _load() async{
  setState((){_busy=true;_error=null;});
  try{final data=await widget.api.sessions();if(mounted)setState(()=>_sessions=(data['sessions'] as List? ?? []).whereType<Map>().toList());}
  catch(_){if(mounted)setState(()=>_error='Could not load sessions. Reconnect and retry.');}
  finally{if(mounted)setState(()=>_busy=false);}
 }
 String _platform(dynamic value)=>switch(value){'android'=>'Android','windows'=>'Windows','ios'=>'iOS','macos'=>'macOS','linux'=>'Linux','web'=>'Browser',_=>'MedFlux device'};
 String _date(dynamic value){final d=DateTime.tryParse('$value')?.toLocal();return d==null?'Not available':'${d.year}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')} ${d.hour.toString().padLeft(2,'0')}:${d.minute.toString().padLeft(2,'0')}';}
 Future<void> _close(String action,{Map? session}) async{
  final label=action=='all'?'all devices':action=='others'?'all other devices':session?['current']==true?'this device':'this device session';
  final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:Text('Sign out $label?'),
   content:const Text('Study progress stays in your account. MedFlux access ends for the selected sessions.'),
   actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Sign out'))]));
  if(ok!=true||!mounted)return;setState(()=>_busy=true);
  try{
   final result=await widget.api.closeSessions(action,sessionId:session?['id'] as String?);
   if(action=='all'||action=='others'||result['currentClosed']==true){
    if(widget.onLocalSignOut!=null){await widget.onLocalSignOut!(action);}else{
     await Supabase.instance.client.auth.signOut(scope:action=='all'?SignOutScope.global:action=='others'?SignOutScope.others:SignOutScope.local);
    }
   }
   if(mounted&&result['currentClosed']!=true)await _load();
  }catch(_){if(mounted)setState(()=>_error='The request could not be confirmed. Refresh sessions before retrying.');}
  finally{if(mounted)setState(()=>_busy=false);}
 }
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Devices & sessions'),actions:[IconButton(tooltip:'Refresh sessions',onPressed:_busy?null:_load,icon:const Icon(Icons.refresh))]),
  body:SafeArea(child:ListView(padding:const EdgeInsets.all(20),children:[
   const Text('Your study history follows your account across devices. Signing out never resets progress.'),const SizedBox(height:16),
   if(_busy)const LinearProgressIndicator(),if(_error!=null)Text(_error!),
   for(final session in _sessions)Padding(padding:const EdgeInsets.only(top:12),child:QynxPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    ListTile(contentPadding:EdgeInsets.zero,leading:Icon(session['platform']=='windows'?Icons.computer:Icons.devices_outlined),
     title:Text('${_platform(session['platform'])} ${session['current']==true?'· This device':''}'),
     subtitle:Text('Signed in: ${_date(session['createdAt'])}\nLast activity: ${_date(session['lastSeen'])}')),
    OutlinedButton(onPressed:_busy?null:()=>_close('revoke',session:session),child:Text(session['current']==true?'Sign out this device':'Sign out session')),
   ]))),const SizedBox(height:20),
   OutlinedButton(onPressed:_busy?null:()=>_close('others'),child:const Text('Sign out other devices')),
   OutlinedButton(onPressed:_busy?null:()=>_close('all'),child:const Text('Sign out all devices')),
  ])));
}
