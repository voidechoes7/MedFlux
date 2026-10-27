import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:qynx_qbank/src/data/cloud_config.dart';
import 'package:qynx_qbank/src/security/app_lock_controller.dart';
import 'package:qynx_qbank/src/security/device_auth_notice.dart';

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
  SupabaseClient get _client => widget.client ?? Supabase.instance.client;
  late final _storage = widget.storage ?? const FlutterSecureStorage();
  late final _local = widget.authentication ?? LocalAuthentication();
  final _password = TextEditingController();
  StreamSubscription<AuthState>? _subscription;
  bool _busy = false;
  bool _localAvailable = false;
  bool _deviceAvailable = false;
  bool _settingsOpen = false;
  DialogRoute<void>? _settingsRoute;
  int _manualLockRevision = 0;
  final _dialogRevision = ValueNotifier<int>(0);
  String? _deviceSuccess;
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

  void _update(VoidCallback change) {
    if (!mounted) return;
    setState(change);
    _dialogRevision.value++;
  }
  void _changed() { _update(() {}); }
  Future<void> _account(User? user) async {
    final previousSettings = _settingsRoute;
    _settingsRoute = null;
    _settingsOpen = false;
    if (previousSettings != null && previousSettings.isActive) {
      _rootNavigator.currentState?.removeRoute(previousSettings);
    }
    _email = user?.email;
    _localAvailable = false;
    _deviceAvailable = false;
    _biometricNotice = null;
    _deviceSuccess = null;
    if (_busy && !kIsWeb) unawaited(_local.stopAuthentication().catchError((Object _) => false));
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
    final ticket = _controller.generation;
    try {
      final supported = await _local.isDeviceSupported();
      final enrolled = defaultTargetPlatform == TargetPlatform.windows
          ? const <BiometricType>[] : await _local.getAvailableBiometrics();
      if (mounted && ticket == _controller.generation) { _update(() {
        _deviceAvailable = supported;
        _localAvailable = defaultTargetPlatform == TargetPlatform.windows ? supported : enrolled.isNotEmpty;
        _biometricNotice = _localAvailable ? null : supported
          ? 'No enrolled biometrics are currently available. You can use your device screen lock or your QYNX password.'
          : 'Set up a fingerprint or screen lock in your device Settings, then retry. Your QYNX password remains available.';
      }); }
    } on LocalAuthException catch (error) {
      if (ticket == _controller.generation) _update(() => _biometricNotice = deviceAuthNotice(error.code));
    } catch (_) {
      if (ticket == _controller.generation) _update(() => _biometricNotice = 'Device authentication could not be checked. You can retry or use your QYNX password.');
    }
  }

  @override void didChangeAppLifecycleState(AppLifecycleState state) {
    // Selection toolbars, clipboard and biometric dialogs can cause inactive.
    // Do not erase input or relock merely because one of these overlays opens.
    if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      if (!_busy) { _password.clear(); }
      _controller.background();
    }
  }

  Future<bool> _foregroundAfterDialog({bool waitForResume = false}) async {
    for (var attempt = 0; attempt < 60; attempt++) {
      if (!mounted) return false;
      final state = WidgetsBinding.instance.lifecycleState;
      if (state == AppLifecycleState.resumed) return true;
      if (!waitForResume && (state == AppLifecycleState.hidden || state == AppLifecycleState.paused || state == AppLifecycleState.detached)) return false;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return false;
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

  Future<bool> _authenticate({required bool local, bool unlock = true, bool deviceCredential = false}) async {
    if (_busy || !_controller.ready) return false;
    final ticket = _controller.generation;
    final wasLocked = _controller.locked;
    final manualRevision = _manualLockRevision;
    final id = _controller.userId;
    final email = _email;
    final password = _password.text;
    _password.clear();
    _update(() { _busy = true; _error = null; _deviceSuccess = null; });
    bool ok = false;
    try {
      if (local) {
        if (kIsWeb) return false;
        FocusManager.instance.primaryFocus?.unfocus();
        // Let text-selection/keyboard overlays close before showing native UI.
        await WidgetsBinding.instance.endOfFrame;
        if (!await _foregroundAfterDialog() || ticket != _controller.generation) return false;
        ok = await _local.authenticate(localizedReason: 'Unlock QYNX on this device',
          biometricOnly: !deviceCredential && defaultTargetPlatform != TargetPlatform.windows,
          persistAcrossBackgrounding: true);
      } else if (id != null && email != null && password.isNotEmpty) {
        ok = await _verifyPassword(password, id, email);
      }
      if (!mounted || ticket != _controller.generation) return false;
      if (ok && await _foregroundAfterDialog(waitForResume: local)) {
        if (!mounted || ticket != _controller.generation) return false;
        if (!unlock) {
          // A native prompt may background the activity on some Android phones.
          // Restore only a previously unlocked session, after verified auth.
          if (!wasLocked && manualRevision == _manualLockRevision) _controller.unlock(ticket);
          _update(() => _deviceSuccess = deviceCredential || defaultTargetPlatform == TargetPlatform.windows
              ? 'Device authentication verified.' : 'Biometrics verified.');
          return true;
        }
        await _storage.delete(key: 'qynx.lock.v1.$id.manual');
        if (!mounted || ticket != _controller.generation ||
            WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) { return false; }
        _controller.unlock(ticket);
        return true;
      }
      _update(() => _error = ok ? 'Return to QYNX and try again. Authentication did not unlock a background session.' : 'Authentication was not completed. Try again or use your QYNX password.');
    } on LocalAuthException catch (error) {
      if (ticket == _controller.generation) _update(() => _error = deviceAuthNotice(error.code));
    } catch (_) {
      if (ticket == _controller.generation) _update(() => _error = 'Unable to authenticate. Check your password and connection, or retry device authentication.');
    } finally {
      _update(() => _busy = false);
    }
    return false;
  }

  Future<void> _lock() async {
    // Persist manual locks as well: restarting the app must not bypass them.
    _manualLockRevision++;
    _controller.lock();
    try {
      await _storage.write(key: '$_preferenceKey.manual', value: 'true');
    } catch (_) {
      if (mounted) setState(() => _error = 'Unable to save the lock. Keep QYNX open or sign out to protect this session.');
    }
  }

  Future<void> _openDeviceSettings() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android || _busy) return;
    try {
      await const MethodChannel('qynx/device_settings').invokeMethod<void>('open');
    } catch (_) {
      _update(() => _error = 'Open your phone Settings → Security to manage fingerprints and screen lock.');
    }
  }

  Future<void> _settings() async {
    final context = _rootNavigator.currentState?.overlay?.context;
    if (context == null || _busy || _settingsOpen) return;
    _settingsOpen = true;
    final ticket = _controller.generation;
    _update(() { _error = null; _deviceSuccess = null; });
    try {
      await _checkBiometrics();
      if (!context.mounted || ticket != _controller.generation) return;
      final route = DialogRoute<void>(context: context, barrierDismissible: false,
        builder: (dialog) => ValueListenableBuilder<int>(valueListenable: _dialogRevision,
          builder: (dialog, _, child) => AlertDialog(
            title: const Text('App lock & biometrics'),
            content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(kIsWeb ? 'This browser uses your QYNX password for the local lock.'
                : defaultTargetPlatform == TargetPlatform.windows
                  ? 'Use Windows Hello when configured. Your QYNX password remains available.'
                  : 'Use a fingerprint enrolled for apps. Device PIN or screen lock is an alternative; your QYNX password remains available.'),
              if (_biometricNotice != null) Text(_biometricNotice!),
              if (!kIsWeb) TextButton(onPressed: _busy ? null : () => _authenticate(local: true, unlock: false),
                child: Text(_busy ? 'Checking device…' : 'Test device authentication')),
              if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
                TextButton(onPressed: _busy ? null : () => _authenticate(local: true, unlock: false, deviceCredential: true),
                  child: const Text('Test fingerprint or device PIN')),
              if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
                TextButton(onPressed: _busy ? null : _openDeviceSettings,
                  child: const Text('Open fingerprint settings')),
              if (!kIsWeb) TextButton(onPressed: _busy ? null : _checkBiometrics,
                child: const Text('Check device again')),
              SwitchListTile(value: _controller.enabled,
                title: const Text('Lock when minimized or in background'),
                onChanged: _busy ? null : (value) async {
                  if (value && !kIsWeb && (_localAvailable || _deviceAvailable)) {
                    if (!await _authenticate(local: true, unlock: false, deviceCredential: !_localAvailable)) return;
                  }
                  await _setEnabled(value);
                }),
              if (_deviceSuccess != null) Text(_deviceSuccess!, semanticsLabel: _deviceSuccess),
              if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(dialog).colorScheme.error)),
            ])),
            actions: [TextButton(onPressed: _busy ? null : () => Navigator.pop(dialog), child: const Text('Done'))],
          )));
      _settingsRoute = route;
      await _rootNavigator.currentState!.push(route);
    } finally {
      if (ticket == _controller.generation) { _settingsOpen = false; _settingsRoute = null; }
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
    if (!kIsWeb) unawaited(_local.stopAuthentication().catchError((Object _) => false));
    _controller.removeListener(_changed);
    _controller.dispose();
    _password.dispose();
    _dialogRevision.dispose();
    super.dispose();
  }

  @override Widget build(BuildContext context) {
    final locked = _controller.locked;
    return AppLockScope(controller: _controller, settings: _settings, lock: _lock, authenticated: _authenticated,
      child: Stack(fit: StackFit.expand, children: [
        AppLockContent(locked: locked, child: widget.child),
        if (locked) HeroControllerScope.none(child: Navigator(pages: [MaterialPage(child: PopScope(canPop: false, child: Scaffold(body: SafeArea(child: Center(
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
                  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) TextButton(
                    onPressed: _busy ? null : () => _authenticate(local: true, deviceCredential: true),
                    child: const Text('Unlock with fingerprint or device PIN')),
                  if (_biometricNotice != null) Text(_biometricNotice!),
                  if (!kIsWeb) TextButton(onPressed: _busy ? null : _checkBiometrics, child: const Text('Check biometrics again')),
                  const SizedBox(height: 16),
                  TextField(controller: _password, obscureText: true, enableSuggestions: false,
                    autocorrect: false, autofillHints: const [AutofillHints.password], decoration: const InputDecoration(labelText: 'QYNX account password'),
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

