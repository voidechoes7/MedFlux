import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_html_table/flutter_html_table.dart';
import 'package:qynx_qbank/src/presentation/widgets/study_table_viewport.dart';
void main(){
 test('normalization keeps table content and media, removing only percentage width hints',(){
  const source='<table style="width:100%;border:1px solid"><tr><td colspan="2" style="width:100%;color:red">Heading <img src="qynx-media:synthetic"></td></tr><tr><td width="30%">Left</td><td width="240">Right</td></tr></table>';
  final normalized=normalizeStudyTables(source);
  expect(normalized,contains('colspan="2"'));expect(normalized,contains('qynx-media:synthetic'));
  expect(normalized,contains('Heading'));expect(normalized,contains('Left'));expect(normalized,contains('Right'));
  expect(normalized,contains('width="240"'));expect(normalized,contains('color:red'));expect(normalized,contains('border:1px solid'));
  expect(normalized, isNot(contains('100%')));expect(normalized,isNot(contains('30%')));
 });
 for(final width in [390.0,1000.0]){
 testWidgets('percentage table with merged header renders within viewport at $width',(t)async{
  t.view.physicalSize=Size(width,1200);t.view.devicePixelRatio=1;addTearDown(t.view.resetPhysicalSize);addTearDown(t.view.resetDevicePixelRatio);
  final rows=List.generate(4,(i)=>'<tr><td style="width:30%"><p>Agent $i</p></td><td style="width:35%"><p>Mechanism $i</p></td><td style="width:35%"><p>Effect $i</p></td></tr>').join();
  await t.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:Html(data:normalizeStudyTables('<div><table style="width:100%"><tbody><tr><td colspan="3" style="width:100%"><p><strong>Synthetic mechanisms</strong></p></td></tr>$rows</tbody></table></div><p>Following explanation</p>'),extensions:[TagWrapExtension(tagsToWrap:{'table'},builder:(child)=>StudyTableViewport(child:child)),TableHtmlExtension()])))));
  await t.pumpAndSettle();expect(t.takeException(),isNull);expect(find.textContaining('Synthetic mechanisms'),findsWidgets);
  expect(t.getTopLeft(find.textContaining('Following explanation').last).dy,lessThan(1100));
 });
}}
