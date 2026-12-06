import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Verifies an existing owner factor. Never enrolls a new authenticator or
/// stores the code, and never treats a local flag as successful verification.
class OwnerPasskeyVerification extends StatefulWidget {
  const OwnerPasskeyVerification({super.key, required this.loadFactors,
    required this.verify, required this.isCurrentAccount});
  final Future<List<Factor>> Function() loadFactors;
  final Future<void> Function(String factorId, String code) verify;
  final bool Function() isCurrentAccount;

  @override
  State<OwnerPasskeyVerification> createState() => _OwnerPasskeyVerificationState();
}

class _OwnerPasskeyVerificationState extends State<OwnerPasskeyVerification>
    with WidgetsBindingObserver {
  final _code = TextEditingController();
  List<Factor> _factors = const [];
  String? _selected;
  bool _loading = true, _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final factors = (await widget.loadFactors())
          .where((factor) => factor.status == FactorStatus.verified &&
            factor.factorType == FactorType.totp).toList();
      if (!mounted) return;
      if (!widget.isCurrentAccount()) { Navigator.pop(context, false); return; }
      setState(() {
        _factors = factors;
        _selected = factors.length == 1 ? factors.single.id : null;
        if (factors.isEmpty) {
          _error = 'Set up your owner authenticator in Users · Owner workspace, then return here.';
        }
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not check your authenticator. Check your connection and retry.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _verify() async {
    if (_busy || _loading || _selected == null) return;
    final code = _code.text.trim();
    _code.clear();
    if (!RegExp(r'^[0-9]{6}$').hasMatch(code)) {
      setState(() => _error = 'Enter the current six-digit authenticator code.');
      return;
    }
    if (!widget.isCurrentAccount()) { Navigator.pop(context, false); return; }
    setState(() { _busy = true; _error = null; });
    try {
      await widget.verify(_selected!, code);
      if (!mounted) return;
      Navigator.pop(context, widget.isCurrentAccount());
    } on AuthException {
      if (mounted) setState(() => _error = 'Code was not accepted. Enter the current code and retry.');
    } catch (_) {
      if (mounted) setState(() => _error = 'Verification was not confirmed. Check your connection and retry.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _code.clear();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(canPop: !_busy,
    child: AlertDialog(
      title: const Text('Verify owner to set up Face ID'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Enter the code from your existing MedFlux Owner authenticator. Then continue to save your passkey with Face ID, Touch ID or the device passcode.'),
          const SizedBox(height: 16),
          if (_loading || _busy) const LinearProgressIndicator(),
          if (_factors.length > 1) DropdownButtonFormField<String>(
            initialValue: _selected,
            decoration: const InputDecoration(labelText: 'Authenticator'),
            items: [for (var i = 0; i < _factors.length; i++)
              DropdownMenuItem(value: _factors[i].id,
                child: Text(_factors[i].friendlyName ?? 'Authenticator ${i + 1}'))],
            onChanged: _busy ? null : (value) => setState(() => _selected = value)),
          if (_factors.isNotEmpty) TextField(
            controller: _code, enabled: !_busy,
            keyboardType: TextInputType.number, maxLength: 6,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            autofillHints: const [AutofillHints.oneTimeCode],
            autocorrect: false, enableSuggestions: false,
            decoration: const InputDecoration(labelText: 'Six-digit authenticator code'),
            onSubmitted: (_) => _verify()),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 12),
            child: Semantics(liveRegion: true, child: Text(_error!))),
          if (!_loading && _factors.isEmpty) TextButton(
            onPressed: _busy ? null : _load, child: const Text('Retry')),
        ])),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel')),
        FilledButton(onPressed: _loading || _busy || _selected == null ? null : _verify,
          child: Text(_busy ? 'Verifying…' : 'Verify and continue')),
      ],
    ));
}
