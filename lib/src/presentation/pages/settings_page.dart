import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qynx_qbank/src/application/app_controller.dart';
import 'package:qynx_qbank/src/presentation/theme.dart';
import 'package:qynx_qbank/src/presentation/pages/app_lock_page.dart';
import 'package:qynx_qbank/src/presentation/widgets/page_frame.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);
    return PageFrame(
      title: 'Settings',
      subtitle:
          'Tune the interface for long study sessions. Settings travel with your encrypted study progress.',
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Appearance',
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 18),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SegmentedButton<ThemeMode>(
                  segments: const [
                    ButtonSegment(
                        value: ThemeMode.system,
                        label: Text('System'),
                        icon: Icon(Icons.brightness_auto_rounded)),
                    ButtonSegment(
                        value: ThemeMode.light,
                        label: Text('Light'),
                        icon: Icon(Icons.light_mode_outlined)),
                    ButtonSegment(
                        value: ThemeMode.dark,
                        label: Text('Dark'),
                        icon: Icon(Icons.dark_mode_outlined)),
                  ],
                  selected: {state.themeMode},
                  onSelectionChanged: (value) =>
                      controller.setThemeMode(value.single),
                  ),
                ),
                const SizedBox(height: 24),
                Text('Color style',
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(
                  'Preview the actual reading surfaces and text colors before choosing.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final columns = constraints.maxWidth >= 700
                        ? 4
                        : constraints.maxWidth >= 290 ? 2 : 1;
                    const gap = 12.0;
                    final cardWidth =
                        (constraints.maxWidth - gap * (columns - 1)) / columns;
                    final palettes = [
                      if (!NeoPalette.featured.contains(state.palette))
                        state.palette,
                      ...NeoPalette.featured,
                    ];
                    return Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        for (final palette in palettes)
                          SizedBox(
                            width: cardWidth,
                            child: _PaletteCard(
                              palette: palette,
                              selected: state.palette == palette,
                              onTap: () => controller.setPalette(palette),
                            ),
                          ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 24),
                Text('Question layout',
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                Text('Switch between Neo Study and classic NBME-style exam. You can also switch while answering.',
                    style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 12),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'modern', label: Text('Neo Study'),
                        icon: Icon(Icons.auto_awesome_outlined)),
                    ButtonSegment(value: 'classic', label: Text('Classic NBME'),
                        icon: Icon(Icons.article_outlined)),
                  ],
                  selected: {controller.userDatabase.readSetting('question_layout') == 'classic'
                      ? 'classic' : 'modern'},
                  onSelectionChanged: (value) =>
                      controller.setQuestionLayout(value.single),
                  ),
                ),
                const SizedBox(height: 24),
                Text('Explanation background',
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                Text('Choose a clear reading surface or a softly tinted panel. You can also switch inside a question.',
                    style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 12),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'clear', label: Text('Clear'),
                        icon: Icon(Icons.format_color_reset_outlined)),
                    ButtonSegment(value: 'tinted', label: Text('Tinted'),
                        icon: Icon(Icons.palette_outlined)),
                  ],
                  selected: {controller.userDatabase.readSetting('explanation_style') == 'tinted'
                      ? 'tinted' : 'clear'},
                  onSelectionChanged: (value) =>
                      controller.setExplanationStyle(value.single),
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    const Icon(Icons.text_fields_rounded),
                    const SizedBox(width: 12),
                    const Expanded(child: Text('Default question text size')),
                    Text('${(state.textScale * 100).round()}%'),
                  ],
                ),
                Slider(
                  value: state.textScale,
                  min: .85,
                  max: 1.4,
                  divisions: 11,
                  label: '${(state.textScale * 100).round()}%',
                  onChanged: controller.setTextScale,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        const AppLockSettingsCard(),
        const SizedBox(height: 18),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Study data',
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                const Text(
                  'Reset attempts and sessions while keeping the imported QBank, notes, marks, appearance, and device settings.',
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  icon: const Icon(Icons.restart_alt_rounded),
                  label: const Text('Reset study history'),
                  onPressed: () async {
                    final confirmed = await showDialog<bool>(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: const Text('Reset study history?'),
                        content: const Text(
                          'Used/unused, correct/incorrect, attempts, and sessions will return to zero. Notes, marks, settings, and imported content will remain.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context, false),
                            child: const Text('Cancel'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(context, true),
                            child: const Text('Reset'),
                          ),
                        ],
                      ),
                    );
                    if (confirmed == true) {
                      controller.resetStudyHistory();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Study history reset. Notes and marks were preserved.',
                            ),
                          ),
                        );
                      }
                    }
                  },
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Content package',
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 10),
                Text('Active version: ${state.contentVersion ?? 'None'}'),
                Text(
                    '${state.questionCount} questions · ${state.mediaCount} media files'),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: state.importing
                      ? null
                      : controller.chooseAndImportContent,
                  icon: const Icon(Icons.system_update_alt_rounded),
                  label: const Text('Import or validate another folder'),
                ),
                if (state.importing) ...[
                  const SizedBox(height: 14),
                  LinearProgressIndicator(value: state.importProgress),
                  const SizedBox(height: 6),
                  Text(state.importLabel),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _PaletteCard extends StatelessWidget {
  const _PaletteCard({
    required this.palette,
    required this.selected,
    required this.onTap,
  });

  final NeoPalette palette;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final preview = buildNeoTheme(Theme.of(context).brightness, palette);
    final colors = preview.colorScheme;
    return Semantics(
      button: true, selected: selected, label: '${palette.label} theme',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: AnimatedContainer(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero : const Duration(milliseconds: 180),
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: selected ? scheme.primaryContainer : scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: selected ? scheme.primary : scheme.outlineVariant,
              width: selected ? 2 : 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: colors.surface,
                  borderRadius: BorderRadius.circular(14)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Container(width: 22, height: 5,
                        decoration: BoxDecoration(color: colors.primary,
                          borderRadius: BorderRadius.circular(3))),
                      const Spacer(),
                      Icon(selected ? Icons.check_circle_rounded : Icons.circle,
                        color: selected ? colors.primary : colors.tertiary, size: 16),
                    ]),
                    const SizedBox(height: 12),
                    Text('Study workspace', style: TextStyle(color: colors.onSurface,
                      fontSize: 12, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 5),
                    Text('Clear text. Quiet surfaces.', style: TextStyle(
                      color: colors.onSurfaceVariant, fontSize: 10)),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(color: colors.primary,
                        borderRadius: BorderRadius.circular(8)),
                      child: Text('Start block', style: TextStyle(color: colors.onPrimary,
                        fontSize: 10, fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(palette.label, style: Theme.of(context).textTheme.labelLarge),
                  const SizedBox(height: 3),
                  Text(palette.pairing, style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: scheme.onSurfaceVariant)),
                ]),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
