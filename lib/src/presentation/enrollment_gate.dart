import 'dart:async';
import 'package:flutter/material.dart';
import 'package:qynx_qbank/src/presentation/offline_library_page.dart';
import 'package:flutter/services.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/presentation/qynx_design.dart';

Future<void> copyPrivateKey(String key) async {
  await Clipboard.setData(ClipboardData(text:key));
  // Do not erase something the user copies afterward.
  Timer(const Duration(seconds:30),() async {
    try {if((await Clipboard.getData(Clipboard.kTextPlain))?.text==key) await Clipboard.setData(const ClipboardData(text:''));}catch(_) { /* OS clipboard may be unavailable. */ }
  });
}

class EnrollmentGate extends StatefulWidget {
  const EnrollmentGate({super.key,required this.api,required this.email,required this.onSignOut,
    required this.child,this.offlineLibraryAccountId});
  final QynxApi api; final String email;final Future<void> Function() onSignOut;final Widget child;
  final String? offlineLibraryAccountId;
  @override State<EnrollmentGate> createState()=>_EnrollmentGateState();
}
class _EnrollmentGateState extends State<EnrollmentGate> with WidgetsBindingObserver {
  Map<String,dynamic>? _access,_recovery;
  String? _error;bool _loading=false,_visible=true;Timer? _timer;
  @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);unawaited(_refresh());_timer=Timer.periodic(const Duration(seconds:15),(_){if(_visible)unawaited(_refresh());});}
  @override void dispose(){_timer?.cancel();WidgetsBinding.instance.removeObserver(this);super.dispose();}
  @override void didChangeAppLifecycleState(AppLifecycleState state){_visible=state==AppLifecycleState.resumed;if(_visible)unawaited(_refresh());}
  Future<void> _refresh() async {
    if(_loading)return;_loading=true;
    try {
      final access=await widget.api.me(),recovery=await widget.api.recoveryKeyStatus();
      if(mounted)setState((){_access=access;_recovery=recovery;_error=null;});
    }on QynxApiException catch(e){if(e.sessionEnded){await widget.onSignOut();return;}if(mounted)setState(()=>_error=e.message);}
    catch(_){if(mounted)setState(()=>_error='Unable to check your account. Reconnect and retry.');}
    finally{_loading=false;}
  }
  @override Widget build(BuildContext context){
    // Restored credentials may be stale or remotely revoked. Keep account
    // identity out of paint and semantics until the server accepts the session.
    if (_access == null || _recovery == null) {
      return Scaffold(body: SafeArea(
      child: Center(child: SingleChildScrollView(padding: const EdgeInsets.all(28),
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.lock_outline_rounded, size: 42),
            const SizedBox(height: 18),
            Text('Opening MedFlux securely', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            if (_error == null) const CircularProgressIndicator()
            else const Text('Your session could not be verified. Reconnect and retry.', textAlign: TextAlign.center),
            if (_error != null) TextButton(onPressed: _refresh, child: const Text('Retry')),
            TextButton(onPressed: () => openOfflineStudyLibrary(context, accountId: widget.offlineLibraryAccountId),
              child: const Text('Open offline study library')),
            TextButton(onPressed: widget.onSignOut, child: const Text('Go to sign in')),
          ]))))));
    }
    if(_recovery?['ready']==true&&['owner','paid','trial'].contains(_access?['access']))return widget.child;
    return Scaffold(appBar:AppBar(title:const Text('Your MedFlux account'),actions:[IconButton(tooltip:'Sign out',onPressed:widget.onSignOut,icon:const Icon(Icons.logout))]),
      body:QynxBackdrop(child:SafeArea(child:Center(child:SingleChildScrollView(padding:const EdgeInsets.all(22),child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:520),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text(widget.email,style:Theme.of(context).textTheme.titleMedium),const SizedBox(height:16),
        if(_access==null||_recovery==null) ...[const LinearProgressIndicator(),const SizedBox(height:14)],
        if(_recovery!=null&&_recovery!['ready']!=true) RecoveryKeySetup(api:widget.api,onReady:_refresh),
        if(_access!=null&&!['owner','paid','trial'].contains(_access!['access'])) ...[
          const SizedBox(height:18),TrialEntry(api:widget.api,onRedeemed:_refresh),
        ],
        if(_error!=null) Padding(padding:const EdgeInsets.symmetric(vertical:16),child:Text(_error!)),
        TextButton.icon(onPressed:_refresh,icon:const Icon(Icons.refresh),label:const Text('Refresh account')),
      ])))))));
  }
}

class RecoveryKeySetup extends StatefulWidget {
  const RecoveryKeySetup({super.key,required this.api,required this.onReady});
  final QynxApi api;final Future<void> Function() onReady;
  @override State<RecoveryKeySetup> createState()=>_RecoveryKeySetupState();
}
class _RecoveryKeySetupState extends State<RecoveryKeySetup> with WidgetsBindingObserver {
  final _password=TextEditingController(),_savedKey=TextEditingController();
  String? _key,_error;bool _busy=false,_saved=false,_useSaved=false;
  @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);}
  @override void didChangeAppLifecycleState(AppLifecycleState state){if(state!=AppLifecycleState.resumed){_password.clear();_savedKey.clear();}}
  @override void dispose(){WidgetsBinding.instance.removeObserver(this);_password.dispose();_savedKey.dispose();_key=null;super.dispose();}
  Future<void> _act() async {
    if(_busy)return;setState((){_busy=true;_error=null;});
    try {
      if(_key!=null||_useSaved){
        if(_key!=null&&!_saved)throw const QynxApiException('Confirm you saved your key first.');
        await widget.api.acknowledgeRecoveryKey(_key??_savedKey.text);_key=null;await widget.onReady();
      } else {
        if(_password.text.isEmpty)throw const QynxApiException('Enter your current password.');
        final r=await widget.api.issueRecoveryKey(_password.text);_password.clear();if(mounted)setState(()=>_key=r['key'] as String);
      }
    }on QynxApiException catch(e){if(mounted)setState(()=>_error=e.message);}
    catch(_){if(mounted)setState(()=>_error='Unable to prepare recovery. Reconnect and retry.');}
    finally{_password.clear();if(mounted)setState(()=>_busy=false);}
  }
  @override Widget build(BuildContext context)=>QynxPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Text('Save your recovery key',style:Theme.of(context).textTheme.titleLarge),const SizedBox(height:10),
    const Text('MedFlux does not send password reset emails. Keep this key in a password manager. Anyone with it and your username can reset your password. If you lose both your password and key, automatic recovery is unavailable.'),
    const SizedBox(height:16),
    if(_key!=null) ...[
      SelectableText(_key!,key:const ValueKey('recovery-key'),style:const TextStyle(fontFamily:'monospace',fontSize:17)),
      TextButton.icon(onPressed:()=>copyPrivateKey(_key!),icon:const Icon(Icons.copy),label:const Text('Copy key · clipboard clears after 30 seconds')),
      CheckboxListTile(contentPadding:EdgeInsets.zero,value:_saved,onChanged:_busy?null:(v)=>setState(()=>_saved=v??false),title:const Text('I saved this key somewhere private')),
    ] else ...[
      if(_useSaved) TextField(controller:_savedKey,obscureText:true,autocorrect:false,enableSuggestions:false,decoration:const InputDecoration(labelText:'Saved recovery key'))
      else TextField(controller:_password,obscureText:true,autofillHints:const [AutofillHints.password],decoration:const InputDecoration(labelText:'Current password')),
      TextButton(onPressed:_busy?null:()=>setState(()=>_useSaved=!_useSaved),child:Text(_useSaved?'Generate a replacement key':'I already saved a recovery key')),
    ],
    if(_error!=null) Padding(padding:const EdgeInsets.symmetric(vertical:10),child:Text(_error!)),
    FilledButton(onPressed:_busy||(_key!=null&&!_saved)?null:_act,child:Text(_busy?'Please wait…':_key!=null||_useSaved?'Continue':'Generate recovery key')),
  ]));
}

class TrialEntry extends StatefulWidget {
  const TrialEntry({super.key,required this.api,required this.onRedeemed});
  final QynxApi api;final Future<void> Function() onRedeemed;
  @override State<TrialEntry> createState()=>_TrialEntryState();
}
class _TrialEntryState extends State<TrialEntry>{
  final _code=TextEditingController();bool _busy=false;String? _error;
  @override void dispose(){_code.dispose();super.dispose();}
  Future<void> _redeem()async{
    if(_busy||_code.text.trim().isEmpty)return;setState((){_busy=true;_error=null;});
    try{await widget.api.redeemTrial(_code.text.trim());_code.clear();await widget.onRedeemed();}
    on QynxApiException catch(e){if(mounted)setState(()=>_error=e.message);}
    catch(_){if(mounted)setState(()=>_error='Unable to redeem. Refresh to check whether access was activated.');}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  @override Widget build(BuildContext context)=>QynxPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Text('Owner approval required',style:Theme.of(context).textTheme.titleLarge),const SizedBox(height:10),
    const Text('Your account is registered. Contact the MedFlux owner for approval. Your first trial lasts 72 hours from the moment you redeem the code. Creating an account does not start it. Expired trials require renewed access from the owner.'),
    const SizedBox(height:16),TextField(controller:_code,autocorrect:false,enableSuggestions:false,textCapitalization:TextCapitalization.characters,decoration:const InputDecoration(labelText:'Personal trial access code')),
    const SizedBox(height:14),FilledButton(onPressed:_busy?null:_redeem,child:Text(_busy?'Checking…':'Start my 3-day trial')),
    if(_error!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(_error!)),
  ]));
}

