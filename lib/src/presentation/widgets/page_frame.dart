import 'package:flutter/material.dart';

class PageFrame extends StatelessWidget {
  const PageFrame({
    required this.title,
    required this.subtitle,
    required this.children,
    this.actions = const [],
    super.key,
  });

  final String title;
  final String subtitle;
  final List<Widget> children;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final desktop = width >= 920;
    final scheme = Theme.of(context).colorScheme;
    final hasDock = Scaffold.maybeOf(context)?.widget.bottomNavigationBar != null;
    final headingContent = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 38,
          height: 4,
          decoration: BoxDecoration(
            color: scheme.primary,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        const SizedBox(height: 14),
        Text(title, style: Theme.of(context).textTheme.headlineMedium?.copyWith(
              color: scheme.onSurface,
            )),
        const SizedBox(height: 6),
        Text(
          subtitle,
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
        ),
      ],
    );
    final heading = desktop
        ? Container(
            padding: const EdgeInsets.fromLTRB(22, 20, 22, 19),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  scheme.primary.withValues(alpha: .13),
                  scheme.tertiary.withValues(alpha: .06),
                  scheme.surfaceContainerLow.withValues(alpha: .42),
                ],
              ),
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: scheme.outlineVariant.withValues(alpha: .42)),
              boxShadow: [
                BoxShadow(
                  color: scheme.primary.withValues(alpha: .08),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: headingContent,
          )
        : headingContent;
    final body = SafeArea(
      top: desktop,
      child: ListView(
        key: PageStorageKey<String>('page-$title'),
        padding: EdgeInsets.fromLTRB(
          desktop ? 34 : 18,
          desktop ? 30 : 22,
          desktop ? 34 : 18,
          hasDock ? 116 : 40,
        ),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1180),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final actionRow =
                          Wrap(spacing: 10, runSpacing: 10, children: actions);
                      if (actions.isEmpty) return heading;
                      if (constraints.maxWidth < 720) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            heading,
                            const SizedBox(height: 18),
                            actionRow,
                          ],
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(child: heading),
                          const SizedBox(width: 24),
                          actionRow,
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 28),
                  ...children,
                ],
              ),
            ),
          ),
        ],
      ),
    );
    // A PageFrame may be a tab body or an independently pushed route.
    // Pushed routes need their own surface and inherited Material text colors.
    final framedBody = desktop
        ? DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  scheme.surface,
                  Color.alphaBlend(scheme.primary.withValues(alpha: .025), scheme.surface),
                  scheme.surface,
                ],
              ),
            ),
            child: body,
          )
        : body;
    return Scaffold.maybeOf(context) == null
        ? Scaffold(
            appBar: Navigator.of(context).canPop()
                ? AppBar(title: const Text('Back to workspace')) : null,
            body: framedBody)
        : framedBody;
  }
}

class MetricCard extends StatelessWidget {
  const MetricCard({
    required this.label,
    required this.value,
    required this.icon,
    this.detail,
    this.tint,
    super.key,
  });

  final String label;
  final String value;
  final IconData icon;
  final String? detail;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final color = tint == null ? Theme.of(context).colorScheme.primary
      : ColorScheme.fromSeed(seedColor: tint!,
          brightness: Theme.of(context).brightness).primary;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: color.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(height: 14),
            Text(value, style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurface,
                )),
            const SizedBox(height: 4),
            Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
            if (detail != null) ...[
              const SizedBox(height: 4),
              Text(
                detail!,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class ResponsiveGrid extends StatelessWidget {
  const ResponsiveGrid(
      {required this.children, this.minimumWidth = 210, super.key});

  final List<Widget> children;
  final double minimumWidth;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 14.0;
        final count =
            ((constraints.maxWidth + gap) / (minimumWidth + gap))
                .floor()
                .clamp(1, 4);
        final itemWidth =
            (constraints.maxWidth - gap * (count - 1)) / count;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final child in children)
              SizedBox(width: itemWidth, child: child),
          ],
        );
      },
    );
  }
}

class EmptyPanel extends StatelessWidget {
  const EmptyPanel({
    required this.icon,
    required this.title,
    required this.message,
    this.action,
    super.key,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 46),
        child: Column(
          children: [
            Icon(icon, size: 48, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 14),
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
            if (action != null) ...[const SizedBox(height: 18), action!],
          ],
        ),
      ),
    );
  }
}
