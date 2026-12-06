import 'dart:async';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:qynx_qbank/src/presentation/app_lock_gate.dart';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:qynx_qbank/src/security/app_lock_controller.dart';
import 'package:qynx_qbank/src/security/account_entry.dart';

class MemoryPkceStorage extends GotrueAsyncStorage {
  final values = <String,String>{};
  @override Future<String?> getItem({required String key}) async => values[key];
  @override Future<void> setItem({required String key,required String value}) async { values[key] = value; }
  @override Future<void> removeItem({required String key}) async { values.remove(key); }
}

class TestLocalAuthentication extends LocalAuthentication {
  int prompts = 0;
  @override Future<bool> isDeviceSupported() async => true;
  @override Future<List<BiometricType>> getAvailableBiometrics() async => [BiometricType.fingerprint];
  @override Future<bool> authenticate({required String localizedReason, Iterable<dynamic> authMessages = const [], bool biometricOnly = false, bool sensitiveTransaction = true, bool persistAcrossBackgrounding = false}) async { prompts++; return true; }
  @override Future<bool> stopAuthentication() async => true;
}

void main() {
  testWidgets('settings do not lock; lock input survives inactive and can paste', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final client = SupabaseClient('https://example.invalid','public-test-key',
      authOptions: const AuthClientOptions(autoRefreshToken:false),
      httpClient: MockClient((request) async => http.Response(jsonEncode({
        'access_token':'eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiJzdHVkZW50IiwiZXhwIjo0MTAyNDQ0ODAwfQ.test-signature',
        'refresh_token':'test-refresh','token_type':'bearer','expires_in':3600,
        'user':{'id':'student','aud':'authenticated','email':'student@example.invalid','created_at':'2026-10-26T00:00:00Z'},
      }),200)));
    await client.auth.signInWithPassword(email:'student@example.invalid',password:'correct-password');
    final navigator = GlobalKey<NavigatorState>();
    final local = TestLocalAuthentication();
    late Future<void> Function() completeSignIn;
    debugPrint('lock-regression: mount');
    await tester.pumpWidget(MaterialApp(navigatorKey:navigator,
      builder:(_,child)=>AppLockGate(navigatorKey:navigator,authentication:local,client:client,child:child!),
      home:Builder(builder:(context) {
        completeSignIn = AppLockScope.maybeOf(context)!.authenticated;
        return Scaffold(body:Column(children:[
        TextButton(onPressed:AppLockScope.maybeOf(context)?.settings,child:const Text('Settings')),
        TextButton(onPressed:AppLockScope.maybeOf(context)?.lock,child:const Text('Lock now')),
      ])); })));
    await tester.pumpAndSettle();
    debugPrint('lock-regression: settings');
    await tester.tap(find.text('Settings'));await tester.pumpAndSettle();
    expect(find.text('App lock & biometrics'),findsOneWidget);
    expect(find.text('MedFlux is locked'),findsNothing);
    debugPrint('lock-regression: authenticate');
    await tester.tap(find.text('Test device authentication'));await tester.pumpAndSettle();
    expect(local.prompts,1);
    await tester.tap(find.text('Done'));await tester.pumpAndSettle();
    debugPrint('lock-regression: lock');
    await tester.tap(find.text('Lock now'));await tester.pumpAndSettle();
    expect(find.text('MedFlux is locked'),findsOneWidget);
    await tester.enterText(find.byType(TextField),'keep-this-password');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,'keep-this-password');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') return {'text':'paste-password'};
      if (call.method == 'Clipboard.hasStrings') return {'value':true};
      return null;
    });
    debugPrint('lock-regression: clipboard');
    await Clipboard.setData(const ClipboardData(text:'paste-password'));
    await tester.longPress(find.byType(TextField));await tester.pumpAndSettle();
    expect(tester.takeException(),isNull);
    debugPrint('lock-regression: paste');
    await tester.state<EditableTextState>(find.byType(EditableText)).pasteText(SelectionChangedCause.toolbar);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,contains('paste-password'));
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null);
    await tester.pumpWidget(const SizedBox.shrink());
    debugPrint('lock-regression: verified sign-in must not relock');
    await client.auth.signOut(scope: SignOutScope.local);
    await tester.pumpAndSettle();
    await client.auth.signInWithPassword(email:'student@example.invalid',password:'correct-password');
    await completeSignIn();
    await tester.pumpAndSettle();
    expect(find.text('MedFlux is locked'),findsNothing);
    expect(client.auth.currentUser?.id,'student');
    debugPrint('lock-regression: dispose');
    // This pinned SDK awaits a root-zone broadcast cancellation in dispose.
    // Do not await its completion from a widget test's fake async zone.
    // All UI assertions above have completed and the widget is unmounted.
    unawaited(client.dispose());
  }, timeout: const Timeout(Duration(seconds:90)));
  testWidgets('lock hides a nested route and retains its state after unlock', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    final locked = ValueNotifier<bool>(false);
    await tester.pumpWidget(MaterialApp(home: ValueListenableBuilder<bool>(
      valueListenable: locked, builder: (_, value, child) => AppLockContent(
        locked: value, child: child!), child: Navigator(key: navigator,
          onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => const Text('Home'))))));
    navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(
      body: TextField(decoration: InputDecoration(labelText: 'Private note')))));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Retain this note');
    locked.value = true;
    await tester.pumpAndSettle();
    expect(find.text('Private note'), findsNothing);
    expect(find.text('Retain this note'), findsNothing);
    locked.value = false;
    await tester.pumpAndSettle();
    expect(find.text('Retain this note'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    locked.dispose();
  });
  test('cold start fails closed; background locks only for enabled account', () {
    final lock = AppLockController();
    final first = lock.beginAccount('student');
    expect(lock.locked, isTrue);
    lock.loaded(first, true);
    lock.unlock(first);
    expect(lock.locked, isFalse);
    lock.background();
    expect(lock.locked, isTrue);
    final second = lock.beginAccount('other');
    lock.unlock(first);
    lock.loaded(first, false);
    expect(lock.locked, isTrue);
    lock.loaded(second, false);
    lock.background();
    expect(lock.locked, isFalse);
    lock.lock();
    expect(lock.locked, isTrue);
    lock.beginAccount(null);
    lock.unlock(second);
    expect(lock.userId, isNull);
    expect(lock.locked, isFalse);
    lock.dispose();
  });
  test('repeated signup verifies password and never requests a confirmation email', () async {
    final paths = <String>[];
    final auth = GoTrueClient(url: 'https://example.invalid/auth/v1',
      autoRefreshToken: false, asyncStorage: MemoryPkceStorage(), httpClient: MockClient((request) async {
        paths.add(request.url.path);
        if (request.url.path.endsWith('/signup')) {
          return http.Response(jsonEncode({'code':422,'error_code':'user_already_exists','msg':'User already registered'}),422);
        }
        return http.Response(jsonEncode({
          'access_token':'eyJhbGciOiAiSFMyNTYiLCAidHlwIjogIkpXVCJ9.eyJzdWIiOiAic3R1ZGVudCIsICJleHAiOiA0MTAyNDQ0ODAwLCAiYXVkIjogImF1dGhlbnRpY2F0ZWQifQ.test-signature', 'refresh_token':'test-refresh',
          'token_type':'bearer','expires_in':3600,
          'user':{'id':'student','aud':'authenticated','email':'student@example.invalid','created_at':'2026-10-26T00:00:00Z'},
        }),200);
      }));
    await enterQynxAccount(auth, email:'student@example.invalid',password:'correct-password',creating:true);
    expect(paths, ['/auth/v1/signup','/auth/v1/token']);
    expect(auth.currentUser?.id,'student');
    auth.dispose();
  });
  test('repeated signup with wrong password stays unauthenticated', () async {
    final auth = GoTrueClient(url:'https://example.invalid/auth/v1',autoRefreshToken:false,asyncStorage: MemoryPkceStorage(),
      httpClient:MockClient((request)async=>http.Response(jsonEncode({
        'code':request.url.path.endsWith('/signup')?422:400,
        'error_code':request.url.path.endsWith('/signup')?'user_already_exists':'invalid_credentials',
        'msg':'Cannot continue',
      }),request.url.path.endsWith('/signup')?422:400)));
    await expectLater(enterQynxAccount(auth,email:'student@example.invalid',password:'wrong-password',creating:true),throwsA(isA<AuthException>()));
    expect(auth.currentSession,isNull);
    auth.dispose();
  });
}
