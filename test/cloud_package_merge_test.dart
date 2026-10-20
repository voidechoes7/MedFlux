import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/data/user_database.dart';
import 'package:qynx_qbank/src/domain/study_models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('video watch position syncs without a QBank and keeps the newest seek',
      () async {
    final directory = await Directory.systemTemp.createTemp('neo-video-sync');
    final phone = await UserDatabase.open('${directory.path}/phone.db');
    final laptop = await UserDatabase.open('${directory.path}/laptop.db');
    final id = List.filled(64, 'a').join();
    Map<String, dynamic> at(int seconds, int minute) => {
      'position': seconds, 'duration': 100,
      'updatedAt': DateTime.utc(2026, 10, 7, 12, minute).toIso8601String(),
    };
    try {
      expect(phone.saveVideoProgress(id, at(30, 0)), isTrue);
      expect(phone.pendingSyncCount, 1);
      final sent = phone.pendingSyncEventIds();
      final payload = phone.exportCloudSyncPayload();
      expect(payload.toString(), isNot(contains('.mp4')));
      expect(laptop.importCompatibleCloudSyncPayload(payload), isTrue);
      expect(laptop.videoProgress()[id]['position'], 30);

      // A newer offline seek on this device should survive an old replay.
      expect(laptop.saveVideoProgress(id, at(70, 2)), isTrue);
      expect(laptop.importCompatibleCloudSyncPayload(payload), isTrue);
      expect(laptop.videoProgress()[id]['position'], 70);
      expect(laptop.saveVideoProgress(id, at(5, 1)), isFalse);

      // A checkpoint created during a push must remain pending afterwards.
      phone.saveVideoProgress(id, at(40, 1));
      phone.markPendingSyncUploaded(sent);
      expect(phone.pendingSyncCount, 1);
      expect(phone.importCompatibleCloudSyncPayload(
          laptop.exportCloudSyncPayload()), isTrue);
      expect(phone.videoProgress()[id]['position'], 70);
    } finally {
      phone.close();
      laptop.close();
      await directory.delete(recursive: true);
    }
  });

  test('cloud merge syncs installed package and defers a missing package',
      () async {
    final directory = await Directory.systemTemp.createTemp('neo-cloud-merge');
    final source = await UserDatabase.open('${directory.path}/source.db');
    final target = await UserDatabase.open('${directory.path}/target.db');
    const step1 = 'step1:source-a';
    const step2 = 'library-4:source-b';
    void register(UserDatabase database, String id, String kind) {
      database.registerContent(
        packageId: id,
        contentKind: kind,
        contentVersion: 'test',
        sourceSha256: 'test',
        manifestSha256: 'test',
        installedPath: directory.path,
        questionCount: 1,
        validationReport: const {},
      );
    }

    try {
      register(source, step1, 'step1');
      register(source, step2, 'library-4');
      register(target, step2, 'library-4');
      final first = source.createSession(
        configuration: const TestConfiguration(),
        questionIds: const [1],
        contentPackageId: step1,
      );
      final second = source.createSession(
        configuration: const TestConfiguration(packageSlot: 4),
        questionIds: const [400000001],
        contentPackageId: step2,
      );
      source.saveNote(1, 'Step 1 note');
      source.saveNote(400000001, 'Step 2 note');
      source.toggleMarked(1);
      source.toggleMarked(400000001);

      final encryptedRecordPayload = source.exportCloudSyncPayload();
      expect(target.importCompatibleCloudSyncPayload(encryptedRecordPayload), isFalse);
      expect(target.hasSessionsForPackage(step2), isTrue);
      expect(target.loadSession(second).questionIds, [400000001]);
      expect(target.noteFor(400000001), 'Step 2 note');
      expect(target.isMarked(400000001), isTrue);
      expect(target.hasSessionsForPackage(step1), isFalse);
      expect(target.noteFor(1), isNull);
      expect(target.isMarked(1), isFalse);

      // Replaying an uncheckpointed record is safe and applies the deferred
      // Step 1 rows once the exact matching content has been imported.
      register(target, step1, 'step1');
      expect(target.importCompatibleCloudSyncPayload(encryptedRecordPayload), isTrue);
      expect(target.loadSession(first).questionIds, [1]);
      expect(target.noteFor(1), 'Step 1 note');
      expect(target.isMarked(1), isTrue);
      expect(target.importCompatibleCloudSyncPayload(encryptedRecordPayload), isTrue);
      expect(target.hasSessionsForPackage(step2), isTrue);
    } finally {
      source.close();
      target.close();
      await directory.delete(recursive: true);
    }
  });

  test('new sessions sync and reset propagates without reviving old snapshots',
      () async {
    final directory = await Directory.systemTemp.createTemp('neo-reset-sync');
    final laptop = await UserDatabase.open('${directory.path}/laptop.db');
    final phone = await UserDatabase.open('${directory.path}/phone.db');
    const packageId = 'step1:same-content';
    for (final database in [laptop, phone]) {
      database.registerContent(
        packageId: packageId, contentKind: 'step1',
        contentVersion: 'test', sourceSha256: 'same',
        manifestSha256: 'same', installedPath: directory.path,
        questionCount: 1, validationReport: const {},
      );
    }
    try {
      final sessionId = laptop.createSession(
        configuration: const TestConfiguration(),
        questionIds: const [1], contentPackageId: packageId,
      );
      laptop.submitAnswer(
        sessionId: sessionId, position: 0, questionId: 1,
        selectedAnswerId: 2, correctAnswerId: 2,
        timeSpentSeconds: 12, contentVersion: 'test',
      );
      expect(laptop.pendingSyncCount, greaterThan(0));
      final oldSnapshot = laptop.exportCloudSyncPayload();
      expect(phone.importCompatibleCloudSyncPayload(oldSnapshot), isTrue);
      expect(phone.loadSession(sessionId).questionIds, [1]);
      expect(phone.answeredQuestionIds(), contains(1));

      phone.saveNote(1, 'Keep this note');
      phone.toggleMarked(1);
      phone.resetStudyHistory();
      expect(phone.sessions(), isEmpty);
      expect(phone.pendingSyncCount, greaterThan(0));
      final resetSnapshot = phone.exportCloudSyncPayload();
      expect(laptop.importCompatibleCloudSyncPayload(resetSnapshot), isTrue);
      expect(laptop.sessions(), isEmpty);
      expect(laptop.answeredQuestionIds(), isEmpty);
      expect(laptop.importCompatibleCloudSyncPayload(oldSnapshot), isTrue);
      expect(laptop.sessions(), isEmpty);
      expect(laptop.answeredQuestionIds(), isEmpty);
      expect(phone.importCompatibleCloudSyncPayload(oldSnapshot), isTrue);
      expect(phone.sessions(), isEmpty);
      expect(phone.noteFor(1), 'Keep this note');
      expect(phone.isMarked(1), isTrue);

      // History created after the reset is still eligible to sync.
      final newId = phone.createSession(
        configuration: const TestConfiguration(),
        questionIds: const [1], contentPackageId: packageId,
      );
      expect(laptop.importCompatibleCloudSyncPayload(
          phone.exportCloudSyncPayload()), isTrue);
      expect(laptop.loadSession(newId).questionIds, [1]);
    } finally {
      laptop.close();
      phone.close();
      await directory.delete(recursive: true);
    }
  });
}
