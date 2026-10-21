import 'package:flutter/material.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Owner operations are still checked by the Worker (verified JWT, AAL2,
/// owner ID and active admin row) and committed to an immutable audit trail.
class AdminPage extends StatefulWidget {
  const AdminPage({super.key});
  @override
  State<AdminPage> createState() => _AdminPageState();
}

class _AdminPageState extends State<AdminPage> {
  final _code = TextEditingController();
  final _reference = TextEditingController();
  late final _api = QynxApi(Supabase.instance.client);
  Map<String, dynamic>? _account;
  int _months = 1;
  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    _code.dispose();
    _reference.dispose();
    super.dispose();
  }

  Future<void> _lookup() async {
    final code = _code.text.trim().toUpperCase();
    if (code.length != 12) {
      setState(() => _message = 'Enter the 12-character account code.');
      return;
    }
    setState(() { _busy = true; _message = null; _account = null; });
    try {
      final account = await _api.lookupOrder(code);
      if (mounted) {
        setState(() => _account = account);
      }
    } on QynxApiException catch (error) {
      if (mounted) {
        setState(() => _message = error.message);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _message = 'Account lookup failed.');
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _apply(String action) async {
    if (_account == null || _busy) return;
    final code = _code.text.trim().toUpperCase();
    final reference = _reference.text.trim();
    if (['grant', 'renew'].contains(action) && reference.length < 3) {
      setState(() => _message = 'Enter a short private reference.');
      return;
    }
    final proceed = await showDialog<bool>(context: context,
      builder: (context) => AlertDialog(
        title: Text('Confirm $action'),
        content: Text(
          'Account: ${_account!['userId']}\n'
          '${['grant', 'renew'].contains(action) ? 'Plan: $_months months\n' : ''}'
          'This change will be recorded in the audit log.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirm')),
        ],
      ),
    );
    if (proceed != true || !mounted) return;
    setState(() { _busy = true; _message = null; });
    try {
      final result = await _api.changeAccess(
        code: code, action: action,
        months: ['grant', 'renew'].contains(action) ? _months : null,
        reference: reference.isEmpty ? null : reference,
      );
      if (mounted) {
        setState(() => _message =
          '${result['action']} recorded. Expires: ${result['expiresAt'] ?? '—'}');
      }
    } on QynxApiException catch (error) {
      if (mounted) {
        setState(() => _message = error.message);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _message =
          'Could not verify this change. Check the account before retrying.');
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('QYNX owner access')),
    body: SafeArea(child: ListView(padding: const EdgeInsets.all(20),
      children: [
        const Text('Enter the code the student sees in their QYNX account. '
          'Check the account ID before making any change. Owner MFA is required.'),
        const SizedBox(height: 12),
        TextField(controller: _code,
          textCapitalization: TextCapitalization.characters,
          onChanged: (_) => setState(() => _account = null),
          decoration: const InputDecoration(labelText: 'Account link code')),
        FilledButton(onPressed: _busy ? null : _lookup,
          child: const Text('Find account')),
        if (_account != null) ...[
          const Divider(),
          SelectableText('Account ID: ${_account!['userId']}'),
          Text('Created: ${_account!['createdAt'] ?? '—'}'),
          Text('Code expires: ${_account!['codeExpiresAt'] ?? '—'}'),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: _busy ? null :
            () => _apply('approve_trial'),
            child: const Text('Approve one 24-hour trial')),
          const Divider(),
          DropdownButtonFormField<int>(
            initialValue: _months,
            decoration: const InputDecoration(labelText: 'Plan'),
            items: const [
              DropdownMenuItem(value: 1, child: Text('1 month')),
              DropdownMenuItem(value: 3, child: Text('3 months')),
              DropdownMenuItem(value: 6, child: Text('6 months')),
            ],
            onChanged: _busy ? null : (value) {
              if (value != null) {
                setState(() => _months = value);
              }
            },
          ),
          TextField(controller: _reference,
            decoration: const InputDecoration(
              labelText: 'Private payment/reference note'),
          ),
          Wrap(spacing: 8, children: [
            FilledButton(onPressed: _busy ? null : () => _apply('grant'),
              child: const Text('Grant plan')),
            FilledButton.tonal(onPressed: _busy ? null : () => _apply('renew'),
              child: const Text('Renew plan')),
            OutlinedButton(onPressed: _busy ? null : () => _apply('suspend'),
              child: const Text('Suspend')),
            OutlinedButton(onPressed: _busy ? null : () => _apply('resume'),
              child: const Text('Resume')),
            OutlinedButton(onPressed: _busy ? null : () => _apply('revoke'),
              child: const Text('Revoke')),
          ]),
        ],
        if (_message != null)
          Padding(padding: const EdgeInsets.only(top: 16),
            child: Text(_message!)),
      ],
    )),
  );
}
