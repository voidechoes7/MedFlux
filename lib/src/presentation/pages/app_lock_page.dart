import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qynx_qbank/src/application/app_controller.dart';

class AppLockScreen extends ConsumerStatefulWidget {
  const AppLockScreen({super.key});

  @override
  ConsumerState<AppLockScreen> createState() => _AppLockScreenState();
}

class _AppLockScreenState extends ConsumerState<AppLockScreen> {
  final _passcode = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _passcode.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final valid = await ref
        .read(appControllerProvider.notifier)
        .unlockApp(_passcode.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = valid ? null : 'That passcode is incorrect.';
    });
  }

  Future<void> _recover() async {
    final recovery = TextEditingController();
    final next = TextEditingController();
    final confirm = TextEditingController();
    String? dialogError;
    String? replacementRecovery;
    final changed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Recover app access'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Enter the recovery code saved when the passcode was created. A successful reset creates a new recovery code.',
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: recovery,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'Recovery code',
                    prefixIcon: Icon(Icons.key_rounded),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: next,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'New passcode',
                    helperText: 'At least 6 characters',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: confirm,
                  obscureText: true,
                  decoration:
                      const InputDecoration(labelText: 'Confirm new passcode'),
                ),
                if (dialogError != null) ...[
                  const SizedBox(height: 12),
                  Text(dialogError!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                if (next.text.length < 6 || next.text != confirm.text) {
                  setDialogState(() => dialogError = next.text.length < 6
                      ? 'Use at least 6 characters.'
                      : 'The new passcodes do not match.');
                  return;
                }
                final newRecovery = await ref
                    .read(appControllerProvider.notifier)
                    .recoverAppLock(
                      recoveryCode: recovery.text,
                      newPasscode: next.text,
                    );
                if (!context.mounted) return;
                if (newRecovery == null) {
                  setDialogState(
                      () => dialogError = 'That recovery code is incorrect.');
                  return;
                }
                replacementRecovery = newRecovery;
                Navigator.pop(context, true);
              },
              child: const Text('Reset passcode'),
            ),
          ],
        ),
      ),
    );
    recovery.dispose();
    next.dispose();
    confirm.dispose();
    if (changed == true && mounted) {
      setState(() => _error = null);
      await showRecoveryCode(context, replacementRecovery!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              scheme.primaryContainer.withValues(alpha: .75),
              scheme.surface,
              scheme.tertiaryContainer.withValues(alpha: .55),
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(30),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircleAvatar(
                          radius: 34,
                          backgroundColor: scheme.primaryContainer,
                          child: Icon(Icons.lock_rounded,
                              size: 34, color: scheme.primary),
                        ),
                        const SizedBox(height: 18),
                        Text('QYNX QBank is locked',
                            style: Theme.of(context).textTheme.headlineSmall),
                        const SizedBox(height: 8),
                        Text(
                          'Your local study workspace remains on this device.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: 22),
                        TextField(
                          controller: _passcode,
                          autofocus: true,
                          obscureText: true,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _unlock(),
                          decoration: InputDecoration(
                            labelText: 'Passcode',
                            prefixIcon: const Icon(Icons.password_rounded),
                            errorText: _error,
                          ),
                        ),
                        const SizedBox(height: 16),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: _busy ? null : _unlock,
                            icon: _busy
                                ? const SizedBox.square(
                                    dimension: 18,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2),
                                  )
                                : const Icon(Icons.lock_open_rounded),
                            label: const Text('Unlock'),
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: _busy ? null : _recover,
                          child: const Text('I forgot my passcode'),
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

class AppLockSettingsCard extends ConsumerWidget {
  const AppLockSettingsCard({super.key});

  Future<String?> _newPasscode(BuildContext context) async {
    final passcode = TextEditingController();
    final confirm = TextEditingController();
    String? error;
    final result = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Set local app passcode'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'This locks this device only. It is separate from activation and sync.',
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: passcode,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'New passcode',
                    helperText: 'At least 6 characters',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: confirm,
                  obscureText: true,
                  decoration:
                      const InputDecoration(labelText: 'Confirm passcode'),
                ),
                if (error != null) ...[
                  const SizedBox(height: 12),
                  Text(error!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (passcode.text.length < 6 || passcode.text != confirm.text) {
                  setState(() => error = passcode.text.length < 6
                      ? 'Use at least 6 characters.'
                      : 'The passcodes do not match.');
                  return;
                }
                Navigator.pop(context, passcode.text);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    passcode.dispose();
    confirm.dispose();
    return result;
  }

  Future<void> _configure(
      BuildContext context, WidgetRef ref) async {
    final passcode = await _newPasscode(context);
    if (passcode == null || !context.mounted) return;
    final recovery = await ref
        .read(appControllerProvider.notifier)
        .setAppPasscode(passcode);
    if (context.mounted) await showRecoveryCode(context, recovery);
  }

  Future<void> _disable(BuildContext context, WidgetRef ref) async {
    final passcode = TextEditingController();
    String? error;
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Turn off app lock?'),
          content: TextField(
            controller: passcode,
            obscureText: true,
            decoration: InputDecoration(
              labelText: 'Current passcode',
              errorText: error,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final valid = await ref
                    .read(appControllerProvider.notifier)
                    .disableAppLock(passcode.text);
                if (!context.mounted) return;
                if (!valid) {
                  setState(() => error = 'Incorrect passcode.');
                  return;
                }
                Navigator.pop(context);
              },
              child: const Text('Turn off'),
            ),
          ],
        ),
      ),
    );
    passcode.dispose();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  state.appLockEnabled
                      ? Icons.lock_rounded
                      : Icons.lock_open_rounded,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text('Local app lock',
                      style: Theme.of(context).textTheme.titleLarge),
                ),
                Chip(
                  label: Text(state.appLockEnabled ? 'Enabled' : 'Off'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            const Text(
              'Protect this installation with a passcode. The recovery code is shown only when the passcode is created or changed.',
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                FilledButton.icon(
                  onPressed: () => _configure(context, ref),
                  icon: const Icon(Icons.password_rounded),
                  label: Text(state.appLockEnabled
                      ? 'Change passcode'
                      : 'Set passcode'),
                ),
                if (state.appLockEnabled) ...[
                  OutlinedButton.icon(
                    onPressed: controller.lockApp,
                    icon: const Icon(Icons.lock_clock_rounded),
                    label: const Text('Lock now'),
                  ),
                  TextButton(
                    onPressed: () => _disable(context, ref),
                    child: const Text('Turn off lock'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> showRecoveryCode(
  BuildContext context,
  String recoveryCode,
) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      title: const Text('Save your recovery code'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'This code is the only way to reset a forgotten local passcode. Store it in your password manager. A new passcode creates a new recovery code.',
            ),
            const SizedBox(height: 18),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(14),
              ),
              child: SelectableText(
                recoveryCode,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontFamily: 'monospace',
                      letterSpacing: 1.2,
                    ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: () {
            Clipboard.setData(ClipboardData(text: recoveryCode));
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Recovery code copied.')),
            );
          },
          icon: const Icon(Icons.copy_rounded),
          label: const Text('Copy'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('I saved it'),
        ),
      ],
    ),
  );
}
