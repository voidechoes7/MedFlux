import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:qynx_qbank/src/presentation/owner_passkey_verification.dart';

Factor factor(String id, {String status = 'verified'}) => Factor.fromJson({
  'id': id, 'factor_type': 'totp', 'status': status,
  'friendly_name': 'Owner $id',
  'created_at': '2026-01-01T00:00:00Z', 'updated_at': '2026-01-01T00:00:00Z',
});

void main() {
  Future<void> open(WidgetTester tester, {
    required Future<List<Factor>> Function() load,
    required Future<void> Function(String, String) verify,
    bool Function()? current,
    void Function(bool?)? result,
  }) async {
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) =>
      Scaffold(body: TextButton(onPressed: () async {
        final value = await showDialog<bool>(context: context,
          builder: (_) => OwnerPasskeyVerification(loadFactors: load,
            verify: verify, isCurrentAccount: current ?? () => true));
        result?.call(value);
      }, child: const Text('Set up Face ID'))))));
    await tester.tap(find.text('Set up Face ID'));
    await tester.pumpAndSettle();
  }

  testWidgets('existing owner factor is verified before continuing', (tester) async {
    String? usedFactor, usedCode; bool? result;
    await open(tester, load: () async => [factor('owner')],
      verify: (id, code) async { usedFactor = id; usedCode = code; },
      result: (value) => result = value);
    expect(find.text('Verify owner to set up Face ID'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '123456');
    await tester.tap(find.text('Verify and continue'));
    await tester.pumpAndSettle();
    expect(usedFactor, 'owner'); expect(usedCode, '123456'); expect(result, true);
  });

  testWidgets('unverified factors cannot authorize passkey setup', (tester) async {
    var called = false;
    await open(tester, load: () async => [factor('pending', status: 'unverified')],
      verify: (_, _) async { called = true; });
    expect(find.byType(TextField), findsNothing);
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    expect(called, false);
  });

  testWidgets('wrong authenticator code keeps dialog open and clears code', (tester) async {
    bool? result;
    await open(tester, load: () async => [factor('owner')],
      verify: (_, _) async { throw const AuthException('Rejected'); },
      result: (value) => result = value);
    await tester.enterText(find.byType(TextField), '123456');
    await tester.tap(find.text('Verify and continue'));
    await tester.pumpAndSettle();
    expect(find.text('Code was not accepted. Enter the current code and retry.'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    expect(result, isNull);
  });

  testWidgets('cancel does not send an MFA challenge', (tester) async {
    var calls = 0; bool? result;
    await open(tester, load: () async => [factor('owner')],
      verify: (_, _) async { calls++; }, result: (value) => result = value);
    await tester.tap(find.text('Cancel')); await tester.pumpAndSettle();
    expect(calls, 0); expect(result, false);
  });

  testWidgets('account replacement during verification cannot continue', (tester) async {
    var current = true; bool? result;
    await open(tester, load: () async => [factor('owner')],
      verify: (_, _) async { current = false; }, current: () => current,
      result: (value) => result = value);
    await tester.enterText(find.byType(TextField), '123456');
    await tester.tap(find.text('Verify and continue'));
    await tester.pumpAndSettle(); expect(result, false);
  });

  testWidgets('multiple authenticators require an explicit selection', (tester) async {
    await open(tester, load: () async => [factor('first'), factor('second')],
      verify: (_, _) async {});
    expect(find.byType(DropdownButtonFormField<String>), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
  });
}
