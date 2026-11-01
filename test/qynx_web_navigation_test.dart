import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/presentation/widgets/glass_dock.dart';

void main() {
  Future<void> mount(WidgetTester tester, ValueChanged<int> onSelected) =>
    tester.pumpWidget(MaterialApp(home: Scaffold(bottomNavigationBar: GlassDock(
      lightweight: true, selectedIndex: 0, onSelected: onSelected,
      destinations: const [GlassDestination('Home', Icons.home),
        GlassDestination('QBank', Icons.book), GlassDestination('Test', Icons.add)],
    ))));

  testWidgets('web dock paints without a backdrop filter or moving selector', (tester) async {
    await mount(tester, (_) {});
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byType(AnimatedPositioned), findsNothing);
  });
  testWidgets('a tap selects its destination once and the current tab is a no-op', (tester) async {
    final selected = <int>[];
    await mount(tester, selected.add);
    await tester.tap(find.text('QBank')); await tester.pumpAndSettle();
    expect(selected, [1]);
    await tester.tap(find.text('Home')); await tester.pumpAndSettle();
    expect(selected, [1]);
  });
  testWidgets('a swipe across the dock does not accidentally change tabs', (tester) async {
    final selected = <int>[];
    await mount(tester, selected.add);
    await tester.drag(find.text('Home'), const Offset(130, 0));
    await tester.pumpAndSettle(); expect(selected, isEmpty);
  });
}
