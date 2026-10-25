import 'dart:async';
import 'package:flutter/material.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/domain/access_deadline.dart';

/// Protects every private route, including study pages above the account gate.
class AccessSessionGuard extends StatefulWidget {
  const AccessSessionGuard({required this.api,required this.onExpired,
    required this.child,super.key});
  final QynxApi api;
  final Future<void> Function() onExpired;
  final Widget child;
  @override State<AccessSessionGuard> createState()=>_AccessSessionGuardState();
}
class _AccessSessionGuardState extends State<AccessSessionGuard> with WidgetsBindingObserver {
  final _clock=AccessClock();
  Timer? _poll;
  Timer? _expiry;
  bool _checking=false,_visible=true,_blocked=false;
  bool _ending=false;
  @override void initState(){
    super.initState();WidgetsBinding.instance.addObserver(this);
    _poll=Timer.periodic(const Duration(seconds:15),(_){if(_visible) unawaited(_check());});
    unawaited(_check());
  }
  Future<void> _check() async {
    if(_checking||_ending||!mounted) return;
    _checking=true;
    try {
      final access=await widget.api.me();
      if(!mounted||_ending) return;
      _clock.sync(access['serverTime']);_expiry?.cancel();
      if(access['access']=='owner') return;
      if(!['paid','trial'].contains(access['access'])) {await _end();return;}
      final expiry=DateTime.tryParse('${access['expiresAt']}');
      if(expiry==null) return; // An older API still enforces every request.
      final remaining=_clock.remaining(access['expiresAt']);
      if(remaining==Duration.zero) {await _end();return;}
      _expiry=Timer(remaining,()=>unawaited(_end()));
    } catch (_) { /* Keep the known deadline; connectivity errors cannot extend it. */ }
    finally {_checking=false;}
  }
  Future<void> _end() async {
    if(_ending||!mounted) return;
    _ending=true;_poll?.cancel();_expiry?.cancel();
    widget.api.clearStudyMemory();
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    setState(()=>_blocked=true);
    try {await widget.onExpired();}
    catch (_) { /* Content remains blocked even if remote sign-out cannot complete. */ }
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){
    _visible=state==AppLifecycleState.resumed;
    if(_visible) unawaited(_check());
  }
  @override void dispose(){WidgetsBinding.instance.removeObserver(this);_poll?.cancel();_expiry?.cancel();_clock.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>_blocked
    ? const Scaffold(body:Center(child:Text('Subscription required · Approval needed')))
    : widget.child;
}
