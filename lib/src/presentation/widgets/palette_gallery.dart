import 'package:flutter/material.dart';
import '../qynx_appearance.dart';
import '../theme.dart';

class QynxPaletteGallery extends StatefulWidget {
  const QynxPaletteGallery({required this.appearance, required this.night, super.key});
  final QynxAppearance appearance;
  final bool night;
  @override
  State<QynxPaletteGallery> createState() => _QynxPaletteGalleryState();
}

class _QynxPaletteGalleryState extends State<QynxPaletteGallery> {
  String _query = '';
  bool _signature = true;
  @override
  Widget build(BuildContext context) {
    final all = NeoPalette.values.where((p) => widget.night || !p.darkOnly);
    final palettes = all.where((p) => (!_signature || NeoPalette.featured.contains(p)) &&
      '${p.label} ${p.pairing}'.toLowerCase().contains(_query.trim().toLowerCase())).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        ChoiceChip(label: const Text('Signature'), selected: _signature,
          onSelected: (_) => setState(() => _signature = true)),
        ChoiceChip(label: Text('All ${all.length} themes'), selected: !_signature,
          onSelected: (_) => setState(() => _signature = false)),
      ]),
      const SizedBox(height: 14),
      TextField(onChanged: (s) => setState(() => _query = s),
        decoration: const InputDecoration(labelText: 'Find a theme',
          prefixIcon: Icon(Icons.search_rounded))),
      const SizedBox(height: 18),
      if (palettes.isEmpty) const Padding(padding: EdgeInsets.all(20),
        child: Text('No matching themes. Try another color or name.')),
      LayoutBuilder(builder: (context, constraints) {
        final columns = (constraints.maxWidth / 230).floor().clamp(1, 5);
        final width = (constraints.maxWidth - (columns - 1) * 12) / columns;
        return Wrap(spacing: 12, runSpacing: 12, children: [
          for (final p in palettes) SizedBox(width: width,
            child: _PalettePreview(palette: p, night: widget.night,
              selected: (widget.night ? widget.appearance.nightPalette : widget.appearance.dayPalette) == p,
              onTap: () => widget.appearance.setPaletteFor(p, night: widget.night))),
        ]);
      }),
    ]);
  }
}

class _PalettePreview extends StatelessWidget {
  const _PalettePreview({required this.palette, required this.night,
    required this.selected, required this.onTap});
  final NeoPalette palette;
  final bool night, selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final s = buildNeoTheme(night ? Brightness.dark : Brightness.light, palette).colorScheme;
    Widget line(double width) => Container(width: width, height: 4,
      decoration: BoxDecoration(color: s.onSurface.withValues(alpha: .2),
        borderRadius: BorderRadius.circular(4)));
    return Semantics(button: true, selected: selected, label: palette.label,
      child: Material(color: s.surfaceContainerLow, borderRadius: BorderRadius.circular(20),
        child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(20),
          child: Container(padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(20),
              border: Border.all(color: selected ? s.primary : s.outlineVariant, width: selected ? 2 : 1)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(height: 85, padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(12),
                  gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
                    colors: [Color.alphaBlend(s.primary.withValues(alpha: .14), s.surface), s.surface])),
                child: Row(children: [
                  Container(width: 24, decoration: BoxDecoration(color: s.primaryContainer,
                    borderRadius: BorderRadius.circular(6)), child: Icon(Icons.menu_book_rounded,
                      size: 14, color: s.onPrimaryContainer)),
                  const SizedBox(width: 9),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('MedFlux', style: TextStyle(color: s.primary, fontSize: 10,
                      fontWeight: FontWeight.w900, letterSpacing: 1.5)),
                    const SizedBox(height: 8), line(75), const SizedBox(height: 5), line(54),
                    const Spacer(),
                    Row(children: [for (final color in [s.primary, s.tertiary, s.primaryContainer])
                      Padding(padding: const EdgeInsets.only(right: 5), child: Container(width: 16,
                        height: 8, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))))]),
                  ])),
                ])),
              const SizedBox(height: 13),
              Row(children: [Expanded(child: Text(palette.label,
                style: TextStyle(color: s.onSurface, fontSize: 14, fontWeight: FontWeight.w800))),
                if (selected) Icon(Icons.check_circle_rounded, color: s.primary, size: 19)]),
              const SizedBox(height: 5),
              Text(palette.pairing, style: TextStyle(color: s.onSurfaceVariant, fontSize: 11, height: 1.4)),
            ])),
        )),
    );
  }
}
