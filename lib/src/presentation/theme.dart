import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';

enum NeoPalette {
  qynxCyber('QYNX cyber', Color(0xFF007CC2)),
  teal('Clinical teal', Color(0xFF087E8B)),
  indigo('Deep indigo', Color(0xFF4F46E5)),
  blue('Cobalt blue', Color(0xFF2563EB)),
  violet('Electric violet', Color(0xFF7C3AED)),
  rose('Warm rose', Color(0xFFE11D48)),
  amber('Focus amber', Color(0xFFD97706)),
  emerald('Emerald', Color(0xFF059669)),
  graphite('Graphite', Color(0xFF475569)),
  cyan('Cyan', Color(0xFF0891B2)),
  forest('Forest', Color(0xFF166534)),
  coral('Coral', Color(0xFFEA580C)),
  burgundy('Burgundy', Color(0xFF881337)),
  royal('Royal blue', Color(0xFF1D4ED8)),
  slate('Slate', Color(0xFF334155)),
  neon('Neon pulse', Color(0xFF00A8E8)),
  clinician('Clinician', Color(0xFF137A89)),
  biohazard('Biohazard', Color(0xFF98EA26)),
  midnight('Midnight', Color(0xFF3757AE)),
  aurora('Aurora glass', Color(0xFF0EA5E9)),
  synthwave('Synthwave', Color(0xFF7C3AED)),
  arctic('Arctic ice', Color(0xFF0F766E)),
  solar('Solar flare', Color(0xFFEA580C)),
  obsidian('Obsidian', Color(0xFF64748B)),
  parchment('Parchment', Color(0xFF8D5E32)),
  ocean('Ocean depth', Color(0xFF0369A1)),
  sakura('Sakura', Color(0xFFBE426E)),
  noirGold('Noir gold', Color(0xFFB2822F)),
  mintPaper('Mint paper', Color(0xFF167D6D)),
  prismGlass('Prism glass', Color(0xFF5267BD)),
  copperNight('Copper night', Color(0xFFA6683E)),
  lilacMist('Lilac mist', Color(0xFF8062A9)),
  neonCircuit('Neon circuit', Color(0xFF00D6CB)),
  ultraviolet('Ultraviolet', Color(0xFFB45CFF)),
  emberGrid('Ember grid', Color(0xFFFF744D)),
  toxicRain('Toxic rain', Color(0xFFB8F550)),
  infrared('Infrared', Color(0xFFF0648C));

  const NeoPalette(this.label, this.seed);

  final String label;
  final Color seed;

  bool get darkOnly => const [
    NeoPalette.biohazard, NeoPalette.neonCircuit, NeoPalette.ultraviolet,
    NeoPalette.emberGrid, NeoPalette.toxicRain, NeoPalette.infrared,
  ].contains(this);

  // Keep all enum values for existing saved preferences and sync payloads.
  // The picker presents the most distinct, readable combinations.
  static const featured = [
    NeoPalette.qynxCyber,
    NeoPalette.prismGlass,
    NeoPalette.aurora,
    NeoPalette.clinician,
    NeoPalette.indigo,
    NeoPalette.teal,
    NeoPalette.emerald,
    NeoPalette.copperNight,
    NeoPalette.noirGold,
    NeoPalette.mintPaper,
    NeoPalette.obsidian,
    NeoPalette.ocean,
    NeoPalette.sakura,
    NeoPalette.lilacMist,
    NeoPalette.midnight,
    NeoPalette.arctic,
    NeoPalette.synthwave,
    NeoPalette.neonCircuit,
    NeoPalette.ultraviolet,
    NeoPalette.emberGrid,
    NeoPalette.toxicRain,
    NeoPalette.infrared,
  ];

  Color get accent => switch (this) {
        NeoPalette.qynxCyber => const Color(0xFF965CFF),
        NeoPalette.teal => const Color(0xFF22D3EE),
        NeoPalette.indigo => const Color(0xFFA855F7),
        NeoPalette.blue => const Color(0xFF06B6D4),
        NeoPalette.violet => const Color(0xFFEC4899),
        NeoPalette.rose => const Color(0xFFF97316),
        NeoPalette.amber => const Color(0xFFEF4444),
        NeoPalette.emerald => const Color(0xFF06B6D4),
        NeoPalette.graphite => const Color(0xFF94A3B8),
        NeoPalette.cyan => const Color(0xFF2563EB),
        NeoPalette.forest => const Color(0xFFD97706),
        NeoPalette.coral => const Color(0xFFDB2777),
        NeoPalette.burgundy => const Color(0xFFC026D3),
        NeoPalette.royal => const Color(0xFF7C3AED),
        NeoPalette.slate => const Color(0xFF0EA5E9),
        NeoPalette.neon => const Color(0xFFD946EF),
        NeoPalette.clinician => const Color(0xFF3AB7AC),
        NeoPalette.biohazard => const Color(0xFFCBFA48),
        NeoPalette.midnight => const Color(0xFF66D9E8),
        NeoPalette.aurora => const Color(0xFF67E8F9),
        NeoPalette.synthwave => const Color(0xFFF0ABFC),
        NeoPalette.arctic => const Color(0xFF5EEAD4),
        NeoPalette.solar => const Color(0xFFFBBF24),
        NeoPalette.obsidian => const Color(0xFFE2E8F0),
        NeoPalette.parchment => const Color(0xFF687855),
        NeoPalette.ocean => const Color(0xFF0D9488),
        NeoPalette.sakura => const Color(0xFF8064B4),
        NeoPalette.noirGold => const Color(0xFFF1C46C),
        NeoPalette.mintPaper => const Color(0xFF4165AC),
        NeoPalette.prismGlass => const Color(0xFF55B8B9),
        NeoPalette.copperNight => const Color(0xFFE9AE77),
        NeoPalette.lilacMist => const Color(0xFF6D9EB8),
        NeoPalette.neonCircuit => const Color(0xFF6EF3A4),
        NeoPalette.ultraviolet => const Color(0xFFFF7DBA),
        NeoPalette.emberGrid => const Color(0xFFFFC878),
        NeoPalette.toxicRain => const Color(0xFF71DBC2),
        NeoPalette.infrared => const Color(0xFFFFAD8F),
      };

  String get pairing => switch (this) {
        NeoPalette.qynxCyber => 'Cyan + ultraviolet · day & night',
        NeoPalette.teal => 'Teal + cyan',
        NeoPalette.indigo => 'Indigo + violet',
        NeoPalette.blue => 'Blue + cyan',
        NeoPalette.violet => 'Violet + pink',
        NeoPalette.rose => 'Rose + orange',
        NeoPalette.amber => 'Amber + red',
        NeoPalette.emerald => 'Emerald + cyan',
        NeoPalette.graphite => 'Graphite + silver',
        NeoPalette.cyan => 'Cyan + blue',
        NeoPalette.forest => 'Forest + gold',
        NeoPalette.coral => 'Coral + berry',
        NeoPalette.burgundy => 'Burgundy + orchid',
        NeoPalette.royal => 'Royal + violet',
        NeoPalette.slate => 'Slate + sky',
        NeoPalette.neon => 'Cyan + magenta',
        NeoPalette.clinician => 'Sea glass + mint',
        NeoPalette.biohazard => 'Lime + carbon',
        NeoPalette.midnight => 'Blue + ice',
        NeoPalette.aurora => 'Sky + cyan',
        NeoPalette.synthwave => 'Violet + fuchsia',
        NeoPalette.arctic => 'Teal + ice',
        NeoPalette.solar => 'Orange + gold',
        NeoPalette.obsidian => 'Carbon + silver',
        NeoPalette.parchment => 'Warm paper + sage',
        NeoPalette.ocean => 'Deep blue + sea glass',
        NeoPalette.sakura => 'Blush + soft lilac',
        NeoPalette.noirGold => 'Ink + brass',
        NeoPalette.mintPaper => 'Mint + cream',
        NeoPalette.prismGlass => 'Periwinkle + sea glass',
        NeoPalette.copperNight => 'Copper + midnight',
        NeoPalette.lilacMist => 'Lilac + silver',
        NeoPalette.neonCircuit => 'Cyan + signal green · dark',
        NeoPalette.ultraviolet => 'Violet + electric pink · dark',
        NeoPalette.emberGrid => 'Ember + amber · dark',
        NeoPalette.toxicRain => 'Acid green + teal · dark',
        NeoPalette.infrared => 'Crimson + coral · dark',
      };
}

ThemeData buildNeoTheme(Brightness brightness, NeoPalette palette) {
  if (palette.darkOnly) brightness = Brightness.dark;
  final softGlass = defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.windows;
  final dark = brightness == Brightness.dark;
  // Give each palette a quiet surface tint while keeping reading areas neutral.
  final surface = switch (palette) {
    NeoPalette.qynxCyber => dark ? const Color(0xFF050D1C) : const Color(0xFFF1F7FF),
    NeoPalette.biohazard => const Color(0xFF0A100B),
    NeoPalette.obsidian => dark ? const Color(0xFF050608) : const Color(0xFFF6F7F9),
    NeoPalette.parchment => dark ? const Color(0xFF191610) : const Color(0xFFF8F3E9),
    NeoPalette.ocean => dark ? const Color(0xFF061520) : const Color(0xFFF1F8FC),
    NeoPalette.sakura => dark ? const Color(0xFF1B111B) : const Color(0xFFFFF4F7),
    NeoPalette.noirGold => dark ? const Color(0xFF10100F) : const Color(0xFFFFF9EA),
    NeoPalette.mintPaper => dark ? const Color(0xFF10221F) : const Color(0xFFF1F9F4),
    NeoPalette.prismGlass => dark ? const Color(0xFF111526) : const Color(0xFFF2F4FF),
    NeoPalette.copperNight => dark ? const Color(0xFF191311) : const Color(0xFFFFF8F0),
    NeoPalette.lilacMist => dark ? const Color(0xFF181421) : const Color(0xFFF8F4FC),
    NeoPalette.neonCircuit => const Color(0xFF061918),
    NeoPalette.ultraviolet => const Color(0xFF170D25),
    NeoPalette.emberGrid => const Color(0xFF1D100D),
    NeoPalette.toxicRain => const Color(0xFF111A0D),
    NeoPalette.infrared => const Color(0xFF210E16),
    _ => Color.alphaBlend(palette.seed.withValues(alpha: dark ? .09 : .035),
      dark ? const Color(0xFF0C111B) : const Color(0xFFF6F8FC)),
  };
  final baseScheme = ColorScheme.fromSeed(
    seedColor: palette.seed, brightness: brightness,
    surface: surface, contrastLevel: .15,
  );
  final accentScheme = ColorScheme.fromSeed(
    seedColor: palette.accent, brightness: brightness, contrastLevel: .15,
  );
  Color layer(double opacity) => Color.alphaBlend(
    (dark ? Colors.white : palette.seed).withValues(alpha: opacity), surface);
  final scheme = baseScheme.copyWith(
    primary: palette == NeoPalette.qynxCyber ? (dark ? const Color(0xFF45DAF4) : const Color(0xFF006B9C)) : palette == NeoPalette.biohazard
        ? const Color(0xFFB6F447) : baseScheme.primary,
    onPrimary: palette == NeoPalette.qynxCyber ? (dark ? const Color(0xFF002D40) : Colors.white) : palette == NeoPalette.biohazard
        ? const Color(0xFF111C0D) : baseScheme.onPrimary,
    tertiary: accentScheme.primary,
    onTertiary: accentScheme.onPrimary,
    tertiaryContainer: accentScheme.primaryContainer,
    onTertiaryContainer: accentScheme.onPrimaryContainer,
    surfaceContainerLowest: dark ? layer(.015) : Colors.white,
    surfaceContainerLow: layer(dark ? .035 : .025),
    surfaceContainer: layer(dark ? .055 : .045),
    surfaceContainerHigh: layer(dark ? .08 : .065),
    surfaceContainerHighest: layer(dark ? .11 : .09),
  );
  final text = ThemeData(brightness: brightness).textTheme.apply(
    bodyColor: scheme.onSurface, displayColor: scheme.onSurface,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: softGlass
        ? Color.alphaBlend(
            scheme.primary.withValues(alpha: brightness == Brightness.dark ? .04 : .025),
            scheme.surface,
          )
        : scheme.surface,
    textTheme: text.copyWith(
      headlineLarge: TextStyle(color: scheme.onSurface,
          fontWeight: FontWeight.w800, letterSpacing: -1),
      headlineMedium:
          TextStyle(color: scheme.onSurface,
              fontWeight: FontWeight.w700, letterSpacing: -.6),
      titleLarge: TextStyle(color: scheme.onSurface, fontWeight: FontWeight.w700),
      titleMedium: TextStyle(color: scheme.onSurface, fontWeight: FontWeight.w700),
    ),
    iconTheme: IconThemeData(color: scheme.onSurfaceVariant),
    listTileTheme: ListTileThemeData(
      textColor: scheme.onSurface,
      iconColor: scheme.onSurfaceVariant,
      selectedColor: scheme.onPrimaryContainer,
      selectedTileColor: scheme.primaryContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: scheme.primary,
      linearTrackColor: scheme.surfaceContainerHighest,
      circularTrackColor: scheme.surfaceContainerHighest,
    ),
    chipTheme: ChipThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      selectedColor: scheme.primaryContainer,
      labelStyle: TextStyle(color: scheme.onSurface, fontWeight: FontWeight.w600),
      side: BorderSide(color: scheme.outlineVariant.withValues(alpha: .6)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    appBarTheme: AppBarTheme(
      elevation: 0,
      scrolledUnderElevation: 0,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      systemOverlayStyle: brightness == Brightness.dark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      titleTextStyle: text.titleLarge?.copyWith(
        color: scheme.onSurface,
        fontSize: 20,
        fontWeight: FontWeight.w800,
        letterSpacing: -.4,
      ),
    ),
    cardTheme: CardThemeData(
      elevation: softGlass ? 1 : 0,
      shadowColor: scheme.primary.withValues(alpha: .12),
      color: softGlass
          ? Color.alphaBlend(
              scheme.primary.withValues(alpha: dark ? .035 : .015),
              scheme.surfaceContainerLow.withValues(alpha: dark ? .94 : .97),
            )
          : scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(softGlass ? 26 : 20),
        side: BorderSide(
          color: softGlass
              ? Colors.white.withValues(
                  alpha: dark ? .18 : .72,
                )
              : scheme.outlineVariant.withValues(alpha: .48),
        ),
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: scheme.surfaceContainerLowest,
      indicatorColor: scheme.primaryContainer,
      selectedIconTheme: IconThemeData(color: scheme.onPrimaryContainer),
      selectedLabelTextStyle: TextStyle(
        color: scheme.primary,
        fontWeight: FontWeight.w700,
      ),
    ),
    navigationDrawerTheme: NavigationDrawerThemeData(
      // A readable frosted drawer: the page beneath cannot print through text.
      backgroundColor: softGlass
          ? Color.alphaBlend(
              scheme.primary.withValues(alpha: dark ? .07 : .025),
              scheme.surface.withValues(alpha: dark ? .98 : .99),
            )
          : scheme.surfaceContainerLowest,
      indicatorColor: softGlass
          ? scheme.primaryContainer.withValues(alpha: dark ? .80 : .88)
          : scheme.primaryContainer,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHighest.withValues(
        alpha: softGlass ? .86 : .72,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 50),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(softGlass ? 18 : 14),
        ),
        textStyle: text.labelLarge?.copyWith(fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 50),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        backgroundColor: softGlass
            ? scheme.surface.withValues(alpha: dark ? .78 : .86)
            : null,
        side: softGlass
            ? BorderSide(
                color: Colors.white.withValues(
                  alpha: brightness == Brightness.dark ? .28 : .78,
                ),
              )
            : null,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(softGlass ? 20 : 14),
        ),
      ),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: scheme.primary,
      inactiveTrackColor: scheme.primary.withValues(alpha: dark ? .25 : .17),
      thumbColor: scheme.primary,
      overlayColor: scheme.primary.withValues(alpha: .14),
      trackHeight: softGlass ? 5 : 4,
    ),
    dividerTheme:
        DividerThemeData(color: scheme.outlineVariant.withValues(alpha: .6)),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(color: scheme.inverseSurface,
        borderRadius: BorderRadius.circular(10)),
      textStyle: TextStyle(color: scheme.onInverseSurface),
    ),
    visualDensity: VisualDensity.standard,
  );
}

