import 'package:qynx_qbank/src/presentation/widgets/auth_workspace.dart';
import 'package:qynx_qbank/src/security/account_entry.dart';
import 'package:qynx_qbank/src/presentation/username_gate.dart';
import 'package:qynx_qbank/src/presentation/app_lock_gate.dart';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:qynx_qbank/src/presentation/owner_signup_notices.dart';
import 'package:qynx_qbank/src/presentation/key_password_recovery_page.dart';
import 'package:qynx_qbank/src/presentation/enrollment_gate.dart';
import 'package:qynx_qbank/src/presentation/offline_library_page.dart';
import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'dart:async';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/presentation/access_session_guard.dart';
import 'package:qynx_qbank/src/presentation/profile_page.dart';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:qynx_qbank/src/data/cloud_config.dart';
import 'package:qynx_qbank/src/data/secure_session_storage.dart';
import 'package:qynx_qbank/src/presentation/qynx_appearance.dart';
import 'package:qynx_qbank/src/presentation/qynx_design.dart';
import 'package:qynx_qbank/src/presentation/qynx_home.dart';
import 'package:qynx_qbank/src/presentation/theme.dart';
import 'package:qynx_qbank/src/presentation/widgets/account_navigation.dart';

final _qynxNavigatorKey = GlobalKey<NavigatorState>();
bool _accessNotice=false;
String _accessReason='access_required';
Future<void>? _accessLogout;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if(!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) MediaKit.ensureInitialized();
  final configured = CloudConfig.supabaseUrl.startsWith('https://') &&
      !CloudConfig.supabaseUrl.contains('example.supabase.co') &&
      CloudConfig.publishableKey.startsWith('sb_publishable_') &&
      !CloudConfig.publishableKey.contains('REPLACE_WITH_YOUR_OWN');
  if (configured) {
    await Supabase.initialize(
      url: CloudConfig.supabaseUrl,
      publishableKey: CloudConfig.publishableKey,
      authOptions: FlutterAuthClientOptions(localStorage: QynxSessionStorage(
        projectRef:Uri.parse(CloudConfig.supabaseUrl).host.split('.').first)),
    );
  }
  _accessNotice=await SharedPreferencesAsync().getBool('qynx.accessRequiredNotice')??false;
  _accessReason=await SharedPreferencesAsync().getString('qynx.accessReason')??'access_required';
  final appearance = QynxAppearance(SharedPreferencesAsync());
  await appearance.load();
  runApp(QynxApp(configured: configured, appearance: appearance));
}

class QynxApp extends StatelessWidget {
  const QynxApp({super.key, required this.configured,
    required this.appearance});
  final bool configured;
  final QynxAppearance appearance;

  @override
  Widget build(BuildContext context) => QynxAppearanceScope(
    appearance: appearance,
    child: AnimatedBuilder(
    animation: appearance,
    builder: (context, _) => MaterialApp(
    title: 'MedFlux',
    navigatorKey: _qynxNavigatorKey,
    debugShowCheckedModeBanner: false,
    theme: buildNeoTheme(Brightness.light, appearance.dayPalette),
    darkTheme: buildNeoTheme(Brightness.dark, appearance.nightPalette),
    themeMode: appearance.mode,
    builder: (context, child) => configured ? AppLockGate(navigatorKey: _qynxNavigatorKey, child: child!) : child!,
    home: configured
      ? const _AccountGate()
      : const Scaffold(body: Center(child: Text(
          'MedFlux development configuration is required before sign-in.'))),
    ),
    ),
  );
}

class _AccountGate extends StatefulWidget {
  const _AccountGate({this.forceLogin=false});
  final bool forceLogin;
  @override
  State<_AccountGate> createState() => _AccountGateState();
}

class _AccountGateState extends State<_AccountGate> {
  StreamSubscription<AuthState>? _subscription;
  Session? _session;
  late bool _forcedLogin=widget.forceLogin;
  late final Future<void>? _logoutTask=widget.forceLogin?_accessLogout:null;
  late final QynxApi _guardApi=QynxApi(Supabase.instance.client);

  @override
  void initState() {
    super.initState();
    final auth = Supabase.instance.client.auth;
    _session = _forcedLogin?null:auth.currentSession;
    _subscription = auth.onAuthStateChange.listen((state) {
      if(state.event==AuthChangeEvent.signedIn) {
        _forcedLogin=false;_accessNotice=false;
        unawaited(SharedPreferencesAsync().remove('qynx.accessRequiredNotice'));
      }
      if(_forcedLogin) return;
      if(mounted && ((_session!=null && _session?.user.id!=state.session?.user.id) || state.event==AuthChangeEvent.passwordRecovery)) {
        replacePrivateAccountRoutes(context,const _AccountGate());
      }
      if (mounted) setState(() => _session = state.session);
    }, onError: (Object _, StackTrace __) {
      // A transient refresh/network error is not a sign-out event.
      // The API continues to verify every live server session.
      if (mounted && !_forcedLogin) setState(() => _session = auth.currentSession);
    });
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _guardApi.close();
    super.dispose();
  }

  Future<void> _leaveAccount(String reason) async {
    _accessNotice=true;_accessReason=reason;
    _accessLogout=Supabase.instance.client.auth.signOut(scope:SignOutScope.local);
    if(mounted) replacePrivateAccountRoutes(context,const _AccountGate(forceLogin:true));
    unawaited(SharedPreferencesAsync().setBool('qynx.accessRequiredNotice',true));
    unawaited(SharedPreferencesAsync().setString('qynx.accessReason',reason));
    await _accessLogout;
  }

  @override
  Widget build(BuildContext context) => _session == null
      ? _forcedLogin&&_logoutTask!=null ? FutureBuilder<void>(future:_logoutTask,builder:(context,snapshot)=>snapshot.connectionState==ConnectionState.done
          ? const QynxLoginPage() : const Scaffold(body:Center(child:Column(mainAxisSize:MainAxisSize.min,children:[
            Text('Subscription required · Approval needed'),SizedBox(height:16),CircularProgressIndicator(),
          ])))) : const QynxLoginPage()
      : EnrollmentGate(key:ValueKey('enrollment-${_session!.user.id}'),api:_guardApi,email:'${_session!.user.appMetadata['qynx_username'] ?? 'Your MedFlux account'}',onSignOut:()=>_leaveAccount('session_closed'),
        offlineLibraryAccountId:_session!.user.id,
        child:AccessSessionGuard(key:ValueKey('guard-${_session!.user.id}'),api:_guardApi,
          onExpired:()=>_leaveAccount('access_required'),onEnded:_leaveAccount,
          offlineLibraryAccountId:_session!.user.id,
          child:UsernameGate(key:ValueKey('username-${_session!.user.id}'),
            api:_guardApi, onSignOut:()=>_leaveAccount('session_closed'),
            child:ProfileGate(key:ValueKey('profile-${_session!.user.id}'),api:_guardApi,
              child:OwnerSignupNotices(api:_guardApi,userId:_session!.user.id,
                child:QynxHome(key:ValueKey(_session!.user.id)))))));
}

class QynxLoginPage extends StatefulWidget {
  const QynxLoginPage({super.key});
  @override
  State<QynxLoginPage> createState() => _QynxLoginPageState();
}

class _QynxLoginPageState extends State<QynxLoginPage> {
  final _form = GlobalKey<FormState>();
  final _identifier = TextEditingController();
  final _password = TextEditingController();
  bool _creating = false;
  bool _legacyEmail = false;
  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    _identifier.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate() || _busy) return;
    setState(() { _busy = true; _message = null; });
    final localLock = AppLockScope.maybeOf(context);
    try {
      final client = Supabase.instance.client;
      final identifier = _identifier.text.trim();
      if (_legacyEmail) {
        await enterQynxAccount(client.auth, email: identifier, password: _password.text, creating: false);
      } else {
        final api = QynxApi(client);
        try {
          await api.enterUsername(identifier, _password.text, creating: _creating);
        } finally {
          api.close();
        }
      }
      TextInput.finishAutofillContext(shouldSave: true);
      await localLock?.authenticated();
    } on AuthException catch (error) {
      if (mounted) setState(() => _message = accountEntryError(error));
    } on QynxApiException catch (error) {
      if (mounted) setState(() => _message = error.message);
    } catch (_) {
      if (mounted) setState(() => _message = 'Unable to connect. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: QynxAuthWorkspace(child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if(_accessNotice) Padding(padding:const EdgeInsets.only(bottom:18),child:QynxPanel(child:Column(children:[
            Icon(Icons.lock_clock_outlined,color:Theme.of(context).colorScheme.primary,size:34),
            const SizedBox(height:10),Text(_accessReason=='session_closed'?'Session signed out':_accessReason=='trial_expired'?'Free trial expired':'Subscription required',style:const TextStyle(fontWeight:FontWeight.w800,fontSize:20)),
            Text(_accessReason=='session_closed'?'This device was signed out. Sign in again to continue. Your study progress is saved.':'Subscription required · Approval needed. Contact the MedFlux owner to activate your access. Your study progress is saved.',textAlign:TextAlign.center),
          ]))),
              QynxPanel(child: AutofillGroup(child: Form(key: _form,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(_creating ? 'Create your account' : 'Welcome back',
                      style: Theme.of(context).textTheme.headlineSmall),
                    const SizedBox(height: 5),
                    Text(_creating
                      ? 'Register, save your recovery key, then request a trial code from the owner.'
                      : 'Continue your question practice.',
                      style: const TextStyle(color: Color(0xFF5E7685))),
                    const SizedBox(height: 23),
                    TextFormField(
                      controller: _identifier,
                      keyboardType: _legacyEmail ? TextInputType.emailAddress : TextInputType.text,
                      autofillHints: [AutofillHints.username, if (_legacyEmail) AutofillHints.email],
                      autocorrect: false, enableSuggestions: false,
                      decoration: InputDecoration(
                        labelText: _legacyEmail ? 'Previous account email' : 'Username',
                        prefixIcon: Icon(_legacyEmail ? Icons.mail_outline : Icons.person_outline)),
                      validator: _legacyEmail
                        ? (v) => v?.contains('@') == true ? null : 'Enter the previous account email.'
                        : validateQynxUsername,
                    ),
                    const SizedBox(height: 13),
                    TextFormField(
                      controller: _password,
                      obscureText: true,
                      autofillHints: [_creating
                        ? AutofillHints.newPassword : AutofillHints.password],
                      decoration: const InputDecoration(
                        labelText: 'Password',
                        prefixIcon: Icon(Icons.lock_outline_rounded)),
                      validator: (v) => v == null || v.isEmpty
                        ? 'Enter your password.' : _creating && v.length<12
                        ? 'Use at least 12 characters.' : _creating && utf8.encode(v).length>72
                        ? 'This password is too long. Use a shorter one.' : null,
                    ),
                    if (_message != null) ...[
                      const SizedBox(height: 15),
                      Text(_message!, style: const TextStyle(color: qynxBlue)),
                    ],
                    const SizedBox(height: 23),
                    FilledButton(
                      onPressed: _busy ? null : _submit,
                      child: Text(_busy ? 'Please wait…'
                        : _creating ? 'Create account' : 'Sign in'),
                    ),
                    if(!_creating) TextButton(onPressed:_busy?null:()async{final api=QynxApi(Supabase.instance.client);try{if(mounted)await Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>KeyPasswordRecoveryPage(initialEmail:_legacyEmail?_identifier.text.trim():'',initialUsername:_legacyEmail?'':_identifier.text.trim(),api:api)));}finally{api.close();}},child:const Text('Forgot password?')),
                    if (!_creating) TextButton(
                      onPressed: _busy ? null : () => setState(() {
                        _legacyEmail = !_legacyEmail;
                        _identifier.clear();
                        _message = null;
                      }),
                      child: Text(_legacyEmail ? 'Use username' : 'Switch an existing email account'),
                    ),
                    TextButton(
                      onPressed: _busy ? null : () => setState(() {
                        _creating = !_creating; _legacyEmail = false; _message = null;
                      }),
                      child: Text(_creating
                        ? 'Already have an account? Sign in'
                        : 'New to MedFlux? Create an account'),
                    ),
                  ]),
              ))),
      const SizedBox(height: 16),
      OutlinedButton.icon(onPressed: () => openOfflineStudyLibrary(context),
        icon: const Icon(Icons.auto_stories_outlined), label: const Text('Open offline study library')),
      const SizedBox(height: 8),
      Text('Questions load only when you study.', textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodySmall),
    ])),
  );
}

