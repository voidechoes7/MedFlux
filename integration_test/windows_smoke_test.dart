import 'package:qynx_qbank/main.dart' show QynxLoginPage;
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:media_kit/media_kit.dart';
import 'package:qynx_qbank/src/presentation/windows_study_media.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/presentation/qynx_home.dart';
import 'package:qynx_qbank/src/presentation/qynx_appearance.dart';
import 'package:qynx_qbank/src/presentation/theme.dart';
import 'package:qynx_qbank/src/presentation/qynx_settings.dart';

class DesktopApi implements QynxApi {
 @override Future<Map<String,dynamic>> me()async=>{'access':'paid','expiresAt':'2070-01-01T00:00:00Z','serverTime':'2069-12-01T00:00:00Z'};
 @override Future<Map<String,dynamic>> profile()async=>{'profile':{'displayName':'Windows learner','examGoal':'step1'}};
 @override Future<Map<String,dynamic>> blocks()async=>{'blocks':[]};
 @override Future<Map<String,dynamic>> progress()async=>{'answered':12,'uniqueAnswered':12,'correct':9,'incorrect':3,'subjects':[],'systems':[]};
 @override Future<Map<String,dynamic>> catalog()async=>{'subjects':[{'id':1,'name':'Microbiology','questionCount':42}], 'systems':[{'id':1,'name':'Infectious disease','questionCount':42}], 'availability':{'version':1,'subjectSystemCounts':[{'subjectId':1,'systemId':1,'available':30}]},'subjectSystemCounts':[{'subjectId':1,'systemId':1,'questionCount':42}]};
 @override void close(){}
 @override dynamic noSuchMethod(Invocation i)=>super.noSuchMethod(i);
}
void main(){
 IntegrationTestWidgetsFlutterBinding.ensureInitialized();
 testWidgets('native Windows sign-in is desktop sized and contains no saved identity',(tester)async{
  final boundary=GlobalKey();
  await tester.pumpWidget(MaterialApp(theme:buildNeoTheme(Brightness.dark,NeoPalette.qynxCyber),home:RepaintBoundary(key:boundary,child:const QynxLoginPage())));
  await tester.pumpAndSettle();
  expect(find.byKey(const Key('qynx-desktop-auth')),findsOneWidget);
  for(final field in tester.widgetList<TextFormField>(find.byType(TextFormField)))expect(field.controller!.text,isEmpty);
  expect(tester.takeException(),isNull);
  await tester.runAsync(()async{final dir=Platform.environment['QYNX_WINDOWS_REVIEW_DIR'];if(dir!=null){
   final image=await(boundary.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage();
   final bytes=await image.toByteData(format:ui.ImageByteFormat.png);await Directory(dir).create(recursive:true);
   await File('$dir/windows-sign-in.png').writeAsBytes(bytes!.buffer.asUint8List());image.dispose();
  }});
  await tester.pumpWidget(const SizedBox.shrink());
 });

 testWidgets('native Windows vault and subscriber dashboard work without owner controls',(tester)async{
  const vault=FlutterSecureStorage();final key='qynx.test.vault.${DateTime.now().microsecondsSinceEpoch}';
  await tester.runAsync(()async{try{await vault.write(key:key,value:'synthetic-only');expect(await vault.read(key:key),'synthetic-only');}finally{await vault.delete(key:key);}});
  final appearance=QynxAppearance(SharedPreferencesAsync());await appearance.load();final boundary=GlobalKey();
  await tester.pumpWidget(MaterialApp(theme:buildNeoTheme(Brightness.dark,NeoPalette.qynxCyber),builder:(c,child)=>QynxAppearanceScope(appearance:appearance,child:child!),home:RepaintBoundary(key:boundary,child:QynxHome(api:DesktopApi()))));
  await tester.pumpAndSettle();expect(find.text('Welcome, Windows learner'),findsOneWidget);expect(find.text('Users · Owner workspace'),findsNothing);expect(find.text('Encrypted general backup'),findsNothing);expect(tester.takeException(),isNull);
  await tester.runAsync(()async{final dir=Platform.environment['QYNX_WINDOWS_REVIEW_DIR'];if(dir!=null){final img=await(boundary.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage();final bytes=await img.toByteData(format:ui.ImageByteFormat.png);await Directory(dir).create(recursive:true);await File('$dir/windows-dashboard.png').writeAsBytes(bytes!.buffer.asUint8List());img.dispose();}});
  await tester.tap(find.byTooltip('Start session'));await tester.pumpAndSettle();expect(find.text('Study mode'),findsOneWidget);expect(tester.takeException(),isNull);
  await tester.pumpWidget(const SizedBox.shrink());
 });
 testWidgets('desktop appearance gallery renders distinct themes without layout errors',(tester)async{
  final appearance=QynxAppearance(SharedPreferencesAsync());
  await appearance.load();
  for(final palette in [NeoPalette.qynxCyber,NeoPalette.noirGold,NeoPalette.ultraviolet]){
   appearance.nightPalette=palette;appearance.mode=ThemeMode.dark;
   final boundary=GlobalKey();
   await tester.pumpWidget(QynxAppearanceScope(appearance:appearance,child:MaterialApp(
    theme:buildNeoTheme(Brightness.dark,palette),home:RepaintBoundary(key:boundary,child:const QynxSettings()))));
   await tester.pumpAndSettle();expect(tester.takeException(),isNull);
   await tester.runAsync(()async{final dir=Platform.environment['QYNX_WINDOWS_REVIEW_DIR'];if(dir!=null){
    final image=await(boundary.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage();
    final bytes=await image.toByteData(format:ui.ImageByteFormat.png);
    await Directory(dir).create(recursive:true);
    await File('$dir/theme-${palette.name}.png').writeAsBytes(bytes!.buffer.asUint8List());image.dispose();
   }});
   await tester.pumpWidget(const SizedBox.shrink());
  }
 });
 testWidgets('Windows multimedia backend forwards authorization and plays a ranged source',(tester)async{
  MediaKit.ensureInitialized();
  final bytes=base64Decode('AAAAIGZ0eXBpc29tAAACAGlzb21pc28yYXZjMW1wNDEAAAOybW9vdgAAAGxtdmhkAAAAAAAAAAAAAAAAAAAD6AAAA+gAAQAAAQAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAgAAAtx0cmFrAAAAXHRraGQAAAADAAAAAAAAAAAAAAABAAAAAAAAA+gAAAAAAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAABAAAAAAEAAAABAAAAAAAAkZWR0cwAAABxlbHN0AAAAAAAAAAEAAAPoAAAIAAABAAAAAAJUbWRpYQAAACBtZGhkAAAAAAAAAAAAAAAAAAAoAAAAKABVxAAAAAAALWhkbHIAAAAAAAAAAHZpZGUAAAAAAAAAAAAAAABWaWRlb0hhbmRsZXIAAAAB/21pbmYAAAAUdm1oZAAAAAEAAAAAAAAAAAAAACRkaW5mAAAAHGRyZWYAAAAAAAAAAQAAAAx1cmwgAAAAAQAAAb9zdGJsAAAAv3N0c2QAAAAAAAAAAQAAAK9hdmMxAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAAAAEAAQABIAAAASAAAAAAAAAABFUxhdmM2MC4zMS4xMDIgbGlieDI2NAAAAAAAAAAAAAAAGP//AAAANWF2Y0MBZAAK/+EAGGdkAAqs2UQmwEQAAAMABAAAAwBQPEiWWAEABmjr48siwP34+AAAAAAQcGFzcAAAAAEAAAABAAAAFGJ0cnQAAAAAAAAa6AAAGugAAAAYc3R0cwAAAAAAAAABAAAACgAABAAAAAAUc3RzcwAAAAAAAAABAAAAAQAAAGBjdHRzAAAAAAAAAAoAAAABAAAIAAAAAAEAABQAAAAAAQAACAAAAAABAAAAAAAAAAEAAAQAAAAAAQAAFAAAAAABAAAIAAAAAAEAAAAAAAAAAQAABAAAAAABAAAIAAAAABxzdHNjAAAAAAAAAAEAAAABAAAACgAAAAEAAAA8c3RzegAAAAAAAAAAAAAACgAAAt0AAAAOAAAADAAAAAwAAAAMAAAAFAAAAA4AAAAMAAAADAAAABQAAAAUc3RjbwAAAAAAAAABAAAD4gAAAGJ1ZHRhAAAAWm1ldGEAAAAAAAAAIWhkbHIAAAAAAAAAAG1kaXJhcHBsAAAAAAAAAAAAAAAALWlsc3QAAAAlqXRvbwAAAB1kYXRhAAAAAQAAAABMYXZmNjAuMTYuMTAwAAAACGZyZWUAAANlbWRhdAAAAq4GBf//qtxF6b3m2Ui3lizYINkj7u94MjY0IC0gY29yZSAxNjQgcjMxMDggMzFlMTlmOSAtIEguMjY0L01QRUctNCBBVkMgY29kZWMgLSBDb3B5bGVmdCAyMDAzLTIwMjMgLSBodHRwOi8vd3d3LnZpZGVvbGFuLm9yZy94MjY0Lmh0bWwgLSBvcHRpb25zOiBjYWJhYz0xIHJlZj0zIGRlYmxvY2s9MTowOjAgYW5hbHlzZT0weDM6MHgxMTMgbWU9aGV4IHN1Ym1lPTcgcHN5PTEgcHN5X3JkPTEuMDA6MC4wMCBtaXhlZF9yZWY9MSBtZV9yYW5nZT0xNiBjaHJvbWFfbWU9MSB0cmVsbGlzPTEgOHg4ZGN0PTEgY3FtPTAgZGVhZHpvbmU9MjEsMTEgZmFzdF9wc2tpcD0xIGNocm9tYV9xcF9vZmZzZXQ9LTIgdGhyZWFkcz0yIGxvb2thaGVhZF90aHJlYWRzPTEgc2xpY2VkX3RocmVhZHM9MCBucj0wIGRlY2ltYXRlPTEgaW50ZXJsYWNlZD0wIGJsdXJheV9jb21wYXQ9MCBjb25zdHJhaW5lZF9pbnRyYT0wIGJmcmFtZXM9MyBiX3B5cmFtaWQ9MiBiX2FkYXB0PTEgYl9iaWFzPTAgZGlyZWN0PTEgd2VpZ2h0Yj0xIG9wZW5fZ29wPTAgd2VpZ2h0cD0yIGtleWludD0yNTAga2V5aW50X21pbj0xMCBzY2VuZWN1dD00MCBpbnRyYV9yZWZyZXNoPTAgcmNfbG9va2FoZWFkPTQwIHJjPWNyZiBtYnRyZWU9MSBjcmY9MjMuMCBxY29tcD0wLjYwIHFwbWluPTAgcXBtYXg9NjkgcXBzdGVwPTQgaXBfcmF0aW89MS40MCBhcT0xOjEuMDAAgAAAACdliIQAEf/+5+P8Cm18xHE6dhj699bXcqLo1x7YozakvH3bhD2xGf0AAAAKQZokbEEP/qpX3gAAAAhBnkJ4h38FvQAAAAgBnmF0Q38HfAAAAAgBnmNqQ38HfQAAABBBmmhJqEFomUwId//+qZ01AAAACkGehkURLDv/Bb0AAAAIAZ6ldEN/B30AAAAIAZ6nakN/B3wAAAAQQZqpSahBbJlMCG///qePiA==');var authorized=0;HttpServer? server;
  await tester.runAsync(()async{
   server=await HttpServer.bind(InternetAddress.loopbackIPv4,0);
   server!.listen((request)async{
    if(request.headers.value('Authorization')!='Bearer synthetic-native-test'){request.response.statusCode=403;await request.response.close();return;}
    authorized++;request.response.headers.set(HttpHeaders.contentTypeHeader,'video/mp4');request.response.headers.set(HttpHeaders.acceptRangesHeader,'bytes');
    final range=RegExp(r'bytes=(\d+)-(\d*)').firstMatch(request.headers.value(HttpHeaders.rangeHeader)??'');
    var start=0,end=bytes.length-1;
    if(range!=null){start=int.parse(range[1]!);if(range[2]!.isNotEmpty)end=int.parse(range[2]!).clamp(0,bytes.length-1).toInt();if(start>=bytes.length){request.response.statusCode=416;await request.response.close();return;}request.response.statusCode=206;request.response.headers.set(HttpHeaders.contentRangeHeader,'bytes $start-$end/${bytes.length}');}
    request.response.contentLength=end-start+1;request.response.add(bytes.sublist(start,end+1));await request.response.close();
   });

  });
  try{
   await tester.pumpWidget(MaterialApp(home:Scaffold(body:WindowsStudyMedia(uri:Uri.parse('http://127.0.0.1:${server!.port}/synthetic.mp4'),headers:const {'Authorization':'Bearer synthetic-native-test'},audioOnly:false,onDiagnostic:debugPrint))));
   final clock=Stopwatch()..start();
   while(find.byKey(const Key('qynx-windows-media-ready')).evaluate().isEmpty&&clock.elapsed<const Duration(seconds:35)){
    await tester.pump(const Duration(milliseconds:100));
    await tester.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:50)));
   }
   expect(authorized,greaterThan(0));expect(find.text('Media playback unavailable.'),findsNothing);expect(find.byKey(const Key('qynx-windows-media-ready')),findsOneWidget);
   expect(tester.widget<Slider>(find.byType(Slider)).max,greaterThan(0));
   await tester.tap(find.byTooltip('Play'));
   await tester.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:350)));await tester.pump();
   expect(tester.widget<Slider>(find.byType(Slider)).value,greaterThan(0));expect(tester.takeException(),isNull);
  }
  finally{await tester.pumpWidget(const SizedBox.shrink());await tester.runAsync(()async{await server?.close(force:true);});}
 });
}

