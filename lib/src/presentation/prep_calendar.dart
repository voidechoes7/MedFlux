import 'dart:convert';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:qynx_qbank/src/domain/imported_plan.dart';
import 'package:qynx_qbank/src/presentation/qynx_design.dart';

typedef PrepChoice = ({PrepDay day, PrepTask task});

class PrepCalendar extends StatefulWidget {
  const PrepCalendar({super.key,required this.account,required this.prepare});
  final String account;
  final ValueChanged<PrepChoice> prepare;
  @override
  State<PrepCalendar> createState()=>_PrepCalendarState();
}

class _PrepCalendarState extends State<PrepCalendar> {
  final _prefs=SharedPreferencesAsync();
  String get key=>'medflux.calendar.v1.${widget.account}';
  var _days=<PrepDay>[];
  var _done=<String>{};
  String _raw='';
  int _index=0;
  bool _busy=true;
  int get today {
    final d=DateUtils.dateOnly(DateTime.now());
    final i=_days.indexWhere((day)=>!day.date.isBefore(d));
    return i<0?_days.length-1:i;
  }
  @override
  void initState(){super.initState();_load();}
  void _notice(String text){
    if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(text)));
  }
  Future<void> _load() async {
    try {
      final stored=await _prefs.getString(key);
      if(stored!=null){
        final data=jsonDecode(stored);
        _raw=data['plan'] as String;
        _days=readPrepPlan(_raw);
        _done=Set<String>.from(data['done'] as List);
        _index=today;
      }
    } catch(_){_notice('Could not read this device’s calendar. Import your file again.');}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _persist(String raw,Set<String> done) async {
    await _prefs.setString(key,jsonEncode({'plan':raw,'done':done.toList()}));
  }
  Future<void> _toggle(String id) async {
    if(_busy)return;
    final next={..._done};
    if(!next.remove(id))next.add(id);
    setState(()=>_busy=true);
    try{
      await _persist(_raw,next);
      _done=next;
    }catch(_){_notice('Could not save this checkmark.');}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _import() async {
    setState(()=>_busy=true);
    try {
      final file=await openFile(acceptedTypeGroups:[const XTypeGroup(
        label:'MedFlux study plan',extensions:['json'],mimeTypes:['application/json'],
        uniformTypeIdentifiers:['public.json'])]);
      if(file==null || !mounted)return;
      if(await file.length()>400000)throw const FormatException();
      final raw=await file.readAsString();
      final plan=readPrepPlan(raw);
      if(!mounted)return;
      final dates=MaterialLocalizations.of(context);
      final same=raw==_raw;
      final confirm=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
        title:const Text('Import Step 1 plan?'),
        content:Text('${plan.length} days · ${dates.formatMediumDate(plan.first.date)} – ${dates.formatMediumDate(plan.last.date)}\n\n'
          'This device only. Your question history and regular planner stay unchanged.'
          '${_days.isNotEmpty&&!same?" The current imported plan and its checkmarks will be replaced.":""}'),
        actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),
          FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Import'))]));
      if(confirm!=true||!mounted)return;
      final done=same?_done:<String>{};
      await _persist(raw,done);
      _raw=raw;_days=plan;_done=done;_index=today;
    }catch(_){_notice('Import failed. Choose a MedFlux Step 1 JSON file under 400 KB and check local storage.');}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _pick() async {
    final date=await showDatePicker(context:context,initialDate:_days[_index].date,
      firstDate:_days.first.date,lastDate:_days.last.date);
    if(date!=null&&mounted)setState(()=>_index=_days.indexWhere((day)=>DateUtils.isSameDay(date,day.date)));
  }
  @override
  Widget build(BuildContext context){
    final d=_days.isEmpty?null:_days[_index];
    final dates=MaterialLocalizations.of(context);
    final theme=Theme.of(context);
    return QynxPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text('Step 1 · Daily plan',style:theme.textTheme.titleLarge),
      if(d==null) const Text('Bring your questions, topics and video checklist into MedFlux. Saved on this device.'),
      if(d!=null)...[
        Text('Day ${_index+1} / ${_days.length} · ${d.title}',style:theme.textTheme.titleMedium),
        Row(children:[
          IconButton(tooltip:'Previous day',onPressed:_index==0?null:()=>setState(()=>_index--),icon:const Icon(Icons.chevron_left)),
          Expanded(child:TextButton(onPressed:_pick,child:Text(dates.formatMediumDate(d.date),textAlign:TextAlign.center))),
          IconButton(tooltip:'Next day',onPressed:_index+1>=_days.length?null:()=>setState(()=>_index++),icon:const Icon(Icons.chevron_right)),
        ]),
        if(_index!=today)TextButton(onPressed:()=>setState(()=>_index=today),child:const Text('Today')),
        Text(d.topic,style:theme.textTheme.titleMedium),
        const SizedBox(height:10),
        LinearProgressIndicator(value:List.generate(d.tasks.length,(j)=>_done.contains('$_index-$j')).where((x)=>x).length/d.tasks.length),
        const SizedBox(height:6),
        const Text('Check off each task here. Test scores are tracked separately.'),
        for(final (j,t) in d.tasks.indexed)...[
          CheckboxListTile(contentPadding:EdgeInsets.zero,controlAffinity:ListTileControlAffinity.leading,
            value:_done.contains('$_index-$j'),onChanged:_busy?null:(_)=>_toggle('$_index-$j'),
            title:Text(t.title),subtitle:Text([if(t.minutes>0)'${t.minutes} min',...t.filters,t.detail].where((v)=>v.isNotEmpty).join(' · '))),
          if(t.size>0)OutlinedButton.icon(icon:const Icon(Icons.play_arrow_rounded),
            onPressed:_busy?null:()=>widget.prepare((day:d,task:t)),
            label:Text('Prepare ${d.mode} · ${t.size}')),
        ],
        const Divider(),
      ],
      TextButton.icon(onPressed:_busy?null:_import,icon:const Icon(Icons.file_open_outlined),
        label:Text(d==null?'Import plan (.json)':'Import another plan')),
    ]));
  }
}
