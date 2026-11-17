import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/main.dart';
import 'package:qynx_qbank/src/presentation/theme.dart';

void main() {
  testWidgets('Windows sign-in uses a desktop workspace with empty account fields', (tester) async {
    debugDefaultTargetPlatformOverride=TargetPlatform.windows;
    try {
    for(final size in [const Size(1280,800),const Size(1024,640),const Size(900,540)]) {
      tester.view.physicalSize=size;tester.view.devicePixelRatio=1;
      await tester.pumpWidget(MaterialApp(theme:buildNeoTheme(Brightness.dark,NeoPalette.qynxCyber),home:const QynxLoginPage()));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('qynx-desktop-auth')),findsOneWidget);
      for(final field in tester.widgetList<TextFormField>(find.byType(TextFormField))) {
        expect(field.controller!.text,isEmpty);
      }
      await tester.ensureVisible(find.widgetWithText(FilledButton,'Sign in'));
      expect(tester.takeException(),isNull);
      await tester.pumpWidget(const SizedBox());
    }
    tester.view.resetPhysicalSize();tester.view.resetDevicePixelRatio();
    } finally {
      debugDefaultTargetPlatformOverride=null;
    }
  });
  testWidgets('small Windows windows and enlarged text remain scrollable', (tester) async {
    debugDefaultTargetPlatformOverride=TargetPlatform.windows;
    try {
    tester.view.physicalSize=const Size(640,480);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(builder:(context,child)=>MediaQuery(data:MediaQuery.of(context).copyWith(textScaler:const TextScaler.linear(1.4)),child:child!),home:const QynxLoginPage()));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(FilledButton,'Sign in'));
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox());
    } finally {
      debugDefaultTargetPlatformOverride=null;
    }
  });
}
