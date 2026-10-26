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

void main() {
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
