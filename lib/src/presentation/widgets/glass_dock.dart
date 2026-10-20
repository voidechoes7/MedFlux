import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// A glass-inspired mobile dock. A touch can begin on a tab, move across
/// neighboring tabs, and select the destination beneath the finger on release.
class GlassDock extends StatefulWidget {
  const GlassDock({
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
    super.key,
  });

  final List<GlassDestination> destinations;
  final int? selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  State<GlassDock> createState() => _GlassDockState();
}

class _GlassDockState extends State<GlassDock> {
  int? _trackingPointer;
  int? _previewIndex;
  double _touchFraction = .5;

  int _indexAt(double x, double width) {
    final fraction = (x / width).clamp(0.0, .999999);
    return (fraction * widget.destinations.length).floor();
  }

  void _onDown(PointerDownEvent event, double width) {
    if (_trackingPointer != null) return;
    HapticFeedback.selectionClick();
    setState(() {
      _trackingPointer = event.pointer;
      _previewIndex = _indexAt(event.localPosition.dx, width);
      _touchFraction =
          (event.localPosition.dx / width).clamp(0.0, 1.0);
    });
  }

  void _onMove(PointerMoveEvent event, double width) {
    if (event.pointer != _trackingPointer) return;
    final next = _indexAt(event.localPosition.dx, width);
    final fraction =
        (event.localPosition.dx / width).clamp(0.0, 1.0);
    final changedTab = next != _previewIndex;
    final changedLens = (fraction - _touchFraction).abs() > .005;
    if (!changedTab && !changedLens) return;
    if (changedTab) HapticFeedback.selectionClick();
    setState(() {
      _previewIndex = next;
      _touchFraction = fraction;
    });
  }

  void _onUp(PointerUpEvent event, double width) {
    if (event.pointer != _trackingPointer) return;
    final inside = event.localPosition.dx >= 0 &&
        event.localPosition.dx <= width &&
        event.localPosition.dy >= 0 &&
        event.localPosition.dy <= 76;
    final chosen = inside ? _indexAt(event.localPosition.dx, width) : null;
    setState(() {
      _trackingPointer = null;
      _previewIndex = null;
      _touchFraction = .5;
    });
    if (chosen != null && chosen != widget.selectedIndex) {
      widget.onSelected(chosen);
    }
  }

  void _onCancel(PointerCancelEvent event) {
    if (event.pointer != _trackingPointer) return;
    setState(() {
      _trackingPointer = null;
      _previewIndex = null;
      _touchFraction = .5;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final active = _previewIndex ?? widget.selectedIndex;
    final duration = reducedMotion
        ? Duration.zero
        : Duration(milliseconds: _trackingPointer == null ? 260 : 55);

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(40),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? .32 : .12),
              blurRadius: 28,
              offset: const Offset(0, 10),
            ),
            BoxShadow(
              color: scheme.primary.withValues(alpha: .08),
              blurRadius: 22,
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(40),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(40),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: dark
                      ? [
                          scheme.surfaceContainerHigh.withValues(alpha: .88),
                          scheme.surface.withValues(alpha: .82),
                        ]
                      : [
                          Colors.white.withValues(alpha: .86),
                          scheme.primaryContainer.withValues(alpha: .72),
                        ],
                ),
                border: Border.all(
                  color: Colors.white.withValues(alpha: dark ? .32 : .91),
                  width: 1.1,
                ),
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  final tabWidth = width / widget.destinations.length;
                  return SizedBox(
                    height: 76,
                    child: Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: (event) => _onDown(event, width),
                      onPointerMove: (event) => _onMove(event, width),
                      onPointerUp: (event) => _onUp(event, width),
                      onPointerCancel: _onCancel,
                      child: Stack(
                        children: [
                          if (active != null)
                            AnimatedPositioned(
                              duration: duration,
                              curve: Curves.easeOutCubic,
                              left: _trackingPointer == null
                                  ? tabWidth * active
                                  : (_touchFraction * width - tabWidth / 2)
                                      .clamp(0.0, width - tabWidth),
                              top: 3,
                              bottom: 3,
                              width: tabWidth,
                              child: IgnorePointer(
                                child: _GlassLens(
                                  dark: dark,
                                  scheme: scheme,
                                  touchFraction: _touchFraction,
                                ),
                              ),
                            ),
                          Row(
                            children: [
                              for (var index = 0;
                                  index < widget.destinations.length;
                                  index++)
                                Expanded(
                                  child: Semantics(
                                    button: true,
                                    selected: active == index,
                                    label: widget.destinations[index].label,
                                    onTap: () => widget.onSelected(index),
                                    child: ExcludeSemantics(
                                      child: SizedBox(
                                        height: 76,
                                        child: Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            AnimatedScale(
                                              duration: duration,
                                              scale: active == index ? 1.12 : 1,
                                              child: Icon(
                                                widget.destinations[index].icon,
                                                size: 24,
                                                color: active == index
                                                    ? scheme.primary
                                                    : scheme.onSurfaceVariant,
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              widget.destinations[index].label,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: active == index
                                                    ? FontWeight.w800
                                                    : FontWeight.w600,
                                                color: active == index
                                                    ? scheme.primary
                                                    : scheme.onSurfaceVariant,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassLens extends StatelessWidget {
  const _GlassLens({
    required this.dark,
    required this.scheme,
    required this.touchFraction,
  });

  final bool dark;
  final ColorScheme scheme;
  final double touchFraction;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(38),
        gradient: LinearGradient(
          begin: Alignment(-1 + touchFraction * .7, -1),
          end: const Alignment(1, 1),
          colors: [
            scheme.tertiary.withValues(alpha: dark ? .40 : .26),
            Colors.white.withValues(alpha: dark ? .65 : .98),
            scheme.primary.withValues(alpha: dark ? .53 : .26),
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: scheme.primary.withValues(alpha: dark ? .25 : .15),
            blurRadius: 16,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(1.5),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(36),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 15, sigmaY: 15),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(36),
                gradient: LinearGradient(
                  begin: Alignment(-.8 + touchFraction * .5, -.9),
                  end: const Alignment(.9, 1),
                  colors: dark
                      ? [
                          Colors.white.withValues(alpha: .25),
                          scheme.primary.withValues(alpha: .24),
                          Colors.white.withValues(alpha: .07),
                        ]
                      : [
                          Colors.white.withValues(alpha: .69),
                          scheme.primaryContainer.withValues(alpha: .49),
                          Colors.white.withValues(alpha: .32),
                        ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class GlassDestination {
  const GlassDestination(this.label, this.icon);

  final String label;
  final IconData icon;
}
