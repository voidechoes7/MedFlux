import 'package:qynx_qbank/src/presentation/owner_passkey_verification.dart';
import 'dart:convert';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/security/web_passkey_stub.dart' if (dart.library.js_interop) 'package:qynx_qbank/src/security/web_passkey_web.dart' as web_passkey;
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
  bool _webPasskeySupported = false;
  bool _webPasskeyReady = false;
  bool _webPasskeyRegistered = false;
  String? _webCredentialId;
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
    _biometricNotice = null;
    _webPasskeySupported = false;
    _webPasskeyReady = false;
    _webPasskeyRegistered = false;
    _webCredentialId = null;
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
    if (kIsWeb) {
      if (!web_passkey.supported()) {
        if (mounted) setState(() => _biometricNotice = 'Passkeys unavailable. Open this site directly in Safari over HTTPS.');
        return;
      }
      final ticket = _controller.generation;
      final api = QynxApi(_client);
      try {
        final status = await api.ownerPasskeyStatus();
        final ids = (status['credentialIds'] as List? ?? const []).whereType<String>().toList();
        final preferences = await _storage.read(key: '$_preferenceKey.passkey');
        if (!mounted || ticket != _controller.generation) return;
        setState(() {
          _biometricNotice = null;
          _webPasskeySupported = true;
          _webPasskeyRegistered = ids.isNotEmpty;
          _webCredentialId = preferences == 'true' && ids.isNotEmpty ? ids.first : null;
          _webPasskeyReady = _webCredentialId != null;
        });
      } catch (_) {
        if (mounted && ticket == _controller.generation) {
          setState(() => _biometricNotice = 'Passkeys require a verified owner session. Open Users, verify your authenticator, then retry here. Check your connection if already verified.');
        }
      } finally { api.close(); }
      return;
    }
    try {
      final supported = await _local.isDeviceSupported();
      final enrolled = defaultTargetPlatform == TargetPlatform.windows
          ? const <BiometricType>[] : await _local.getAvailableBiometrics();
      if (mounted) { setState(() {
        _localAvailable = defaultTargetPlatform == TargetPlatform.windows ? supported : enrolled.isNotEmpty;
        _biometricNotice = _localAvailable ? null : 'Set up fingerprint or device authentication in your device Settings, then retry.';
      }); }
    } catch (_) {
      if (mounted) setState(() => _biometricNotice = 'Device authentication could not be checked. You can retry or use your MedFlux password.');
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
        if (kIsWeb && _webPasskeyReady) {
          final primary = _client.auth.currentSession;
          final api = QynxApi(_client);
          try {
            final options = await api.ownerPasskey('authenticate/options', {});
            if (!mounted || ticket != _controller.generation) return false;
            final assertion = await web_passkey.authenticate(jsonEncode(options['options']));
            final verified = await api.ownerPasskey('authenticate/verify', {
              'challengeId': options['challengeId'], 'response': jsonDecode(assertion)});
            ok = verified['ok'] == true && primary?.user.id == id &&
              _client.auth.currentSession?.user.id == id;
          } finally { api.close(); }
        } else if (!kIsWeb) {
          ok = await _local.authenticate(localizedReason: 'Unlock MedFlux on this device',
            biometricOnly: defaultTargetPlatform != TargetPlatform.windows, persistAcrossBackgrounding: false);
        }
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
      setState(() => _error = 'App remains locked. Try again or use your MedFlux password.');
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
      if (mounted) setState(() => _error = 'Unable to save the lock. Keep MedFlux open or sign out to protect this session.');
    }
  }

  Future<void> _enrollPasskey() async {
    if (_busy || !_webPasskeySupported || _controller.locked) return;
    final ticket = _controller.generation;
    final api = QynxApi(_client);
    setState(() { _busy = true; _error = null; });
    try {
      final userId = _controller.userId;
      bool currentAccount() => mounted && ticket == _controller.generation &&
          !_controller.locked && userId != null && _client.auth.currentUser?.id == userId;
      Map<String, dynamic> options;
      try {
        options = await api.ownerPasskey('register/options', {});
      } on QynxApiException catch (error) {
        if (error.code != 'MFA_REVERIFY_REQUIRED') rethrow;
        final dialogContext = _rootNavigator.currentState?.overlay?.context;
        if (!currentAccount() || dialogContext == null || !dialogContext.mounted) return;
        final verified = await showDialog<bool>(context: dialogContext,
          barrierDismissible: false,
          builder: (_) => OwnerPasskeyVerification(
            loadFactors: () async => (await _client.auth.mfa.listFactors()).totp,
            verify: (factorId, code) async {
              if (!currentAccount()) throw StateError('Account changed');
              await _client.auth.mfa.challengeAndVerify(factorId: factorId, code: code);
            },
            isCurrentAccount: currentAccount,
          ));
        if (verified != true || !currentAccount()) return;
        // Obtain a fresh, session-bound challenge after real server MFA.
        options = await api.ownerPasskey('register/options', {});
      }
      if (!currentAccount()) return;
      final attestation = await web_passkey.create(jsonEncode(options['options']));
      if (!currentAccount()) return;
      final verified = await api.ownerPasskey('register/verify', {
        'challengeId': options['challengeId'], 'response': jsonDecode(attestation)});
      if (verified['ok'] != true || !currentAccount()) return;
      await _storage.write(key: '$_preferenceKey.passkey', value: 'true');
      await _checkBiometrics();
      if (!currentAccount()) return;
      await _storage.write(key: _preferenceKey, value: 'true');
      if (!currentAccount()) return;
      _controller.configure(true);
      setState(() => _error = 'Passkey saved. Background lock enabled. Tap Test passkey to check this device.');
    } on QynxApiException catch (error) {
      if (mounted) { setState(() => _error = error.code == 'MFA_REVERIFY_REQUIRED'
        ? 'Owner verification expired. Tap Set up passkey / Face ID and verify the current authenticator code again.'
        : error.message); }
    } catch (_) {
      if (mounted) setState(() => _error = 'Passkey was not saved. Retry in Safari with Passwords/iCloud Keychain enabled, or keep using your password.');
    } finally { api.close(); if (mounted) setState(() => _busy = false); }
  }

  Future<void> _settings() async {
    final context = _rootNavigator.currentState?.overlay?.context;
    if (context == null || _busy) return;
    await _checkBiometrics();
    if (!context.mounted) return;
    await showDialog<void>(context: context, builder: (dialog) => StatefulBuilder(
      builder: (dialog, update) => AlertDialog(
        title: const Text('App lock & biometrics'),
        scrollable: true,
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(kIsWeb ? 'The owner can use a passkey to unlock this saved session with Face ID, Touch ID or the device passcode. Your MedFlux password remains available. Account sign-in and owner MFA are still required if the session expires.' : 'Use your enrolled fingerprint or Windows Hello. Your MedFlux password remains available.'),
          if (_biometricNotice != null) Text(_biometricNotice!),
          if (kIsWeb && _biometricNotice != null)
            TextButton(onPressed: () async {
              await _checkBiometrics();
              if (dialog.mounted) update(() {});
            }, child: const Text('Check again')),
          if (kIsWeb && _webPasskeySupported) ...[
            Text('Passkeys for ${Uri.base.host} only. Setup enables background lock.'),
            if (_busy) const LinearProgressIndicator(),
            if (_webPasskeyRegistered && !_webPasskeyReady) TextButton.icon(onPressed: _busy ? null : () async {
              // Only a preference is enabled here. Unlock still requires a real
              // server-verified assertion with this account's registered key.
              await _storage.write(key: '$_preferenceKey.passkey', value: 'true');
              await _checkBiometrics();
              final ok = await _authenticate(local: true);
              if (ok) {
                await _setEnabled(true);
              } else {
                await _storage.write(key: '$_preferenceKey.passkey', value: 'false');
                await _checkBiometrics();
              }
              if (dialog.mounted) update(() {});
            }, icon: const Icon(Icons.key), label: const Text('Use existing passkey on this browser')),

            TextButton.icon(onPressed: _busy ? null : () async {
              final task = _enrollPasskey();
              update(() {});
              await task; if (dialog.mounted) update(() {});
            }, icon: const Icon(Icons.key), label: Text(_webPasskeyReady ? 'Add another passkey' : 'Set up passkey / Face ID')),
            if (_webPasskeyReady) TextButton(onPressed: _busy ? null : () async {
              final ok = await _authenticate(local: true);
              if (dialog.mounted) update(() {});
              if (ok && dialog.mounted) ScaffoldMessenger.of(dialog).showSnackBar(const SnackBar(content: Text('Passkey verified.')));
            }, child: const Text('Test passkey')),
            if (_webPasskeyReady) TextButton(onPressed: _busy ? null : () async {
              await _storage.write(key: '$_preferenceKey.passkey', value: 'false');
              if (mounted) setState(() { _webPasskeyReady = false; _webCredentialId = null; });
              if (dialog.mounted) update(() {});
            }, child: const Text('Disable passkey on this browser')),
          ],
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
                Text('MedFlux is locked', textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 10),
                const Text('Your study session stays saved. Unlock to continue.', textAlign: TextAlign.center),
                const SizedBox(height: 24),
                if (!_controller.ready) const Center(child: CircularProgressIndicator()) else ...[
                  if (kIsWeb && _webPasskeyReady) FilledButton.icon(onPressed: _busy ? null : () => _authenticate(local: true),
                    icon: const Icon(Icons.face), label: const Text('Unlock with passkey / Face ID')),
                  if (!kIsWeb) FilledButton.icon(onPressed: _busy ? null : () => _authenticate(local: true),
                    icon: Icon((!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) ? Icons.security : Icons.fingerprint),
                    label: Text((!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) ? 'Unlock with Windows Hello' : 'Unlock with biometrics')),
                  if (_biometricNotice != null) Text(_biometricNotice!),
                  if (!kIsWeb || !_webPasskeyReady) TextButton(onPressed: _busy ? null : _checkBiometrics, child: const Text('Check biometrics again')),
                  const SizedBox(height: 16),
                  if (kIsWeb) web_lock.WebLockForm(email: _email ?? '', busy: _busy,
                    onUnlock: (password) async { await _authenticate(local: false, passwordOverride: password); }) else ...[
                  TextField(controller: _password, obscureText: true, enableSuggestions: false,
                    autocorrect: false, autofillHints: const [AutofillHints.password], decoration: const InputDecoration(labelText: 'MedFlux account password'),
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


