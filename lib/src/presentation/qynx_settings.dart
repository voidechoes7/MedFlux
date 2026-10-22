import 'package:flutter/material.dart';
import 'package:qynx_qbank/src/presentation/qynx_appearance.dart';
import 'package:qynx_qbank/src/presentation/qynx_design.dart';
import 'package:qynx_qbank/src/presentation/theme.dart';

class QynxSettings extends StatelessWidget {
  const QynxSettings({super.key});

  @override
  Widget build(BuildContext context) {
    final appearance = QynxAppearanceScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: QynxBackdrop(child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 40),
        children: [
          const QynxIntro(title: 'Make study your own',
            subtitle: 'Choose a comfortable reading surface and color style.'),
          QynxPanel(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Appearance', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 16),
              SingleChildScrollView(scrollDirection: Axis.horizontal,
                child: SegmentedButton<ThemeMode>(
                  segments: const [
                    ButtonSegment(value: ThemeMode.system,
                      label: Text('System'), icon: Icon(Icons.brightness_auto)),
                    ButtonSegment(value: ThemeMode.light,
                      label: Text('Day'), icon: Icon(Icons.light_mode_outlined)),
                    ButtonSegment(value: ThemeMode.dark,
                      label: Text('Night'), icon: Icon(Icons.dark_mode_outlined)),
                  ],
                  selected: {appearance.mode},
                  onSelectionChanged: (value) => appearance.setMode(value.single),
                )),
              const SizedBox(height: 12),
              if (appearance.palette.darkOnly)
                const Text('This palette uses a dark reading surface.'),
            ],
          )),
          const SizedBox(height: 16),
          QynxPanel(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Color themes', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              const Text('Preview an accent with the current reading mode.'),
              const SizedBox(height: 17),
              Wrap(spacing: 10, runSpacing: 10, children: [
                for (final palette in NeoPalette.featured)
                  InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () => appearance.setPalette(palette),
                    child: Container(
                      width: (MediaQuery.sizeOf(context).width - 76) / 2,
                      constraints: const BoxConstraints(minHeight: 94),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        color: Color.alphaBlend(
                          palette.seed.withValues(alpha: .13),
                          scheme.surfaceContainerLow),
                        border: Border.all(
                          color: appearance.palette == palette
                            ? scheme.primary : scheme.outlineVariant,
                          width: appearance.palette == palette ? 2 : 1),
                      ),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            CircleAvatar(backgroundColor: palette.seed,
                              radius: 11),
                            const SizedBox(width: 5),
                            CircleAvatar(backgroundColor: palette.accent,
                              radius: 8),
                            const Spacer(),
                            if (appearance.palette == palette)
                              Icon(Icons.check_circle, color: scheme.primary,
                                size: 19),
                          ]),
                          const SizedBox(height: 10),
                          Text(palette.label, maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                        ]),
                    ),
                  ),
              ]),
            ],
          )),
          const SizedBox(height: 16),
          QynxPanel(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Question reading', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              Text('Text size · ${(appearance.textScale * 100).round()}%'),
              Slider(value: appearance.textScale, min: .85, max: 1.4,
                divisions: 11, onChanged: appearance.setTextScale),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Tinted explanation'),
                subtitle: const Text('Use a soft accent behind explanations.'),
                value: appearance.tintedExplanation,
                onChanged: appearance.setTint,
              ),
            ],
          )),
          const SizedBox(height: 16),
          const QynxPanel(child: Text(
            'Question content is loaded for the active block only. '
            'Progress and account access are checked with the QYNX server.')),
        ],
      )),
    );
  }
}
