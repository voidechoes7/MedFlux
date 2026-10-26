import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:qynx_qbank/src/presentation/email_verification_page.dart';
void main(){
 testWidgets('verification preserves leading zeroes and succeeds only after server approval',(t)async{
  String? sent;await t.pumpWidget(MaterialApp(home:EmailVerificationPage(email:'synthetic@example.invalid',verify:(code)async{sent=code;},resend:()async{})));
  await t.tap(find.text('Verify email'));await t.pump();expect(sent,isNull);
  await t.enterText(find.byType(TextField),'012345');await t.tap(find.text('Verify email'));await t.pumpAndSettle();expect(sent,'012345');
 });
 testWidgets('expired code stays on verification screen and resend has local cooldown',(t)async{
  var resends=0;await t.pumpWidget(MaterialApp(home:EmailVerificationPage(email:'synthetic@example.invalid',verify:(_)async{throw const AuthException('expired');},resend:()async{resends++;})));
  await t.enterText(find.byType(TextField),'123456');await t.tap(find.text('Verify email'));await t.pumpAndSettle();expect(find.textContaining('code was not accepted'),findsOneWidget);
  await t.tap(find.text('Resend verification code'));await t.pump();expect(resends,0);expect(find.textContaining('wait a minute'),findsOneWidget);
 });
}
