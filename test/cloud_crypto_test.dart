import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/data/cloud_crypto.dart';

void main() {
  const cipher = CloudSyncCipher();

  test('encrypted sync payload round-trips with the recovery key', () async {
    final key = cipher.generateRecoveryKey();
    final encrypted = await cipher.encrypt(
      payload: {
        'format': 'neo-qbank-user-data',
        'format_version': 1,
        'tables': <String, Object?>{
          'attempts': <Object?>[
            <String, Object?>{'id': 'attempt-1', 'result': 'correct'},
          ],
        },
      },
      recoveryKey: key,
    );

    expect(encrypted.ciphertext, isNot(contains('attempt-1')));
    final clear = await cipher.decrypt(
      nonce: encrypted.nonce,
      ciphertext: encrypted.ciphertext,
      recoveryKey: key,
    );
    expect(clear['format'], 'neo-qbank-user-data');
  });

  test('a different recovery key cannot decrypt the payload', () async {
    final encrypted = await cipher.encrypt(
      payload: <String, Object?>{'private': 'progress'},
      recoveryKey: cipher.generateRecoveryKey(),
    );

    expect(
      cipher.decrypt(
        nonce: encrypted.nonce,
        ciphertext: encrypted.ciphertext,
        recoveryKey: cipher.generateRecoveryKey(),
      ),
      throwsA(anything),
    );
  });
}
