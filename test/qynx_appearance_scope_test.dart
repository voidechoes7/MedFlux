import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/main.dart';
import 'package:qynx_qbank/src/presentation/qynx_appearance.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  testWidgets('theme updates keep appearance available across routes',
      (tester) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final appearance = QynxAppearance(SharedPreferencesAsync());
    await tester.pumpWidget(QynxApp(
      configured: false, appearance: appearance));

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(MaterialPageRoute<void>(builder: (context) => Scaffold(
      body: Text(QynxAppearanceScope.of(context).palette.label))));
    await tester.pumpAndSettle();

    appearance.mode = ThemeMode.dark;
    appearance.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text(appearance.palette.label), findsOneWidget);

    navigator.pop();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
