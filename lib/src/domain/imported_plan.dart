import 'dart:convert';

class PrepTask {
  PrepTask(this.title,this.detail,this.minutes,this.size,this.filters,this.subject);
  final String title, detail;
  final int minutes, size;
  final List<String> filters;
  final bool subject;

  Set<int> resolve(Map<String,dynamic> catalog) {
    final rows = (catalog[subject?'subjects':'systems'] as List? ?? []).whereType<Map>();
    final result = <int>{};
    for (final name in filters) {
      final matches = rows.where((r)=>r['id'] is int &&
        '${r['name']}'.split(' (').first.trim().toLowerCase()==name.toLowerCase());
      if (matches.isEmpty) throw const FormatException('Filter unavailable');
      result.addAll(matches.map((r)=>r['id'] as int));
    }
    return result;
  }
}

class PrepDay {
  PrepDay(this.date,this.title,this.topic,this.mode,this.form,this.tasks);
  final DateTime date;
  final String title, topic, mode;
  final int? form;
  final List<PrepTask> tasks;
  int get count => tasks.fold<int>(0,(n,t)=>n+t.size);
}

List<PrepDay> readPrepPlan(String raw) {
  void check(bool ok) { if (!ok) throw const FormatException('Invalid plan'); }
  String label(dynamic x,int max) {
    check(x is String && x.length<=max && !RegExp(r'[\x00-\x1f]').hasMatch(x));
    return x as String;
  }
  check(raw.length<=400000);
  final data=jsonDecode(raw);
  check(data is Map && data['format']=='medflux-step1-v1');
  final rows=data['days'];
  check(rows is List && rows.isNotEmpty && rows.length<=366);
  final days=<PrepDay>[];
  for(final row in rows as List) {
    check(row is Map);
    final iso=label(row['date'],10);
    final date=DateTime.parse(iso);
    check(date.year>=2020 && date.year<=2100 && date.toIso8601String().split('T').first==iso);
    if(days.isNotEmpty){
      final last=days.last.date;
      check(date==DateTime(last.year,last.month,last.day+1));
    }
    final mode=label(row['mode'],8);
    check(['tutor','exam','review'].contains(mode));
    final form=row['nbme'] as int?;
    check(form==null || (mode=='exam' && form>=1 && form<=99));
    final items=row['tasks'];
    check(items is List && items.isNotEmpty && items.length<=24);
    final tasks=<PrepTask>[];
    for(final item in items as List) {
      check(item is Map);
      final size=item['size'] as int;
      final minutes=item['minutes'] as int;
      check(minutes>=0 && minutes<=1440 && size>=0 && size<=40);
      check(mode!='review'||size==0);
      final filters=(item['filters'] as List? ?? []).map((s)=>label(s,110)).toList();
      check(filters.length<=8 && (form==null || filters.isEmpty));
      tasks.add(PrepTask(label(item['title'],200),label(item['detail'],700),
        minutes,size,filters,item['subject']==true));
    }
    days.add(PrepDay(date,label(row['title'],130),label(row['topic'],210),mode,form,tasks));
  }
  return days;
}
