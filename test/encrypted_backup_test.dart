import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/data/encrypted_backup.dart';
import 'package:qynx_qbank/src/domain/auth_contract.dart';
import 'package:qynx_qbank/src/domain/backup_models.dart';

void main() {
  test('encrypted backup round-trips without plaintext leakage', () async {
    final directory = await Directory.systemTemp.createTemp('neo-backup-test');
    final file = File('${directory.path}/progress.neobackup');
    const password = 'correct horse battery staple';
    const privateNote = 'private learning note';
    final payload = <String, Object?>{
      'format': 'neo-qbank-user-data',
      'format_version': 1,
      'tables': {
        'notes': [
          {'question_id': 42, 'body': privateNote},
        ],
      },
    };
    try {
      await const EncryptedBackup().write(
        destination: file,
        password: password,
        payload: payload,
      );
      expect(await file.readAsString(), isNot(contains(privateNote)));
      final restored = await const EncryptedBackup().read(
        source: file,
        password: password,
      );
      expect(restored['format'], 'neo-qbank-user-data');
      expect(restored['tables'], isA<Map<String, Object?>>());
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test('encrypted backup rejects the wrong password', () async {
    final directory = await Directory.systemTemp.createTemp('neo-backup-test');
    final file = File('${directory.path}/progress.neobackup');
    try {
      await const EncryptedBackup().write(
        destination: file,
        password: 'correct horse battery staple',
        payload: const {
          'format': 'neo-qbank-user-data',
          'format_version': 1,
          'tables': <String, Object?>{},
        },
      );
      await expectLater(
        const EncryptedBackup().read(
          source: file,
          password: 'this password is incorrect',
        ),
        throwsA(isA<BackupException>()),
      );
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test('offline authentication gateway never creates a session', () async {
    const gateway = DisabledAuthGateway();
    expect(await gateway.restoreOptionalSession(), isNull);
    expect(
      () => gateway.signIn(username: 'local', password: 'not-used'),
      throwsUnsupportedError,
    );
  });
}
