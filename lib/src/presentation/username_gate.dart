import 'package:flutter/material.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/presentation/widgets/auth_workspace.dart';
import 'package:qynx_qbank/src/security/account_entry.dart';

class UsernameGate extends StatefulWidget {
  const UsernameGate({super.key, required this.api, required this.onSignOut,
    required this.child});

  final QynxApi api;
  final VoidCallback onSignOut;
  final Widget child;

  @override
  State<UsernameGate> createState() => _UsernameGateState();
}

class _UsernameGateState extends State<UsernameGate> {
  final _form = GlobalKey<FormState>();
  final _controller = TextEditingController();
  bool _ready = false;
  bool _loaded = false;
  bool _busy = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool save = false}) async {
    try {
      final result = save ? await widget.api.saveUsername(_controller.text.trim()) :
        await widget.api.username();
      if (!mounted) return;
      setState(() {
        _ready = result['username'] is String;
        _loaded = true;
        _busy = false;
      });
    } catch (error) {
      if (mounted) setState(() {
        _busy = false;
        _error = error is QynxApiException ? error.message : 'Reconnect and retry.';
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (_busy || (_loaded && !_form.currentState!.validate())) return;
    setState(() { _busy = true; _error = null; });
    _load(save: _loaded);
  }

  @override
  Widget build(BuildContext context) {
    if (_ready) return widget.child;
    return Scaffold(body: QynxAuthWorkspace(child: Form(key: _form, child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(_loaded ? 'Choose your username' : 'Checking your account',
          style: Theme.of(context).textTheme.headlineSmall),
        if (_loaded) ...[
          const SizedBox(height: 10),
          const Text('This username will sign you in to this account on all your devices.'),
          const SizedBox(height: 18),
          TextFormField(controller: _controller, autocorrect: false,
            enableSuggestions: false, autofillHints: const [AutofillHints.username],
            decoration: const InputDecoration(labelText: 'Username'),
            validator: validateQynxUsername, onFieldSubmitted: (_) => _submit()),
        ],
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 10),
          child: Text(_error!)),
        const SizedBox(height: 14),
        if (_busy) const LinearProgressIndicator() else
          FilledButton(onPressed: _submit,
            child: Text(_loaded ? 'Save username' : 'Retry')),
        TextButton(onPressed: widget.onSignOut, child: const Text('Sign out')),
      ],
    ))));
  }
}
