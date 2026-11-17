import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:qynx_qbank/src/presentation/qynx_appearance.dart';
import 'package:qynx_qbank/src/presentation/theme.dart';
import 'package:qynx_qbank/src/presentation/widgets/palette_gallery.dart';
import 'package:qynx_qbank/src/presentation/widgets/desktop_workspace.dart';

void main() {
  setUp(() => SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty());
  testWidgets('all night palettes can be found and a selection survives restart', (tester) async {
    final appearance = QynxAppearance(SharedPreferencesAsync());
    await appearance.load();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: QynxPaletteGallery(appearance: appearance, night: true)))));
    await tester.tap(find.text('All ${NeoPalette.values.length} themes'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Sakura');
    await tester.pumpAndSettle();
    await tester.tap(find.byWidgetPredicate((widget) => widget is Text && widget.data == 'Sakura'));
    await tester.pumpAndSettle();
    final restored = QynxAppearance(SharedPreferencesAsync());
    await restored.load();
    expect(restored.nightPalette, NeoPalette.sakura);
    expect(restored.mode, ThemeMode.dark);
    expect(tester.takeException(), isNull);
  });
  testWidgets('palette cards adapt to narrow containers and large text', (tester) async {
    final appearance = QynxAppearance(SharedPreferencesAsync());
    await tester.pumpWidget(MaterialApp(home: MediaQuery(
      data: const MediaQueryData(textScaler: TextScaler.linear(1.4)),
      child: Scaffold(body: Center(child: SizedBox(width: 300,
        child: SingleChildScrollView(child: QynxPaletteGallery(appearance: appearance, night: false))))))));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
  testWidgets('desktop navigation dispatches destinations without opening owner controls', (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    int? selected;
    String? review;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: QynxDesktopWorkspace(
      selected: 0, reviewKind: 'marked', onSelect: (v) => selected = v,
      onReview: (v) => review = v, onSettings: () {}, onFind: () {},
      child: const Text('Study content')))));
    await tester.tap(find.text('Create test'));
    expect(selected, 2);
    await tester.tap(find.text('Incorrect'));
    expect(review, 'incorrect');
    expect(find.text('Owner workspace'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
