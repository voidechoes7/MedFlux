import 'dart:async';
import 'package:qynx_qbank/src/data/app_lock_preferences.dart';
import 'package:qynx_qbank/src/security/lock_password_verifier.dart';
import 'package:qynx_qbank/src/presentation/web_lock_form_stub.dart' if (dart.library.js_interop) 'package:qynx_qbank/src/presentation/web_lock_form_web.dart' as web_lock;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:qynx_qbank/src/data/cloud_config.dart';
import 'package:qynx_qbank/src/security/app_lock_controller.dart';

class AppLockScope extends InheritedNotifier<AppLockController> {
  const AppLockScope({super.key, required AppLockController controller,
    required this.settings, required this.lock, required this.authenticated, required super.child}) : super(notifier: controller);
  final VoidCallback settings;
  final VoidCallback lock;
  final Future<void> Function() authenticated;
  static AppLockScope? maybeOf(BuildContext context) =>
    context.dependOnInheritedWidgetOfExactType<AppLockScope>();
}

/// Above the Navigator so dialogs, media and nested routes cannot cover the lock.
class AppLockGate extends StatefulWidget {
  const AppLockGate({super.key, required this.child, required this.navigatorKey, this.authentication, this.storage, this.client});
  final Widget child;
  final GlobalKey<NavigatorState> navigatorKey;
  final LocalAuthentication? authentication;
  final FlutterSecureStorage? storage;
  final SupabaseClient? client;
  @override State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  final _controller = AppLockController();
  final _lockNavigator = GlobalKey<NavigatorState>();
  SupabaseClient get _client => widget.client ?? Supabase.instance.client;
  late final _storage = AppLockPreferences(secureStorage: widget.storage);
  late final _local = widget.authentication ?? LocalAuthentication();
  final _password = TextEditingController();
  StreamSubscription<AuthState>? _subscription;
  bool _busy = false;
  bool _localAvailable = false;
  String? _biometricNotice;
  GlobalKey<NavigatorState> get _rootNavigator => widget.navigatorKey;
  String? _error;
  String? _email;
  String? _justAuthenticated;
  String get _preferenceKey => 'qynx.lock.v1.${_controller.userId}';

  @override void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller.addListener(_changed);
    _account(_client.auth.currentUser);
    _subscription = _client.auth.onAuthStateChange.listen((event) {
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
    if (user == null) { _justAuthenticated = null; return; }
    try {
      final enabled = await _storage.read(key: _preferenceKey) == 'true';
      final manuallyLocked = await _storage.read(key: '$_preferenceKey.manual') == 'true';
      if (!mounted || ticket != _controller.generation) return;

      _controller.loaded(ticket, enabled);
      if (manuallyLocked) _controller.lock();
      if (_justAuthenticated == user.id) await _authenticated();
      await _checkBiometrics();
    } catch (_) {
      // A missing biometric device must not prevent password unlock.
      if (mounted) _controller.loaded(ticket, true);
    }
  }

  // Called only after the sign-in form has completed server authentication.
  // Restoring a saved session never calls this and still requires local unlock.
  Future<void> _authenticated() async {
    final id = _client.auth.currentUser?.id;
    if (id == null) return;
    _justAuthenticated = id;
    if (_controller.userId != id || !_controller.ready) return;
    if (!await _foregroundAfterDialog()) return;
    final ticket = _controller.generation;
    try {
      await _storage.delete(key: 'qynx.lock.v1.$id.manual');
      if (!mounted || ticket != _controller.generation || _client.auth.currentUser?.id != id) return;
      _justAuthenticated = null;
      _controller.unlock(ticket);
    } catch (_) {
      if (mounted) setState(() => _error = 'Sign-in succeeded. Unlock to continue.');
    }
  }

  Future<void> _checkBiometrics() async {
    if (kIsWeb) { return; }
    try {
      final supported = await _local.isDeviceSupported();
      final enrolled = defaultTargetPlatform == TargetPlatform.windows
          ? const <BiometricType>[] : await _local.getAvailableBiometrics();
      if (mounted) { setState(() {
        _localAvailable = defaultTargetPlatform == TargetPlatform.windows ? supported : enrolled.isNotEmpty;
        _biometricNotice = _localAvailable ? null : 'Set up fingerprint or device authentication in your device Settings, then retry.';
      }); }
    } catch (_) {
      if (mounted) setState(() => _biometricNotice = 'Device authentication could not be checked. You can retry or use your QYNX password.');
    }
  }

  @override void didChangeAppLifecycleState(AppLifecycleState state) {
    // Selection toolbars, clipboard and biometric dialogs can cause inactive.
    // Do not erase input or relock merely because one of these overlays opens.
    if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      if (kIsWeb && !web_lock.pageHidden()) return;
      if (!_busy) { _password.clear(); }
      _controller.background();
    }
  }

  Future<bool> _foregroundAfterDialog() async {
    for (var attempt = 0; attempt < 20; attempt++) {
      if (!mounted) return false;
      final state = WidgetsBinding.instance.lifecycleState;
      if (state == AppLifecycleState.resumed) return true;
      if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused || state == AppLifecycleState.detached) return false;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return false;
  }

  Future<bool> _verifyPassword(String password, String id, String email) async {
    final primary = _client.auth.currentSession;
    if (primary == null || primary.user.id != id) return false;
    final ok = await verifyLockPassword(
      supabaseUrl: Uri.parse(CloudConfig.supabaseUrl),
      publishableKey: CloudConfig.publishableKey,
      userId: id, email: email, password: password,
      primaryAccessToken: primary.accessToken,
    );
    // Reject account/session replacement while the network check was running.
    return ok && _client.auth.currentSession?.accessToken == primary.accessToken;
  }

  Future<bool> _authenticate({required bool local, String? passwordOverride}) async {
    if (_busy || !_controller.ready) return false;
    final ticket = _controller.generation;
    final id = _controller.userId;
    final email = _email;
    final password = passwordOverride ?? _password.text;
    _password.clear();
    setState(() { _busy = true; _error = null; });
    bool ok = false;
    try {
      if (local) {
        ok = await _local.authenticate(localizedReason: 'Unlock QYNX on this device',
          biometricOnly: !(!kIsWeb && defaultTargetPlatform == TargetPlatform.windows), persistAcrossBackgrounding: false);
      } else if (id != null && email != null && password.isNotEmpty) {
        ok = await _verifyPassword(password, id, email);
      }
      if (!mounted || ticket != _controller.generation) return false;
      if (ok && await _foregroundAfterDialog()) {
        await _storage.delete(key: 'qynx.lock.v1.$id.manual');
        if (!mounted || ticket != _controller.generation ||
            WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) { return false; }
        _controller.unlock(ticket);
        return true;
      }
      setState(() => _error = 'App remains locked. Try again or use your QYNX password.');
    } on LocalAuthException catch (_) {
      if (mounted) setState(() => _error = 'Device authentication is unavailable or was cancelled. Check enrolled fingerprints in Settings, or unlock with your password.');
    } catch (_) {
      if (mounted) setState(() => _error = 'Unable to unlock. Check your password and connection, or try device authentication.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    return false;
  }

  Future<void> _lock() async {
    // Persist manual locks as well: restarting the app must not bypass them.
    _controller.lock();
    try {
      await _storage.write(key: '$_preferenceKey.manual', value: 'true');
    } catch (_) {
      if (mounted) setState(() => _error = 'Unable to save the lock. Keep QYNX open or sign out to protect this session.');
    }
  }

  Future<void> _settings() async {
    final context = _rootNavigator.currentState?.overlay?.context;
    if (context == null || _busy) return;
    await _checkBiometrics();
    if (!context.mounted) return;
    await showDialog<void>(context: context, builder: (dialog) => StatefulBuilder(
      builder: (dialog, update) => AlertDialog(
        title: const Text('App lock & biometrics'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(kIsWeb ? 'This browser uses your QYNX password for the local lock. Native fingerprint authentication is available in the Android app.' : 'Use your enrolled fingerprint or Windows Hello. Your QYNX password remains available.'),
          if (_biometricNotice != null) Text(_biometricNotice!),
          if (!kIsWeb) TextButton(onPressed: () async {
            final ok = await _authenticate(local: true);
            if (dialog.mounted) update(() {});
            if (!ok && dialog.mounted) ScaffoldMessenger.of(dialog).showSnackBar(SnackBar(content: Text(_error ?? 'Device authentication is unavailable.')));
          }, child: const Text('Test device authentication')),
          SwitchListTile(value: _controller.enabled, title: const Text('Lock when minimized or in background'),
            onChanged: (value) async {
              if (value && !kIsWeb && _localAvailable) {
                if (!await _authenticate(local: true)) { if (dialog.mounted) update(() {}); return; }
              }
              await _setEnabled(value);
              if (dialog.mounted) update(() {});
            }),
          if (_error != null) Text(_error!),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Done'))],
      )));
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
    if (!kIsWeb) unawaited(_local.stopAuthentication().catchError((Object _) => false));
    _controller.removeListener(_changed);
    _controller.dispose();
    _password.dispose();
    super.dispose();
  }

  @override Widget build(BuildContext context) {
    final locked = _controller.locked;
    return AppLockScope(controller: _controller, settings: _settings, lock: _lock, authenticated: _authenticated,
      child: Stack(fit: StackFit.expand, children: [
        AppLockContent(locked: locked, child: widget.child),
        if (locked) HeroControllerScope.none(child: Navigator(key: _lockNavigator, pages: [MaterialPage(key: const ValueKey('qynx-lock-screen'), child: PopScope(canPop: false, child: Scaffold(body: SafeArea(child: Center(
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
                  if (!kIsWeb) FilledButton.icon(onPressed: _busy ? null : () => _authenticate(local: true),
                    icon: Icon((!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) ? Icons.security : Icons.fingerprint),
                    label: Text((!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) ? 'Unlock with Windows Hello' : 'Unlock with biometrics')),
                  if (_biometricNotice != null) Text(_biometricNotice!),
                  if (!kIsWeb) TextButton(onPressed: _busy ? null : _checkBiometrics, child: const Text('Check biometrics again')),
                  const SizedBox(height: 16),
                  if (kIsWeb) web_lock.WebLockForm(email: _email ?? '', busy: _busy,
                    onUnlock: (password) async { await _authenticate(local: false, passwordOverride: password); }) else ...[
                  TextField(controller: _password, obscureText: true, enableSuggestions: false,
                    autocorrect: false, autofillHints: const [AutofillHints.password], decoration: const InputDecoration(labelText: 'QYNX account password'),
                    onSubmitted: (_) => _authenticate(local: false)),
                  const SizedBox(height: 12),
                  OutlinedButton(onPressed: _busy ? null : () => _authenticate(local: false),
                    child: Text(_busy ? 'Checking…' : 'Unlock with password')),
                  ],
                  if (_error != null) Padding(padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(_error!, semanticsLabel: _error, style: TextStyle(color: Theme.of(context).colorScheme.error))),
                  TextButton(onPressed: _busy ? null : () async {
                    setState(() { _busy = true; _error = null; });
                    _password.clear();
                    try {
                      await _client.auth.signOut(scope: SignOutScope.local);
                    } catch (_) {
                      if (mounted) setState(() => _error = 'Unable to sign out. Please try again.');
                    } finally {
                      if (mounted) setState(() => _busy = false);
                    }
                  }, child: const Text('Sign out / recover password')),
                ],
              ]))))))))], onDidRemovePage: (_) {})),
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

