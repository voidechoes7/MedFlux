import 'package:flutter/material.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/presentation/qynx_design.dart';

String examLabel(String? exam)=>switch(exam){'step2ck'=>'USMLE Step 2 CK','step3'=>'USMLE Step 3',_=>'USMLE Step 1'};

class ProfileGate extends StatefulWidget {
  const ProfileGate({required this.api,required this.child,super.key});
  final QynxApi api;final Widget child;
  @override State<ProfileGate> createState()=>_ProfileGateState();
}
class _ProfileGateState extends State<ProfileGate>{
  bool _loading=true,_complete=false;String? _error;
  @override void initState(){super.initState();_load();}
  Future<void> _load() async {
    setState((){_loading=true;_error=null;});
    try {final data=await widget.api.profile();if(mounted) setState(()=>_complete=data['profile'] is Map);}
    catch(_){if(mounted) setState(()=>_error='Could not load your profile. Your study history is saved.');}
    finally{if(mounted) setState(()=>_loading=false);}
  }
  @override Widget build(BuildContext context){
    if(_loading) return const Scaffold(body:Center(child:CircularProgressIndicator()));
    if(_error!=null) return Scaffold(body:Center(child:Column(mainAxisSize:MainAxisSize.min,children:[Text(_error!),TextButton(onPressed:_load,child:const Text('Retry'))])));
    if(_complete) return widget.child;
    return ProfilePage(api:widget.api,onSaved:()=>setState(()=>_complete=true));
  }
}
class ProfilePage extends StatefulWidget {
  const ProfilePage({required this.api,this.profile,this.onSaved,super.key});
  final QynxApi api;final Map? profile;final VoidCallback? onSaved;
  @override State<ProfilePage> createState()=>_ProfilePageState();
}
class _ProfilePageState extends State<ProfilePage>{
  final _form=GlobalKey<FormState>();late final _name=TextEditingController(text:widget.profile?['displayName'] as String? ?? '');
  late String _exam=widget.profile?['examGoal'] as String? ?? 'step1';bool _busy=false;String? _error;
  @override void dispose(){_name.dispose();super.dispose();}
  Future<void> _save() async {
    if(_busy||!_form.currentState!.validate()) return;
    setState((){_busy=true;_error=null;});
    try{
      await widget.api.saveProfile(_name.text.trim(),_exam);
      if(!mounted)return;
      if(widget.onSaved!=null){widget.onSaved!();}else{Navigator.pop(context,true);}
    }catch(_){if(mounted)setState(()=>_error='Could not save your profile. Please retry.');}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  @override Widget build(BuildContext context)=>PopScope(canPop:!_busy,child:Scaffold(
    appBar:AppBar(automaticallyImplyLeading:widget.onSaved==null,title:Text(widget.onSaved==null?'Your study profile':'Welcome to QYNX')),
    body:QynxBackdrop(child:SafeArea(child:Center(child:SingleChildScrollView(padding:const EdgeInsets.all(22),child:ConstrainedBox(
      constraints:const BoxConstraints(maxWidth:460),child:QynxPanel(child:Form(key:_form,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text('Make this your study space',style:Theme.of(context).textTheme.headlineSmall),const SizedBox(height:10),
        const Text('A name or nickname and your exam goal are all we need. You can change both later.'),const SizedBox(height:22),
        TextFormField(controller:_name,maxLength:60,textCapitalization:TextCapitalization.words,decoration:const InputDecoration(labelText:'Name or nickname',prefixIcon:Icon(Icons.person_outline)),
          validator:(v)=>v==null||v.trim().isEmpty?'Enter a name or nickname.':RegExp(r'[\x00-\x1f\x7f]').hasMatch(v)?'Use a name without control characters.':null),
        const SizedBox(height:14),DropdownButtonFormField<String>(initialValue:_exam,decoration:const InputDecoration(labelText:'Exam goal'),items:[
          for(final goal in ['step1','step2ck','step3'])DropdownMenuItem(value:goal,child:Text(examLabel(goal))),
        ],onChanged:_busy?null:(v)=>setState(()=>_exam=v??'step1')),
        const SizedBox(height:12),const Text('Exam goal personalizes your profile. The available QBank is currently Step 1.',style:TextStyle(fontSize:12)),
        if(_error!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(_error!)),const SizedBox(height:22),
        FilledButton(onPressed:_busy?null:_save,child:Text(_busy?'Saving…':widget.onSaved==null?'Save profile':'Start studying')),
      ])))))))),
  ));
}
