import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/presentation/forgot_password_page.dart';
void main() {
 testWidgets('recovery validates email and requests once with neutral response',(tester) async {
  final sent=<String>[];
  await tester.pumpWidget(MaterialApp(home:ForgotPasswordPage(send:(email)async{sent.add(email);}))); 
  await tester.tap(find.text('Send recovery link'));await tester.pump();expect(sent,isEmpty);
  await tester.enterText(find.byType(TextField),' synthetic@example.invalid ');
  await tester.tap(find.text('Send recovery link'));await tester.pumpAndSettle();
  expect(sent,['synthetic@example.invalid']);expect(find.textContaining('If this email belongs'),findsOneWidget);
  await tester.tap(find.text('Send recovery link'));await tester.pump();expect(sent.length,1);
 });
 testWidgets('recovery failure does not claim that email was delivered',(tester)async {
  await tester.pumpWidget(MaterialApp(home:ForgotPasswordPage(initialEmail:'synthetic@example.invalid',send:(_)async{throw Exception('offline');})));
  await tester.tap(find.text('Send recovery link'));await tester.pumpAndSettle();
  expect(find.textContaining('Unable to request'),findsOneWidget);expect(find.textContaining('If this email belongs'),findsNothing);
 });
}
