import 'package:qynx_qbank/src/presentation/app_lock_gate.dart';
import 'package:qynx_qbank/src/presentation/enrollment_gate.dart';
import 'package:qynx_qbank/src/presentation/key_password_recovery_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:qynx_qbank/src/presentation/qynx_design.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/presentation/device_sessions_page.dart';

/// Personal identity controls are separate from owner user administration.
class AccountIdentityPanel extends StatelessWidget {
  const AccountIdentityPanel({required this.api,super.key});
  final QynxApi api;
  @override Widget build(BuildContext context) {
    final user=Supabase.instance.client.auth.currentUser;
    return QynxPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(children:[Icon(Icons.verified_user_outlined,color:Theme.of(context).colorScheme.primary),
        const SizedBox(width:10),Text('Sign-in & security',style:Theme.of(context).textTheme.titleLarge)]),
      const SizedBox(height:12),OutlinedButton.icon(onPressed: AppLockScope.maybeOf(context)?.settings, icon:const Icon(Icons.fingerprint), label:const Text('App lock & biometrics')),
      const SizedBox(height:18),const Text('Signed in as',style:TextStyle(fontSize:12)),
      const SizedBox(height:5),SelectableText(user?.email ?? 'No active session',style:const TextStyle(fontWeight:FontWeight.w700)),
      const SizedBox(height:8),const Text('Account email · email confirmation is not required'),
      const SizedBox(height:14),const Text('Your password is never shown. Your account and study history stay linked when the app updates.'),
      OutlinedButton.icon(onPressed:()=>Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>DeviceSessionsPage(api:api))),icon:const Icon(Icons.devices_outlined),label:const Text('Devices & sessions')),
      const SizedBox(height:14),OutlinedButton.icon(
        onPressed:()async{
          final transport=QynxApi(Supabase.instance.client);
          try{
            final status=await transport.recoveryKeyStatus();
            if(!context.mounted)return;
            if(status['exempt']==true){await showDialog<void>(context:context,barrierDismissible:false,builder:(_)=>const _PasswordDialog());}
            else{await Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>KeyPasswordRecoveryPage(api:transport,initialEmail:user?.email??'')));}
          }catch(_){if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Unable to check recovery. Reconnect and retry.')));}
          finally{transport.close();}
        },
        icon:const Icon(Icons.password_rounded),label:const Text('Change password')),
      OutlinedButton.icon(onPressed:()async{
        final transport=QynxApi(Supabase.instance.client);
        try{if(context.mounted)await Navigator.of(context).push(MaterialPageRoute<void>(builder:(page)=>Scaffold(appBar:AppBar(title:const Text('Recovery key')),body:SafeArea(child:SingleChildScrollView(padding:const EdgeInsets.all(20),child:RecoveryKeySetup(api:transport,onReady:()async{Navigator.of(page).pop();}))))));}
        finally{transport.close();}
      },icon:const Icon(Icons.key_outlined),label:const Text('Manage student recovery key')),
      OutlinedButton.icon(onPressed:() async {
        final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(
          title:const Text('Sign out on all devices?'),content:const Text('All sign-in sessions will be closed. Your study progress is kept.'),
          actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Cancel')),
            FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Sign out everywhere'))]));
        if(ok!=true) return;
        try { await Supabase.instance.client.auth.signOut(scope:SignOutScope.global); }
        catch (_) { if(context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not close all sessions. Check your connection and retry.'))); }
      },icon:const Icon(Icons.devices_outlined),label:const Text('Sign out on all devices')),
    ]));
  }
}

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog();
  @override State<_PasswordDialog> createState()=>_PasswordDialogState();
}
class _PasswordDialogState extends State<_PasswordDialog> {
  final _form=GlobalKey<FormState>();
  final _password=TextEditingController(),_confirmation=TextEditingController(),_nonce=TextEditingController();
  bool _busy=false,_sent=false;
  String? _message;
  @override void dispose(){_password.dispose();_confirmation.dispose();_nonce.dispose();super.dispose();}
  Future<void> _send() async {
    setState((){_busy=true;_message=null;});
    try {
      await Supabase.instance.client.auth.reauthenticate();
      if(mounted) setState((){_sent=true;_message='Enter the verification code sent to your email.';});
    } catch (_) {if(mounted) setState(()=>_message='Could not send verification. Sign in again and retry.');}
    finally {if(mounted) setState(()=>_busy=false);}
  }
  Future<void> _save() async {
    if(!_form.currentState!.validate() || !_sent || _busy) return;
    setState((){_busy=true;_message=null;});
    try {
      await Supabase.instance.client.auth.updateUser(UserAttributes(password:_password.text,nonce:_nonce.text.trim()));
      _password.clear();_confirmation.clear();_nonce.clear();
      if(!mounted) return;
      final messenger=ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(const SnackBar(content:Text('Password updated. Use the new password next time you sign in.')));
    } on AuthException {if(mounted) setState(()=>_message='Could not update the password. Check the code, use a new strong password, or request a new code.');}
    catch (_) {if(mounted) setState(()=>_message='Connection unavailable. Your password change was not confirmed.');}
    finally {if(mounted) setState(()=>_busy=false);}
  }
  @override Widget build(BuildContext context)=>PopScope(canPop:!_busy,child:AlertDialog(
    title:const Text('Change your password'),
    content:SingleChildScrollView(child:Form(key:_form,child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const Text('Verify your email before changing your password.'),
      TextButton.icon(onPressed:_busy?null:_send,icon:const Icon(Icons.mark_email_read_outlined),label:Text(_sent?'Send a new verification code':'Send verification code')),
      if(_sent) ...[
        TextFormField(controller:_nonce,keyboardType:TextInputType.number,autofillHints:const [AutofillHints.oneTimeCode],
          inputFormatters:[FilteringTextInputFormatter.digitsOnly],decoration:const InputDecoration(labelText:'Email verification code'),validator:(v)=>v==null||v.trim().length<6?'Enter the email code.':null),
        const SizedBox(height:12),TextFormField(controller:_password,obscureText:true,enableSuggestions:false,autocorrect:false,
          autofillHints:const [AutofillHints.newPassword],decoration:const InputDecoration(labelText:'New password · 12+ characters'),validator:(v)=>v==null||v.length<12?'Use at least 12 characters.':null),
        const SizedBox(height:12),TextFormField(controller:_confirmation,obscureText:true,enableSuggestions:false,autocorrect:false,
          decoration:const InputDecoration(labelText:'Confirm new password'),validator:(v)=>v!=_password.text?'Passwords must match.':null),
      ],
      if(_message!=null) Padding(padding:const EdgeInsets.only(top:12),child:Text(_message!)),
      if(_busy) const LinearProgressIndicator(),
    ]))),actions:[TextButton(onPressed:_busy?null:()=>Navigator.pop(context),child:const Text('Cancel')),
      FilledButton(onPressed:_busy||!_sent?null:_save,child:const Text('Update password'))]));
}
