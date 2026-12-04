import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../qynx_design.dart';

/// A desktop account workspace with independently scrollable branding and form.
/// No account identity is rendered by the frame itself.
class QynxAuthWorkspace extends StatelessWidget {
  const QynxAuthWorkspace({required this.child, super.key});
  final Widget child;

  Widget _brand(BuildContext context, {required bool desktop}) => Column(
    crossAxisAlignment: desktop ? CrossAxisAlignment.start : CrossAxisAlignment.center,
    children: [
      ClipRRect(borderRadius: BorderRadius.circular(22), child: Image.asset(
        'assets/branding/qynx_logo.jpg', width: desktop ? 104 : 140,
        height: desktop ? 104 : 130, fit: BoxFit.cover)),
      const SizedBox(height: 24),
      Text('QYNX Medical QBank', textAlign: desktop ? TextAlign.left : TextAlign.center,
        style: Theme.of(context).textTheme.headlineLarge),
      const SizedBox(height: 12),
      Text('USMLE Step 1, Step 2 CK and Step 3.', style: Theme.of(context).textTheme.titleMedium),
      if (desktop) ...[
        const SizedBox(height: 36),
        for (final row in const [
          (Icons.menu_book_outlined, 'Tutor & exam practice'),
          (Icons.insights_outlined, 'Progress across your devices'),
          (Icons.lock_outline_rounded, 'Protected account access'),
        ]) Padding(padding: const EdgeInsets.only(bottom: 20), child: Row(children: [
          Icon(row.$1, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 14), Expanded(child: Text(row.$2)),
        ])),
      ],
    ],
  );

  @override Widget build(BuildContext context) => QynxBackdrop(child: SafeArea(
    child: LayoutBuilder(builder: (context, constraints) {
      final desktop = !kIsWeb && defaultTargetPlatform == TargetPlatform.windows && constraints.maxWidth >= 820;
      if (!desktop) return Center(child: SingleChildScrollView(
        padding: const EdgeInsets.all(22), child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480), child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _brand(context, desktop: false), const SizedBox(height: 28), child,
            ]))));
      return Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1280),
        child: Row(key: const Key('qynx-desktop-auth'), children: [
          Expanded(flex: 5, child: SingleChildScrollView(padding: const EdgeInsets.all(40),
            child: _brand(context, desktop: true))),
          VerticalDivider(width: 1, color: Theme.of(context).colorScheme.outlineVariant),
          Expanded(flex: 6, child: Center(child: SingleChildScrollView(
            padding: const EdgeInsets.all(28), child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480), child: child)))),
        ])));
    }),
  ));
}

