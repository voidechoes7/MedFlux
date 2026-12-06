import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qynx_qbank/src/data/recovery_files.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/presentation/qynx_design.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class GeneralBackupPage extends StatefulWidget {
 const GeneralBackupPage({required this.api,this.verifyOwner,this.saveEncryptedFile,super.key});
 final QynxApi api;
 final Future<bool> Function()? verifyOwner;
 final Future<bool?> Function(String name,String data)? saveEncryptedFile;
 @override State<GeneralBackupPage> createState()=>_GeneralBackupPageState();
}
class _GeneralBackupPageState extends State<GeneralBackupPage>{
 Map<String,dynamic>? _status;bool _busy=false;String? _message,_pairCode;
 @override void initState(){super.initState();_load();}
 Future<void> _load() async{
  setState(()=>_busy=true);
  try{final status=await widget.api.backupStatus();if(mounted)setState(()=>_status=status);}
  catch(_){if(mounted)setState(()=>_message='Could not load backup status. Verify owner access and retry.');}
  finally{if(mounted)setState(()=>_busy=false);}
 }
 Future<bool> _verify() async{
  if(widget.verifyOwner!=null)return widget.verifyOwner!();
  final code=await showDialog<String>(context:context,builder:(_)=>const _BackupMfaDialog());
  if(code==null)return false;
  final factors=await Supabase.instance.client.auth.mfa.listFactors();
  if(factors.totp.isEmpty)throw const QynxApiException('Set up your owner authenticator first.');
  await Supabase.instance.client.auth.mfa.challengeAndVerify(factorId:factors.totp.first.id,code:code);
  return true;
 }
 Future<void> _action(String action) async{
  if(_busy)return;
  setState((){_busy=true;_message=null;_pairCode=null;});
  try{
   if(!await _verify()||!mounted)return;
   final data=await widget.api.generalBackup(action);
   if(action=='create'){
    final cipher=data['ciphertext'];
    if(cipher is! String||!cipher.startsWith('-----BEGIN PGP MESSAGE-----'))throw const FormatException();
    final saved=await (widget.saveEncryptedFile??RecoveryFiles.save)(data['filename'] as String,cipher);
    if(mounted){setState(()=>_message=saved==true?'Encrypted backup saved. Keep your separate recovery key and passphrase.':'Save cancelled. No backup file was saved on this device.');ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(_message!)));}
   }else if(action=='pair'){
    if(mounted)setState(()=>_pairCode=data['pairingCode'] as String?);
   }else{if(mounted)setState(()=>_message='Computer backup access revoked. Existing encrypted files are kept.');}
   if(mounted)await _load();
  }on QynxApiException catch(e){if(mounted)setState(()=>_message=e.message);}
  catch(_){if(mounted)setState(()=>_message='The backup request could not be completed. Check the authenticator code and connection, then retry.');}
  finally{if(mounted)setState(()=>_busy=false);}
 }
 String _date(dynamic v){final d=DateTime.tryParse('$v')?.toLocal();return d==null?'None yet':'${d.year}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')} ${d.hour.toString().padLeft(2,'0')}:${d.minute.toString().padLeft(2,'0')}';}
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Encrypted general backup'),actions:[IconButton(tooltip:'Refresh backups',onPressed:_busy?null:_load,icon:const Icon(Icons.refresh))]),
 body:SafeArea(child:ListView(padding:const EdgeInsets.all(20),children:[
  QynxPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
   const Icon(Icons.enhanced_encryption_outlined,size:42),const SizedBox(height:12),
   Text('Owner only',style:Theme.of(context).textTheme.titleLarge),const SizedBox(height:8),
   const Text('Accounts, subscriptions, all study history, notes, markers and database definitions are encrypted before leaving Supabase. Cloudflare files are excluded.'),
   const SizedBox(height:12),const Text('Only your separate recovery key and its passphrase can open these files. Neither is stored in the app, Supabase or GitHub.'),
   const SizedBox(height:16),FilledButton.icon(onPressed:_busy||_status==null?null:()=>_action('create'),icon:const Icon(Icons.save_alt),label:const Text('Create encrypted backup')),
   const Text('Choose a private folder in the system file picker. A cancelled save does not create a local backup. Manual exports are limited to one every 10 minutes.',style:TextStyle(fontSize:12)),
  ])),const SizedBox(height:16),
  QynxPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
   Text('Weekly copy on your computer',style:Theme.of(context).textTheme.titleLarge),const SizedBox(height:8),
   Text(_status?['computerPaired']==true?'A computer helper is paired. Its local status confirms whether files were saved.':'Not paired yet. Install the MedFlux Backup Helper supplied with this release.'),
   const SizedBox(height:10),const Text('Open the helper on your Windows PC, choose a private backup folder, then enter the one-time code from this page. It saves an encrypted copy every 7 days while Windows is signed in and online. Missed copies run when the helper next starts.'),
   const SizedBox(height:12),OutlinedButton(onPressed:_busy||_status==null?null:()=>_action('pair'),child:const Text('Get one-time computer code')),
   if(_pairCode!=null)...[const Text('Valid for 10 minutes. Enter this only in your trusted MedFlux Backup Helper.'),SelectableText(_pairCode!),TextButton.icon(onPressed:()=>Clipboard.setData(ClipboardData(text:_pairCode!)),icon:const Icon(Icons.copy),label:const Text('Copy pairing code'))],
   if(_status?['computerPaired']==true)TextButton(onPressed:_busy?null:()=>_action('revoke'),child:const Text('Revoke computer backup access')),
   const Text('The helper can request encrypted copies only. It cannot sign in to MedFlux, decrypt files, administer users or delete data.',style:TextStyle(fontSize:12)),
  ])),const SizedBox(height:16),
  if(_status!=null)QynxPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
   Text('Last manual export generated: ${_date(_status!['lastManualAt'])}'),Text('Last computer export generated: ${_date(_status!['lastWeeklyAt'])}'),
   const SizedBox(height:8),const Text('These dates confirm generation, not a successful save on a device. Check the file in your selected folder.'),
   const SizedBox(height:8),const Text('Recovery-key fingerprint'),SelectableText('${_status!['fingerprint']}'),
  ])),const SizedBox(height:14),
  const Text('A general archive is for recovery of the service in a separate compatible project. Full restoration is not a button in the app. Existing sign-in sessions and MFA secret factors are excluded; accounts keep their IDs and sign in again. Hosting secrets and Android signing keys are kept separately.'),
  if(_busy)const LinearProgressIndicator(),if(_message!=null)Padding(padding:const EdgeInsets.symmetric(vertical:14),child:Text(_message!)),
 ])));
}
class _BackupMfaDialog extends StatefulWidget{
 const _BackupMfaDialog();
 @override State<_BackupMfaDialog> createState()=>_BackupMfaDialogState();
}
class _BackupMfaDialogState extends State<_BackupMfaDialog>{
 final _code=TextEditingController();
 @override void dispose(){_code.clear();_code.dispose();super.dispose();}
 @override Widget build(BuildContext context)=>AlertDialog(title:const Text('Verify owner access'),content:TextField(controller:_code,autofocus:true,keyboardType:TextInputType.number,maxLength:6,inputFormatters:[FilteringTextInputFormatter.digitsOnly],decoration:const InputDecoration(labelText:'Authenticator code')),
 actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),FilledButton(onPressed:(){if(_code.text.length==6)Navigator.pop(context,_code.text);},child:const Text('Verify'))]);
}
