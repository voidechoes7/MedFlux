import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:qynx_qbank/src/data/cloud_config.dart';
import 'package:qynx_qbank/src/security/app_lock_controller.dart';

class AppLockScope extends InheritedNotifier<AppLockController> {
  const AppLockScope({super.key, required AppLockController controller,
    required this.settings, required super.child}) : super(notifier: controller);
  final VoidCallback settings;
  static AppLockScope? maybeOf(BuildContext context) =>
    context.dependOnInheritedWidgetOfExactType<AppLockScope>();
}

/// Above the Navigator so dialogs, media and nested routes cannot cover the lock.
class AppLockGate extends StatefulWidget {
  const AppLockGate({super.key, required this.child});
  final Widget child;
  @override State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  final _controller = AppLockController();
  final _storage = const FlutterSecureStorage();
  final _local = LocalAuthentication();
  final _password = TextEditingController();
  StreamSubscription<AuthState>? _subscription;
  bool _busy = false;
  bool _localAvailable = false;
  String? _error;
  String? _email;
  String get _preferenceKey => 'qynx.lock.v1.${_controller.userId}';

  @override void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller.addListener(_changed);
    _account(Supabase.instance.client.auth.currentUser);
    _subscription = Supabase.instance.client.auth.onAuthStateChange.listen((event) {
      if (event.session?.user.id != _controller.userId) _account(event.session?.user);
    }, onError: (Object _) {});
  }

  void _changed() { if (mounted) setState(() {}); }
  Future<void> _account(User? user) async {
    _email = user?.email;
    _localAvailable = false;
    _password.clear();
    _error = null;
    final ticket = _controller.beginAccount(user?.id);
    if (user == null) return;
    try {
      final enabled = await _storage.read(key: _preferenceKey) == 'true';
      final manuallyLocked = await _storage.read(key: '$_preferenceKey.manual') == 'true';
      final available = Platform.isWindows ? await _local.isDeviceSupported()
        : (await _local.getAvailableBiometrics()).isNotEmpty;
      if (!mounted || ticket != _controller.generation) return;
      _localAvailable = available;
      _controller.loaded(ticket, enabled);
      if (manuallyLocked) _controller.lock();
    } catch (_) {
      // A missing biometric device must not prevent password unlock.
      if (mounted) _controller.loaded(ticket, true);
    }
  }

  @override void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _password.clear();
    if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached || (state == AppLifecycleState.inactive && !_busy)) {
      _controller.background();
    }
  }

  Future<bool> _verifyPassword(String password, String id, String email) async {
    // Isolated, non-persistent client: never replaces the primary session or MFA.
    final client = SupabaseClient(CloudConfig.supabaseUrl, CloudConfig.publishableKey,
      authOptions: const AuthClientOptions(autoRefreshToken: false));
    try {
      final result = await client.auth.signInWithPassword(email: email, password: password);
      return result.user?.id == id && result.session != null;
    } finally {
      try { await client.auth.signOut(scope: SignOutScope.local); } catch (_) {}
      await client.dispose();
    }
  }

  Future<bool> _authenticate({required bool local}) async {
    if (_busy || !_controller.ready) return false;
    final ticket = _controller.generation;
    final id = _controller.userId;
    final email = _email;
    final password = _password.text;
    _password.clear();
    setState(() { _busy = true; _error = null; });
    bool ok = false;
    try {
      if (local) {
        ok = await _local.authenticate(localizedReason: 'Unlock QYNX on this device',
          biometricOnly: !Platform.isWindows, persistAcrossBackgrounding: false);
      } else if (id != null && email != null && password.isNotEmpty) {
        ok = await _verifyPassword(password, id, email);
      }
      if (!mounted || ticket != _controller.generation) return false;
      if (ok && WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        await _storage.delete(key: 'qynx.lock.v1.$id.manual');
        if (!mounted || ticket != _controller.generation ||
            WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) { return false; }
        _controller.unlock(ticket);
        return true;
      }
      setState(() => _error = 'App remains locked. Try again or use your QYNX password.');
    } catch (_) {
      if (mounted) setState(() => _error = 'Unable to unlock. Check your password and connection, or try device authentication.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    return false;
  }

  Future<void> _settings() async {
    // Persist manual locks as well: restarting the app must not bypass them.
    _controller.lock();
    try {
      await _storage.write(key: '$_preferenceKey.manual', value: 'true');
    } catch (_) {
      if (mounted) setState(() => _error = 'Unable to save the lock. Keep QYNX open or sign out to protect this session.');
    }
  }

  Future<void> _setEnabled(bool value) async {
    if (_busy) return;
    final ticket = _controller.generation;
    try {
      await _storage.write(key: _preferenceKey, value: value.toString());
      if (mounted && ticket == _controller.generation) _controller.configure(value);
    } catch (_) {
      if (mounted) setState(() => _error = 'Unable to save this device setting.');
    }
  }

  @override void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _subscription?.cancel();
    unawaited(_local.stopAuthentication());
    _controller.removeListener(_changed);
    _controller.dispose();
    _password.dispose();
    super.dispose();
  }

  @override Widget build(BuildContext context) {
    final locked = _controller.locked;
    return AppLockScope(controller: _controller, settings: _settings,
      child: Stack(fit: StackFit.expand, children: [
        AppLockContent(locked: locked, child: widget.child),
        if (locked) PopScope(canPop: false, child: Scaffold(body: SafeArea(child: Center(
          child: SingleChildScrollView(padding: const EdgeInsets.all(24), child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420), child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Icon(Icons.lock_outline_rounded, size: 54),
                const SizedBox(height: 16),
                Text('QYNX is locked', textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 10),
                const Text('Your study session stays saved. Unlock to continue.', textAlign: TextAlign.center),
                const SizedBox(height: 24),
                if (!_controller.ready) const Center(child: CircularProgressIndicator()) else ...[
                  if (_localAvailable) FilledButton.icon(onPressed: _busy ? null : () => _authenticate(local: true),
                    icon: Icon(Platform.isWindows ? Icons.security : Icons.fingerprint),
                    label: Text(Platform.isWindows ? 'Unlock with Windows Hello' : 'Unlock with biometrics')),
                  const SizedBox(height: 16),
                  TextField(controller: _password, obscureText: true, enableSuggestions: false,
                    autocorrect: false, decoration: const InputDecoration(labelText: 'QYNX account password'),
                    onSubmitted: (_) => _authenticate(local: false)),
                  const SizedBox(height: 12),
                  OutlinedButton(onPressed: _busy ? null : () => _authenticate(local: false),
                    child: Text(_busy ? 'Checking…' : 'Unlock with password')),
                  if (_error != null) Padding(padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(_error!, semanticsLabel: _error, style: TextStyle(color: Theme.of(context).colorScheme.error))),
                  TextButton(onPressed: _busy ? null : () async {
                    setState(() { _busy = true; _error = null; });
                    _password.clear();
                    try {
                      await Supabase.instance.client.auth.signOut(scope: SignOutScope.local);
                    } catch (_) {
                      if (mounted) setState(() => _error = 'Unable to sign out. Please try again.');
                    } finally {
                      if (mounted) setState(() => _busy = false);
                    }
                  }, child: const Text('Sign out / recover password')),
                  SwitchListTile(contentPadding: EdgeInsets.zero, value: _controller.enabled,
                    title: const Text('Lock automatically when leaving QYNX'),
                    subtitle: const Text('Applies on this device, including the next app launch.'),
                    // Require unlocking before a lock preference can be disabled.
                    onChanged: _busy ? null : (value) async {
                      if (await _authenticate(local: _localAvailable)) await _setEnabled(value);
                    }),
                ],
              ]))))))),
      ]));
  }
}

/// Keep navigation and study state mounted while removing private paint,
/// interaction, animation and accessibility output from a locked app.
class AppLockContent extends StatelessWidget {
  const AppLockContent({super.key, required this.locked, required this.child});
  final bool locked;
  final Widget child;
  @override Widget build(BuildContext context) => ExcludeSemantics(
    excluding: locked, child: ExcludeFocus(excluding: locked,
      child: TickerMode(enabled: !locked,
        child: Offstage(offstage: locked, child: child))));
}
