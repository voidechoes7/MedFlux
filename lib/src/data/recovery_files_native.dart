import 'dart:convert';
import 'dart:io';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';

/// OS pickers save encrypted envelopes only. No credentials or plaintext data are exported.
class RecoveryFiles {
 static const _native=MethodChannel('qynx/recovery_file');
 static const maxBytes=12*1024*1024;
 static Future<bool?> save(String name,String encrypted) async {
  if(!RegExp(r'^[A-Za-z0-9_.-]{1,100}$').hasMatch(name)||!(name.endsWith('.asc')||name.endsWith('.qynxbackup')))throw const FormatException('Invalid backup filename');
  if(utf8.encode(encrypted).length>maxBytes)throw const FormatException('Backup is too large');
  if(!encrypted.startsWith('-----BEGIN PGP MESSAGE-----')){
   final envelope=jsonDecode(encrypted);
   if(envelope is! Map||envelope['format']!='qynx-encrypted-progress')throw const FormatException('Encrypted backup required');
  }
  if(!Platform.isWindows)return _native.invokeMethod<bool>('save',{'filename':name,'data':encrypted});
  final location=await getSaveLocation(suggestedName:name);
  if(location==null)return null;
  await File(location.path).writeAsString(encrypted,encoding:utf8,flush:true);
  return true;
 }
 static Future<String?> open() async {
  if(!Platform.isWindows)return _native.invokeMethod<String>('open');
  final file=await openFile(acceptedTypeGroups:[const XTypeGroup(label:'MedFlux encrypted progress',extensions:['qynxbackup'])]);
  if(file==null)return null;
  if(await file.length()>maxBytes)throw const FormatException('Backup is too large');
  return file.readAsString();
 }
}
