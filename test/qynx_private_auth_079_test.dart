import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/presentation/enrollment_gate.dart';
import 'package:qynx_qbank/src/presentation/key_password_recovery_page.dart';

class EnrollmentApi implements QynxApi {
  bool ready=false,active=false,owner=false;String? redeemed,issuedPassword,acknowledged;int recoveryCalls=0;
  @override Future<Map<String,dynamic>> me()async=>{'access':owner?'owner':active?'trial':'none'};
  @override Future<Map<String,dynamic>> recoveryKeyStatus()async=>{'ready':ready||owner,'exempt':owner};
  @override Future<Map<String,dynamic>> issueRecoveryKey(String password)async{issuedPassword=password;return {'key':'A'*52};}
  @override Future<Map<String,dynamic>> acknowledgeRecoveryKey(String key)async{acknowledged=key;ready=true;return {'ok':true};}
  @override Future<Map<String,dynamic>> redeemTrial(String code)async{redeemed=code;if(code!='ABCD-EFGH-JKLM-NPQR')throw const QynxApiException('Invalid trial code.');active=true;return {'ok':true};}
  @override Future<Map<String,dynamic>> recoverPassword(String email,String key,String password)async{recoveryCalls++;return {'key':'B'*52};}
  @override dynamic noSuchMethod(Invocation invocation)=>super.noSuchMethod(invocation);
}
class PendingEnrollmentApi extends EnrollmentApi {
 final pending=Completer<Map<String,dynamic>>();
 @override Future<Map<String,dynamic>> me()=>pending.future;
}
void main(){
 testWidgets('restored account email and private content stay hidden before session validation',(t)async{
  final api=PendingEnrollmentApi();var ended=false;
  await t.pumpWidget(MaterialApp(home:EnrollmentGate(api:api,email:'private-owner@example.invalid',onSignOut:()async{ended=true;},child:const Text('Private study content'))));
  await t.pump();
  expect(find.text('private-owner@example.invalid'),findsNothing);
  expect(find.text('Private study content'),findsNothing);
  expect(find.text('Opening MedFlux securely'),findsOneWidget);
  api.pending.completeError(const QynxApiException('Session revoked',sessionEnded:true));
  await t.pump();await t.pump();
  expect(ended,isTrue);expect(find.text('private-owner@example.invalid'),findsNothing);
  expect(find.text('Private study content'),findsNothing);
  await t.pumpWidget(const SizedBox.shrink());
 });

 testWidgets('registration remains pending, recovery must be saved, and only redeem starts study access',(t)async{
  final api=EnrollmentApi();
  await t.pumpWidget(MaterialApp(home:EnrollmentGate(api:api,email:'student@example.invalid',onSignOut:()async{},child:const Text('Private study content'))));await t.pumpAndSettle();
  expect(find.text('Private study content'),findsNothing);expect(find.text('Owner approval required'),findsOneWidget);expect(api.redeemed,isNull);
  await t.enterText(find.byType(TextField).first,'current password');await t.ensureVisible(find.text('Generate recovery key'));await t.tap(find.text('Generate recovery key'));await t.pumpAndSettle();
  expect(api.issuedPassword,'current password');expect(api.ready,isFalse);expect(find.text('A'*52),findsOneWidget);
  final continueButton=t.widget<FilledButton>(find.widgetWithText(FilledButton,'Continue'));expect(continueButton.onPressed,isNull);
  await t.ensureVisible(find.byType(CheckboxListTile));await t.tap(find.byType(CheckboxListTile));await t.pump();await t.ensureVisible(find.text('Continue'));await t.tap(find.text('Continue'));await t.pumpAndSettle();
  expect(api.acknowledged,'A'*52);expect(find.text('Private study content'),findsNothing);
  await t.enterText(find.byType(TextField),'ABCD-EFGH-JKLM-NPQR');await t.ensureVisible(find.text('Start my 3-day trial'));await t.tap(find.text('Start my 3-day trial'));await t.pumpAndSettle();
  expect(api.redeemed,'ABCD-EFGH-JKLM-NPQR');expect(find.text('Private study content'),findsOneWidget);
  await t.pumpWidget(const SizedBox.shrink());
 });
 testWidgets('a rejected invitation keeps the question bank hidden and owner stays exempt from student recovery',(t)async{
  final api=EnrollmentApi()..ready=true;
  await t.pumpWidget(MaterialApp(home:EnrollmentGate(api:api,email:'student@example.invalid',onSignOut:()async{},child:const Text('Private study content'))));await t.pumpAndSettle();
  await t.enterText(find.byType(TextField),'BADCODE');await t.ensureVisible(find.text('Start my 3-day trial'));await t.tap(find.text('Start my 3-day trial'));await t.pumpAndSettle();expect(find.text('Invalid trial code.'),findsOneWidget);expect(find.text('Private study content'),findsNothing);
  await t.pumpWidget(const SizedBox.shrink());api.owner=true;
  await t.pumpWidget(MaterialApp(home:EnrollmentGate(api:api,email:'owner@example.invalid',onSignOut:()async{},child:const Text('Owner workspace'))));await t.pumpAndSettle();expect(find.text('Owner workspace'),findsOneWidget);expect(find.byType(RecoveryKeySetup),findsNothing);await t.pumpWidget(const SizedBox.shrink());
 });
 testWidgets('saved replacement key can be confirmed without generating another one',(t)async{
  final api=EnrollmentApi();
  await t.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:RecoveryKeySetup(api:api,onReady:()async{})))));await t.pumpAndSettle();
  await t.tap(find.text('I already saved a recovery key'));await t.pumpAndSettle();await t.enterText(find.byType(TextField),'B'*52);await t.tap(find.text('Continue'));await t.pumpAndSettle();expect(api.acknowledged,'B'*52);expect(api.issuedPassword,isNull);await t.pumpWidget(const SizedBox.shrink());
 });
 testWidgets('password recovery validates matching strong passwords and requires saving the replacement key',(t)async{
  final api=EnrollmentApi();await t.pumpWidget(MaterialApp(home:KeyPasswordRecoveryPage(api:api,initialEmail:'student@example.invalid')));await t.pumpAndSettle();
  await t.ensureVisible(find.text('Set new password'));await t.tap(find.text('Set new password'));await t.pumpAndSettle();expect(api.recoveryCalls,0);
  final fields=find.byType(TextFormField);await t.enterText(fields.at(1),'A'*52);await t.enterText(fields.at(2),'new-password-123');await t.enterText(fields.at(3),'new-password-123');await t.ensureVisible(find.text('Set new password'));await t.tap(find.text('Set new password'));await t.pumpAndSettle();expect(api.recoveryCalls,1);expect(find.text('B'*52),findsOneWidget);
  expect(t.widget<FilledButton>(find.widgetWithText(FilledButton,'Return to sign in')).onPressed,isNull);await t.pumpWidget(const SizedBox.shrink());
 });
 testWidgets('pending page fits a narrow mobile window with enlarged text',(t)async{
  t.view.physicalSize=const Size(360,720);t.view.devicePixelRatio=1;addTearDown(t.view.resetPhysicalSize);addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(MaterialApp(builder:(c,child)=>MediaQuery(data:MediaQuery.of(c).copyWith(textScaler:const TextScaler.linear(1.3)),child:child!),home:EnrollmentGate(api:EnrollmentApi(),email:'student@example.invalid',onSignOut:()async{},child:const Text('Study'))));await t.pumpAndSettle();expect(t.takeException(),isNull);await t.pumpWidget(const SizedBox.shrink());
 });
}
