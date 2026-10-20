import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:neo_qbank/src/application/app_controller.dart';
import 'package:neo_qbank/src/domain/activation_models.dart';

class ActivationGateScreen extends ConsumerStatefulWidget {
  const ActivationGateScreen({super.key});

  @override
  ConsumerState<ActivationGateScreen> createState() =>
      _ActivationGateScreenState();
}

class _ActivationGateScreenState extends ConsumerState<ActivationGateScreen> {
  final _activationCode = TextEditingController();
  final _syncKey = TextEditingController();
  var _showSyncKey = false;

  @override
  void dispose() {
    _activationCode.dispose();
    _syncKey.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final activation = state.activation;
    final canActivate = activation.status == ActivationStatus.notConfigured;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              scheme.primaryContainer.withValues(alpha: .76),
              scheme.surface,
              scheme.tertiaryContainer.withValues(alpha: .42),
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(30),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Align(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(22),
                            child: Image.asset(
                              'assets/branding/neo_qbank_neon_icon.png',
                              width: 78,
                              height: 78,
                              fit: BoxFit.cover,
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          canActivate ? 'Activate NEO-QBANK' : 'Access unavailable',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          canActivate
                              ? 'Enter the private code provided by the owner. No email, username, or QBank content is sent.'
                              : _statusMessage(activation.status),
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                                color: scheme.onSurfaceVariant,
                                height: 1.45,
                              ),
                        ),
                        const SizedBox(height: 22),
                        if (canActivate) ...[
                          TextField(
                            controller: _activationCode,
                            enabled: !state.cloudBusy,
                            autocorrect: false,
                            textCapitalization: TextCapitalization.characters,
                            decoration: const InputDecoration(
                              labelText: 'Activation code',
                              prefixIcon: Icon(Icons.key_rounded),
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: _syncKey,
                            enabled: !state.cloudBusy,
                            autocorrect: false,
                            obscureText: !_showSyncKey,
                            decoration: InputDecoration(
                              labelText: 'Sync recovery key (optional)',
                              helperText: 'Leave blank on your first device. Paste the saved key on additional devices.',
                              prefixIcon: const Icon(Icons.sync_lock_rounded),
                              suffixIcon: IconButton(
                                tooltip: _showSyncKey ? 'Hide key' : 'Show key',
                                onPressed: () => setState(
                                  () => _showSyncKey = !_showSyncKey,
                                ),
                                icon: Icon(_showSyncKey
                                    ? Icons.visibility_off_rounded
                                    : Icons.visibility_rounded),
                              ),
                            ),
                          ),
                          const SizedBox(height: 22),
                          FilledButton.icon(
                            onPressed: state.cloudBusy ? null : _activate,
                            icon: const Icon(Icons.verified_user_rounded),
                            label: const Text('Activate this device'),
                          ),
                        ] else ...[
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: scheme.errorContainer.withValues(alpha: .55),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.gpp_maybe_rounded,
                                    color: scheme.onErrorContainer),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text('Status: ${activation.label}'),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed: state.cloudBusy
                                ? null
                                : ref
                                    .read(appControllerProvider.notifier)
                                    .refreshCloudStatus,
                            icon: const Icon(Icons.refresh_rounded),
                            label: const Text('Check access again'),
                          ),
                        ],
                        if (state.cloudBusy) ...[
                          const SizedBox(height: 18),
                          const LinearProgressIndicator(),
                        ],
                        if (state.cloudError != null) ...[
                          const SizedBox(height: 16),
                          Text(
                            state.cloudError!,
                            textAlign: TextAlign.center,
                            style: TextStyle(color: scheme.error),
                          ),
                        ],
                        const SizedBox(height: 18),
                        Text(
                          'The 1.7 GB question package stays only on your device. Sync contains encrypted progress, sessions, marks, notes, and preferences.',
                          textAlign: TextAlign.center,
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

  Future<void> _activate() async {
    FocusScope.of(context).unfocus();
    try {
      await ref.read(appControllerProvider.notifier).activateCloud(
            activationCode: _activationCode.text,
            syncRecoveryKey: _syncKey.text,
          );
    } on Object {
      // The controller exposes a safe, user-facing error in AppState.
    }
  }

  static String _statusMessage(ActivationStatus status) => switch (status) {
        ActivationStatus.revoked =>
          'This installation was revoked by the owner. Contact the owner if access should be restored.',
        ActivationStatus.suspended =>
          'This license is temporarily suspended. Contact the owner, then check again.',
        ActivationStatus.expired =>
          'The license or offline grace period has expired. Connect to the internet and check again.',
        _ => 'This installation needs a valid activation.',
      };
}

class SyncRecoveryKeyScreen extends ConsumerWidget {
  const SyncRecoveryKeyScreen({super.key, required this.recoveryKey});

  final String recoveryKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 580),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(30),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Icon(Icons.sync_lock_rounded,
                          size: 58, color: scheme.primary),
                      const SizedBox(height: 18),
                      Text(
                        'Save your sync recovery key',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'You need this same key on Windows, Android, and iPhone. NEO-QBANK cannot recover it from the server because your data is end-to-end encrypted.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 22),
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: SelectableText(
                          recoveryKey,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      OutlinedButton.icon(
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: recoveryKey),
                          );
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Sync recovery key copied.'),
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.copy_rounded),
                        label: const Text('Copy key'),
                      ),
                      const SizedBox(height: 10),
                      FilledButton.icon(
                        onPressed: ref
                            .read(appControllerProvider.notifier)
                            .acknowledgeSyncRecoveryKey,
                        icon: const Icon(Icons.check_rounded),
                        label: const Text('I saved the key securely'),
                      ),
                    ],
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
