import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/presentation/general_backup_page.dart';

class BackupApi implements QynxApi{
 int exports=0;String? action;
 @override Future<Map<String,dynamic>> backupStatus() async=>{'configured':true,'computerPaired':false,'fingerprint':'A'*40};
 @override Future<Map<String,dynamic>> generalBackup(String value) async{
  action=value;if(value=='create'){exports++;return {'filename':'QYNX-general-test.asc','ciphertext':'-----BEGIN PGP MESSAGE-----\nencrypted\n-----END PGP MESSAGE-----'};}
  return {'pairingCode':'a'*64};
 }
 @override dynamic noSuchMethod(Invocation i)=>super.noSuchMethod(i);
}
void main(){
 TestWidgetsFlutterBinding.ensureInitialized();
 testWidgets('general backup verifies owner before export and reports a cancelled file save honestly',(tester)async{
  final api=BackupApi();bool verified=false;
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('qynx/recovery_file'),(call)async{expect(call.arguments['data'],startsWith('-----BEGIN PGP MESSAGE-----'));return null;});
  await tester.pumpWidget(MaterialApp(home:GeneralBackupPage(api:api,verifyOwner:()async=>verified,saveEncryptedFile:(name,data)async{expect(data,startsWith('-----BEGIN PGP MESSAGE-----'));return null;})));await tester.pumpAndSettle();
  await tester.tap(find.text('Create encrypted backup'));await tester.pumpAndSettle();expect(api.exports,0);
  verified=true;await tester.tap(find.text('Create encrypted backup'));await tester.pumpAndSettle();expect(api.exports,1);
  expect(find.textContaining('Save cancelled.'),findsWidgets);
  await tester.pumpWidget(const SizedBox.shrink());
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('qynx/recovery_file'),null);
 });
 testWidgets('computer setup remains unpaired until a real helper redeems the owner code',(tester)async{
  final api=BackupApi();await tester.pumpWidget(MaterialApp(home:GeneralBackupPage(api:api,verifyOwner:()async=>true)));await tester.pumpAndSettle();
  await tester.scrollUntilVisible(find.text('Get one-time computer code'),300,scrollable:find.byType(Scrollable).first);
  await tester.ensureVisible(find.widgetWithText(OutlinedButton,'Get one-time computer code'));await tester.pumpAndSettle();
  await tester.tap(find.text('Get one-time computer code'));await tester.pumpAndSettle();
  expect(api.action,'pair');expect(find.text('a'*64),findsOneWidget);expect(find.textContaining('Not paired yet.'),findsOneWidget);
  await tester.pumpWidget(const SizedBox.shrink());
 });
}
