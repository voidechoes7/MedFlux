import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/presentation/widgets/glass_dock.dart';

void main() {
  testWidgets('dock selects on tap and on press-and-slide release',
      (tester) async {
    var selected = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: StatefulBuilder(
            builder: (context, setState) => GlassDock(
              destinations: const [
                GlassDestination('Home', Icons.home),
                GlassDestination('QBank', Icons.book),
                GlassDestination('Test', Icons.add),
                GlassDestination('Progress', Icons.insights),
                GlassDestination('Videos', Icons.video_library),
              ],
              selectedIndex: selected,
              onSelected: (index) => setState(() => selected = index),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Test'));
    await tester.pumpAndSettle();
    expect(selected, 2);

    final gesture = await tester.startGesture(tester.getCenter(find.text('Home')));
    await gesture.moveTo(tester.getCenter(find.text('Progress')));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(selected, 3);
  });
}
