import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/presentation/theme.dart';
import 'package:qynx_qbank/src/presentation/widgets/page_frame.dart';

void main() {
  testWidgets('pushed pages retain a dark surface and readable heading',
      (tester) async {
    final theme = buildNeoTheme(Brightness.dark, NeoPalette.synthwave);
    await tester.pumpWidget(MaterialApp(
      theme: theme,
      home: Scaffold(
        body: Builder(builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => const PageFrame(
              title: 'Step 2 CK QBank',
              subtitle: 'Validated local content',
              children: [MetricCard(label: 'Questions', value: '4085', icon: Icons.quiz)],
            ),
          )),
          child: const Text('Open'),
        )),
      ),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(Scaffold), findsOneWidget);
    expect(tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        isNull); // Uses the configured scaffold background.
    expect(tester.widget<Text>(find.text('Step 2 CK QBank')).style?.color,
        theme.colorScheme.onSurface);
    expect(tester.widget<Text>(find.text('4085')).style?.color,
        theme.colorScheme.onSurface);
  });
}
