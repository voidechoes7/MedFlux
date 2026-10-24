import 'package:flutter/material.dart';
import 'dart:ui';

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
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark=scheme.brightness==Brightness.dark;
    return DecoratedBox(decoration:BoxDecoration(color:scheme.surface),child:Stack(children:[
      Positioned.fill(child:IgnorePointer(child:DecoratedBox(decoration:BoxDecoration(
        gradient:RadialGradient(center:const Alignment(-1,-.9),radius:1.3,colors:[
          scheme.primary.withValues(alpha:dark? .12:.07),Colors.transparent]))))),
      Positioned.fill(child:IgnorePointer(child:DecoratedBox(decoration:BoxDecoration(
        gradient:RadialGradient(center:const Alignment(1,.8),radius:1.1,colors:[
          scheme.tertiary.withValues(alpha:dark? .09:.05),Colors.transparent]))))),
      child,
    ]));
  }
}

class QynxPanel extends StatelessWidget {
  const QynxPanel({required this.child, this.padding = const EdgeInsets.all(20),
    super.key});
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final s=Theme.of(context).colorScheme;
    return Container(decoration:BoxDecoration(
      color:s.surfaceContainerLow.withValues(alpha:.9),
      borderRadius:BorderRadius.circular(22),
      border:Border.all(color:s.primary.withValues(alpha:.15)),
      boxShadow:[BoxShadow(color:Colors.black.withValues(alpha:s.brightness==Brightness.dark? .12:.025),blurRadius:22,offset:const Offset(0,8))]),
      child:Material(type:MaterialType.transparency,child:Padding(padding:padding,child:child)));
  }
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
        color: Theme.of(context).colorScheme.primary,
        borderRadius: BorderRadius.circular(4))),
      const SizedBox(height: 18),
      Text(kicker, style: TextStyle(color: Theme.of(context).colorScheme.primary,
        fontSize: 12, letterSpacing: 2, fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      Text(title, style: Theme.of(context).textTheme.headlineMedium?.copyWith(
        fontWeight: FontWeight.w400, letterSpacing: -.6)),
      const SizedBox(height: 8),
      Text(subtitle, style: Theme.of(context).textTheme.bodyLarge?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant, height: 1.35)),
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
    padding:const EdgeInsets.all(14),child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(14)),
        child: Icon(icon, color: Theme.of(context).colorScheme.primary)),
      const SizedBox(height: 12),
      Text(value, maxLines:1,style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight:FontWeight.w700)),
      const SizedBox(height: 4),
      Text(label, style: Theme.of(context).textTheme.labelMedium),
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
    final s=Theme.of(context).colorScheme;
    final dark=s.brightness==Brightness.dark;
    return SafeArea(top:false,child:Padding(padding:const EdgeInsets.fromLTRB(16,8,16,8),
      child:ClipRRect(borderRadius:BorderRadius.circular(26),child:BackdropFilter(
        filter:ImageFilter.blur(sigmaX:26,sigmaY:26),child:Container(
          decoration:BoxDecoration(color:s.surface.withValues(alpha:dark? .66:.70),
            borderRadius:BorderRadius.circular(26),border:Border.all(color:s.primary.withValues(alpha:.24))),
          padding:const EdgeInsets.symmetric(horizontal:6,vertical:7),
          child:Row(children:[for(var i=0;i<tabs.length;i++) Expanded(child:Semantics(
            selected:selected==i,button:true,label:tabs[i].$2,child:InkWell(
              borderRadius:BorderRadius.circular(20),onTap:()=>onSelect(i),
              child:AnimatedContainer(duration:MediaQuery.disableAnimationsOf(context)?Duration.zero:const Duration(milliseconds:220),
                padding:const EdgeInsets.symmetric(vertical:9),decoration:BoxDecoration(
                  borderRadius:BorderRadius.circular(20),
                  gradient:selected==i?LinearGradient(colors:[s.primary.withValues(alpha:.19),s.tertiary.withValues(alpha:.13)]):null,
                  border:Border.all(color:selected==i?s.primary.withValues(alpha:.35):Colors.transparent)),
                child:Column(mainAxisSize:MainAxisSize.min,children:[
                  Icon(tabs[i].$1,color:selected==i?s.primary:s.onSurfaceVariant,size:23),
                  const SizedBox(height:5),Text(tabs[i].$2,style:TextStyle(fontSize:11,
                    color:selected==i?s.primary:s.onSurfaceVariant,fontWeight:selected==i?FontWeight.w700:FontWeight.w400)),
                ])))))]),
        )))));
  }
}
