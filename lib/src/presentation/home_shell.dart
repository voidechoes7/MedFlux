import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qynx_qbank/src/application/app_controller.dart';
import 'package:qynx_qbank/src/domain/study_models.dart';
import 'package:qynx_qbank/src/presentation/pages/about_page.dart';
import 'package:qynx_qbank/src/presentation/pages/assessments_page.dart';
import 'package:qynx_qbank/src/presentation/pages/activation_page.dart';
import 'package:qynx_qbank/src/presentation/pages/app_lock_page.dart';
import 'package:qynx_qbank/src/presentation/pages/backup_page.dart';
import 'package:qynx_qbank/src/presentation/pages/create_test_page.dart';
import 'package:qynx_qbank/src/presentation/pages/dashboard_page.dart';
import 'package:qynx_qbank/src/presentation/pages/library_page.dart';
import 'package:qynx_qbank/src/presentation/pages/notes_page.dart';
import 'package:qynx_qbank/src/presentation/pages/progress_page.dart';
import 'package:qynx_qbank/src/presentation/pages/question_lookup_page.dart';
import 'package:qynx_qbank/src/presentation/pages/question_list_page.dart';
import 'package:qynx_qbank/src/presentation/pages/sessions_page.dart';
import 'package:qynx_qbank/src/presentation/pages/settings_page.dart';
import 'package:qynx_qbank/src/presentation/pages/video_library_page.dart';
import 'package:qynx_qbank/src/presentation/widgets/glass_dock.dart';

class AppBootstrap extends ConsumerWidget {
  const AppBootstrap({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    return switch (state.status) {
      BootstrapStatus.loading => const _LaunchScreen(),
      BootstrapStatus.failure =>
        _FailureScreen(message: state.error ?? 'Unknown error'),
      BootstrapStatus.ready =>
        !state.appUnlocked
            ? const AppLockScreen()
            : state.newSyncRecoveryKey != null
                ? SyncRecoveryKeyScreen(
                    recoveryKey: state.newSyncRecoveryKey!,
                  )
                : !state.activation.isUsable
                    ? const ActivationGateScreen()
                    : state.contentReady
                        ? const HomeShell()
                        : const _ContentSetupScreen(),
    };
  }
}

class _LaunchScreen extends StatelessWidget {
  const _LaunchScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const _NeoMark(size: 76),
            const SizedBox(height: 22),
            Text('QYNX QBank',
                style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 8),
            Text(
              'Opening your private study workspace',
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 28),
            const SizedBox(width: 180, child: LinearProgressIndicator()),
          ],
        ),
      ),
    );
  }
}

class _FailureScreen extends StatelessWidget {
  const _FailureScreen({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.error_outline_rounded,
                      size: 52,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'QYNX QBank could not start',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 10),
                    SelectableText(message, textAlign: TextAlign.center),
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

class _ContentSetupScreen extends ConsumerWidget {
  const _ContentSetupScreen();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);
    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Theme.of(context)
                  .colorScheme
                  .primaryContainer
                  .withValues(alpha: .72),
              Theme.of(context).colorScheme.surface,
              Theme.of(context)
                  .colorScheme
                  .tertiaryContainer
                  .withValues(alpha: .35),
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: Card(
                  color: Theme.of(context)
                      .colorScheme
                      .surface
                      .withValues(alpha: .92),
                  child: Padding(
                    padding: const EdgeInsets.all(36),
                    child: Column(
                      children: [
                        const _NeoMark(size: 84),
                        const SizedBox(height: 20),
                        Text(
                          'Build your offline workspace',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Open the extracted Step 1 folder where db.db and media appear together. '
                          'On Android or iPhone, choose that folder and allow access. Keep QYNX QBank open while the one-time copy finishes. '
                          'QYNX QBank validates and copies it into private app storage. Your source is never modified.',
                          textAlign: TextAlign.center,
                          style:
                              Theme.of(context).textTheme.bodyLarge?.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                    height: 1.5,
                                  ),
                        ),
                        const SizedBox(height: 24),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 10,
                          runSpacing: 10,
                          children: const [
                            _SetupBadge(
                                icon: Icons.wifi_off_rounded,
                                label: 'Works offline'),
                            _SetupBadge(
                                icon: Icons.lock_outline_rounded,
                                label: 'No personal login'),
                            _SetupBadge(
                                icon: Icons.sync_lock_rounded,
                                label: 'Encrypted sync'),
                            _SetupBadge(
                                icon: Icons.fact_check_outlined,
                                label: 'Integrity checked'),
                          ],
                        ),
                        if (state.importing) ...[
                          const SizedBox(height: 30),
                          LinearProgressIndicator(value: state.importProgress),
                          const SizedBox(height: 10),
                          Text(state.importLabel),
                          const SizedBox(height: 8),
                          const Text(
                              'Keep QYNX QBank open while your local files are copied.',
                              textAlign: TextAlign.center),
                          Text(
                            '${(state.importProgress * 100).round()}%',
                            style: Theme.of(context).textTheme.labelMedium,
                          ),
                        ] else ...[
                          const SizedBox(height: 30),
                          FilledButton.icon(
                            onPressed: controller.chooseAndImportContent,
                            icon: const Icon(Icons.folder_open_rounded),
                            label: const Text('Choose Step 1 folder'),
                          ),
                        ],
                        if (state.error != null) ...[
                          const SizedBox(height: 18),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color:
                                  Theme.of(context).colorScheme.errorContainer,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child:
                                Text(state.error!, textAlign: TextAlign.center),
                          ),
                        ],
                        const SizedBox(height: 22),
                        Text(
                          'Content stays on this device. Only progress is mutable.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  var _selected = 0;

  static const _dockPages = [0, 1, 2, 3, 14];
  static const _dockDestinations = [
    GlassDestination('Home', Icons.home_rounded),
    GlassDestination('QBank', Icons.local_library_rounded),
    GlassDestination('Test', Icons.add_circle_outline_rounded),
    GlassDestination('Progress', Icons.insights_rounded),
    GlassDestination('Videos', Icons.smart_display_outlined),
  ];

  static const destinations = <_Destination>[
    _Destination('Dashboard', Icons.space_dashboard_rounded),
    _Destination('Study library', Icons.local_library_rounded),
    _Destination('Create test', Icons.add_task_rounded),
    _Destination('Progress', Icons.insights_rounded),
    _Destination('Previous tests', Icons.history_rounded),
    _Destination('Marked', Icons.bookmark_rounded),
    _Destination('Incorrect', Icons.error_outline_rounded),
    _Destination('Unused', Icons.fiber_new_rounded),
    _Destination('Notes', Icons.sticky_note_2_rounded),
    _Destination('Find questions', Icons.manage_search_rounded),
    _Destination('Backup & sync', Icons.shield_outlined),
    _Destination('Settings', Icons.tune_rounded),
    _Destination('About', Icons.info_outline_rounded),
    _Destination('Self assessments', Icons.fact_check_rounded),
    _Destination('Video library', Icons.smart_display_outlined),
  ];

  Widget _page() => switch (_selected) {
        0 => DashboardPage(
            onNavigate: (index) => setState(() => _selected = index)),
        1 => LibraryPage(
            onNavigate: (index) => setState(() => _selected = index)),
        2 => const CreateTestPage(),
        3 => const ProgressPage(),
        4 => const SessionsPage(),
        5 => const QuestionListPage(
            pool: QuestionPool.marked,
            title: 'Marked questions',
          ),
        6 => const QuestionListPage(
            pool: QuestionPool.incorrect,
            title: 'Incorrect questions',
          ),
        7 => const QuestionListPage(
            pool: QuestionPool.unused,
            title: 'Unused questions',
          ),
        8 => const NotesPage(),
        9 => const QuestionLookupPage(),
        10 => const BackupPage(),
        11 => const SettingsPage(),
        12 => const AboutPage(),
        13 => const AssessmentsPage(),
        _ => const VideoLibraryPage(),
      };

  Widget _animatedPage() {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    return AnimatedSwitcher(
      duration: reducedMotion
          ? Duration.zero
          : const Duration(milliseconds: 220),
      reverseDuration: reducedMotion
          ? Duration.zero
          : const Duration(milliseconds: 140),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) {
        final offset = Tween<Offset>(
          begin: const Offset(.018, 0),
          end: Offset.zero,
        ).animate(animation);
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(position: offset, child: child),
        );
      },
      child: KeyedSubtree(
        key: ValueKey<int>(_selected),
        child: _page(),
      ),
    );
  }

  List<Widget> _drawerGroup(String label, int start, int end) {
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(28, 16, 20, 7),
        child: Text(
          label.toUpperCase(),
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.15,
          ),
        ),
      ),
      for (var index = start; index < end; index++)
        NavigationDrawerDestination(
          icon: Icon(destinations[index].icon),
          label: Text(destinations[index].label),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final desktop = MediaQuery.sizeOf(context).width >= 920;
    if (!desktop) {
      final iosGlass = defaultTargetPlatform == TargetPlatform.iOS;
      return Scaffold(
        extendBody: true,
        appBar: AppBar(
          leading: iosGlass
              ? Builder(
                  builder: (context) => _GlassAction(
                    icon: Icons.menu_rounded,
                    label: 'Open menu',
                    onPressed: () => Scaffold.of(context).openDrawer(),
                  ),
                )
              : null,
          title: Text(destinations[_selected].label,
            maxLines: 1, overflow: TextOverflow.ellipsis),
          flexibleSpace: iosGlass
              ? ClipRect(
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                    child: ColoredBox(
                      color: Theme.of(context)
                          .colorScheme
                          .surface
                          .withValues(alpha: .82),
                    ),
                  ),
                )
              : null,
          actions: [
            if (iosGlass)
              _GlassAction(
                icon: Icons.manage_search_rounded,
                label: 'Find questions',
                onPressed: () => setState(() => _selected = 9),
              )
            else
              IconButton(
                tooltip: 'Find questions',
                onPressed: () => setState(() => _selected = 9),
                icon: const Icon(Icons.manage_search_rounded),
              ),
            if (iosGlass)
              _GlassAction(
                icon: Icons.add_circle_outline_rounded,
                label: 'Create test',
                onPressed: () => setState(() => _selected = 2),
              )
            else
              IconButton(
                tooltip: 'Create test',
                onPressed: () => setState(() => _selected = 2),
                icon: const Icon(Icons.add_circle_outline_rounded),
              ),
            const SizedBox(width: 6),
          ],
        ),
        drawer: NavigationDrawer(
          selectedIndex: _selected,
          onDestinationSelected: (value) {
            setState(() => _selected = value);
            Navigator.pop(context);
          },
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(22, 24, 16, 16),
              child: _BrandLockup(),
            ),
            ..._drawerGroup('Study', 0, 5),
            ..._drawerGroup('Review', 5, 10),
            ..._drawerGroup('Security & settings', 10, 13),
            ..._drawerGroup('Self assessments', 13, 14),
            ..._drawerGroup('Video library', 14, 15),
            const Padding(
              padding: EdgeInsets.all(20),
              child: _OfflinePill(),
            ),
          ],
        ),
        body: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Theme.of(context).colorScheme.surface,
                      Theme.of(context)
                          .colorScheme
                          .primaryContainer
                          .withValues(alpha: .28),
                      Theme.of(context).colorScheme.surface,
                    ],
                  ),
                ),
                child: _animatedPage(),
              ),
        bottomNavigationBar: SafeArea(
                top: false,
                child: GlassDock(
                  destinations: _dockDestinations,
                  selectedIndex: _dockPages.contains(_selected)
                      ? _dockPages.indexOf(_selected)
                      : null,
                  onSelected: (index) =>
                      setState(() => _selected = _dockPages[index]),
                ),
              ),
      );
    }

    return Scaffold(
      body: Row(
        children: [
          Container(
            width: 264,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerLowest,
              border: Border(
                right: BorderSide(
                    color: Theme.of(context).colorScheme.outlineVariant),
              ),
            ),
            child: SafeArea(
              child: Column(
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(22, 24, 18, 18),
                    child: _BrandLockup(),
                  ),
                  Expanded(
                    child: ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      itemCount: destinations.length,
                      itemBuilder: (context, index) {
                        final item = destinations[index];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 3),
                          child: Material(
                            color: Colors.transparent,
                            child: ListTile(
                            selected: index == _selected,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            leading: Icon(item.icon, size: 21),
                            title: Text(item.label),
                            onTap: () => setState(() => _selected = index),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.all(18),
                    child: _OfflinePill(),
                  ),
                ],
              ),
            ),
          ),
          Expanded(child: _animatedPage()),
        ],
      ),
    );
  }
}

class _GlassAction extends StatelessWidget {
  const _GlassAction({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 5),
      child: Tooltip(
        message: label,
        child: ClipOval(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
            child: Material(
              color: scheme.surface.withValues(alpha: dark ? .70 : .76),
              shape: CircleBorder(
                side: BorderSide(
                  color: Colors.white.withValues(alpha: dark ? .40 : .90),
                ),
              ),
              child: InkWell(
                onTap: onPressed,
                customBorder: const CircleBorder(),
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Icon(icon, color: scheme.onSurface, size: 24),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BrandLockup extends StatelessWidget {
  const _BrandLockup();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        border: Border.all(color: scheme.primary.withValues(alpha: .18)),
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: scheme.primary.withValues(alpha: .18),
            blurRadius: 18,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      child: Row(
        children: [
          const _NeoMark(size: 42),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'QYNX QBank',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: scheme.onPrimaryContainer,
                      ),
                ),
                Text(
                  'PRIVATE · OFFLINE',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        letterSpacing: .8,
                        color: scheme.onPrimaryContainer,
                      ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NeoMark extends StatelessWidget {
  const _NeoMark({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * .28),
        color: const Color(0xFF02050B),
        border: Border.all(
          color: scheme.tertiary.withValues(alpha: .5),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: scheme.primary.withValues(alpha: .24),
            blurRadius: 18,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Image.asset(
        'assets/branding/qynx_logo.jpg',
        fit: BoxFit.cover,
        filterQuality: FilterQuality.high,
      ),
    );
  }
}

class _OfflinePill extends ConsumerWidget {
  const _OfflinePill();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final state = ref.watch(appControllerProvider);
    final hasError = state.cloudError != null;
    final waiting = state.syncWaitingForContent && !hasError;
    final color = hasError ? scheme.error : scheme.primary;
    final label = _syncLabel(state);
    final icon = hasError
        ? Icons.cloud_off_rounded
        : waiting
            ? Icons.cloud_done_rounded
        : state.cloudBusy
            ? Icons.sync_rounded
            : state.syncConfigured
                ? Icons.cloud_done_rounded
                : Icons.cloud_outlined;

    return Tooltip(
      message: hasError
          ? state.cloudError!
          : waiting
              ? 'Installed packages are synced. Progress for another package will finish restoring after you import its matching content.'
          : state.syncConfigured
              ? 'Tap to synchronize encrypted progress now'
              : 'Encrypted synchronization is not configured',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: state.cloudBusy
              ? null
              : hasError
                  ? () => _showSyncDetails(context, ref)
                  : state.syncConfigured
                      ? () => _retrySync(context, ref)
                      : null,
          borderRadius: BorderRadius.circular(14),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: (hasError ? scheme.errorContainer : scheme.primaryContainer)
                  .withValues(alpha: .5),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: color.withValues(alpha: .18)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 18, color: color),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                if (state.syncConfigured && !state.cloudBusy) ...[
                  const SizedBox(width: 6),
                  Icon(Icons.refresh_rounded, size: 16, color: color),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showSyncDetails(BuildContext context, WidgetRef ref) async {
    final state = ref.read(appControllerProvider);
    final retry = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.sync_problem_rounded),
        title: const Text('Progress sync needs attention'),
        content: Text(
          '${state.cloudError ?? 'The last sync did not finish.'}\n\n'
          'Questions and progress remain on this device. Open Backup & sync '
          'from the menu for your last successful sync time and recovery options.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Close'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(dialogContext, true),
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Retry'),
          ),
        ],
      ),
    );
    if (!context.mounted) return;
    if (retry == true) await _retrySync(context, ref);
  }

  Future<void> _retrySync(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(appControllerProvider.notifier).syncNow();
    } catch (_) {
      // The controller stores a safe, actionable message in cloudError.
    }
    if (!context.mounted) return;
    final error = ref.read(appControllerProvider).cloudError;
    final waiting = ref.read(appControllerProvider).syncWaitingForContent;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(error ?? (waiting
          ? 'Installed packages synced. Another package is waiting for its matching content.'
          : 'Encrypted progress sync completed.'))),
    );
  }

  String _syncLabel(AppState state) {
    if (state.cloudBusy) return 'Syncing securely';
    if (state.cloudError?.startsWith('Cloud check unavailable.') == true) {
      return 'Cloud unavailable · saved locally';
    }
    if (state.cloudError != null) return 'Sync needs attention';
    if (state.syncWaitingForContent) return 'Synced · other package pending';
    if (!state.syncConfigured) return 'Local study only';
    final syncedAt = state.lastSyncAt;
    if (syncedAt == null) return 'Tap to sync';
    final elapsed = DateTime.now().difference(syncedAt);
    if (elapsed.inMinutes < 1) return 'Synced just now';
    if (elapsed.inHours < 1) return 'Synced ${elapsed.inMinutes}m ago';
    if (elapsed.inDays < 1) return 'Synced ${elapsed.inHours}h ago';
    return 'Synced ${elapsed.inDays}d ago';
  }
}

class _SetupBadge extends StatelessWidget {
  const _SetupBadge({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Chip(avatar: Icon(icon, size: 18), label: Text(label));
  }
}

class _Destination {
  const _Destination(this.label, this.icon);
  final String label;
  final IconData icon;
}
