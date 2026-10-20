import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qynx_qbank/src/application/app_controller.dart';
import 'package:qynx_qbank/src/domain/backup_models.dart';
import 'package:qynx_qbank/src/presentation/widgets/page_frame.dart';

class BackupPage extends ConsumerStatefulWidget {
  const BackupPage({super.key});

  @override
  ConsumerState<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends ConsumerState<BackupPage> {
  var _busy = false;

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider);
    return PageFrame(
      title: 'Backup & sync',
      subtitle:
          'Protect or transfer your progress without uploading the QBank.',
      actions: [
        OutlinedButton.icon(
          onPressed: _busy || appState.cloudBusy ? null : _syncNow,
          icon: appState.cloudBusy
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.sync_rounded),
          label: const Text('Sync now'),
        ),
        OutlinedButton.icon(
          onPressed: _busy ? null : _restore,
          icon: const Icon(Icons.settings_backup_restore_rounded),
          label: const Text('Restore'),
        ),
        FilledButton.icon(
          onPressed: _busy ? null : _export,
          icon: const Icon(Icons.enhanced_encryption_outlined),
          label: const Text('Create encrypted backup'),
        ),
      ],
      children: [
        if (_busy) ...[
          const LinearProgressIndicator(),
          const SizedBox(height: 16),
        ],
        Card(
          color: Theme.of(context)
              .colorScheme
              .primaryContainer
              .withValues(alpha: .28),
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.sync_lock_rounded, size: 30),
                const SizedBox(width: 15),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        appState.cloudError != null
                            ? 'Progress saved on this device'
                            : appState.syncWaitingForContent
                                ? 'Installed packages synced'
                            : appState.syncConfigured
                                ? 'Encrypted sync is ready'
                                : 'Local progress is ready',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        appState.syncWaitingForContent
                            ? 'Progress for another package is waiting for its matching local content. Your installed packages can sync now. ${_lastSyncText(appState.lastSyncAt)}'
                            : 'Your work stays available without Wi-Fi. When cloud sync is ready, progress can synchronize across activated devices. ${_lastSyncText(appState.lastSyncAt)}',
                      ),
                    ],
                  ),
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
                Row(
                  children: [
                    const CircleAvatar(
                      child: Icon(Icons.verified_user_outlined),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Activation status',
                              style: Theme.of(context).textTheme.titleLarge),
                          const SizedBox(height: 3),
                          Text(appState.activation.licenseLabel ??
                              'This installation has no cloud license yet.'),
                        ],
                      ),
                    ),
                    Chip(label: Text(appState.activation.label)),
                  ],
                ),
                const SizedBox(height: 14),
                const Text(
                  'When connected, each installation receives a private device identity and a seven-day offline grace period. Revocation takes effect during the next license check.',
                ),
                if (appState.cloudError != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    appState.cloudError!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _copySyncKey,
                  icon: const Icon(Icons.key_rounded),
                  label: const Text('Copy sync recovery key'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        _FeatureCard(
          icon: Icons.enhanced_encryption_outlined,
          title: 'Encrypted .neobackup',
          description:
              'Exports attempts, sessions, notes, marks, settings, and future-sync metadata using AES-256-GCM with a password-derived key. The question database and media are excluded.',
          status: 'AVAILABLE',
          color: const Color(0xFF059669),
        ),
        const SizedBox(height: 12),
        _FeatureCard(
          icon: Icons.merge_type_rounded,
          title: 'Non-destructive restore',
          description:
              'Restore merges immutable attempts and sessions by ID, rebuilds progress aggregates, and resolves note and mark revisions. It does not replace the entire local database.',
          status: 'AVAILABLE',
          color: const Color(0xFF2563EB),
        ),
        const SizedBox(height: 12),
        _FeatureCard(
          icon: Icons.sync_lock_rounded,
          title: 'Android ↔ Windows ↔ iPhone encrypted sync',
          description:
              'Progress, attempts, blocks, marks, notes, and settings synchronize as encrypted records. QBank text and media remain local and separate.',
          status: appState.cloudError != null
              ? 'ATTENTION'
              : appState.syncWaitingForContent
                  ? 'PARTIAL'
              : appState.syncConfigured ? 'READY' : 'SETUP NEEDED',
          color: appState.cloudError == null && appState.syncConfigured
              ? const Color(0xFF059669) : null,
        ),
        const SizedBox(height: 22),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Important backup rules',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 14),
                const _Boundary(
                  icon: Icons.password_rounded,
                  text:
                      'The password is never stored. If you lose it, the backup cannot be decrypted.',
                ),
                const _Boundary(
                  icon: Icons.copy_all_rounded,
                  text:
                      'Keep two copies in different encrypted locations before an app or device migration.',
                ),
                const _Boundary(
                  icon: Icons.inventory_2_outlined,
                  text:
                      'Import the same Step 1 content package on the destination device before restoring progress.',
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _export() async {
    final password = await _passwordDialog(confirm: true);
    if (password == null || !mounted) return;
    final timestamp = DateTime.now()
        .toUtc()
        .toIso8601String()
        .replaceAll(':', '-')
        .split('.')
        .first;
    setState(() => _busy = true);
    try {
      final bytes = await ref
          .read(appControllerProvider.notifier)
          .exportEncryptedBackupBytes(password: password);
      final destination = await FilePicker.saveFile(
        dialogTitle: 'Save encrypted QYNX QBank backup',
        fileName: 'QYNX QBank-backup-$timestamp.neobackup',
        bytes: bytes,
        mimeType: 'application/octet-stream',
        type: FileType.custom,
        allowedExtensions: const ['neobackup'],
      );
      if (destination == null || !mounted) return;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Encrypted backup created successfully.')),
        );
      }
    } on BackupException catch (error) {
      _showError(error.message);
    } on Object catch (error) {
      _showError('Backup failed: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _syncNow() async {
    try {
      await ref.read(appControllerProvider.notifier).syncNow();
    } catch (_) {
      // The controller records a user-facing reason in cloudError.
    }
    if (!mounted) return;
    final error = ref.read(appControllerProvider).cloudError;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(error ?? 'Encrypted progress sync completed.'),
      ),
    );
  }

  Future<void> _copySyncKey() async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.key_rounded),
        title: const Text('Copy recovery key?'),
        content: const Text(
          'Anyone with this key and a valid activation code can decrypt the progress for this license. Store it in a password manager and do not send it casually.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Copy securely'),
          ),
        ],
      ),
    );
    if (approved != true) return;
    final key = await ref
        .read(appControllerProvider.notifier)
        .readSyncRecoveryKey();
    if (key == null || !mounted) {
      _showError('No sync recovery key is stored on this device.');
      return;
    }
    await Clipboard.setData(ClipboardData(text: key));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sync recovery key copied.')),
      );
    }
  }

  static String _lastSyncText(DateTime? value) {
    if (value == null) return 'The first sync has not completed yet.';
    final local = value.toLocal();
    String two(int number) => number.toString().padLeft(2, '0');
    return 'Last sync: ${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}.';
  }

  Future<void> _restore() async {
    final selected = await FilePicker.pickFile(
      dialogTitle: 'Select a QYNX QBank backup',
      type: FileType.custom,
      allowedExtensions: const ['neobackup'],
    );
    if (selected == null || !mounted) return;
    final bytes = await selected.readAsBytes();
    final password = await _passwordDialog(confirm: false);
    if (password == null || !mounted) return;
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Merge this backup?'),
        content: const Text(
          'QYNX QBank will add missing attempts and sessions and merge newer notes and marks. Existing immutable attempts will not be deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Merge backup'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final result = await ref
          .read(appControllerProvider.notifier)
          .importEncryptedBackupBytes(bytes: bytes, password: password);
      if (mounted) await _showImportResult(result);
    } on BackupException catch (error) {
      _showError(error.message);
    } on Object catch (error) {
      _showError('Restore failed: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _passwordDialog({required bool confirm}) async {
    final password = TextEditingController();
    final confirmation = TextEditingController();
    var hidden = true;
    final result = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(
              confirm ? 'Create backup password' : 'Enter backup password'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: password,
                  obscureText: hidden,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: 'Password',
                    helperText:
                        'At least 12 characters. It cannot be recovered.',
                    suffixIcon: IconButton(
                      onPressed: () => setDialogState(() => hidden = !hidden),
                      icon: Icon(hidden
                          ? Icons.visibility_rounded
                          : Icons.visibility_off_rounded),
                    ),
                  ),
                ),
                if (confirm) ...[
                  const SizedBox(height: 14),
                  TextField(
                    controller: confirmation,
                    obscureText: hidden,
                    decoration:
                        const InputDecoration(labelText: 'Confirm password'),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                if (password.text.length < 12) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                        content: Text('Use at least 12 characters.')),
                  );
                  return;
                }
                if (confirm && password.text != confirmation.text) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                        content: Text('The passwords do not match.')),
                  );
                  return;
                }
                Navigator.pop(context, password.text);
              },
              child: Text(confirm ? 'Continue' : 'Unlock'),
            ),
          ],
        ),
      ),
    );
    password.dispose();
    confirmation.dispose();
    return result;
  }

  Future<void> _showImportResult(BackupImportSummary result) {
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.verified_rounded,
            color: Color(0xFF059669), size: 42),
        title: const Text('Backup merged'),
        content: Text(
          '${result.attemptsAdded} attempts and ${result.sessionsAdded} sessions were added. '
          '${result.notesMerged} note rows and ${result.marksMerged} mark rows were evaluated for merging.',
        ),
        actions: [
          FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Done')),
        ],
      ),
    );
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text(message),
          backgroundColor: Theme.of(context).colorScheme.error),
    );
  }
}

class _FeatureCard extends StatelessWidget {
  const _FeatureCard({
    required this.icon,
    required this.title,
    required this.description,
    required this.status,
    this.color,
  });
  final IconData icon;
  final String title;
  final String description;
  final String status;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.all(18),
        leading: CircleAvatar(
          backgroundColor: color?.withValues(alpha: .14),
          child: Icon(icon, color: color),
        ),
        title: Text(title),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(description),
        ),
        trailing: Chip(
          label: Text(status, style: Theme.of(context).textTheme.labelSmall),
        ),
      ),
    );
  }
}

class _Boundary extends StatelessWidget {
  const _Boundary({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Icon(icon, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}
