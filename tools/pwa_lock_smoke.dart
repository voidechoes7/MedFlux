import 'package:flutter/material.dart';
import 'package:qynx_qbank/src/presentation/web_lock_form_web.dart';
// Isolated QA entrypoint. Never shipped in the production Site.
void main()=>runApp(const MaterialApp(home:LockSmoke()));
class LockSmoke extends StatefulWidget{
 const LockSmoke({super.key});
 @override State<LockSmoke> createState()=>_LockSmokeState();
}
class _LockSmokeState extends State<LockSmoke>{
 bool locked=true,busy=false;int rebuilds=0;String error='';
 final navigator=GlobalKey<NavigatorState>();
 @override Widget build(BuildContext context)=>Stack(children:[
  Offstage(offstage:locked,child:const Scaffold(body:Center(child:Text('Saved study session')))),
  if(locked)Navigator(key:navigator,pages:[MaterialPage(key:const ValueKey('lock'),child:Scaffold(body:Center(child:SizedBox(width:380,child:Column(mainAxisSize:MainAxisSize.min,children:[
   const Text('QYNX lock input QA'),
   WebLockForm(email:'owner@example.invalid',busy:busy,onUnlock:(password)async{
    setState(()=>busy=true);
    await Future<void>.delayed(const Duration(milliseconds:250));
    if(mounted)setState((){busy=false;if(password=='test-pass-084')locked=false;else error='Try again';});
   }),
   Text(error),TextButton(onPressed:()=>setState(()=>rebuilds++),child:Text('Rebuild $rebuilds')),
  ])))))],onDidRemovePage:(_){}),
 ]);
}
