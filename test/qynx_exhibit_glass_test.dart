import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/presentation/qynx_design.dart';
import 'package:qynx_qbank/src/presentation/widgets/study_glass_bar.dart';
import 'package:qynx_qbank/src/presentation/theme.dart';
import 'qynx_feedback_clock_test.dart' as fixture;

class ExhibitApi extends fixture.MediaApi {
  int submissions=0;
  @override Future<Map<String,dynamic>> question(String id,int position) async=>{
    'position':position,'sourceId':15425,
    'stemHtml':'<p><a href="qynx-media:${fixture.MediaApi.stem}">exhibit</a></p>',
    'choices':[{'id':4,'html':'First answer'},{'id':8,'html':'Second answer'}],
    'attachedMediaIds':[],'media':[{'id':fixture.MediaApi.stem,'mime':'image/png'}]};
  @override Future<Map<String,dynamic>> answer(String id,int position,int selected) async {
    submissions++;return super.answer(id,position,selected);
  }
}
void main(){
  testWidgets('linked exhibit opens a zoomable image before answering and closes in background',(tester) async {
    final api=ExhibitApi();await fixture.open(tester,api);
    expect(api.reads,isEmpty);
    // RichText occupies the paragraph width; tap the linked glyphs at its start.
    await tester.tapAt(tester.getTopLeft(find.text('exhibit',findRichText:true))+const Offset(12,8));
    await tester.pumpAndSettle();
    expect(find.text('Exhibit'),findsOneWidget);expect(find.byType(InteractiveViewer),findsOneWidget);
    expect(api.reads[fixture.MediaApi.stem],1);expect(api.submissions,0);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);await tester.pumpAndSettle();
    expect(find.text('Exhibit'),findsNothing);expect(tester.takeException(),isNull);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());tester.view.resetPhysicalSize();tester.view.resetDevicePixelRatio();
  });
  testWidgets('study glass swipe navigates without submitting the selected answer',(tester) async {
    final api=ExhibitApi();await fixture.open(tester,api);
    await tester.tap(find.text('A'));await tester.pumpAndSettle();
    expect(find.text('Submit & next'),findsOneWidget);
    await tester.drag(find.byKey(const ValueKey('study-glass-swipe')),const Offset(-150,0));await tester.pumpAndSettle();
    expect(find.text('Question 4 / 20'),findsOneWidget);expect(api.submissions,0);
    await tester.drag(find.byKey(const ValueKey('study-glass-swipe')),const Offset(150,0));await tester.pumpAndSettle();
    expect(find.text('Question 3 / 20'),findsOneWidget);expect(api.submissions,0);expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());tester.view.resetPhysicalSize();tester.view.resetDevicePixelRatio();
  });
  testWidgets('active MedFlux dock follows press and slide to the destination',(tester) async {
    var selected=0;
    await tester.pumpWidget(MaterialApp(theme:buildNeoTheme(Brightness.dark,NeoPalette.toxicRain),home:Scaffold(
      bottomNavigationBar:StatefulBuilder(builder:(c,setState)=>QynxDock(selected:selected,onSelect:(i)=>setState(()=>selected=i))))));
    final gesture=await tester.startGesture(tester.getCenter(find.text('Home')));
    await gesture.moveTo(tester.getCenter(find.text('Progress')));await tester.pump();
    expect(selected,0);await gesture.up();await tester.pumpAndSettle();expect(selected,3);
    expect(tester.takeException(),isNull);
  });
  test('restored signature themes remain selectable',(){
    expect(NeoPalette.featured,containsAll([NeoPalette.toxicRain,NeoPalette.biohazard]));
    expect(NeoPalette.featured.length,12);
  });
}
