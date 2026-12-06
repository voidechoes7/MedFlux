import 'dart:convert';
import 'package:file_selector/file_selector.dart';
class RecoveryFiles {
  static const maxBytes = 12*1024*1024;
  static Future<bool?> save(String name, String encrypted) async {
    if (!RegExp(r'^[A-Za-z0-9_.-]{1,100}$').hasMatch(name) || !(name.endsWith('.asc') || name.endsWith('.qynxbackup'))) throw const FormatException('Invalid filename');
    final bytes = utf8.encode(encrypted);
    if (bytes.length > maxBytes) throw const FormatException('Backup is too large');
    if (!encrypted.startsWith('-----BEGIN PGP MESSAGE-----')) {
      final envelope = jsonDecode(encrypted);
      if (envelope is! Map || envelope['format'] != 'qynx-encrypted-progress') throw const FormatException('Encrypted backup required');
    }
    await XFile.fromData(bytes, mimeType: 'application/octet-stream', name: name).saveTo(name);
    return true;
  }
  static Future<String?> open() async {
    final file = await openFile(acceptedTypeGroups: [const XTypeGroup(label: 'MedFlux encrypted progress', extensions: ['qynxbackup'])]);
    if (file == null) return null;
    if (await file.length() > maxBytes) throw const FormatException('Backup is too large');
    return file.readAsString();
  }
}
