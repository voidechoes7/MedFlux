import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:qynx_qbank/src/domain/backup_models.dart';

class EncryptedBackup {
  const EncryptedBackup();

  static const format = 'neo-qbank-backup';
  static const formatVersion = 1;
  static const iterations = 310000;

  Future<void> write({
    required File destination,
    required String password,
    required Map<String, Object?> payload,
  }) async {
    final bytes = await encode(password: password, payload: payload);
    await destination.parent.create(recursive: true);
    await destination.writeAsBytes(bytes, flush: true);
  }

  Future<Uint8List> encode({
    required String password,
    required Map<String, Object?> payload,
  }) async {
    _validatePassword(password);
    final salt = _secureBytes(16);
    final cipher = AesGcm.with256bits();
    final nonce = cipher.newNonce();
    final key = await _deriveKey(password, salt);
    final clearText = utf8.encode(jsonEncode(payload));
    final secretBox = await cipher.encrypt(
      clearText,
      secretKey: key,
      nonce: nonce,
    );
    final envelope = <String, Object?>{
      'format': format,
      'format_version': formatVersion,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'kdf': {
        'name': 'PBKDF2-HMAC-SHA256',
        'iterations': iterations,
        'salt': base64Encode(salt),
      },
      'cipher': {
        'name': 'AES-256-GCM',
        'nonce': base64Encode(secretBox.nonce),
        'mac': base64Encode(secretBox.mac.bytes),
      },
      'ciphertext': base64Encode(secretBox.cipherText),
    };
    return Uint8List.fromList(utf8.encode(jsonEncode(envelope)));
  }

  Future<Map<String, Object?>> read({
    required File source,
    required String password,
  }) async {
    try {
      return await decode(
        bytes: await source.readAsBytes(),
        password: password,
      );
    } on FileSystemException catch (error) {
      throw BackupException(
        'The backup file could not be read: ${error.message}',
      );
    }
  }

  Future<Map<String, Object?>> decode({
    required List<int> bytes,
    required String password,
  }) async {
    _validatePassword(password);
    try {
      final rawEnvelope = jsonDecode(utf8.decode(bytes));
      if (rawEnvelope is! Map) {
        throw const BackupException(
            'This is not a supported NEO-QBANK backup.');
      }
      final decoded = Map<String, Object?>.from(rawEnvelope);
      if (decoded['format'] != format ||
          decoded['format_version'] != formatVersion) {
        throw const BackupException(
            'This is not a supported NEO-QBANK backup.');
      }
      final kdf = Map<String, Object?>.from(decoded['kdf'] as Map);
      final cipherInfo = Map<String, Object?>.from(decoded['cipher'] as Map);
      final configuredIterations = kdf['iterations'] as int;
      if (configuredIterations < 200000 || configuredIterations > 1000000) {
        throw const BackupException(
            'The backup uses an unsafe or unsupported KDF configuration.');
      }
      final salt = base64Decode(kdf['salt'] as String);
      final nonce = base64Decode(cipherInfo['nonce'] as String);
      final mac = base64Decode(cipherInfo['mac'] as String);
      final cipherText = base64Decode(decoded['ciphertext'] as String);
      final key = await _deriveKey(
        password,
        salt,
        configuredIterations: configuredIterations,
      );
      final clearText = await AesGcm.with256bits().decrypt(
        SecretBox(cipherText, nonce: nonce, mac: Mac(mac)),
        secretKey: key,
      );
      final rawPayload = jsonDecode(utf8.decode(clearText));
      if (rawPayload is! Map) {
        throw const BackupException('The decrypted backup payload is invalid.');
      }
      final payload = Map<String, Object?>.from(rawPayload);
      if (payload['format'] != 'neo-qbank-user-data') {
        throw const BackupException('The decrypted backup payload is invalid.');
      }
      return payload;
    } on BackupException {
      rethrow;
    } on SecretBoxAuthenticationError {
      throw const BackupException('Incorrect password or damaged backup file.');
    } on FormatException {
      throw const BackupException('The backup file is malformed or damaged.');
    } on Object {
      throw const BackupException(
          'The backup could not be decrypted. Check the password and file.');
    }
  }

  Future<SecretKey> _deriveKey(
    String password,
    List<int> salt, {
    int configuredIterations = iterations,
  }) {
    return Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: configuredIterations,
      bits: 256,
    ).deriveKey(
      secretKey: SecretKey(utf8.encode(password)),
      nonce: salt,
    );
  }

  static Uint8List _secureBytes(int length) {
    final random = Random.secure();
    return Uint8List.fromList(
      List<int>.generate(length, (_) => random.nextInt(256), growable: false),
    );
  }

  static void _validatePassword(String password) {
    if (password.length < 12) {
      throw const BackupException(
          'Use a backup password of at least 12 characters.');
    }
  }
}
