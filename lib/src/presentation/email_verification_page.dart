import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class EmailVerificationPage extends StatefulWidget {
 const EmailVerificationPage({required this.email,required this.verify,required this.resend,super.key});
 final String email;
 final Future<void> Function(String code) verify;
 final Future<void> Function() resend;
 @override State<EmailVerificationPage> createState()=>_EmailVerificationPageState();
}
class _EmailVerificationPageState extends State<EmailVerificationPage>{
 final _code=TextEditingController();bool _busy=false;String? _message;
 DateTime _nextResend=DateTime.now().add(const Duration(seconds:60));
 @override void dispose(){_code.clear();_code.dispose();super.dispose();}
 Future<void> _run(bool resend) async{
  if(_busy)return;
  if(resend&&DateTime.now().isBefore(_nextResend)){setState(()=>_message='Please wait a minute before requesting another code.');return;}
  if(!resend&&!RegExp(r'^\d{6}$').hasMatch(_code.text.trim())){setState(()=>_message='Enter the verification code from your email.');return;}
  setState((){_busy=true;_message=null;});
  try{
   if(resend){await widget.resend();_nextResend=DateTime.now().add(const Duration(seconds:60));if(mounted)setState(()=>_message='A new verification email was requested. Check your inbox and spam folder.');}
   else{await widget.verify(_code.text.trim());_code.clear();if(mounted)Navigator.pop(context,true);}
  }on AuthException catch(e){if(mounted)setState(()=>_message=e.statusCode=='429'?'Too many requests. Please wait before trying again.':'The code was not accepted. It may have expired or been used. Request a new code and retry.');}
  catch(_){if(mounted)setState(()=>_message='Unable to verify right now. Check your connection and retry.');}
  finally{if(mounted)setState(()=>_busy=false);}
 }
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Verify your email')),body:Center(child:SingleChildScrollView(padding:const EdgeInsets.all(24),child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:440),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
  Text('Check ${widget.email}',style:Theme.of(context).textTheme.titleLarge),const SizedBox(height:14),
  const Text('Enter the code from your MedFlux confirmation email here. Keep this page open; verification happens inside the app.'),const SizedBox(height:20),
  TextField(controller:_code,enabled:!_busy,keyboardType:TextInputType.number,autofillHints:const [AutofillHints.oneTimeCode],inputFormatters:[FilteringTextInputFormatter.digitsOnly,LengthLimitingTextInputFormatter(6)],decoration:const InputDecoration(labelText:'6-digit verification code'),onSubmitted:(_)=>_run(false)),
  const SizedBox(height:16),FilledButton(onPressed:_busy?null:()=>_run(false),child:Text(_busy?'Please wait…':'Verify email')),
  TextButton(onPressed:_busy?null:()=>_run(true),child:const Text('Resend verification code')),
  if(_message!=null)Text(_message!),
 ])))));
}
