import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:qynx_qbank/src/data/cloud_config.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/presentation/admin_page.dart';
import 'package:qynx_qbank/src/presentation/study_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final configured = CloudConfig.supabaseUrl.startsWith('https://') &&
      !CloudConfig.supabaseUrl.contains('example.supabase.co') &&
      CloudConfig.publishableKey.startsWith('sb_publishable_') &&
      !CloudConfig.publishableKey.contains('REPLACE_WITH_YOUR_OWN');
  if (configured) {
    await Supabase.initialize(
      url: CloudConfig.supabaseUrl,
      publishableKey: CloudConfig.publishableKey,
    );
  }
  runApp(QynxApp(configured: configured));
}

class QynxApp extends StatelessWidget {
  const QynxApp({super.key, required this.configured});
  final bool configured;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'QYNX QBank',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF00C8E8),
            brightness: Brightness.dark,
          ),
          useMaterial3: true,
        ),
        home: configured
            ? const _AccountGate()
            : const Scaffold(
                body: Center(child: Text(
                  'QYNX development configuration is required before sign-in.',
                  textAlign: TextAlign.center,
                )),
              ),
      );
}

class _AccountGate extends StatefulWidget {
  const _AccountGate();
  @override
  State<_AccountGate> createState() => _AccountGateState();
}

class _AccountGateState extends State<_AccountGate> {
  StreamSubscription<AuthState>? _subscription;
  Session? _session;

  @override
  void initState() {
    super.initState();
    final auth = Supabase.instance.client.auth;
    _session = auth.currentSession;
    _subscription = auth.onAuthStateChange.listen((state) {
      if (mounted) {
        setState(() => _session = state.session);
      }
    }, onError: (Object error, StackTrace stack) {
      if (mounted) {
        setState(() => _session = null);
      }
    });
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _session == null
      ? const _LoginPage()
      : _CatalogPage(key: ValueKey(_session!.user.id));
}

class _LoginPage extends StatefulWidget {
  const _LoginPage();
  @override
  State<_LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<_LoginPage> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _creating = false;
  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate() || _busy) return;
    setState(() { _busy = true; _message = null; });
    try {
      final auth = Supabase.instance.client.auth;
      final email = _email.text.trim();
      if (_creating) {
        final result = await auth.signUp(email: email, password: _password.text);
        if (mounted && result.session == null) {
          setState(() => _message =
              'Check your email to confirm your account, then sign in.');
        }
      } else {
        await auth.signInWithPassword(email: email, password: _password.text);
      }
    } on AuthException {
      if (mounted) {
        setState(() => _message =
            'Check your email, password, and confirmation status.');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _message = 'Unable to connect. Try again.');
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(child: Center(child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Form(key: _form, child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Image.asset('assets/branding/qynx_logo.jpg', height: 132),
                const SizedBox(height: 18),
                Text(_creating ? 'Create a QYNX account' : 'Sign in to QYNX',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 24),
                TextFormField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  decoration: const InputDecoration(labelText: 'Email'),
                  validator: (v) => v == null || !v.contains('@')
                      ? 'Enter your email address.' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _password,
                  obscureText: true,
                  autofillHints: [_creating
                      ? AutofillHints.newPassword : AutofillHints.password],
                  decoration: const InputDecoration(labelText: 'Password'),
                  validator: (v) => v == null || v.isEmpty
                      ? 'Enter your password.' : null,
                ),
                if (_message != null) ...[
                  const SizedBox(height: 12),
                  Text(_message!, textAlign: TextAlign.center),
                ],
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: _busy ? null : _submit,
                  child: Text(_busy ? 'Please wait…' :
                      (_creating ? 'Create account' : 'Sign in')),
                ),
                TextButton(
                  onPressed: _busy ? null : () => setState(() {
                    _creating = !_creating;
                    _message = null;
                  }),
                  child: Text(_creating
                      ? 'Already have an account? Sign in'
                      : 'New to QYNX? Create an account'),
                ),
              ],
            )),
          ),
        ))),
      );
}

class _CatalogPage extends StatefulWidget {
  const _CatalogPage({super.key});
  @override
  State<_CatalogPage> createState() => _CatalogPageState();
}

class _CatalogPageState extends State<_CatalogPage> {
  Map<String, dynamic>? _account;
  Map<String, dynamic>? _catalog;
  List<dynamic> _blocks = const [];
  String? _linkCode;
  String? _pendingKey;
  String? _pendingMode;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final api = QynxApi(Supabase.instance.client);
      final results = await Future.wait([api.me(), api.catalog(), api.blocks()]);
      if (mounted) {
        setState(() {
          _account = results[0];
          _catalog = results[1];
          _blocks = (results[2]['blocks'] as List?) ?? const [];
        });
      }
    } on QynxApiException catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Unable to connect. Try again.');
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _requestLinkCode() async {
    setState(() { _busy = true; _error = null; });
    try {
      final result = await QynxApi(Supabase.instance.client).linkCode();
      if (mounted) {
        setState(() => _linkCode = result['code'] as String?);
      }
    } on QynxApiException catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Unable to issue a link code.');
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _createBlock(String mode) async {
    if (_busy) return;
    if (_pendingKey == null || _pendingMode != mode) {
      final random = Random.secure();
      _pendingKey = base64Url.encode(List<int>.generate(
        18, (_) => random.nextInt(256))).replaceAll('=', '');
      _pendingMode = mode;
    }
    setState(() { _busy = true; _error = null; });
    try {
      final block = await QynxApi(Supabase.instance.client).createBlock(
        mode: mode, size: 40, idempotencyKey: _pendingKey!);
      _pendingKey = null;
      _pendingMode = null;
      if (!mounted) return;
      final id = block['id'] as String;
      setState(() => _busy = false);
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (context) => StudyPage(blockId: id)));
      if (mounted) {
        await _refresh();
      }
    } on QynxApiException catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Unable to confirm this block. Retry the same mode.');
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final subjects = (_catalog?['subjects'] as List?) ?? const [];
    final access = _account?['access'] as String? ?? 'unknown';
    final expiresAt = _account?['expiresAt'] as String?;
    return Scaffold(
      appBar: AppBar(
        title: const Text('QYNX QBank'),
        actions: [
          IconButton(tooltip: 'Refresh',
            onPressed: _busy ? null : _refresh,
            icon: const Icon(Icons.refresh)),
          IconButton(tooltip: 'Sign out',
            onPressed: () => Supabase.instance.client.auth.signOut(),
            icon: const Icon(Icons.logout)),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(padding: const EdgeInsets.all(20), children: [
          if (_busy) const LinearProgressIndicator(),
          if (_error != null) Text(_error!),
          if (_account != null) Card(child: ListTile(
            title: Text('Access: ${access.toUpperCase()}'),
            subtitle: Text(expiresAt == null
                ? 'Your access status is checked by the server.'
                : 'Expires: ${DateTime.parse(expiresAt).toLocal()}'),
          )),
          if (access == 'owner')
            OutlinedButton.icon(
              icon: const Icon(Icons.admin_panel_settings_outlined),
              label: const Text('Owner access controls'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (context) => const AdminPage())),
            ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _busy ? null : _requestLinkCode,
            icon: const Icon(Icons.key_outlined),
            label: const Text('Generate account link code'),
          ),
          if (_linkCode != null)
            SelectableText('Your code: $_linkCode\n'
              'Send it privately to the QYNX owner. It is not a password.'),
          const SizedBox(height: 14),
          Text('Study blocks', style: Theme.of(context).textTheme.titleLarge),
          if (['owner','paid','trial'].contains(access))
            Row(children: [
              Expanded(child: FilledButton(
                onPressed: _busy ? null : () => _createBlock('tutor'),
                child: const Text('Tutor · 40 questions'))),
              const SizedBox(width: 8),
              Expanded(child: FilledButton.tonal(
                onPressed: _busy ? null : () => _createBlock('exam'),
                child: const Text('Exam · 40 questions'))),
            ])
          else
            const Text('Request trial approval or access from the owner.'),
          for (final entry in _blocks)
            if (entry is Map)
              ListTile(
                title: Text('${entry['mode'] ?? 'Block'} · '
                  '${entry['size'] ?? 0} questions'),
                subtitle: Text('${entry['status'] ?? ''}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  final id = entry['id'] as String?;
                  if (id == null) return;
                  await Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (context) => StudyPage(blockId: id)));
                  if (mounted) {
                    await _refresh();
                  }
                },
              ),
          const SizedBox(height: 16),
          Text('Step 1 subjects',
              style: Theme.of(context).textTheme.titleLarge),
          if (subjects.isEmpty && !_busy)
            const Padding(padding: EdgeInsets.only(top: 14),
              child: Text('The question catalog is not available yet.')),
          for (final item in subjects)
            if (item is Map)
              ListTile(
                title: Text('${item['name'] ?? ''}'),
                trailing: Text('${item['questionCount'] ?? 0} questions'),
              ),
        ]),
      ),
    );
  }
}

