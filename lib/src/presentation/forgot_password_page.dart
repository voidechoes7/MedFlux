import 'package:flutter/material.dart';

class ForgotPasswordPage extends StatefulWidget {
 const ForgotPasswordPage({required this.send,this.initialEmail='',super.key});
 final Future<void> Function(String email) send;
 final String initialEmail;
 @override State<ForgotPasswordPage> createState()=>_ForgotPasswordPageState();
}
class _ForgotPasswordPageState extends State<ForgotPasswordPage>{
 late final _email=TextEditingController(text:widget.initialEmail);
 bool _busy=false;String? _message;DateTime? _nextRequest;
 @override void dispose(){_email.dispose();super.dispose();}
 Future<void> _send()async{
  if(_busy)return;final email=_email.text.trim();
  if(!email.contains('@')){setState(()=>_message='Enter your email address.');return;}
  if(_nextRequest?.isAfter(DateTime.now())??false){setState(()=>_message='Please wait a minute before requesting another email.');return;}
  setState(()=>_busy=true);
  try{await widget.send(email);_nextRequest=DateTime.now().add(const Duration(seconds:60));if(mounted)setState(()=>_message='If this email belongs to a MedFlux account, a recovery link will arrive shortly. Check your inbox and spam folder. Open it to choose a new password, then return here to sign in.');}
  catch(_){if(mounted)setState(()=>_message='Unable to request the email right now. Check your connection or wait before trying again.');}
  finally{if(mounted)setState(()=>_busy=false);}
 }
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Forgot password?')),body:Center(child:SingleChildScrollView(padding:const EdgeInsets.all(24),child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:440),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
  const Text('Recover your MedFlux account'),const SizedBox(height:16),TextField(controller:_email,enabled:!_busy,keyboardType:TextInputType.emailAddress,autofillHints:const [AutofillHints.email],decoration:const InputDecoration(labelText:'Email'),onSubmitted:(_)=>_send()),const SizedBox(height:16),
  FilledButton(onPressed:_busy?null:_send,child:Text(_busy?'Please wait…':'Send recovery link')),
  if(_message!=null)Padding(padding:const EdgeInsets.only(top:16),child:Text(_message!)),
 ])))));
}
