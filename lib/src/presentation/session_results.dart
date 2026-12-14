import 'package:flutter/material.dart';
import 'package:qynx_qbank/src/presentation/block_difficulty.dart';
import 'package:flutter/services.dart';
import 'package:qynx_qbank/src/presentation/qynx_design.dart';

String studyDuration(int seconds) {
  final minutes=seconds~/60;
  return '${minutes.toString().padLeft(2,'0')}:${(seconds%60).toString().padLeft(2,'0')}';
}

/// Results are derived exclusively from the finished, account-scoped response.
class SessionResults extends StatefulWidget {
  const SessionResults({required this.block,required this.onReview,
    required this.onRetry,this.ratings,super.key});
  final Map<String,dynamic> block;
  final void Function(List<int> positions) onReview;
  final VoidCallback onRetry;
  final BlockDifficulty? ratings;
  @override State<SessionResults> createState()=>_SessionResultsState();
}

class _SessionResultsState extends State<SessionResults> {
  String _filter='All';
  List<Map> get _items=>(widget.block['items'] as List? ?? const []).whereType<Map>().toList();
  bool _matches(Map item)=>switch(_filter) {
    'Correct'=>item['answered']==true && item['correct']==true,
    'Incorrect'=>item['answered']==true && item['correct']==false,
    'Omitted'=>item['answered']!=true,
    _=>true,
  };
  void _review(List<Map> rows) {
    final positions=rows.map((r)=>r['position']).whereType<int>().toList();
    if(positions.isNotEmpty) widget.onReview(positions);
  }
  @override Widget build(BuildContext context) {
    final s=Theme.of(context).colorScheme;
    final rows=_items;
    final total=widget.block['size'] as int? ?? 0;
    final correct=rows.where((r)=>r['correct']==true && r['answered']==true).length;
    final incorrect=rows.where((r)=>r['correct']==false && r['answered']==true).length;
    final omitted=rows.where((r)=>r['answered']!=true).length;
    final unknown=rows.where((r)=>r['answered']==true && r['correct']==null).length;
    final available=rows.length==total && total>0;
    final score=available && unknown==0 ? '${(100*correct/total).round()}%' : '—';
    final elapsed=widget.block['elapsedSeconds'] as int? ?? 0;
    final filtered=rows.where(_matches).toList();
    final bad=rows.where((r)=>r['correct']==false && r['answered']==true).toList();
    return ListView(padding:const EdgeInsets.fromLTRB(18,20,18,36),children:[
      Text('SESSION COMPLETE',style:TextStyle(color:s.primary,letterSpacing:2,fontSize:11,fontWeight:FontWeight.w800)),
      const SizedBox(height:8),
      Text('Session performance',style:Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight:FontWeight.w800)),
      const SizedBox(height:6),
      Text('${widget.block['mode']=='exam'?'Exam':'Tutor'} · $total questions',style:TextStyle(color:s.onSurfaceVariant)),
      const SizedBox(height:20),
      QynxPanel(child:Column(children:[
        SizedBox(width:142,height:142,child:Stack(alignment:Alignment.center,children:[
          SizedBox.expand(child:CircularProgressIndicator(value:available?correct/total:0,
            strokeWidth:10,backgroundColor:s.surfaceContainerHighest)),
          Column(mainAxisSize:MainAxisSize.min,children:[
            Text(score,style:Theme.of(context).textTheme.displaySmall?.copyWith(fontWeight:FontWeight.w900,color:s.primary)),
            const Text('Your score'),
          ]),
        ])),
        const SizedBox(height:18),
        Wrap(alignment:WrapAlignment.center,spacing:16,runSpacing:8,children:[
          _count('Correct',available?'$correct':'—',Icons.check_circle_outline,Colors.green),
          _count('Incorrect',available?'$incorrect':'—',Icons.highlight_off,s.error),
          _count('Omitted',available?'$omitted':'—',Icons.remove_circle_outline,s.onSurfaceVariant),
        ]),
        if(available) ...[const SizedBox(height:14),Text('Score = correct / all $total questions. Omitted items count toward the total.',
          textAlign:TextAlign.center,style:Theme.of(context).textTheme.bodySmall)],
        if(unknown>0) Text('$unknown earlier answers have no stored score. Retry to verify.',style:TextStyle(color:s.error)),
      ])),
      const SizedBox(height:12),
      QynxPanel(child:Wrap(spacing:24,runSpacing:12,children:[
        _setting('Mode',widget.block['mode']=='exam'?'Exam':'Tutor'),
        _setting('Total time',studyDuration(elapsed)),
        _setting('Avg / question',total==0?'—':studyDuration((elapsed/total).round())),
        _setting('Answered',available?'${total-omitted} / $total':'—'),
      ])),
      const SizedBox(height:18),
      if(!available) QynxPanel(child:Column(children:[
        const Text('The finished review is temporarily unavailable. Your answers are saved.'),
        TextButton(onPressed:widget.onRetry,child:const Text('Retry results')),
      ])),
      if(available) ...[
        FilledButton.icon(onPressed:()=>_review(rows),icon:const Icon(Icons.menu_book_outlined),label:const Text('Review all questions')),
        const SizedBox(height:9),
        OutlinedButton.icon(onPressed:bad.isEmpty?null:()=>_review(bad),icon:const Icon(Icons.rule_rounded),label:Text('Review incorrect ($incorrect)')),
        if (widget.ratings case final BlockDifficulty ratings)
          ListenableBuilder(listenable: ratings, builder: (context, _) {
            final hard = ratings.difficult(rows.map((r) => r['position']).whereType<int>());
            if (hard.isEmpty) return const SizedBox.shrink();
            return Padding(padding: const EdgeInsets.only(top: 9),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.bolt_outlined),
                onPressed: () => widget.onReview(hard),
                label: Text('Review my 4–5 ratings (${hard.length})'),
              ),
            );
          }),
        const SizedBox(height:22),
        Text('Performance by discipline',style:Theme.of(context).textTheme.titleMedium),
        const SizedBox(height:10),
        for(final name in rows.map((r)=>'${r['subject'] ?? 'Uncategorized'}').toSet())
          _discipline(name,rows.where((r)=>'${r['subject'] ?? 'Uncategorized'}'==name).toList()),
        const SizedBox(height:16),
        Text('Question review',style:Theme.of(context).textTheme.titleLarge),
        const SizedBox(height:10),
        Wrap(spacing:7,runSpacing:6,children:[
          for(final value in ['All','Correct','Incorrect','Omitted'])
            ChoiceChip(label:Text(value),selected:_filter==value,onSelected:(_)=>setState(()=>_filter=value)),
        ]),
        Wrap(spacing:8,children:[
          TextButton.icon(onPressed:filtered.isEmpty?null:()=>_review(filtered),icon:const Icon(Icons.playlist_play),label:Text('Review shown (${filtered.length})')),
          TextButton.icon(onPressed:filtered.any((r)=>r['sourceId'] is int)?() async {
            await Clipboard.setData(ClipboardData(text:filtered.map((r)=>r['sourceId']).whereType<int>().join(', ')));
            if(context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Question IDs copied')));
          }:null,icon:const Icon(Icons.copy_outlined),label:const Text('Copy QIDs')),
        ]),
        if(filtered.isEmpty) const Padding(padding:EdgeInsets.all(20),child:Text('No questions match this filter.')),
        for(final row in filtered) Padding(padding:const EdgeInsets.only(bottom:9),child:QynxPanel(padding:EdgeInsets.zero,child:ListTile(
          leading:Icon(row['answered']!=true?Icons.remove_circle_outline:row['correct']==true?Icons.check_circle_outline:row['correct']==false?Icons.highlight_off:Icons.help_outline,
            color:row['answered']!=true?s.onSurfaceVariant:row['correct']==true?Colors.green:row['correct']==false?s.error:s.onSurfaceVariant),
          title:Text('${(row['position'] as int)+1} · QID ${row['sourceId'] ?? '—'}',style:const TextStyle(fontWeight:FontWeight.w700)),
          subtitle:Text('${row['subject'] ?? '—'} · ${row['system'] ?? '—'}${row['topic']==null?'':'\n${row['topic']}'}'),
          isThreeLine:row['topic']!=null,
          trailing:const Icon(Icons.chevron_right_rounded),
          onTap:()=>widget.onReview([row['position'] as int,...rows.where((r)=>(r['position'] as int)>(row['position'] as int)).map((r)=>r['position'] as int)]),
        ))),
      ],
    ]);
  }
  Widget _count(String label,String value,IconData icon,Color color)=>Column(mainAxisSize:MainAxisSize.min,children:[
    Icon(icon,color:color),const SizedBox(height:4),Text(value,style:const TextStyle(fontWeight:FontWeight.w800,fontSize:20)),Text(label),
  ]);
  Widget _setting(String label,String value)=>Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[Text(label,style:Theme.of(context).textTheme.bodySmall),Text(value,style:const TextStyle(fontWeight:FontWeight.w700))]);
  Widget _discipline(String name,List<Map> rows) {
    final correct=rows.where((r)=>r['correct']==true && r['answered']==true).length;
    return Padding(padding:const EdgeInsets.only(bottom:10),child:QynxPanel(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(name,style:const TextStyle(fontWeight:FontWeight.w700)),const SizedBox(height:6),
      LinearProgressIndicator(value:correct/rows.length,minHeight:5),const SizedBox(height:6),
      Text('${(100*correct/rows.length).round()}% · $correct / ${rows.length} correct'),
    ])));
  }
}
