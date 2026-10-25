import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/presentation/qynx_home.dart';
import 'package:qynx_qbank/src/presentation/qynx_appearance.dart';
import 'package:qynx_qbank/src/presentation/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class DashboardApi implements QynxApi {
  String access='owner';
  Map<String,dynamic>? requested;
  @override Future<Map<String,dynamic>> me() async=>{'access':access};
  @override Future<Map<String,dynamic>> blocks() async=>{'blocks':[]};
  @override Future<Map<String,dynamic>> progress() async=>{'answered':12,'correct':9,'incorrect':3,'uniqueAnswered':12,'subjects':[{'id':1,'answered':12,'correct':9}]};
  @override Future<Map<String,dynamic>> catalog() async=>{
    'subjects':[{'id':1,'name':'Microbiology','questionCount':17},{'id':2,'name':'Physiology','questionCount':25}],
    'systems':[{'id':10,'name':'Infectious Diseases (Fungal infections)','questionCount':7},{'id':11,'name':'Dermatology (Parasites)','questionCount':10},{'id':12,'name':'Cardiovascular System (Physiology)','questionCount':25}],
    'availability':{'version':1,'subjectSystemCounts':[{'subjectId':1,'systemId':10,'available':7},{'subjectId':1,'systemId':11,'available':10},{'subjectId':2,'systemId':12,'available':25}]},
    'subjectSystemCounts':[{'subjectId':1,'systemId':10,'questionCount':7},{'subjectId':1,'systemId':11,'questionCount':10},{'subjectId':2,'systemId':12,'questionCount':25}]};
  @override void close(){}
  @override dynamic noSuchMethod(Invocation i)=>super.noSuchMethod(i);
}
void main(){
 for(final brightness in Brightness.values){
  testWidgets('cyber dashboard and focused systems work in ${brightness.name}',(tester) async {
    tester.view.physicalSize=const Size(390,844);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferencesAsyncPlatform.instance=InMemorySharedPreferencesAsync.empty();
    final appearance=QynxAppearance(SharedPreferencesAsync());final api=DashboardApi();final key=GlobalKey();
    await tester.pumpWidget(MaterialApp(theme:buildNeoTheme(brightness,NeoPalette.qynxCyber),
      builder:(context,child)=>QynxAppearanceScope(appearance:appearance,child:child!),
      home:RepaintBoundary(key:key,child:QynxHome(api:api))));
    await tester.pumpAndSettle();
    expect(find.text('75%'),findsWidgets);expect(tester.takeException(),isNull);
    final boundary=key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image=await boundary.toImage(pixelRatio:1);
      final data=await image.toByteData(format:ui.ImageByteFormat.png);
      final path=File('build/review/cyber-${brightness.name}.png');
      await path.parent.create(recursive:true);
      await path.writeAsBytes(data!.buffer.asUint8List());image.dispose();
    });
    // Selecting a dashboard subject starts a focused source, not every system.
    await tester.scrollUntilVisible(find.text('Microbiology'),150,scrollable:find.byType(Scrollable).first);
    await Scrollable.ensureVisible(tester.element(find.text('Microbiology')),alignment:.4);await tester.pumpAndSettle();
    await tester.tap(find.text('Microbiology'));await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Systems'),150,scrollable:find.byType(Scrollable).first);
    await Scrollable.ensureVisible(tester.element(find.text('Systems')),alignment:.4);await tester.pumpAndSettle();
    await tester.tap(find.text('Systems'));await tester.pumpAndSettle();
    expect(find.text('Infectious Diseases'),findsOneWidget);expect(find.text('Dermatology'),findsOneWidget);
    expect(find.text('Cardiovascular System'),findsNothing);
    await tester.tap(find.text('Dermatology'));await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.textContaining('Start tutor block'),150,scrollable:find.byType(Scrollable).first);
    final button=tester.widget<FilledButton>(find.widgetWithText(FilledButton,'Start tutor block'));
    expect(button.onPressed,isNotNull);expect(tester.takeException(),isNull);
    api.access='none';await tester.tap(find.byTooltip('Refresh'));await tester.pumpAndSettle();
    expect(find.text('Subscription required'),findsOneWidget);
    expect(find.text('Start tutor block'),findsNothing);expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
 }
}
