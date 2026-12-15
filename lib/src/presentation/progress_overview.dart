import 'package:flutter/material.dart';
import 'package:qynx_qbank/src/presentation/qynx_design.dart';

String completionLabel(int unique,int total) {
  if (total<=0 || unique<=0) return '0%';
  if (unique>=total) return '100%';
  final pct=100*unique/total;
  if(pct<0.01) return '<0.01%';
  if(pct>99.99) return '>99.99%';
  return '${pct.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')}%';
}

class ProgressOverview extends StatelessWidget {
  const ProgressOverview({required this.progress,required this.total,super.key});
  final Map<String,dynamic> progress;
  final int total;
  @override Widget build(BuildContext context) {
    final s=Theme.of(context).colorScheme;
    final unique=(progress['uniqueAnswered'] as int? ?? 0).clamp(0,total);
    final correct=progress['correct'] as int? ?? 0;
    final incorrect=progress['incorrect'] as int? ?? 0;
    final scored=correct+incorrect;
    return QynxPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('Bank progress',style:Theme.of(context).textTheme.titleLarge),
      const SizedBox(height:18),
      Row(children:[
        SizedBox(width:100,height:100,child:Stack(alignment:Alignment.center,children:[
          SizedBox.expand(child:CircularProgressIndicator(value:total==0?0:unique/total,strokeWidth:9,backgroundColor:s.surfaceContainerHighest)),
          Text(completionLabel(unique,total),style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w800)),
        ])),
        const SizedBox(width:18),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('Bank completed',style:TextStyle(fontWeight:FontWeight.w700)),
          const SizedBox(height:5),Text('$unique / $total unique questions'),
          Text('${total-unique} remaining',style:TextStyle(color:s.onSurfaceVariant)),
        ])),
      ]),
      const Divider(height:30),
      Text(scored==0?'Accuracy · —':'Accuracy · ${(100*correct/scored).round()}%',style:Theme.of(context).textTheme.titleMedium),
      const SizedBox(height:8),
      LinearProgressIndicator(value:scored==0?0:correct/scored,minHeight:6,backgroundColor:s.error.withValues(alpha:.2)),
      const SizedBox(height:8),
      Text('$correct correct · $incorrect incorrect'),
      const SizedBox(height:6),
      Text('Completion counts each question once. Accuracy uses scored attempts. Active exam scores appear after finishing.',style:Theme.of(context).textTheme.bodySmall),
    ]));
  }
}

class DisciplineProgress extends StatelessWidget {
  const DisciplineProgress({required this.row,super.key});
  final Map row;
  @override Widget build(BuildContext context) {
    final answered=row['answered'] as int? ?? 0;
    final correct=row['correct'] as int? ?? 0;
    final scored=row['scored'] as int? ?? answered;
    final total=row['questionCount'] as int? ?? 0;
    final unique=row['uniqueAnswered'] as int?;
    return Padding(padding:const EdgeInsets.fromLTRB(18,8,18,16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text('${row['name']}',style:const TextStyle(fontWeight:FontWeight.w700)),
      const SizedBox(height:8),
      LinearProgressIndicator(value:unique==null||total==0?0:(unique/total).clamp(0,1).toDouble(),minHeight:5),
      const SizedBox(height:6),
      Text(unique==null?'Completion unavailable':'${total==0?0:(100*unique/total).round()}% completed · $unique / $total'),
      Text(scored==0?'Accuracy · —':'Accuracy · ${(100*correct/scored).round()}% · $correct / $scored correct'),
    ]));
  }
}
