import 'package:qynx_qbank/src/presentation/forgot_password_page.dart';
import 'package:qynx_qbank/src/presentation/email_verification_page.dart';
import 'dart:io';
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

bool _accessNotice=false;
String _accessReason='access_required';
Future<void>? _accessLogout;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if(Platform.isWindows) MediaKit.ensureInitialized();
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
    title: 'QYNX QBank',
    debugShowCheckedModeBanner: false,
    theme: buildNeoTheme(Brightness.light, appearance.dayPalette),
    darkTheme: buildNeoTheme(Brightness.dark, appearance.nightPalette),
    themeMode: appearance.mode,
    home: configured
      ? const _AccountGate()
      : const Scaffold(body: Center(child: Text(
          'QYNX development configuration is required before sign-in.'))),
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
          ? const _LoginPage() : const Scaffold(body:Center(child:Column(mainAxisSize:MainAxisSize.min,children:[
            Text('Subscription required · Approval needed'),SizedBox(height:16),CircularProgressIndicator(),
          ])))) : const _LoginPage()
      : AccessSessionGuard(key:ValueKey('guard-${_session!.user.id}'),api:_guardApi,
          onExpired:()=>_leaveAccount('access_required'),onEnded:_leaveAccount,
          child:ProfileGate(key:ValueKey('profile-${_session!.user.id}'),api:_guardApi,child:QynxHome(key:ValueKey(_session!.user.id))));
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
        final result = await auth.signUp(
          email: email, password: _password.text);
        if (mounted && result.session == null) {
          await _verifyEmail(email);
        }
      } else {
        await auth.signInWithPassword(
          email: email, password: _password.text);
      }
    } on AuthException catch (error) {
      if(error.code=='email_not_confirmed'&&mounted){await _verifyEmail(_email.text.trim());}
      else if (mounted) {
        setState(() => _message =
          'Check your email, password, and confirmation status.');
      }
    } catch (_) {
      if (mounted) setState(() => _message = 'Unable to connect. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifyEmail(String email) async {
    await Navigator.of(context).push<bool>(MaterialPageRoute(builder:(_)=>EmailVerificationPage(email:email,
      verify:(code)async{final result=await Supabase.instance.client.auth.verifyOTP(email:email,token:code,type:OtpType.email);if(result.session==null)throw const AuthException('Verification did not produce a session.');},
      resend:()async{await Supabase.instance.client.auth.resend(email:email,type:OtpType.signup);}))); 
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: QynxBackdrop(child: SafeArea(child: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(22),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
          if(_accessNotice) Padding(padding:const EdgeInsets.only(bottom:18),child:QynxPanel(child:Column(children:[
            Icon(Icons.lock_clock_outlined,color:Theme.of(context).colorScheme.primary,size:34),
            const SizedBox(height:10),Text(_accessReason=='session_closed'?'Session signed out':_accessReason=='trial_expired'?'Free trial expired':'Subscription required',style:const TextStyle(fontWeight:FontWeight.w800,fontSize:20)),
            Text(_accessReason=='session_closed'?'This device was signed out. Sign in again to continue. Your study progress is saved.':'Subscription required · Approval needed. Contact the QYNX owner to activate your access. Your study progress is saved.',textAlign:TextAlign.center),
          ]))),
              const SizedBox(height: 18),
              Center(child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: Image.asset('assets/branding/qynx_logo.jpg',
                  width: 230, height: 213, fit: BoxFit.cover))),
              const SizedBox(height: 22),
              Text('QYNX QBank', textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                  fontWeight: FontWeight.w500)),
              const SizedBox(height: 6),
              const Text('A focused space for Step 1.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFF58788C))),
              const SizedBox(height: 30),
              QynxPanel(child: Form(key: _form,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(_creating ? 'Create your account' : 'Welcome back',
                      style: Theme.of(context).textTheme.headlineSmall),
                    const SizedBox(height: 5),
                    Text(_creating
                      ? 'Your study history follows your QYNX account.'
                      : 'Continue your question practice.',
                      style: const TextStyle(color: Color(0xFF5E7685))),
                    const SizedBox(height: 23),
                    TextFormField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      decoration: const InputDecoration(
                        labelText: 'Email', prefixIcon: Icon(Icons.mail_outline)),
                      validator: (v) => v == null || !v.contains('@')
                        ? 'Enter your email address.' : null,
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
                        ? 'Use at least 12 characters.' : null,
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
                    if(!_creating) TextButton(onPressed:_busy?null:()=>Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>ForgotPasswordPage(initialEmail:_email.text.trim(),send:(email)=>Supabase.instance.client.auth.resetPasswordForEmail(email)))),child:const Text('Forgot password?')),
                    TextButton(
                      onPressed: _busy ? null : () => setState(() {
                        _creating = !_creating; _message = null;
                      }),
                      child: Text(_creating
                        ? 'Already have an account? Sign in'
                        : 'New to QYNX? Create an account'),
                    ),
                  ]),
              )),
              const SizedBox(height: 20),
              const Text('Questions load only when you study.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFF617E8E), fontSize: 12)),
            ]),
        ),
      ),
    ))),
  );
}

