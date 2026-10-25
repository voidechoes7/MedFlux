import 'package:flutter/material.dart';
import 'package:qynx_qbank/src/presentation/qynx_design.dart';

class ReviewSessions extends StatelessWidget {
  const ReviewSessions({required this.items,required this.blocks,required this.onOpen,super.key});
  final List<dynamic> items,blocks;
  final void Function(String,int?) onOpen;
  @override Widget build(BuildContext context) {
    final groups=<String,List<Map>>{};
    for(final item in items.whereType<Map>()) {
      if(item['blockId'] is String && item['position'] is int) {
        (groups[item['blockId'] as String]??=[]).add(item);
      }
    }
    final ids=groups.keys.toList();
    Map metadata(String id)=>blocks.whereType<Map>().where((b)=>b['id']==id).firstOrNull??groups[id]!.first;
    DateTime date(String id)=>DateTime.tryParse('${metadata(id)['createdAt']??groups[id]!.first['createdAt']}')??DateTime.fromMillisecondsSinceEpoch(0);
    ids.sort((a,b)=>date(b).compareTo(date(a)));
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      for(final id in ids) Padding(padding:const EdgeInsets.only(bottom:12),child:QynxPanel(padding:EdgeInsets.zero,
        child:Builder(builder:(context){
          final rows=groups[id]!..sort((a,b)=>(a['position'] as int).compareTo(b['position'] as int));
          final info=metadata(id),when=date(id).toLocal();
          final stamp='${when.year}-${when.month.toString().padLeft(2,'0')}-${when.day.toString().padLeft(2,'0')} ${when.hour.toString().padLeft(2,'0')}:${when.minute.toString().padLeft(2,'0')}';
          final mode=info['mode']??rows.first['blockMode'];
          return ExpansionTile(key:PageStorageKey('review-$id'),initiallyExpanded:ids.length==1,
            leading:Icon(mode=='exam'?Icons.timer_outlined:Icons.school_outlined),
            title:Text('${mode=='exam'?'Exam':mode=='tutor'?'Tutor':'Study'} session · $stamp',style:const TextStyle(fontWeight:FontWeight.w700)),
            subtitle:Text('${rows.length} matching questions · ${info['size']??rows.first['blockSize']??'—'} in session'),
            children:[
              if(info['status']=='finished'||rows.first['blockStatus']=='finished')
                TextButton.icon(onPressed:()=>onOpen(id,null),icon:const Icon(Icons.assessment_outlined),label:const Text('Session results')),
              for(final row in rows) ListTile(
                leading:CircleAvatar(radius:17,child:Text('${(row['position'] as int)+1}',style:const TextStyle(fontSize:12))),
                title:Text(row['sourceId']==null?'Question ${(row['position'] as int)+1}':'QID ${row['sourceId']}'),
                subtitle:Text('${row['correct']==false?'Incorrect':row['correct']==true?'Correct':'Not scored'}${row['hasNote']==true?' · Note':''}${row['bookmarked']==true?' · Marked':''}'),
                trailing:const Icon(Icons.chevron_right_rounded),onTap:()=>onOpen(id,row['position'] as int)),
            ]);
        }))),
    ]);
  }
}
