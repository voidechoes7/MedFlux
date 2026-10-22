import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/data/app_paths.dart';
import 'package:qynx_qbank/src/data/content_importer.dart';
import 'package:qynx_qbank/src/data/content_source.dart';
import 'package:qynx_qbank/src/data/legacy_content_database.dart';
import 'package:qynx_qbank/src/data/user_database.dart';
import 'package:qynx_qbank/src/application/app_controller.dart';
import 'package:qynx_qbank/src/domain/study_models.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:sqlite3/open.dart';

// Original synthetic data only: no third-party QBank text in tests or source.
void createFixture(String path,
    {int questionId = 118742, bool invalidKey = false}) {
  final db = sqlite3.open(path);
  db.execute('''
    CREATE TABLE Questions (id INTEGER PRIMARY KEY, question TEXT, explanation TEXT,
      corrAns INTEGER, subId INTEGER, sysId INTEGER, title TEXT, questionType INTEGER,
      questionFormatType INTEGER, mediaName TEXT, otherMedias TEXT, parentQId INTEGER);
    CREATE TABLE Answers (qId INTEGER, answerId INTEGER, answerText TEXT, correctPercentage INTEGER);
    CREATE TABLE Subjects (subId INTEGER, name TEXT);
    CREATE TABLE Systems (sysId INTEGER, name TEXT);
    INSERT INTO Subjects VALUES (1, 'Synthetic subject');
    INSERT INTO Systems VALUES (2, 'Synthetic system');
  ''');
  db.execute(
      'INSERT INTO Questions VALUES (?, ?, ?, ?, 1, 2, ?, 0, 0, ?, ?, 0)', [
    questionId,
    '<p>Synthetic stem</p>',
    '<p>Synthetic explanation</p>',
    invalidKey ? 999 : 10,
    'Fixture',
    'Diagram.JPG',
    ''
  ]);
  db.execute('INSERT INTO Answers VALUES (?, 10, ?, 100)',
      [questionId, 'Synthetic answer']);
  db.dispose();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // Host-side tests use the OS SQLite runtime; production Android uses the
  // SQLite library bundled in its APK. No developer-library symlink required.
  if (Platform.isLinux) {
    open.overrideFor(
        OperatingSystem.linux, () => DynamicLibrary.open('libsqlite3.so.0'));
  } else if (Platform.isWindows) {
    open.overrideFor(
        OperatingSystem.windows, () => DynamicLibrary.open('winsqlite3.dll'));
  }
  late Directory temp;
  late AppPaths paths;
  late UserDatabase user;
  late ContentImporter importer;
  late Directory input;
  late List<int> originalDb;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('neo-import-test-');
    paths = await AppPaths.create(
        supportDirectory: Directory(p.join(temp.path, 'private')));
    user = await UserDatabase.open(paths.userDatabase.path);
    importer = ContentImporter(paths: paths, userDatabase: user);
    input = await Directory(p.join(temp.path, 'step1', 'step1'))
        .create(recursive: true);
    createFixture(p.join(input.path, 'db.db'));
    originalDb = await File(p.join(input.path, 'db.db')).readAsBytes();
    await Directory(p.join(input.path, 'media')).create();
    await File(p.join(input.path, 'media', 'Diagram.JPG')).writeAsBytes(
        base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a5WQAAAAASUVORK5CYII='));
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(AndroidContentSource.channel, null);
    user.close();
    await temp.delete(recursive: true);
  });

  test(
      'nested local import preserves IDs and database bytes, detects true media MIME',
      () async {
    final result =
        await importer.importFolder(input.parent, onProgress: (_, __) {});
    expect(result.questionCount, 1);
    expect(await File(result.contentDatabasePath).readAsBytes(), originalDb);
    expect(await File(p.join(input.path, 'db.db')).readAsBytes(), originalDb);
    final content =
        LegacyContentDatabase.openReadOnly(result.contentDatabasePath);
    expect(content.getQuestion(118742).correctAnswerId, 10);
    content.close();
    final index = sqlite3
        .open(p.join(p.dirname(result.contentDatabasePath), 'media_index.db'));
    final row = index.select('SELECT * FROM media_index').single;
    expect(row['canonical_name'], 'diagram.jpg');
    expect(row['mime_type'], 'image/png');
    index.dispose();
    expect(await paths.stagingDirectory.list().isEmpty, isTrue);
  });

  test('exact sparse ID lookup and immutable attempt analytics stay aligned',
      () async {
    final imported =
        await importer.importFolder(input, onProgress: (_, __) {});
    final content =
        LegacyContentDatabase.openReadOnly(imported.contentDatabasePath);
    expect(content.getQuestion(118742).id, 118742);
    expect(() => content.getQuestion(118741), throwsStateError);
    content.close();

    final session = user.createSession(
      configuration: const TestConfiguration(questionCount: 1),
      questionIds: [118742],
      contentPackageId: imported.packageId,
    );
    user.submitAnswer(
      sessionId: session,
      position: 0,
      questionId: 118742,
      selectedAnswerId: 10,
      correctAnswerId: 10,
      timeSpentSeconds: 12,
      contentVersion: imported.contentVersion,
    );

    final lifetime = user.performanceAttempts();
    final block = user.performanceAttempts(sessionId: session);
    expect(lifetime, hasLength(1));
    expect(block, hasLength(1));
    expect(block.single.questionId, 118742);
    expect(block.single.sessionId, session);
    expect(block.single.result, 'correct');
    expect(user.performanceAttempts(sessionId: 'missing-session'), isEmpty);
  });

  test('three assessment slots keep colliding source IDs separate from the QBank',
      () async {
    final main = await importer.importFolder(input, onProgress: (_, __) {});
    final questionId = 118742;
    final ids = <int>{questionId};
    for (var slot = 1; slot <= 3; slot++) {
      final folder = await Directory(p.join(temp.path, 'assessment-$slot'))
          .create(recursive: true);
      await File(p.join(input.path, 'db.db'))
          .copy(p.join(folder.path, 'assessment.db'));
      await Directory(p.join(folder.path, 'media')).create();
      await File(p.join(input.path, 'media', 'Diagram.JPG'))
          .copy(p.join(folder.path, 'media', 'Diagram.JPG'));
      final result = await importer.importSource(LocalContentSource(folder),
          assessmentSlot: slot, onProgress: (_, __) {});
      expect(result.questionCount, 1);
      expect(user.assessmentContent(slot)!['package_id'], result.packageId);
      expect(user.activeContent()!['package_id'], main.packageId);
      ids.add(slot * assessmentQuestionStride + questionId);
      final block = user.createSession(
          configuration: const TestConfiguration(questionCount: 1),
          questionIds: [slot * assessmentQuestionStride + questionId],
          contentPackageId: result.packageId);
      expect(user.loadSession(block).questionIds.single,
          slot * assessmentQuestionStride + questionId);
    }
    expect(ids.length, 4);
    expect(user.dashboardStats(1).totalQuestions, 1);
  });

  test('two different banks with the same raw ID retain separate progress', () async {
    final source = await Directory(p.join(temp.path, 'other-bank')).create();
    await File(p.join(input.path, 'db.db'))
        .copy(p.join(source.path, 'questions.db'));
    await Directory(p.join(source.path, 'media')).create();
    await File(p.join(input.path, 'media', 'Diagram.JPG'))
        .copy(p.join(source.path, 'media', 'Diagram.JPG'));
    final first = await importer.importSource(LocalContentSource(source),
        librarySlot: 4, onProgress: (_, __) {});
    final second = await importer.importSource(LocalContentSource(source),
        librarySlot: 11, onProgress: (_, __) {});
    expect(first.packageId, isNot(second.packageId));
    expect(user.activeContentForKind('library-4')?['package_id'], first.packageId);
    expect(user.activeContentForKind('library-11')?['package_id'], second.packageId);
    final firstId = 4 * assessmentQuestionStride + 118742;
    final secondId = 11 * assessmentQuestionStride + 118742;
    user.toggleMarked(firstId);
    expect(user.isMarked(firstId), isTrue);
    expect(user.isMarked(secondId), isFalse);
    expect(user.dashboardStats(1, slot: 4, packageId: first.packageId).marked, 1);
    expect(user.dashboardStats(1, slot: 11, packageId: second.packageId).marked, 0);
  });

  test(
      'Android opaque document IDs import through channel, never as File paths',
      () async {
    final copiedIds = <String>[];
    final bytes = {
      'opaque:db-7': originalDb,
      'opaque:image-9':
          await File(p.join(input.path, 'media', 'Diagram.JPG')).readAsBytes(),
    };
    var closed = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(AndroidContentSource.channel, (call) async {
      switch (call.method) {
        case 'pickDirectory':
          return 'tree-grant';
        case 'listFiles':
          return [
            {
              'id': 'opaque:db-7',
              'relativePath': 'db.db',
              'size': originalDb.length
            },
            {
              'id': 'opaque:image-9',
              'relativePath': 'media/Diagram.JPG',
              'size': -1
            },
          ];
        case 'copyFile':
          final args = call.arguments as Map;
          expect(args['sourceId'], 'tree-grant');
          copiedIds.add(args['fileId'] as String);
          final target = File(args['destination'] as String);
          await target.parent.create(recursive: true);
          await target.writeAsBytes(bytes[args['fileId']]!);
          return null;
        case 'close':
          closed = true;
          return null;
        default:
          throw StateError('Unexpected call');
      }
    });
    final source = (await AndroidContentSource.pick())!;
    final result = await importer.importSource(source, onProgress: (_, __) {});
    await source.close();
    expect(copiedIds, ['opaque:db-7', 'opaque:image-9']);
    expect(await File(result.contentDatabasePath).readAsBytes(), originalDb);
    expect(closed, isTrue);
  });

  test('picker cancellation returns no source', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            AndroidContentSource.channel, (_) async => null);
    expect(await AndroidContentSource.pick(), isNull);
  });

  test('permission errors propagate without registering content', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(AndroidContentSource.channel, (call) async {
      if (call.method == 'pickDirectory') return 'grant';
      throw PlatformException(
          code: 'folder_read_failed', message: 'Allow folder access');
    });
    final source = (await AndroidContentSource.pick())!;
    await expectLater(importer.importSource(source, onProgress: (_, __) {}),
        throwsA(isA<PlatformException>()));
    expect(user.activeContent(), isNull);
  });

  test(
      'truncated copy cleans staging and does not replace active content or settings',
      () async {
    final first = await importer.importFolder(input, onProgress: (_, __) {});
    user.writeSetting('sentinel', 'preserve');
    final session = user.createSession(
        configuration: const TestConfiguration(questionCount: 1),
        questionIds: [118742],
        contentPackageId: first.packageId);
    user.submitAnswer(
        sessionId: session,
        position: 0,
        questionId: 118742,
        selectedAnswerId: 10,
        correctAnswerId: 10,
        timeSpentSeconds: 15,
        contentVersion: first.contentVersion);
    user.toggleMarked(118742);
    user.saveNote(118742, 'Keep my note');
    final before = user.exportBackupPayload()['tables'];
    await expectLater(
        importer.importSource(_TruncatedSource(input), onProgress: (_, __) {}),
        throwsStateError);
    expect(user.activeContent()!['package_id'], first.packageId);
    expect(user.readSetting('sentinel'), 'preserve');
    expect(user.exportBackupPayload()['tables'], before);
    expect(await paths.stagingDirectory.list().isEmpty, isTrue);
  });

  test('invalid answer key rejects copied database and cleans staging',
      () async {
    final invalid = await Directory(p.join(temp.path, 'invalid')).create();
    createFixture(p.join(invalid.path, 'db.db'), invalidKey: true);
    await File(p.join(input.path, 'media', 'Diagram.JPG'))
        .copy(p.join(invalid.path, 'test.jpg'));
    await expectLater(importer.importFolder(invalid, onProgress: (_, __) {}),
        throwsStateError);
    expect(user.activeContent(), isNull);
    expect(await paths.stagingDirectory.list().isEmpty, isTrue);
  });

  test('reimport is idempotent and keeps the actual manifest hash', () async {
    final first = await importer.importFolder(input, onProgress: (_, __) {});
    final second = await importer.importFolder(input, onProgress: (_, __) {});
    expect(first.packageId, second.packageId);
    final manifest = await File(
            p.join(p.dirname(first.contentDatabasePath), 'manifest.json'))
        .readAsBytes();
    final db = sqlite3.open(paths.userDatabase.path);
    expect(
        db
            .select('SELECT manifest_sha256 FROM content_packages')
            .single['manifest_sha256'],
        sha256.convert(manifest).toString());
    db.dispose();
    expect(await paths.stagingDirectory.list().isEmpty, isTrue);
  });

  test(
      'missing database, multiple databases and missing media report clear errors',
      () async {
    await expectLater(
        importer.importFolder(Directory(p.join(input.path, 'media')),
            onProgress: (_, __) {}),
        throwsA(predicate((e) => e.toString().contains('No db.db'))));
    final extra = await Directory(p.join(input.path, 'duplicate')).create();
    await File(p.join(input.path, 'db.db')).copy(p.join(extra.path, 'db.db'));
    await expectLater(importer.importFolder(input, onProgress: (_, __) {}),
        throwsA(predicate((e) => e.toString().contains('2 copies'))));
    await expectLater(importer.importFolder(extra, onProgress: (_, __) {}),
        throwsA(predicate((e) => e.toString().contains('no media'))));
  });

  test('unsafe relative paths are rejected', () {
    for (final name in [
      '../db.db',
      '/db.db',
      'a//b',
      'a/../b',
      r'C:\db.db',
      'a/./b',
      'a\u0000b'
    ]) {
      expect(() => safeContentPath(name), throwsStateError);
    }
    expect(safeContentPath('step1/media/a.png'),
        p.join('step1', 'media', 'a.png'));
  });
}

class _TruncatedSource extends LocalContentSource {
  _TruncatedSource(super.directory);
  @override
  Future<void> copyTo(ContentFile file, File destination) async {
    await destination.parent.create(recursive: true);
    await destination.writeAsBytes([1, 2, 3]);
  }
}
