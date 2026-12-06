import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/presentation/enrollment_gate.dart';
import 'package:qynx_qbank/src/presentation/qynx_design.dart';
import 'package:qynx_qbank/src/security/account_entry.dart';
class KeyPasswordRecoveryPage extends StatefulWidget {
  const KeyPasswordRecoveryPage({super.key,required this.api,this.initialEmail='',this.initialUsername=''});
  final QynxApi api;final String initialEmail,initialUsername;
  @override State<KeyPasswordRecoveryPage> createState()=>_KeyPasswordRecoveryPageState();
}
class _KeyPasswordRecoveryPageState extends State<KeyPasswordRecoveryPage> with WidgetsBindingObserver {
  final _form=GlobalKey<FormState>();
  late final _email=TextEditingController(text:widget.initialEmail.isEmpty?widget.initialUsername:widget.initialEmail);
  late bool _legacy=widget.initialEmail.isNotEmpty;
  final _key=TextEditingController(),_password=TextEditingController(),_confirm=TextEditingController();
  bool _busy=false,_saved=false;String? _error,_newKey;
  @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);}
  @override void didChangeAppLifecycleState(AppLifecycleState state){if(state!=AppLifecycleState.resumed){_key.clear();_password.clear();_confirm.clear();}}
  @override void dispose(){WidgetsBinding.instance.removeObserver(this);_email.dispose();_key.dispose();_password.dispose();_confirm.dispose();_newKey=null;super.dispose();}
  Future<void> _recover()async{
    if(_busy||!_form.currentState!.validate())return;setState((){_busy=true;_error=null;});
    try{final r=await widget.api.recoverPassword(_email.text.trim(),_key.text,_password.text);if(mounted)setState(()=>_newKey=r['key'] as String);}
    on QynxApiException catch(e){if(mounted)setState(()=>_error=e.message);}
    catch(_){if(mounted)setState(()=>_error='Unable to confirm recovery. Wait five minutes and retry with your original key.');}
    finally{_password.clear();_confirm.clear();_key.clear();if(mounted)setState(()=>_busy=false);}
  }
  @override Widget build(BuildContext context)=>PopScope(canPop:!_busy&&(_newKey==null||_saved),child:Scaffold(
    appBar:AppBar(title:const Text('Recover password'),automaticallyImplyLeading:!_busy&&(_newKey==null||_saved)),
    body:QynxBackdrop(child:SafeArea(child:Center(child:SingleChildScrollView(padding:const EdgeInsets.all(22),child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:480),child:QynxPanel(child:Form(key:_form,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(_newKey==null) ...[
        Text('Use your saved recovery key',style:Theme.of(context).textTheme.titleLarge),const SizedBox(height:10),
        const Text('Enter your username and private recovery key. Your owner approval, study history and trial dates will stay the same. Recovery signs out your other MedFlux sessions.'),const SizedBox(height:18),
        TextFormField(controller:_email,autocorrect:false,
          keyboardType:_legacy?TextInputType.emailAddress:TextInputType.text,
          decoration:InputDecoration(labelText:_legacy?'Previous account email':'Username'),
          validator:_legacy?(v)=>v?.contains('@')==true?null:'Enter your previous email.':validateQynxUsername),
        TextButton(onPressed:_busy?null:()=>setState((){_legacy=!_legacy;_email.clear();}),
          child:Text(_legacy?'Use username':'Recover an older email account')),
        const SizedBox(height:12),
        TextFormField(controller:_key,obscureText:true,autocorrect:false,enableSuggestions:false,decoration:const InputDecoration(labelText:'Recovery key'),validator:(v)=>v==null||v.trim().isEmpty?'Enter your saved key.':null),const SizedBox(height:12),
        TextFormField(controller:_password,obscureText:true,autofillHints:const [AutofillHints.newPassword],decoration:const InputDecoration(labelText:'New password'),validator:(v)=>v!=null&&v.length>=12&&utf8.encode(v).length<=72?null:'Use at least 12 characters. Shorten very long passwords.'),const SizedBox(height:12),
        TextFormField(controller:_confirm,obscureText:true,decoration:const InputDecoration(labelText:'Confirm new password'),validator:(v)=>v==_password.text?null:'Passwords do not match.'),const SizedBox(height:18),
        FilledButton(onPressed:_busy?null:_recover,child:Text(_busy?'Recovering…':'Set new password')),
        const SizedBox(height:12),const Text('This recovery method is for student accounts. Owner accounts retain their separate recovery and authenticator protection.'),
      ] else ...[
        Text('Password changed',style:Theme.of(context).textTheme.titleLarge),const SizedBox(height:12),
        const Text('Save this replacement recovery key now. Your previous key no longer works. When you sign in, choose “I already saved a recovery key” and paste this key to confirm it.'),const SizedBox(height:16),
        SelectableText(_newKey!,style:const TextStyle(fontFamily:'monospace',fontSize:17)),
        TextButton.icon(onPressed:()=>copyPrivateKey(_newKey!),icon:const Icon(Icons.copy),label:const Text('Copy new key · clipboard clears after 30 seconds')),
        CheckboxListTile(contentPadding:EdgeInsets.zero,value:_saved,onChanged:(v)=>setState(()=>_saved=v??false),title:const Text('I saved my replacement key')),
        FilledButton(onPressed:_saved?()=>Navigator.pop(context):null,child:const Text('Return to sign in')),
      ],
      if(_error!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(_error!)),
    ]))))))))));
}

