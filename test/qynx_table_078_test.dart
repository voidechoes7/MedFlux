import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_html_table/flutter_html_table.dart';
import 'package:qynx_qbank/src/presentation/widgets/study_table_viewport.dart';
void main(){for(final width in [390.0,1000.0]){
 testWidgets('percentage table with merged header renders within viewport at $width',(t)async{
  t.view.physicalSize=Size(width,1200);t.view.devicePixelRatio=1;addTearDown(t.view.resetPhysicalSize);addTearDown(t.view.resetDevicePixelRatio);
  final rows=List.generate(4,(i)=>'<tr><td style="width:30%"><p>Agent $i</p></td><td style="width:35%"><p>Mechanism $i</p></td><td style="width:35%"><p>Effect $i</p></td></tr>').join();
  await t.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:Html(data:'<div><table style="width:100%"><tbody><tr><td colspan="3" style="width:100%"><p><strong>Synthetic mechanisms</strong></p></td></tr>$rows</tbody></table></div><p>Following explanation</p>',extensions:[TagWrapExtension(tagsToWrap:{'table'},builder:(child)=>StudyTableViewport(child:child)),TableHtmlExtension()])))));
  await t.pumpAndSettle();expect(t.takeException(),isNull);expect(find.textContaining('Synthetic mechanisms'),findsWidgets);
  expect(t.getTopLeft(find.textContaining('Following explanation').last).dy,lessThan(1100));
 });
}}
