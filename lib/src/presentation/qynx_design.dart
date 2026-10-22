import 'dart:ui';

import 'package:flutter/material.dart';

const qynxInk = Color(0xFF1C3447);
const qynxBlue = Color(0xFF245C83);
const qynxSky = Color(0xFF87B9DB);
const qynxMist = Color(0xFFF1F8FC);

ThemeData qynxTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: qynxBlue, brightness: Brightness.light,
    surface: const Color(0xFFF8FCFF),
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: qynxMist,
    appBarTheme: const AppBarTheme(
      backgroundColor: Color(0xFFF2F9FD),
      foregroundColor: qynxInk,
      elevation: 0,
      centerTitle: false,
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: const Color(0xEFFFFDFD),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(25),
        side: const BorderSide(color: Color(0xFFCEDFE9)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: const Color(0xFFE5F2F8),
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 17),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(19),
        borderSide: BorderSide.none,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: qynxBlue,
        foregroundColor: Colors.white,
        minimumSize: const Size(48, 52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: qynxBlue,
        minimumSize: const Size(48, 50),
        side: const BorderSide(color: Color(0xFF9CBBD0)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
    ),
    textTheme: ThemeData.light().textTheme.apply(
      bodyColor: qynxInk, displayColor: qynxInk,
    ),
  );
}

class QynxBackdrop extends StatelessWidget {
  const QynxBackdrop({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft, end: Alignment.bottomRight,
        colors: [Color(0xFFD7EDFA), Color(0xFFE9F8FC), Color(0xFFD7F4EF)],
      ),
    ),
    child: child,
  );
}

class QynxPanel extends StatelessWidget {
  const QynxPanel({required this.child, this.padding = const EdgeInsets.all(20),
    super.key});
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: Padding(padding: padding, child: child),
  );
}

class QynxIntro extends StatelessWidget {
  const QynxIntro({required this.title, required this.subtitle,
    this.kicker = 'QYNX  /  STEP 1', super.key});
  final String title;
  final String subtitle;
  final String kicker;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 25),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(width: 42, height: 4, decoration: BoxDecoration(
        color: qynxBlue, borderRadius: BorderRadius.circular(4))),
      const SizedBox(height: 18),
      Text(kicker, style: const TextStyle(color: qynxBlue,
        fontSize: 12, letterSpacing: 2, fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      Text(title, style: Theme.of(context).textTheme.headlineMedium?.copyWith(
        fontWeight: FontWeight.w400, letterSpacing: -.6)),
      const SizedBox(height: 8),
      Text(subtitle, style: Theme.of(context).textTheme.bodyLarge?.copyWith(
        color: const Color(0xFF536B79), height: 1.35)),
    ]),
  );
}

class QynxMetric extends StatelessWidget {
  const QynxMetric({required this.icon, required this.value,
    required this.label, super.key});
  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => QynxPanel(
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(
        color: const Color(0xFFDBEFF5),
        borderRadius: BorderRadius.circular(14)),
        child: Icon(icon, color: qynxBlue)),
      const SizedBox(height: 22),
      Text(value, style: Theme.of(context).textTheme.headlineMedium),
      const SizedBox(height: 4),
      Text(label, style: Theme.of(context).textTheme.bodyMedium),
    ]),
  );
}

class QynxDock extends StatelessWidget {
  const QynxDock({required this.selected, required this.onSelect, super.key});
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    const tabs = [
      (Icons.home_rounded, 'Home'),
      (Icons.menu_book_rounded, 'QBank'),
      (Icons.add_circle_outline_rounded, 'Test'),
      (Icons.insights_rounded, 'Progress'),
    ];
    return SafeArea(top: false, child: Padding(
      padding: const EdgeInsets.fromLTRB(13, 0, 13, 9),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(34),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 15, sigmaY: 15),
          child: Container(
            height: 76,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(34),
              border: Border.all(color: Colors.white.withValues(alpha: .9),
                width: 1.5),
              gradient: const LinearGradient(colors: [
                Color(0xEDFFFFFF), Color(0xD7B6DBF1), Color(0xE1FFFFFF)]),
              boxShadow: const [BoxShadow(color: Color(0x3389B9D8),
                blurRadius: 19, offset: Offset(0, 5))],
            ),
            child: Row(children: [
              for (var i = 0; i < tabs.length; i++)
                Expanded(child: InkWell(
                  onTap: () => onSelect(i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    margin: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i == selected ? const Color(0x9987BDE0) : null,
                    ),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(tabs[i].$1, color: i == selected
                          ? qynxBlue : const Color(0xFF4A5F70)),
                        const SizedBox(height: 3),
                        Text(tabs[i].$2, style: TextStyle(
                          fontSize: 11, color: i == selected
                            ? qynxBlue : const Color(0xFF4A5F70))),
                      ]),
                  ),
                )),
            ]),
          ),
        ),
      ),
    ));
  }
}
