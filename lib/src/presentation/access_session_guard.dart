import 'dart:async';
import 'package:flutter/material.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/domain/access_deadline.dart';
import 'package:qynx_qbank/src/presentation/offline_library_page.dart';

/// Protects every private route, including study pages above the account gate.
class AccessSessionGuard extends StatefulWidget {
  const AccessSessionGuard({required this.api,required this.onExpired,
    required this.child,this.onEnded,this.offlineLibraryAccountId,super.key});
  final QynxApi api;
  final Future<void> Function() onExpired;
  final Future<void> Function(String reason)? onEnded;
  final String? offlineLibraryAccountId;
  final Widget child;
  @override State<AccessSessionGuard> createState()=>_AccessSessionGuardState();
}
class _AccessSessionGuardState extends State<AccessSessionGuard> with WidgetsBindingObserver {
  final _clock=AccessClock();
  Timer? _poll;
  Timer? _expiry;
  bool _checking=false,_visible=true,_blocked=false,_verified=false,_connectionFailed=false;
  String _reason='access_required',_accessKind='trial';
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
      if(!['owner','paid','trial'].contains(access['access'])) {await _end(reason:access['accessReason'] as String? ?? 'access_required');return;}
      _accessKind=access['access'] as String;
      setState((){_verified=true;_connectionFailed=false;});
      if(access['access']=='owner') return;
      final expiry=DateTime.tryParse('${access['expiresAt']}');
      if(expiry==null) return; // An older API still enforces every request.
      final remaining=_clock.remaining(access['expiresAt']);
      if(remaining==Duration.zero) {await _end(reason:_accessKind=='trial'?'trial_expired':'access_expired');return;}
      _expiry=Timer(remaining,()=>unawaited(_end(reason:_accessKind=='trial'?'trial_expired':'access_expired')));
    } on QynxApiException catch(error) {
      if(error.sessionEnded) {await _end(reason:'session_closed');}
      else if(mounted&&!_verified) {setState(()=>_connectionFailed=true);}
    } catch (_) { if(mounted&&!_verified) setState(()=>_connectionFailed=true); }
    finally {_checking=false;}
  }
  Future<void> _end({String reason='access_required'}) async {
    if(_ending||!mounted) return;
    _ending=true;_reason=reason;_poll?.cancel();_expiry?.cancel();
    widget.api.clearStudyMemory();
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    setState(()=>_blocked=true);
    try {if(widget.onEnded!=null) {await widget.onEnded!(reason);} else {await widget.onExpired();}}
    catch (_) { /* Content remains blocked even if remote sign-out cannot complete. */ }
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){
    _visible=state==AppLifecycleState.resumed;
    if(_visible) unawaited(_check());
  }
  @override void dispose(){WidgetsBinding.instance.removeObserver(this);_poll?.cancel();_expiry?.cancel();_clock.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>_blocked
    ? Scaffold(body:Center(child:Text(_reason=='session_closed'?'This session was signed out.':_reason=='trial_expired'?'Free trial expired · Subscription required · Approval needed':'Subscription required · Approval needed')))
    : _verified?widget.child:Scaffold(body:Center(child:_connectionFailed?Column(mainAxisSize:MainAxisSize.min,children:[
      const Text('Reconnect to verify your access. Your progress is saved.'),TextButton(onPressed:_check,child:const Text('Retry')),
      TextButton(onPressed: () => openOfflineStudyLibrary(context, accountId: widget.offlineLibraryAccountId),
        child: const Text('Open offline study library')),
    ]):const CircularProgressIndicator()));
}
