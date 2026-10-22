import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:qynx_qbank/src/data/app_paths.dart';
import 'package:qynx_qbank/src/data/content_source.dart';
import 'package:qynx_qbank/src/data/legacy_content_database.dart';
import 'package:qynx_qbank/src/data/user_database.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

typedef ImportProgress = void Function(double progress, String label);

class ContentImportResult {
  const ContentImportResult({
    required this.contentDatabasePath,
    required this.mediaDirectoryPath,
    required this.packageId,
    required this.contentVersion,
    required this.questionCount,
    required this.warnings,
  });

  final String contentDatabasePath;
  final String mediaDirectoryPath;
  final String packageId;
  final String contentVersion;
  final int questionCount;
  final List<String> warnings;
}

class ContentImporter {
  const ContentImporter({required this.paths, required this.userDatabase});

  final AppPaths paths;
  final UserDatabase userDatabase;
  static const _uuid = Uuid();
  static const _mediaExtensions = {
    '.jpg',
    '.jpeg',
    '.png',
    '.gif',
    '.mp4',
    '.mp3'
  };

  Future<ContentImportResult> importFolder(
    Directory source, {
    required ImportProgress onProgress,
  }) =>
      importSource(LocalContentSource(source), onProgress: onProgress);

  Future<ContentImportResult> importSource(
    ContentSource source, {
    required ImportProgress onProgress,
    int? assessmentSlot,
    int? librarySlot,
  }) async {
    if (assessmentSlot != null && librarySlot != null) {
      throw ArgumentError('Choose one content namespace.');
    }
    if (assessmentSlot != null && (assessmentSlot < 1 || assessmentSlot > 3)) {
      throw ArgumentError.value(assessmentSlot, 'assessmentSlot');
    }
    if (librarySlot != null && (librarySlot < 4 || librarySlot > 25)) {
      throw ArgumentError.value(librarySlot, 'librarySlot');
    }
    final slot = assessmentSlot ?? librarySlot;
    onProgress(.01, 'Scanning selected folder');
    final files = await source.listFiles();
    final uniquePaths = <String>{};
    for (final file in files) {
      safeContentPath(file.relativePath);
      if (!uniquePaths.add(file.relativePath)) {
        throw StateError(
            'The selected folder returned duplicate file paths. Select one extracted Step 1 folder.');
      }
    }
    final databaseCandidates = files
        .where((file) => slot == null
            ? file.name.toLowerCase() == 'db.db'
            : file.name.toLowerCase().endsWith('.db') &&
                file.name.toLowerCase() != 'progress.db')
        .toList(growable: false);
    if (databaseCandidates.length != 1) {
      throw StateError(
        databaseCandidates.isEmpty
            ? slot == null
                ? 'No db.db was readable in the selected folder. Open the innermost Step 1 folder where db.db and media are visible, then tap Use this folder and Allow. Do not select the media folder alone.'
                : 'No question database was readable. Select the innermost extracted folder containing one database and media.'
            : slot == null
                ? 'Found ${databaseCandidates.length} copies of db.db. Select just one extracted Step 1 folder.'
                : 'Found ${databaseCandidates.length} question databases. Select one assessment folder at a time.',
      );
    }
    final sourceDatabase = databaseCandidates.single;
    final media = files
        .where((file) => _mediaExtensions
            .contains(p.posix.extension(file.relativePath).toLowerCase()))
        .toList(growable: false);

    if (media.isEmpty) {
      throw StateError(
          'The database was found, but no media files were readable. Select the folder containing both db.db and the extracted media folder.');
    }
    final staging =
        Directory(p.join(paths.stagingDirectory.path, 'import-${_uuid.v4()}'));
    final stagingMedia = Directory(p.join(staging.path, 'media'));
    await stagingMedia.create(recursive: true);
    try {
      // SAF documents must be streamed into private storage before SQLite can open
      // them. Never turn a content:// URI into a guessed /storage/... path.
      onProgress(.03, 'Reading db.db through the selected folder permission');
      final stagedDatabase = File(p.join(staging.path, 'content.db'));
      await source.copyTo(sourceDatabase, stagedDatabase);
      await _verifyCopy(sourceDatabase, stagedDatabase);

      onProgress(.04, 'Validating the read-only question database');
      final legacy = LegacyContentDatabase.openReadOnly(stagedDatabase.path);
      late final int questionCount;
      late final Map<String, Object?> validation;
      try {
        final summary = legacy.inspect();
        final permittedIncomplete = librarySlot != null &&
            (librarySlot == 12 || librarySlot == 13 || librarySlot == 14) &&
            summary.integrityCheck.toLowerCase() == 'ok' &&
            summary.missingRequiredTableCount == 0 &&
            summary.questionCount > 0 && summary.answerCount > 0 &&
            summary.missingCorrectAnswerCount == 0 &&
            summary.missingStemCount == 0 &&
            summary.missingAnswerTextCount == 0;
        if (!summary.isBlockingValid && !permittedIncomplete) {
          throw StateError(
            'The copied database failed structural validation (schema, question text, explanations or answer keys). Your original files were not changed.',
          );
        }
        questionCount = summary.questionCount;
        if (slot != null &&
            legacy.questionIds().any((id) => id <= 0 || id >= 100000000)) {
          throw StateError('Assessment question IDs are outside the supported range.');
        }
        validation = {
          'integrity_check': summary.integrityCheck,
          'missing_required_table_count': summary.missingRequiredTableCount,
          'question_count': summary.questionCount,
          'answer_count': summary.answerCount,
          'subject_count': summary.subjectCount,
          'system_count': summary.systemCount,
          'orphan_answer_count': summary.orphanAnswerCount,
          'missing_correct_answer_count': summary.missingCorrectAnswerCount,
          'missing_stem_count': summary.missingStemCount,
          'missing_explanation_count': summary.missingExplanationCount,
          'missing_answer_text_count': summary.missingAnswerTextCount,
        };
      } finally {
        legacy.close();
      }

      final sourceHash = await sha256.bind(stagedDatabase.openRead()).first;
      final sourceSha = sourceHash.toString();
      final kind = assessmentSlot != null ? 'assessment-$assessmentSlot'
          : librarySlot != null ? 'library-$librarySlot' : 'step1';
      final version = '$kind-${sourceSha.substring(0, 12)}';
      final packageId = '$kind:$sourceSha';
      if (slot != null) {
        final previous = userDatabase.activeContentForKind(kind);
        if (previous != null && previous['package_id'] != packageId &&
            userDatabase.hasSessionsForPackage(previous['package_id'] as String)) {
          throw StateError('This package has saved sessions. To protect their answers, '
              'import the exact same database package.');
        }
      }
      final baselineWarnings = <String>[];
      if (slot == null &&
          (questionCount != 3659 || validation['answer_count'] != 19551)) {
        baselineWarnings.add(
          'This package differs from the inspected baseline of 3,659 questions and 19,551 answers.',
        );
      }
      if (assessmentSlot != null && questionCount != 160) {
        baselineWarnings.add('This assessment has $questionCount questions rather than 160.');
      }
      if (validation['missing_explanation_count'] != 0 ||
          validation['orphan_answer_count'] != 0) {
        baselineWarnings.add('Some explanations are absent and/or unused answer rows exist in the source.');
      }
      final target = Directory(
          p.join(paths.contentDirectory.path, kind, 'versions', version));
      final targetDatabase = File(p.join(target.path, 'content.db'));
      final targetMedia = Directory(p.join(target.path, 'media'));
      if (await targetDatabase.exists()) {
        if (!await File(p.join(target.path, 'media_index.db')).exists() ||
            !await File(p.join(target.path, 'manifest.json')).exists() ||
            !await targetMedia.exists()) {
          throw StateError(
              'The existing installed package is incomplete. It has not been activated.');
        }
        final check = LegacyContentDatabase.openReadOnly(targetDatabase.path);
        try {
          final existingSummary = check.inspect();
          final tolerated = librarySlot != null && librarySlot >= 12 &&
              librarySlot <= 14 && existingSummary.integrityCheck.toLowerCase() == 'ok' &&
              existingSummary.missingRequiredTableCount == 0 &&
              existingSummary.questionCount > 0 && existingSummary.answerCount > 0 &&
              existingSummary.missingCorrectAnswerCount == 0 &&
              existingSummary.missingStemCount == 0 &&
              existingSummary.missingAnswerTextCount == 0;
          if (!existingSummary.isBlockingValid && !tolerated) {
            throw StateError('The existing installed package is damaged.');
          }
        } finally {
          check.close();
        }
        final installedManifest = File(p.join(target.path, 'manifest.json'));
        final installedBytes = await installedManifest.readAsBytes();
        final installed =
            jsonDecode(utf8.decode(installedBytes)) as Map<String, dynamic>;
        final installedIndex = sqlite3.open(
            p.join(target.path, 'media_index.db'),
            mode: OpenMode.readOnly);
        try {
          final entries =
              installedIndex.select('SELECT relative_path FROM media_index');
          if (entries.length != installed['media_file_count'] ||
              entries.isEmpty ||
              entries.any((row) => !File(p.join(
                      targetMedia.path,
                      safeContentPath((row['relative_path'] as String)
                          .replaceAll('\\', '/'))))
                  .existsSync())) {
            throw StateError(
                'The existing installed media package is incomplete. It has not been activated.');
          }
        } finally {
          installedIndex.dispose();
        }
        userDatabase.registerContent(
          packageId: packageId,
          contentKind: kind,
          contentVersion: version,
          sourceSha256: sourceSha,
          manifestSha256: sha256.convert(installedBytes).toString(),
          installedPath: target.path,
          questionCount: questionCount,
          validationReport:
              Map<String, Object?>.from(installed['validation'] as Map),
        );
        onProgress(1, 'Content package is ready');
        return ContentImportResult(
          contentDatabasePath: targetDatabase.path,
          mediaDirectoryPath: targetMedia.path,
          packageId: packageId,
          contentVersion: version,
          questionCount: questionCount,
          warnings: baselineWarnings,
        );
      }

      final warnings = [...baselineWarnings];
      final canonicalNames = <String, String>{};
      var signatureMismatches = 0;
      for (var index = 0; index < media.length; index++) {
        final sourceFile = media[index];
        final relative = safeContentPath(sourceFile.relativePath);
        final destination = File(p.join(stagingMedia.path, relative));
        await destination.parent.create(recursive: true);
        await source.copyTo(sourceFile, destination);
        await _verifyCopy(sourceFile, destination);
        final canonical = sourceFile.name.toLowerCase();
        if (canonicalNames.containsKey(canonical)) {
          throw StateError(
              'Ambiguous media filename: ${sourceFile.name}. Select only one extracted QBank folder.');
        } else {
          canonicalNames[canonical] =
              p.relative(destination.path, from: stagingMedia.path);
        }
        final detected = await _detectMime(destination);
        final expected = _expectedMime(p.extension(destination.path));
        if (detected != null && expected != null && detected != expected) {
          signatureMismatches++;
        }
        if (index % 16 == 0 || index == media.length - 1) {
          onProgress(
            .05 + .86 * (index + 1) / media.length,
            'Copying media ${index + 1} of ${media.length}',
          );
        }
      }

      onProgress(.93, 'Building the case-insensitive media index');
      final mediaIndex = sqlite3.open(p.join(staging.path, 'media_index.db'));
      try {
        mediaIndex.execute('''
          CREATE TABLE media_index (
            canonical_name TEXT PRIMARY KEY,
            relative_path TEXT NOT NULL,
            mime_type TEXT
          )
        ''');
        final insert = mediaIndex.prepare(
          'INSERT INTO media_index (canonical_name, relative_path, mime_type) VALUES (?, ?, ?)',
        );
        try {
          mediaIndex.execute('BEGIN');
          for (final entry in canonicalNames.entries) {
            final file = File(p.join(stagingMedia.path, entry.value));
            insert.execute([entry.key, entry.value, await _detectMime(file)]);
          }
          mediaIndex.execute('COMMIT');
        } finally {
          insert.dispose();
        }
      } finally {
        mediaIndex.dispose();
      }

      validation['media_file_count'] = media.length;
      validation['media_signature_mismatch_count'] = signatureMismatches;
      validation['warnings'] = warnings;
      final manifest = {
        'format': 'neo-qbank-content',
        'format_version': 1,
        'content_version': version,
        'source_database_sha256': sourceSha,
        'question_count': questionCount,
        'media_file_count': media.length,
        'validation': validation,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      };
      final manifestBytes =
          utf8.encode(const JsonEncoder.withIndent('  ').convert(manifest));
      await File(p.join(staging.path, 'manifest.json'))
          .writeAsBytes(manifestBytes, flush: true);
      final manifestSha = sha256.convert(manifestBytes).toString();

      onProgress(.97, 'Activating the validated content package');
      await target.parent.create(recursive: true);
      await staging.rename(target.path);
      userDatabase.registerContent(
        packageId: packageId,
        contentKind: kind,
        contentVersion: version,
        sourceSha256: sourceSha,
        manifestSha256: manifestSha,
        installedPath: target.path,
        questionCount: questionCount,
        validationReport: validation,
      );
      onProgress(1, 'Import complete');
      return ContentImportResult(
        contentDatabasePath: targetDatabase.path,
        mediaDirectoryPath: targetMedia.path,
        packageId: packageId,
        contentVersion: version,
        questionCount: questionCount,
        warnings: warnings,
      );
    } finally {
      if (await staging.exists()) {
        await staging.delete(recursive: true);
      }
    }
  }

  static Future<void> _verifyCopy(ContentFile original, File copy) async {
    final length = await copy.length();
    if (length == 0 || (original.size >= 0 && length != original.size)) {
      throw StateError(
          'Incomplete read of ${original.name}. Check that extraction finished and enough free storage is available, then retry.');
    }
  }

  static String? _expectedMime(String extension) =>
      switch (extension.toLowerCase()) {
        '.jpg' || '.jpeg' => 'image/jpeg',
        '.png' => 'image/png',
        '.gif' => 'image/gif',
        '.mp4' => 'video/mp4',
        '.mp3' => 'audio/mpeg',
        _ => null,
      };

  static Future<String?> _detectMime(File file) async {
    final handle = await file.open();
    try {
      final bytes = await handle.read(16);
      if (bytes.length >= 3 &&
          bytes[0] == 0xFF &&
          bytes[1] == 0xD8 &&
          bytes[2] == 0xFF) {
        return 'image/jpeg';
      }
      if (bytes.length >= 8 &&
          bytes[0] == 0x89 &&
          ascii.decode(bytes.sublist(1, 4), allowInvalid: true) == 'PNG') {
        return 'image/png';
      }
      if (bytes.length >= 6 &&
          ascii.decode(bytes.sublist(0, 3), allowInvalid: true) == 'GIF') {
        return 'image/gif';
      }
      if (bytes.length >= 8 &&
          ascii.decode(bytes.sublist(4, 8), allowInvalid: true) == 'ftyp') {
        return 'video/mp4';
      }
      if (bytes.length >= 3 &&
          ascii.decode(bytes.sublist(0, 3), allowInvalid: true) == 'ID3') {
        return 'audio/mpeg';
      }
      return null;
    } finally {
      await handle.close();
    }
  }
}
