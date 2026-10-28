import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/presentation/app_lock_gate.dart';
import 'package:qynx_qbank/src/presentation/trial_requests_page.dart';

/// Foreground-only owner inbox. No email or access code in notification text.
class OwnerSignupNotices extends StatefulWidget {
  const OwnerSignupNotices({super.key,required this.api,required this.userId,required this.child});
  final QynxApi api;
  final String userId;
  final Widget child;
  @override State<OwnerSignupNotices> createState()=>_OwnerSignupNoticesState();
}
class _OwnerSignupNoticesState extends State<OwnerSignupNotices> with WidgetsBindingObserver {
  Timer? _timer;
  bool _visible=true,_busy=false;
  Set<String> _pending={};
  String get _key=>'qynx.signupSeen.${widget.userId}';
  @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);unawaited(_check());_timer=Timer.periodic(const Duration(seconds:15),(_)=>unawaited(_check()));}
  @override void dispose(){WidgetsBinding.instance.removeObserver(this);_timer?.cancel();super.dispose();}
  @override void didChangeAppLifecycleState(AppLifecycleState state){_visible=state==AppLifecycleState.resumed;if(_visible)unawaited(_check());}
  Future<void> _check() async {
    if(_busy||!_visible||!mounted)return;
    _busy=true;
    try {
      final me=await widget.api.me();
      if(!mounted)return;
      if(me['access']!='owner'){if(_pending.isNotEmpty)setState(()=>_pending={});return;}
      final result=await widget.api.trialRequests();
      final seen=(await SharedPreferencesAsync().getStringList(_key)??[]).toSet();
      final pending=(result['requests'] as List? ?? []).whereType<Map>().where((r)=>r['status']!='issued').map((r)=>r['userId']).whereType<String>().where((id)=>!seen.contains(id)).toSet();
      if(mounted)setState(()=>_pending=pending);
    }catch(_){/* Retry on next foreground tick; never infer approval. */}
    finally{_busy=false;}
  }
  Future<void> _dismiss() async {
    final ids=Set<String>.of(_pending);
    setState(()=>_pending={});
    final prefs=SharedPreferencesAsync();
    final seen=(await prefs.getStringList(_key)??[]).toSet()..addAll(ids);
    await prefs.setStringList(_key,seen.toList());
  }
  Future<void> _open()async{
    await _dismiss();if(!mounted)return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>TrialRequestsPage(api:widget.api)));
    await _check();
  }
  @override Widget build(BuildContext context){
    final locked=AppLockScope.maybeOf(context)?.notifier?.locked==true;
    return Stack(children:[widget.child,if(_pending.isNotEmpty&&!locked)Positioned(left:12,right:12,top:0,child:SafeArea(child:Material(elevation:8,borderRadius:BorderRadius.circular(16),color:Theme.of(context).colorScheme.surfaceContainerHigh,child:Padding(padding:const EdgeInsets.all(12),child:Row(children:[const Icon(Icons.person_add_alt_1),const SizedBox(width:10),Expanded(child:Text('${_pending.length} registration(s) awaiting your approval')),TextButton(onPressed:_open,child:const Text('Review')),IconButton(tooltip:'Dismiss notice',onPressed:_dismiss,icon:const Icon(Icons.close))])))))]);
  }
}
