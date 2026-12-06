import 'package:flutter/material.dart';

/// Presentation only: destinations never decide account authorization.
class QynxDesktopWorkspace extends StatelessWidget {
  const QynxDesktopWorkspace({required this.child, required this.selected,
    required this.reviewKind, required this.onSelect, required this.onReview,
    required this.onSettings, required this.onFind, super.key});
  final Widget child;
  final int selected;
  final String reviewKind;
  final ValueChanged<int> onSelect;
  final ValueChanged<String> onReview;
  final VoidCallback onSettings, onFind;

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    Widget section(String label) => Padding(
      padding: const EdgeInsets.fromLTRB(18, 22, 16, 9),
      child: Text(label, style: Theme.of(context).textTheme.labelSmall?.copyWith(
        color: s.onSurfaceVariant, letterSpacing: 1.7)));
    Widget destination(String title, IconData icon, bool active, VoidCallback tap) =>
      Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        child: ListTile(dense: true, selected: active,
          selectedTileColor: s.primaryContainer,
          selectedColor: s.onPrimaryContainer,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          leading: Icon(icon, size: 21), title: Text(title), onTap: tap,
          trailing: active ? Icon(Icons.circle, size: 6, color: s.primary) : null));
    return Row(children: [
      SizedBox(width: 244, child: Material(color: s.surfaceContainerLow,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: const EdgeInsets.fromLTRB(24, 26, 20, 12), child: Row(children: [
            ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.asset(
              'assets/branding/medflux_icon.jpg', width: 43, height: 43)),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('MedFlux', style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w900, letterSpacing: 2)),
              Text('STUDY WORKSPACE', style: TextStyle(fontSize: 9,
                letterSpacing: 1.2, color: s.onSurfaceVariant), maxLines: 1, overflow: TextOverflow.ellipsis),
            ])),
          ])),
          Expanded(child: ListView(children: [
            section('WORKSPACE'),
            destination('Dashboard', Icons.space_dashboard_outlined, selected == 0, () => onSelect(0)),
            destination('Medical QBank', Icons.menu_book_rounded, selected == 1, () => onSelect(1)),
            destination('Create test', Icons.add_circle_outline_rounded, selected == 2, () => onSelect(2)),
            destination('Progress', Icons.insights_rounded, selected == 3, () => onSelect(3)),
            destination('Previous tests', Icons.history_rounded, selected == 4, () => onSelect(4)),
            section('YOUR REVIEW'),
            for (final row in const [
              ('marked', 'Marked', Icons.bookmark_outline_rounded),
              ('incorrect', 'Incorrect', Icons.error_outline_rounded),
              ('unused', 'Unused', Icons.auto_awesome_outlined),
              ('notes', 'Notes', Icons.sticky_note_2_outlined),
            ]) destination(row.$2, row.$3, selected == 6 && reviewKind == row.$1,
              () => onReview(row.$1)),
            destination('Find question', Icons.manage_search_rounded, false, onFind),
          ])),
          Divider(height: 1, color: s.outlineVariant),
          const SizedBox(height: 8),
          destination('Account & access', Icons.person_outline_rounded, selected == 5, () => onSelect(5)),
          destination('Appearance & settings', Icons.palette_outlined, false, onSettings),
          Padding(padding: const EdgeInsets.fromLTRB(24, 12, 20, 22),
            child: Text('USMLE STEPS 1–3', style: TextStyle(fontSize: 10,
              letterSpacing: 1.8, color: s.onSurfaceVariant))),
        ]))),
      VerticalDivider(width: 1, thickness: 1, color: s.outlineVariant),
      Expanded(child: Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1320), child: child))),
    ]);
  }
}

