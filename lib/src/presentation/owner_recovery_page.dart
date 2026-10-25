import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/presentation/qynx_design.dart';

class OwnerRecoveryPage extends StatefulWidget {
 const OwnerRecoveryPage({required this.api,required this.userId,required this.label,super.key});
 final QynxApi api;final String userId,label;
 @override State<OwnerRecoveryPage> createState()=>_OwnerRecoveryPageState();
}
class _OwnerRecoveryPageState extends State<OwnerRecoveryPage>{
 static const _files=MethodChannel('qynx/recovery_file');
 Map<String,dynamic> _data={};bool _busy=false;String? _message;
 @override void initState(){super.initState();_load();}
 Future<void> _load({bool capture=false}) async{
  setState((){_busy=true;_message=null;});
  try{final data=await widget.api.recovery(widget.userId,capture?'capture':'list');if(mounted)setState(()=>_data=data);}
  catch(_){if(mounted)setState(()=>_message='Could not load recovery points. Verify owner access and retry.');}
  finally{if(mounted)setState(()=>_busy=false);}
 }
 String _reason(dynamic value)=>switch(value){'owner_manual'=>'Manual recovery point','before_reset'=>'Before progress reset','before_delete_session'=>'Before session deletion','before_restore'=>'Before restoration','after_restore'=>'After restoration','finish'=>'Session completed',_=>'Automatic progress checkpoint'};
 String _date(dynamic v){final d=DateTime.tryParse('$v')?.toLocal();return d==null?'Unknown date':'${d.year}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')} ${d.hour.toString().padLeft(2,'0')}:${d.minute.toString().padLeft(2,'0')}';}
 Future<String?> _passphrase({required bool exporting}) async{
  final pass=TextEditingController(),again=TextEditingController();final form=GlobalKey<FormState>();
  try{return await showDialog<String>(context:context,builder:(c)=>AlertDialog(title:Text(exporting?'Encrypt progress backup':'Open encrypted backup'),
   content:SingleChildScrollView(child:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,children:[
    const Text('Use a separate backup passphrase of at least 20 characters. Four or more random words work well. Keep it in your password manager; QYNX does not save it.'),const SizedBox(height:14),
    TextFormField(controller:pass,obscureText:true,autocorrect:false,enableSuggestions:false,decoration:const InputDecoration(labelText:'Backup passphrase'),validator:(v)=>v==null||v.length<20?'Use at least 20 characters.':null),
    if(exporting)TextFormField(controller:again,obscureText:true,autocorrect:false,enableSuggestions:false,decoration:const InputDecoration(labelText:'Confirm passphrase'),validator:(v)=>v!=pass.text?'Passphrases must match.':null),
   ]))),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Cancel')),FilledButton(onPressed:(){if(form.currentState!.validate())Navigator.pop(c,pass.text);},child:const Text('Continue'))]));}
  finally{pass.clear();again.clear();pass.dispose();again.dispose();}
 }
 Future<void> _export(Map point) async{
  final password=await _passphrase(exporting:true);if(password==null||!mounted)return;setState(()=>_busy=true);
  try{
   final result=await widget.api.recovery(widget.userId,'export',checkpointId:point['id'] as String,passphrase:password);
   final saved=await _files.invokeMethod<bool>('save',{'filename':result['filename'],'data':jsonEncode(result['backup'])});
   if(mounted)setState(()=>_message=saved==true?'Encrypted progress backup saved.':'Save cancelled.');
  }catch(_){if(mounted)setState(()=>_message='Could not export the backup. Reconnect and retry.');}
  finally{if(mounted)setState(()=>_busy=false);}
 }
 Future<void> _restore({Map? point,Map<String,dynamic>? backup,String? passphrase}) async{
  final confirmed=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Restore missing study history?'),
   content:Text('${widget.label}\n${point==null?'Encrypted backup':_date(point['createdAt'])}\n\nMissing sessions and responses will be merged into this account. Existing responses and access time are kept. A recovery point is saved first.'),
   actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Restore missing history'))]));
  if(confirmed!=true||!mounted)return;setState(()=>_busy=true);
  try{
   final result=await widget.api.recovery(widget.userId,'restore',checkpointId:point?['id'] as String?,backup:backup,passphrase:passphrase);
   await _load();if(mounted)setState(()=>_message='Restored ${result['sessionsRestored']} sessions and ${result['answersRestored']} missing responses.');
  }catch(_){if(mounted)setState(()=>_message='Restore was not confirmed. Check the backup, passphrase and selected account, then refresh.');}
  finally{if(mounted)setState(()=>_busy=false);}
 }
 Future<void> _import() async{
  setState(()=>_busy=true);
  try{
   final text=await _files.invokeMethod<String>('open');if(text==null||!mounted)return;
   final backup=jsonDecode(text);if(backup is! Map<String,dynamic>||backup['format']!='qynx-encrypted-progress')throw const FormatException();
   final password=await _passphrase(exporting:false);if(password==null||!mounted)return;
   await _restore(backup:backup,passphrase:password);
  }catch(_){if(mounted)setState(()=>_message='Could not open this encrypted QYNX backup.');}
  finally{if(mounted)setState(()=>_busy=false);}
 }
 Widget _breakdown(String title,List rows)=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
  Text(title,style:Theme.of(context).textTheme.titleMedium),for(final row in rows.whereType<Map>().where((r)=>(r['answered'] as int? ?? 0)>0))
   ListTile(contentPadding:EdgeInsets.zero,title:Text('${row['name']}'),subtitle:Text('${row['answered']} responses · ${row['correct']} correct')),
 ]);
 @override Widget build(BuildContext context){
  final progress=_data['progress'] as Map? ?? {};final unique=progress['uniqueAnswered'] as int? ?? 0;final total=_data['totalQuestions'] as int? ?? 0;
  final points=(_data['checkpoints'] as List? ?? []).whereType<Map>();
  return Scaffold(appBar:AppBar(title:const Text('Study progress & recovery'),actions:[IconButton(tooltip:'Refresh recovery',onPressed:_busy?null:_load,icon:const Icon(Icons.refresh))]),
   body:SafeArea(child:ListView(padding:const EdgeInsets.all(20),children:[
    Text(widget.label,style:Theme.of(context).textTheme.titleLarge),const SizedBox(height:12),
    if(_busy)const LinearProgressIndicator(),if(_message!=null)Padding(padding:const EdgeInsets.symmetric(vertical:12),child:Text(_message!)),
    QynxPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
     Text(total==0?'$unique unique answered':'$unique / $total unique answered · ${(100*unique/total).round()}%',style:Theme.of(context).textTheme.titleLarge),
     Text('${progress['blocks']??0} sessions · ${progress['finishedBlocks']??0} finished'),
     Text('${progress['tutorSessions']??0} Tutor · ${progress['examSessions']??0} Exam'),
     Text('${progress['correct']??0} correct · ${progress['incorrect']??0} incorrect'),
     const SizedBox(height:12),_breakdown('By subject',progress['subjects'] as List? ?? []),_breakdown('By system',progress['systems'] as List? ?? []),
    ])),const SizedBox(height:16),
    const Text('Recovery points contain study metadata: session settings, question IDs, recorded responses, markers, saved position and time. They exclude passwords, login tokens, question text, media and private note text.'),
    const SizedBox(height:10),const Text('The latest 10 points are kept automatically. Export an encrypted file for an independent copy. Restoring never changes account access or overwrites an existing response.'),
    const SizedBox(height:14),FilledButton.icon(onPressed:_busy?null:()=>_load(capture:true),icon:const Icon(Icons.backup_outlined),label:const Text('Create recovery point now')),
    OutlinedButton.icon(onPressed:_busy?null:_import,icon:const Icon(Icons.file_open_outlined),label:const Text('Restore from encrypted file')),
    const SizedBox(height:14),for(final point in points)Padding(padding:const EdgeInsets.only(bottom:12),child:QynxPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
     Text(_date(point['createdAt']),style:Theme.of(context).textTheme.titleMedium),Text('${_reason(point['reason'])} · ${point['uniqueAnswered']??0} unique answered · ${point['sessions']??0} sessions'),
     TextButton.icon(onPressed:_busy?null:()=>_export(point),icon:const Icon(Icons.file_download_outlined),label:const Text('Export encrypted backup')),
     OutlinedButton(onPressed:_busy?null:()=>_restore(point:point),child:const Text('Restore missing history')),
    ]))),
   ])));
 }
}
