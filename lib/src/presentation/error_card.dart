import 'package:flutter/material.dart';
import 'package:html/parser.dart' as html;
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/data/recall.dart';
import 'package:qynx_qbank/src/data/prompt_stub.dart'
  if (dart.library.js_interop) 'package:qynx_qbank/src/data/prompt_web.dart';
import 'package:qynx_qbank/src/presentation/widgets/study_library_sections.dart';

const topics = <String,String>{
 'Cardiology':r'cardiac|cardio|myocard|ventric|coronary|aortic|mitral',
 'Pulmonary':r'pulmon|alveol|asthma|bronch|lung',
 'Renal':r'kidney|renal|nephro|glomerul|diuretic',
 'Neurology':r'neur|brain|spinal|seizure|cerebr',
 'Immunology':r'immun|antibod|hypersens|complement',
 'Microbiology':r'infect|bacter|viru|fung|parasit',
 'Hematology':r'anemia|leukemia|lymphoma|platelet|coagula',
 'Endocrine':r'thyroid|diabet|insulin|adrenal|pituit',
 'Reproduction':r'pregnan|ovari|uter|testicul|prostat',
 'GI':r'gastr|hepat|intestin|pancrea|biliary',
 'Biochemistry':r'metaboli|glyco|vitamin|enzym',
 'Genetics':r'gene|chromosom|mutation|inherit',
 'MSK':r'muscle|bone|joint|arthritis',
 'Dermatology':r'skin|derm|epiderm',
 'Behavioral':r'psychi|anxiety|depressi|schizophren',
 'Statistics':r'specificity|sensitivity|incidence|prevalence',
 'Pharmacology':r'drug|agonist|antagonist|inhibitor',
 'Pathology':r'apoptosis|necrosis|injury|tumor',
 'Other':r'.*',
};
String cleanText(String s)=>(html.parseFragment(s).text??'').replaceAll(RegExp(r'\s+'),' ').trim();
String topicOf(Object? back) => RegExp(r'^\[Review: ([^\]\n]+)\]').firstMatch('$back')?.group(1)??'Other';
String inferTopic(String text)=>topics.entries.firstWhere((p)=>RegExp(p.value,caseSensitive:false).hasMatch(text),orElse:()=>topics.entries.last).key;

class ErrorCard extends StatefulWidget {
 const ErrorCard({super.key,required this.api,required this.markup,required this.answer,required this.source,required this.exam});
 final QynxApi api;
 final String markup,answer,source;
 final QynxExam exam;
 @override
 State<ErrorCard> createState()=>_ErrorCardState();
}

class _ErrorCardState extends State<ErrorCard>{
 late final content=cleanText(widget.markup);
 late final answer=cleanText(widget.answer);
 late final drafts=errorDrafts(content,answer,widget.source);
 late final front=TextEditingController(text:drafts.first.front);
 late final back=TextEditingController(text:drafts.first.back);
 late String topic=inferTopic('$answer $content');
 late QynxExam exam=widget.exam;
 bool busy=false;
 String message='';
 @override
 void dispose(){front.dispose();back.dispose();super.dispose();}
 Future<void> generate()async{
  setState((){busy=true;message='';});
  try{
   final draft=await localPrompt(String.fromCharCodes(content.runes.take(1600)));
   if(!mounted)return;
   if(draft==null){message='On-device AI unavailable. Use the local draft or edit it.';}
   else {front.text=draft.front;back.text=draft.back;message='AI draft. Verify the answer against the explanation.';}
  }catch(_){message='AI unavailable. Your existing draft is unchanged.';}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> save()async{
  final f=front.text.trim(),b='[Review: $topic]\n${back.text.trim()}\nItem ${widget.source}';
  if(f.isEmpty||back.text.trim().isEmpty||f.length>500||b.length>2000){setState(()=>message='Check the prompt and answer lengths.');return;}
  setState((){busy=true;message='';});
  try{
   final cards=(await widget.api.flashcards())['cards'] as List;
   if(!mounted)return;
   if(cards.length>=250){message='Your account has 250 cards. Manage the deck in Flashcards before adding another.';return;}
   if(cards.whereType<Map>().any((c)=>c['exam']==exam.name&&c['front']==f)){
    message='This prompt already exists in the deck.';return;
   }
   await widget.api.changeFlashcard({'action':'create','exam':exam.name,'front':f,'back':b});
   if(mounted)Navigator.pop(context,true);
  }catch(_){message='Could not save. Check the deck before retrying.';}
  finally{if(mounted)setState(()=>busy=false);}
 }
 @override
 Widget build(BuildContext context)=>AlertDialog(
  title:const Text('Learn from this error'),
  content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
   const Text('Drafted on this device from the explanation. Check the facts before saving to your MedFlux account.'),
   DropdownButton<QynxExam>(isExpanded:true,value:exam,items:[for(final e in QynxExam.values)DropdownMenuItem(value:e,child:Text(e.label))],onChanged:busy?null:(x)=>setState(()=>exam=x!)),
   DropdownButton<String>(isExpanded:true,value:topic,items:[for(final t in topics.keys)DropdownMenuItem(value:t,child:Text(t))],onChanged:busy?null:(x)=>setState(()=>topic=x!)),
   if(drafts.length>1) Wrap(children:[for(var i=0;i<drafts.length&&i<5;i++)TextButton(onPressed:busy?null:(){front.text=drafts[i].front;back.text=drafts[i].back;},child:Text('Draft ${i+1}'))]),
   if(canPrompt)OutlinedButton(onPressed:busy?null:generate,child:const Text('Try on-device AI')),
   TextField(enabled:!busy,controller:front,maxLength:500,maxLines:4,decoration:const InputDecoration(labelText:'Prompt')),
   TextField(enabled:!busy,controller:back,maxLength:1850,maxLines:5,decoration:const InputDecoration(labelText:'Answer')),
   if(busy)const LinearProgressIndicator(),if(message.isNotEmpty)Text(message),
  ])),
  actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(context),child:const Text('Cancel')),
  FilledButton(onPressed:busy?null:save,child:const Text('Save card'))]);
}
