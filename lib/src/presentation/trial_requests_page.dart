import 'dart:async';
import 'package:flutter/material.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/presentation/enrollment_gate.dart';

Future<void> issueTrialCode(BuildContext context,QynxApi api,String userId,String email)async{
  try{
    final r=await api.trialInvitation(userId,'issue');
    if(!context.mounted)return;
    final code=r['code'] as String;
    await showDialog<void>(context:context,builder:(dialog)=>AlertDialog(title:const Text('Personal trial code'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(email),const SizedBox(height:12),SelectableText(code,style:const TextStyle(fontFamily:'monospace',fontSize:22)),const SizedBox(height:12),
      const Text('Send this code privately to this student. It works once, only on this account, and expires after seven days. The 72-hour trial starts when the student redeems it. Generating another code replaces this one.'),
    ])),actions:[TextButton(onPressed:()=>copyPrivateKey(code),child:const Text('Copy code')),FilledButton(onPressed:()=>Navigator.pop(dialog),child:const Text('Done'))]));
  }on QynxApiException catch(e){if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.message)));}
  catch(_){if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Unable to generate the trial code. Refresh and retry.')));}
}
class TrialRequestsPage extends StatefulWidget {
  const TrialRequestsPage({super.key,required this.api});final QynxApi api;
  @override State<TrialRequestsPage> createState()=>_TrialRequestsPageState();
}
class _TrialRequestsPageState extends State<TrialRequestsPage> with WidgetsBindingObserver {
  List<dynamic> _requests=[];bool _loading=false,_visible=true;String? _error;Timer? _timer;
  @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);unawaited(_load());_timer=Timer.periodic(const Duration(seconds:15),(_){if(_visible)unawaited(_load());});}
  @override void dispose(){WidgetsBinding.instance.removeObserver(this);_timer?.cancel();super.dispose();}
  @override void didChangeAppLifecycleState(AppLifecycleState state){_visible=state==AppLifecycleState.resumed;if(_visible)unawaited(_load());}
  Future<void> _load()async{
    if(_loading)return;_loading=true;
    try{final r=await widget.api.trialRequests();if(mounted)setState((){_requests=r['requests'] as List? ?? [];_error=null;});}
    on QynxApiException catch(e){if(mounted)setState(()=>_error=e.message);}
    catch(_){if(mounted)setState(()=>_error='Unable to load requests. Refresh to retry.');}
    finally{if(mounted)setState(()=>_loading=false);}
  }
  Future<void> _issue(Map r)async{await issueTrialCode(context,widget.api,r['userId'] as String,'${r['email']}');await _load();}
  Future<void> _decline(Map r)async{
    final ok=await showDialog<bool>(context:context,builder:(d)=>AlertDialog(title:const Text('Decline trial request?'),content:Text('${r['email']}\nAny unredeemed trial code will stop working.'),actions:[TextButton(onPressed:()=>Navigator.pop(d,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(d,true),child:const Text('Decline'))]));
    if(ok!=true)return;
    try{await widget.api.trialInvitation(r['userId'] as String,'decline');await _load();}
    catch(_){if(mounted)setState(()=>_error='Unable to decline. Refresh before retrying.');}
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Trial requests'),actions:[IconButton(tooltip:'Refresh requests',onPressed:_load,icon:const Icon(Icons.refresh))]),body:SafeArea(child:ListView(padding:const EdgeInsets.all(20),children:[
    const Text('New registrations appear here. Approve only students you recognize. Owner notices appear while MedFlux is open and refresh every 15 seconds. Background push notifications are not configured; check this inbox when reopening the app.'),const SizedBox(height:14),
    if(_loading)const LinearProgressIndicator(),
    if(_error!=null)Text(_error!),
    for(final r in _requests.whereType<Map>())Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('${r['email']}',style:Theme.of(context).textTheme.titleMedium),Text(r['status']=='issued'?'Code issued · awaiting redemption':'Awaiting your approval'),const SizedBox(height:12),
      Wrap(spacing:10,runSpacing:8,children:[FilledButton(onPressed:()=>_issue(r),child:Text(r['status']=='issued'?'Replace code':'Approve & generate code')),TextButton(onPressed:()=>_decline(r),child:const Text('Decline'))]),
    ]))),
    if(_requests.isEmpty&&!_loading)const Padding(padding:EdgeInsets.all(20),child:Text('No pending requests.')),
    const Text('Up to 100 pending requests are shown, oldest first. Trials already used and accounts with paid access are excluded.',style:TextStyle(fontSize:12)),
  ])));
}

