import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

class AppLockSetup {
  const AppLockSetup({required this.record, required this.recoveryCode});

  final Map<String, Object?> record;
  final String recoveryCode;
}

class AppLockService {
  const AppLockService();

  static const int iterations = 310000;

  Future<AppLockSetup> create(String passcode) async {
    _validatePasscode(passcode);
    final salt = _secureBytes(16);
    final recoverySalt = _secureBytes(16);
    final recoveryCode = _recoveryCode();
    return AppLockSetup(
      recoveryCode: recoveryCode,
      record: {
        'version': 1,
        'kdf': 'PBKDF2-HMAC-SHA256',
        'iterations': iterations,
        'salt': base64Encode(salt),
        'verifier': base64Encode(await _derive(passcode, salt, iterations)),
        'recovery_salt': base64Encode(recoverySalt),
        'recovery_verifier': base64Encode(
          await _derive(_normalizeRecovery(recoveryCode), recoverySalt, iterations),
        ),
      },
    );
  }

  Future<bool> verifyPasscode(
    String passcode,
    Map<String, Object?> record,
  ) async {
    if (passcode.isEmpty) return false;
    return _verify(
      value: passcode,
      salt: record['salt'],
      expected: record['verifier'],
      configuredIterations: record['iterations'],
    );
  }

  Future<bool> verifyRecoveryCode(
    String recoveryCode,
    Map<String, Object?> record,
  ) async {
    if (recoveryCode.trim().isEmpty) return false;
    return _verify(
      value: _normalizeRecovery(recoveryCode),
      salt: record['recovery_salt'],
      expected: record['recovery_verifier'],
      configuredIterations: record['iterations'],
    );
  }

  Future<bool> _verify({
    required String value,
    required Object? salt,
    required Object? expected,
    required Object? configuredIterations,
  }) async {
    if (salt is! String ||
        expected is! String ||
        configuredIterations is! int ||
        configuredIterations < 200000 ||
        configuredIterations > 1000000) {
      return false;
    }
    try {
      final candidate = await _derive(
        value,
        base64Decode(salt),
        configuredIterations,
      );
      return _constantTimeEquals(candidate, base64Decode(expected));
    } on Object {
      return false;
    }
  }

  static Future<List<int>> _derive(
    String value,
    List<int> salt,
    int configuredIterations,
  ) async {
    final key = await Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: configuredIterations,
      bits: 256,
    ).deriveKey(
      secretKey: SecretKey(utf8.encode(value)),
      nonce: salt,
    );
    return key.extractBytes();
  }

  static bool _constantTimeEquals(List<int> left, List<int> right) {
    if (left.length != right.length) return false;
    var difference = 0;
    for (var index = 0; index < left.length; index++) {
      difference |= left[index] ^ right[index];
    }
    return difference == 0;
  }

  static void _validatePasscode(String passcode) {
    if (passcode.length < 6) {
      throw const FormatException(
        'Use at least 6 characters for the local app passcode.',
      );
    }
  }

  static Uint8List _secureBytes(int length) {
    final random = Random.secure();
    return Uint8List.fromList(
      List<int>.generate(length, (_) => random.nextInt(256), growable: false),
    );
  }

  static String _recoveryCode() {
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final random = Random.secure();
    final raw = List<String>.generate(
      24,
      (_) => alphabet[random.nextInt(alphabet.length)],
      growable: false,
    ).join();
    return [for (var index = 0; index < raw.length; index += 4)
      raw.substring(index, index + 4)].join('-');
  }

  static String _normalizeRecovery(String value) =>
      value.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
}
