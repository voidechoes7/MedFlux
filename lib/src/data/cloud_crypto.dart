import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as hashes;
import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:qynx_qbank/src/domain/backup_models.dart';

class CloudCiphertext {
  const CloudCiphertext({required this.nonce, required this.ciphertext});

  final String nonce;
  final String ciphertext;
}

class SyncKeyStore {
  const SyncKeyStore();

  static const _keyName = 'neo_qbank_sync_key_v1';
  static const _storage = FlutterSecureStorage();

  Future<String?> read() => _storage.read(key: _keyName);

  Future<void> write(String recoveryKey) =>
      _storage.write(key: _keyName, value: recoveryKey);

  Future<void> clear() => _storage.delete(key: _keyName);
}

class CloudSyncCipher {
  const CloudSyncCipher();

  String generateRecoveryKey() {
    final random = Random.secure();
    final bytes = Uint8List.fromList(
      List<int>.generate(32, (_) => random.nextInt(256), growable: false),
    );
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  String normalizeRecoveryKey(String value) =>
      value.trim().replaceAll(RegExp(r'\s+'), '');

  Uint8List decodeRecoveryKey(String value) {
    try {
      final normalized = normalizeRecoveryKey(value);
      final padding = '=' * ((4 - normalized.length % 4) % 4);
      final bytes = base64Url.decode('$normalized$padding');
      if (bytes.length != 32) throw const FormatException();
      return Uint8List.fromList(bytes);
    } on Object {
      throw const BackupException(
        'The sync recovery key is invalid. Copy all of it from the first device.',
      );
    }
  }

  String fingerprint(String recoveryKey) =>
      hashes.sha256.convert(decodeRecoveryKey(recoveryKey)).toString();

  Future<CloudCiphertext> encrypt({
    required Map<String, Object?> payload,
    required String recoveryKey,
  }) async {
    final cipher = AesGcm.with256bits();
    final nonce = cipher.newNonce();
    final box = await cipher.encrypt(
      utf8.encode(jsonEncode(payload)),
      secretKey: SecretKey(decodeRecoveryKey(recoveryKey)),
      nonce: nonce,
    );
    final combined = Uint8List(box.cipherText.length + box.mac.bytes.length)
      ..setRange(0, box.cipherText.length, box.cipherText)
      ..setRange(box.cipherText.length, box.cipherText.length + box.mac.bytes.length,
          box.mac.bytes);
    return CloudCiphertext(
      nonce: base64Encode(box.nonce),
      ciphertext: base64Encode(combined),
    );
  }

  Future<Map<String, Object?>> decrypt({
    required String nonce,
    required String ciphertext,
    required String recoveryKey,
  }) async {
    try {
      final combined = base64Decode(ciphertext);
      if (combined.length < 17) throw const FormatException();
      final cipherBytes = combined.sublist(0, combined.length - 16);
      final macBytes = combined.sublist(combined.length - 16);
      final clear = await AesGcm.with256bits().decrypt(
        SecretBox(
          cipherBytes,
          nonce: base64Decode(nonce),
          mac: Mac(macBytes),
        ),
        secretKey: SecretKey(decodeRecoveryKey(recoveryKey)),
      );
      final value = jsonDecode(utf8.decode(clear));
      if (value is! Map) throw const FormatException();
      return Map<String, Object?>.from(value);
    } on BackupException {
      rethrow;
    } on Object {
      throw const BackupException(
        'A cloud record could not be decrypted. Check the sync recovery key.',
      );
    }
  }
}
