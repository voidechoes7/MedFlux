import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:qynx_qbank/src/domain/backup_models.dart';
import 'package:qynx_qbank/src/domain/activation_models.dart';
import 'package:qynx_qbank/src/domain/study_models.dart';
import 'package:qynx_qbank/src/domain/study_activity.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

class UserDatabase {
  UserDatabase._(this._db, this.path, this.deviceId);

  final Database _db;
  final String path;
  final String deviceId;
  static const _uuid = Uuid();
  static const _studyResetKey = 'study_reset_at_ms';

  static Future<UserDatabase> open(String path) async {
    final file = File(path);
    await file.parent.create(recursive: true);

    // Let Dart create and verify the sandboxed file before passing its path to
    // SQLite. This avoids SQLITE_CANTOPEN on iOS when a freshly re-signed app
    // receives a new private data-container location.
    await file.create(recursive: true);
    final writableProbe = await file.open(mode: FileMode.append);
    try {
      await writableProbe.flush();
    } finally {
      await writableProbe.close();
    }

    final db = sqlite3.open(path, mode: OpenMode.readWriteCreate);
    try {
      db.execute('PRAGMA foreign_keys = ON');
      // WAL sidecars are reliable on Android and Windows. Rollback journaling
      // is more resilient to iOS container moves and data-protection changes.
      db.execute(
        Platform.isIOS
            ? 'PRAGMA journal_mode = DELETE'
            : 'PRAGMA journal_mode = WAL',
      );
      db.execute('PRAGMA synchronous = NORMAL');
    } catch (_) {
      db.dispose();
      rethrow;
    }
    var version =
        (db.select('PRAGMA user_version').first.values.first as num).toInt();
    if (version < 1) {
      final sql = await rootBundle.loadString('database/local/001_initial.sql');
      db.execute('BEGIN IMMEDIATE');
      try {
        _executeScript(db, sql);
        db.execute(
          'INSERT OR REPLACE INTO schema_migrations '
          '(version, applied_at_ms, checksum) VALUES (?, ?, ?)',
          [1, DateTime.now().millisecondsSinceEpoch, 'bundled-001'],
        );
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        db.dispose();
        rethrow;
      }
    }
    version =
        (db.select('PRAGMA user_version').first.values.first as num).toInt();
    if (version < 2) {
      final sql =
          await rootBundle.loadString('database/local/002_quality_review.sql');
      db.execute('BEGIN IMMEDIATE');
      try {
        _executeScript(db, sql);
        db.execute(
          'INSERT OR REPLACE INTO schema_migrations '
          '(version, applied_at_ms, checksum) VALUES (?, ?, ?)',
          [2, DateTime.now().millisecondsSinceEpoch, 'bundled-002'],
        );
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        db.dispose();
        rethrow;
      }
    }
    version =
        (db.select('PRAGMA user_version').first.values.first as num).toInt();
    if (version < 3) {
      final sql =
          await rootBundle.loadString('database/local/003_local_security.sql');
      db.execute('BEGIN IMMEDIATE');
      try {
        _executeScript(db, sql);
        db.execute(
          'INSERT OR REPLACE INTO schema_migrations '
          '(version, applied_at_ms, checksum) VALUES (?, ?, ?)',
          [3, DateTime.now().millisecondsSinceEpoch, 'bundled-003'],
        );
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        db.dispose();
        rethrow;
      }
    }
    version =
        (db.select('PRAGMA user_version').first.values.first as num).toInt();
    if (version < 4) {
      final sql =
          await rootBundle.loadString('database/local/004_cloud_sync.sql');
      db.execute('BEGIN IMMEDIATE');
      try {
        _executeScript(db, sql);
        db.execute(
          'INSERT OR REPLACE INTO schema_migrations '
          '(version, applied_at_ms, checksum) VALUES (?, ?, ?)',
          [4, DateTime.now().millisecondsSinceEpoch, 'bundled-004'],
        );
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        db.dispose();
        rethrow;
      }
    }
    version =
        (db.select('PRAGMA user_version').first.values.first as num).toInt();
    if (version < 5) {
      final sql = await rootBundle
          .loadString('database/local/005_activation_status.sql');
      db.execute('BEGIN IMMEDIATE');
      try {
        _executeScript(db, sql);
        db.execute(
          'INSERT OR REPLACE INTO schema_migrations '
          '(version, applied_at_ms, checksum) VALUES (?, ?, ?)',
          [5, DateTime.now().millisecondsSinceEpoch, 'bundled-005'],
        );
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        db.dispose();
        rethrow;
      }
    }
    version =
        (db.select('PRAGMA user_version').first.values.first as num).toInt();
    if (version < 6) {
      final sql =
          await rootBundle.loadString('database/local/006_ios_platform.sql');
      // SQLite cannot alter a CHECK constraint in place. Replace the parent
      // table with enforcement paused, then validate every relationship before
      // committing so existing study data remains intact.
      db.execute('PRAGMA foreign_keys = OFF');
      db.execute('BEGIN IMMEDIATE');
      try {
        _executeScript(db, sql);
        final violations = db.select('PRAGMA foreign_key_check');
        if (violations.isNotEmpty) {
          throw StateError('Migration 006 introduced foreign-key violations.');
        }
        db.execute(
          'INSERT OR REPLACE INTO schema_migrations '
          '(version, applied_at_ms, checksum) VALUES (?, ?, ?)',
          [6, DateTime.now().millisecondsSinceEpoch, 'bundled-006'],
        );
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        db.execute('PRAGMA foreign_keys = ON');
        db.dispose();
        rethrow;
      }
      db.execute('PRAGMA foreign_keys = ON');
    }

    final existing = db.select(
      "SELECT value_json FROM settings WHERE key = 'local_device_id'",
    );
    final String deviceId;
    if (existing.isEmpty) {
      deviceId = _uuid.v4();
      final now = DateTime.now().millisecondsSinceEpoch;
      db.execute(
        'INSERT INTO devices '
        '(id, label, platform, created_at_ms, last_seen_at_ms) '
        'VALUES (?, ?, ?, ?, ?)',
        [deviceId, Platform.localHostname, _platformName(), now, now],
      );
      db.execute(
        'INSERT INTO settings '
        '(key, value_json, logical_clock, device_id, updated_at_ms) '
        'VALUES (?, ?, 1, ?, ?)',
        ['local_device_id', jsonEncode(deviceId), deviceId, now],
      );
    } else {
      deviceId = jsonDecode(existing.single['value_json'] as String) as String;
      db.execute(
        'UPDATE devices SET last_seen_at_ms = ? WHERE id = ?',
        [DateTime.now().millisecondsSinceEpoch, deviceId],
      );
    }
    return UserDatabase._(db, path, deviceId);
  }

  static String _platformName() {
    if (Platform.isAndroid) return 'android';
    if (Platform.isIOS) return 'ios';
    if (Platform.isWindows) return 'windows';
    return 'other';
  }

  static void _executeScript(Database db, String script) {
    for (final statement in script.split(';')) {
      final sql = statement.trim();
      if (sql.isNotEmpty) db.execute(sql);
    }
  }

  Map<String, Object?>? activeContent() {
    return activeContentForKind('step1');
  }

  Map<String, Object?>? activeContentForKind(String kind) {
    final rows = _db.select('''
      SELECT package_id, content_version, installed_path, question_count,
             validation_report_json
      FROM content_packages WHERE content_kind = ? AND active = 1 LIMIT 1
    ''', [kind]);
    return rows.isEmpty ? null : Map<String, Object?>.from(rows.single);
  }

  Map<String, Object?>? assessmentContent(int slot) {
    if (slot < 1 || slot > 3) throw ArgumentError.value(slot, 'slot');
    final rows = _db.select('''
      SELECT package_id, content_version, installed_path, question_count
      FROM content_packages WHERE content_kind = ? AND active = 1 LIMIT 1
    ''', ['assessment-$slot']);
    return rows.isEmpty ? null : Map<String, Object?>.from(rows.single);
  }

  bool hasSessionsForPackage(String packageId) => _db.select(
        'SELECT 1 FROM sessions WHERE content_package_id = ? LIMIT 1',
        [packageId],
      ).isNotEmpty;

  void repairActiveContentPath({
    required String packageId,
    required String installedPath,
  }) {
    _db.execute(
      'UPDATE content_packages SET installed_path = ? '
      'WHERE package_id = ? AND active = 1',
      [installedPath, packageId],
    );
  }

  void registerContent({
    required String packageId,
    String contentKind = 'step1',
    required String contentVersion,
    required String sourceSha256,
    required String manifestSha256,
    required String installedPath,
    required int questionCount,
    required Map<String, Object?> validationReport,
  }) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _transaction(() {
      _db.execute(
          'UPDATE content_packages SET active = 0 WHERE content_kind = ?',
          [contentKind]);
      _db.execute('''
        INSERT INTO content_packages (
          package_id, content_kind, content_version, source_sha256,
          manifest_sha256, installed_path, question_count, installed_at_ms,
          active, validation_report_json
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 1, ?)
        ON CONFLICT(package_id) DO UPDATE SET
          content_version = excluded.content_version,
          source_sha256 = excluded.source_sha256,
          manifest_sha256 = excluded.manifest_sha256,
          installed_path = excluded.installed_path,
          question_count = excluded.question_count,
          installed_at_ms = excluded.installed_at_ms,
          active = 1,
          validation_report_json = excluded.validation_report_json
      ''', [
        packageId,
        contentKind,
        contentVersion,
        sourceSha256,
        manifestSha256,
        installedPath,
        questionCount,
        now,
        jsonEncode(validationReport),
      ]);
    });
  }

  StudyActivity studyActivity({DateTime? now}) => StudyActivity.fromAttempts(
    _db.select("SELECT answered_at_ms, result, time_spent_seconds FROM attempts "
        "WHERE result IN ('correct', 'incorrect')")
      .map((row) => Map<String, Object?>.from(row)),
    now: now ?? DateTime.now(),
  );

  Object? readSetting(String key) {
    final rows =
        _db.select('SELECT value_json FROM settings WHERE key = ?', [key]);
    return rows.isEmpty
        ? null
        : jsonDecode(rows.single['value_json'] as String);
  }

  void writeSetting(String key, Object? value) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _transaction(() {
      final clock = _nextCounter('logical_clock');
      _db.execute('''
        INSERT INTO settings (key, value_json, logical_clock, device_id, updated_at_ms)
        VALUES (?, ?, ?, ?, ?)
        ON CONFLICT(key) DO UPDATE SET
          value_json = excluded.value_json,
          logical_clock = excluded.logical_clock,
          device_id = excluded.device_id,
          updated_at_ms = excluded.updated_at_ms
      ''', [key, jsonEncode(value), clock, deviceId, now]);
    });
  }

  /// Only an opaque video ID and playback times enter the encrypted sync
  /// payload. Media, filenames, R2 keys, and access tokens stay on-device.
  Map<String, dynamic> videoProgress() {
    final progress = <String, dynamic>{};
    for (final row in _db.select(
        "SELECT key, value_json FROM settings WHERE key LIKE 'video_progress:%'")) {
      final id = (row['key'] as String).substring('video_progress:'.length);
      if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(id)) continue;
      try {
        final value = jsonDecode(row['value_json'] as String);
        if (value is Map && value['position'] is num &&
            value['duration'] is num && value['updatedAt'] is String) {
          progress[id] = Map<String, dynamic>.from(value);
        }
      } catch (_) { /* Ignore a damaged individual progress record. */ }
    }
    return progress;
  }

  bool saveVideoProgress(String id, Map<String, dynamic> record) {
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(id)) return false;
    final position = record['position'];
    final duration = record['duration'];
    final updated = DateTime.tryParse('${record['updatedAt']}')?.toUtc();
    if (position is! num || duration is! num || duration <= 0 ||
        position < 0 || position > duration || updated == null) {
      return false;
    }
    final key = 'video_progress:$id';
    final current = readSetting(key);
    if (current is Map) {
      final previous = DateTime.tryParse('${current['updatedAt']}')?.toUtc();
      if (previous != null && !updated.isAfter(previous)) return false;
    }
    final safe = <String, Object>{
      'position': position.toInt(), 'duration': duration.toInt(),
      'updatedAt': updated.toIso8601String(),
    };
    _transaction(() {
      final clock = _nextCounter('logical_clock');
      _db.execute('''
        INSERT INTO settings (key, value_json, logical_clock, device_id, updated_at_ms)
        VALUES (?, ?, ?, ?, ?)
        ON CONFLICT(key) DO UPDATE SET value_json = excluded.value_json,
          logical_clock = excluded.logical_clock, device_id = excluded.device_id,
          updated_at_ms = excluded.updated_at_ms
      ''', [key, jsonEncode(safe), clock, deviceId, updated.millisecondsSinceEpoch]);
      _queueEvent(eventId: _uuid.v4(), entityType: 'video_progress',
          entityId: id, operation: 'upsert', logicalClock: clock,
          payload: safe);
    });
    return true;
  }

  Object? readLocalSecurity(String key) {
    final rows = _db.select(
      'SELECT value_json FROM local_security WHERE key = ?',
      [key],
    );
    return rows.isEmpty
        ? null
        : jsonDecode(rows.single['value_json'] as String);
  }

  void writeLocalSecurity(String key, Object? value) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _db.execute('''
      INSERT INTO local_security (key, value_json, updated_at_ms)
      VALUES (?, ?, ?)
      ON CONFLICT(key) DO UPDATE SET
        value_json = excluded.value_json,
        updated_at_ms = excluded.updated_at_ms
    ''', [key, jsonEncode(value), now]);
  }

  void deleteLocalSecurity(String key) {
    _db.execute('DELETE FROM local_security WHERE key = ?', [key]);
  }

  ActivationSnapshot activationSnapshot() {
    final rows = _db.select('''
      SELECT status, license_id, license_label, device_id, last_verified_at_ms,
        next_verification_at_ms, grace_ends_at_ms
      FROM activation_cache WHERE id = 1
    ''');
    if (rows.isEmpty) return const ActivationSnapshot.notConfigured();
    final row = rows.single;
    DateTime? date(Object? value) => value == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch((value as num).toInt());
    final status = switch (row['status'] as String) {
      'active' => ActivationStatus.active,
      'grace' => ActivationStatus.grace,
      'suspended' => ActivationStatus.suspended,
      'revoked' => ActivationStatus.revoked,
      'expired' => ActivationStatus.expired,
      _ => ActivationStatus.notConfigured,
    };
    final snapshot = ActivationSnapshot(
      status: status,
      licenseId: row['license_id'] as String?,
      licenseLabel: row['license_label'] as String?,
      deviceId: row['device_id'] as String?,
      lastVerifiedAt: date(row['last_verified_at_ms']),
      nextVerificationAt: date(row['next_verification_at_ms']),
      graceEndsAt: date(row['grace_ends_at_ms']),
    );
    if (snapshot.isUsable &&
        snapshot.graceEndsAt != null &&
        !snapshot.graceEndsAt!.isAfter(DateTime.now().toUtc())) {
      return ActivationSnapshot(
        status: ActivationStatus.expired,
        licenseId: snapshot.licenseId,
        licenseLabel: snapshot.licenseLabel,
        deviceId: snapshot.deviceId,
        lastVerifiedAt: snapshot.lastVerifiedAt,
        nextVerificationAt: snapshot.nextVerificationAt,
        graceEndsAt: snapshot.graceEndsAt,
      );
    }
    return snapshot;
  }

  void writeActivationSnapshot(ActivationSnapshot snapshot) {
    final now = DateTime.now().millisecondsSinceEpoch;
    int? milliseconds(DateTime? value) => value?.millisecondsSinceEpoch;
    final status = switch (snapshot.status) {
      ActivationStatus.active => 'active',
      ActivationStatus.grace => 'grace',
      ActivationStatus.revoked => 'revoked',
      ActivationStatus.suspended => 'suspended',
      ActivationStatus.expired => 'expired',
      ActivationStatus.notConfigured => 'not_configured',
    };
    _db.execute('''
      INSERT INTO activation_cache (
        id, status, license_id, license_label, device_id,
        last_verified_at_ms, next_verification_at_ms, grace_ends_at_ms,
        updated_at_ms
      ) VALUES (1, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        status = excluded.status,
        license_id = excluded.license_id,
        license_label = excluded.license_label,
        device_id = excluded.device_id,
        last_verified_at_ms = excluded.last_verified_at_ms,
        next_verification_at_ms = excluded.next_verification_at_ms,
        grace_ends_at_ms = excluded.grace_ends_at_ms,
        updated_at_ms = excluded.updated_at_ms
    ''', [
      status,
      snapshot.licenseId,
      snapshot.licenseLabel,
      snapshot.deviceId,
      milliseconds(snapshot.lastVerifiedAt),
      milliseconds(snapshot.nextVerificationAt),
      milliseconds(snapshot.graceEndsAt),
      now,
    ]);
  }

  Map<String, Object?> exportCloudSyncPayload() {
    final payload = exportBackupPayload();
    final tables = Map<String, Object?>.from(payload['tables']! as Map);
    tables['sync_outbox'] = <Object?>[];
    tables['sync_checkpoint'] = <Object?>[];
    return {...payload, 'format': 'neo-qbank-user-data', 'tables': tables};
  }

  /// Merge progress for installed packages, leaving other packages available
  /// in the remote record for a later import of the exact content package.
  /// A partially applied record must never be checkpointed by the caller.
  bool importCompatibleCloudSyncPayload(Map<String, Object?> payload) {
    if (payload['format'] != 'neo-qbank-user-data' ||
        payload['format_version'] != 1 || payload['tables'] is! Map) {
      throw const BackupException('Unsupported NEO-QBANK backup payload.');
    }
    final tables = Map<String, Object?>.from(payload['tables']! as Map);
    final localPackages = _db
        .select('SELECT package_id FROM content_packages')
        .map((row) => row['package_id'] as String)
        .toSet();
    final remoteIds = payload['content_package_ids'];
    if (remoteIds is! List || remoteIds.any((id) => id is! String)) {
      throw const BackupException('Cloud progress is missing its content package manifest.');
    }
    final remoteBySlot = <int, Set<String>>{};
    for (final id in remoteIds.cast<String>()) {
      final slot = _packageSlot(id);
      if (slot != null) remoteBySlot.putIfAbsent(slot, () => {}).add(id);
    }
    bool matchesQuestion(Object? value) {
      if (value is! int || value < 0) return false;
      final packages = remoteBySlot[value ~/ 100000000];
      // Every possible source in a slot must be present before its question
      // state can be applied, since older payloads key marks by question ID.
      return packages != null && packages.isNotEmpty &&
          packages.every(localPackages.contains);
    }
    List<Map<String, Object?>> rows(String name, int limit) =>
        _backupRows(tables, name, limit);
    final remoteReset = rows('settings', 10000)
        .where((row) => row['key'] == _studyResetKey)
        .map((row) => jsonDecode(row['value_json'] as String))
        .whereType<int>()
        .fold<int>(0, (latest, value) => value > latest ? value : latest);
    final localReset = (readSetting(_studyResetKey) as num?)?.toInt() ?? 0;
    if (remoteReset > localReset) {
      _transaction(() => _clearStudyHistoryBefore(remoteReset));
    }
    final reset = remoteReset > localReset ? remoteReset : localReset;
    final sessions = rows('sessions', 100000);
    final liveSessions = sessions.where((row) =>
        (row['started_at_ms'] as num).toInt() > reset).toList();
    final liveIds = liveSessions.map((row) => row['id']).toSet();
    final compatibleSessions = liveSessions.where((row) =>
        row['content_package_id'] is String &&
        localPackages.contains(row['content_package_id'])).toList();
    final sessionIds = compatibleSessions.map((row) => row['id']).toSet();
    final sessionQuestions = rows('session_questions', 1000000)
        .where((row) => liveIds.contains(row['session_id'])).toList();
    final compatibleQuestions = sessionQuestions.where((row) =>
        sessionIds.contains(row['session_id']) &&
        matchesQuestion(row['question_id'])).toList();
    final attempts = rows('attempts', 2000000).where((row) =>
        (row['answered_at_ms'] as num).toInt() > reset &&
        (row['session_id'] == null || liveIds.contains(row['session_id']))).toList();
    final compatibleAttempts = attempts.where((row) =>
        sessionIds.contains(row['session_id']) &&
        matchesQuestion(row['question_id'])).toList();
    final filtered = <String, List<Map<String, Object?>>>{
      'sessions': compatibleSessions,
      'session_questions': compatibleQuestions,
      'attempts': compatibleAttempts,
    };
    var complete = liveSessions.length == compatibleSessions.length &&
        sessionQuestions.length == compatibleQuestions.length &&
        attempts.length == compatibleAttempts.length;
    for (final entry in <String, int>{
      'question_marks': 500000,
      'notes': 500000,
      'highlights': 2000000,
    }.entries) {
      final source = rows(entry.key, entry.value);
      final compatible = source.where((row) => matchesQuestion(row['question_id'])).toList();
      filtered[entry.key] = compatible;
      complete = complete && source.length == compatible.length;
    }
    importBackupPayload({
      ...payload,
      'tables': {...tables, ...filtered},
    });
    return complete;
  }

  static int? _packageSlot(String id) {
    final kind = id.split(':').first;
    if (kind == 'step1') return 0;
    if (kind.startsWith('assessment-')) {
      return int.tryParse(kind.substring('assessment-'.length));
    }
    if (kind.startsWith('library-')) {
      return int.tryParse(kind.substring('library-'.length));
    }
    return null;
  }

  int get pendingSyncCount => (_db.select('''
    SELECT COUNT(*) AS count FROM sync_outbox WHERE uploaded_at_ms IS NULL
  ''').single['count'] as num).toInt();

  List<String> pendingSyncEventIds() => [
    for (final row in _db.select(
        'SELECT event_id FROM sync_outbox WHERE uploaded_at_ms IS NULL'))
      row['event_id'] as String,
  ];

  int nextCloudSequence() => _nextCounter('cloud_sequence');

  void markPendingSyncUploaded(List<String> eventIds) {
    if (eventIds.isEmpty) return;
    for (var start = 0; start < eventIds.length; start += 400) {
      final batch = eventIds.skip(start).take(400).toList();
      _db.execute(
        'UPDATE sync_outbox SET uploaded_at_ms = ? WHERE uploaded_at_ms IS NULL '
        'AND event_id IN (${List.filled(batch.length, '?').join(',')})',
        [DateTime.now().millisecondsSinceEpoch, ...batch],
      );
    }
  }

  bool hasSyncCheckpoint(String remoteEventId) => _db.select(
        'SELECT 1 FROM sync_checkpoint WHERE remote_event_id = ? LIMIT 1',
        [remoteEventId],
      ).isNotEmpty;

  void recordSyncCheckpoint(String remoteEventId) {
    _db.execute(
      'INSERT OR IGNORE INTO sync_checkpoint (remote_event_id, applied_at_ms) '
      'VALUES (?, ?)',
      [remoteEventId, DateTime.now().millisecondsSinceEpoch],
    );
  }

  DateTime? lastCloudSyncAt() {
    final rows = _db.select(
      "SELECT value_json FROM cloud_sync_state WHERE key = 'last_sync_at'",
    );
    if (rows.isEmpty) return null;
    final value = jsonDecode(rows.single['value_json'] as String);
    return value is String ? DateTime.tryParse(value) : null;
  }

  void recordCloudSyncAt(DateTime value) {
    _db.execute('''
      INSERT INTO cloud_sync_state (key, value_json, updated_at_ms)
      VALUES ('last_sync_at', ?, ?)
      ON CONFLICT(key) DO UPDATE SET value_json = excluded.value_json,
        updated_at_ms = excluded.updated_at_ms
    ''', [
      jsonEncode(value.toUtc().toIso8601String()),
      DateTime.now().millisecondsSinceEpoch,
    ]);
  }

  /// Clears study attempts/sessions while preserving imported content,
  /// notes, marks, device identity, and appearance settings.
  void resetStudyHistory() {
    final now = DateTime.now().millisecondsSinceEpoch;
    _transaction(() {
      final previous = (readSetting(_studyResetKey) as num?)?.toInt() ?? 0;
      final reset = now > previous ? now : previous + 1;
      _db.execute('DELETE FROM attempts');
      _db.execute('DELETE FROM sessions');
      _db.execute('''
        UPDATE question_state SET
          attempts = 0,
          correct_count = 0,
          incorrect_count = 0,
          omitted_count = 0,
          last_answer_id = NULL,
          last_result = NULL,
          last_answered_at_ms = NULL,
          time_spent_seconds = 0,
          updated_at_ms = ?
      ''', [now]);
      _db.execute('DELETE FROM question_state WHERE marked = 0');
      _db.execute(
        "DELETE FROM sync_outbox WHERE entity_type IN ('attempt', 'session')",
      );
      final clock = _nextCounter('logical_clock');
      _db.execute('''
        INSERT INTO settings (key, value_json, logical_clock, device_id, updated_at_ms)
        VALUES (?, ?, ?, ?, ?)
        ON CONFLICT(key) DO UPDATE SET value_json = excluded.value_json,
          logical_clock = excluded.logical_clock, device_id = excluded.device_id,
          updated_at_ms = excluded.updated_at_ms
      ''', [_studyResetKey, jsonEncode(reset), clock, deviceId, reset]);
      _queueEvent(
        eventId: _uuid.v4(), entityType: 'studyReset', entityId: _studyResetKey,
        operation: 'upsert', logicalClock: clock, payload: {'at_ms': reset},
      );
    });
  }

  void _clearStudyHistoryBefore(int reset) {
    _db.execute('''
      DELETE FROM attempts WHERE answered_at_ms <= ? OR session_id IN
        (SELECT id FROM sessions WHERE started_at_ms <= ?)
    ''', [reset, reset]);
    _db.execute('DELETE FROM sessions WHERE started_at_ms <= ?', [reset]);
    _db.execute('''
      UPDATE question_state SET attempts = 0, correct_count = 0,
        incorrect_count = 0, omitted_count = 0, last_answer_id = NULL,
        last_result = NULL, last_answered_at_ms = NULL,
        time_spent_seconds = 0, updated_at_ms = ?
    ''', [reset]);
    _db.execute('DELETE FROM question_state WHERE marked = 0');
    _rebuildQuestionAggregates();
  }

  DashboardStats dashboardStats(int totalQuestions, {
    int slot = 0,
    String? packageId,
  }) {
    final start = slot * 100000000;
    final end = start + 100000000;
    int scalar(String sql) => (_db.select(sql, [start, end]).first.values.first as num).toInt();
    final sessionCount = packageId == null
        ? (_db.select("SELECT COUNT(*) AS count FROM sessions WHERE status = 'completed' "
            "AND content_package_id LIKE 'step1:%'").single['count'] as num).toInt()
        : (_db.select("SELECT COUNT(*) AS count FROM sessions WHERE status = 'completed' "
            'AND content_package_id = ?', [packageId]).single['count'] as num).toInt();
    return DashboardStats(
      totalQuestions: totalQuestions,
      answered: scalar('SELECT COUNT(*) FROM question_state '
          'WHERE question_id >= ? AND question_id < ? AND attempts > 0'),
      correct: scalar('SELECT COALESCE(SUM(correct_count), 0) '
          'FROM question_state WHERE question_id >= ? AND question_id < ?'),
      incorrect: scalar(
          'SELECT COALESCE(SUM(incorrect_count), 0) FROM question_state '
          'WHERE question_id >= ? AND question_id < ?'),
      omitted:
          scalar('SELECT COALESCE(SUM(omitted_count), 0) FROM question_state '
              'WHERE question_id >= ? AND question_id < ?'),
      marked: scalar('SELECT COUNT(*) FROM question_state '
          'WHERE question_id >= ? AND question_id < ? AND marked = 1'),
      sessions: sessionCount,
    );
  }

  Map<String, Object?> exportBackupPayload() {
    List<Map<String, Object?>> rows(String sql) => [
          for (final row in _db.select(sql)) Map<String, Object?>.from(row),
        ];

    return {
      'format': 'neo-qbank-user-data',
      'format_version': 1,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'content_package_ids': [
        for (final row in _db.select('''
          SELECT DISTINCT content_package_id FROM sessions
          UNION SELECT package_id FROM content_packages WHERE active = 1
        ''')) row.values.first as String,
      ],
      'tables': {
        'devices': rows('SELECT * FROM devices'),
        'sessions': rows('SELECT * FROM sessions'),
        'session_questions': rows('SELECT * FROM session_questions'),
        'attempts': rows('SELECT * FROM attempts'),
        'question_marks': rows('''
          SELECT question_id, marked, marked_clock, marked_device_id, updated_at_ms
          FROM question_state WHERE marked = 1 OR marked_clock > 0
        '''),
        'notes': rows('SELECT * FROM notes'),
        'highlights': rows('SELECT * FROM highlights'),
        'settings': rows('''
          SELECT * FROM settings WHERE key <> 'local_device_id'
        '''),
        'sync_outbox': rows('SELECT * FROM sync_outbox'),
        'sync_checkpoint': rows('SELECT * FROM sync_checkpoint'),
      },
    };
  }

  BackupImportSummary importBackupPayload(Map<String, Object?> payload) {
    if (payload['format'] != 'neo-qbank-user-data' ||
        payload['format_version'] != 1) {
      throw const BackupException('Unsupported NEO-QBANK backup payload.');
    }
    final rawTables = payload['tables'];
    if (rawTables is! Map) {
      throw const BackupException('The backup table manifest is missing.');
    }
    final tables = Map<String, Object?>.from(rawTables);
    final devices = _backupRows(tables, 'devices', 1000);
    final sessions = _backupRows(tables, 'sessions', 100000);
    final sessionQuestions = _backupRows(tables, 'session_questions', 1000000);
    final attempts = _backupRows(tables, 'attempts', 2000000);
    final marks = _backupRows(tables, 'question_marks', 500000);
    final notes = _backupRows(tables, 'notes', 500000);
    final highlights = _backupRows(tables, 'highlights', 2000000);
    final settings = _backupRows(tables, 'settings', 10000);
    final outbox = _backupRows(tables, 'sync_outbox', 2000000);
    final checkpoints = _backupRows(tables, 'sync_checkpoint', 2000000);

    final localPackages = _db
        .select('SELECT package_id FROM content_packages')
        .map((row) => row['package_id'] as String)
        .toSet();
    final requiredPackages = sessions
        .map((row) => row['content_package_id'])
        .whereType<String>()
        .toSet();
    if (requiredPackages.difference(localPackages).isNotEmpty) {
      throw const BackupException(
        'Import the matching content package on this device before restoring its progress.',
      );
    }

    final attemptsBefore = _scalar('SELECT COUNT(*) FROM attempts');
    final sessionsBefore = _scalar('SELECT COUNT(*) FROM sessions');
    _transaction(() {
      for (final row in devices) {
        _db.execute('''
          INSERT OR IGNORE INTO devices (
            id, label, platform, created_at_ms, last_seen_at_ms, revoked_at_ms
          ) VALUES (?, ?, ?, ?, ?, ?)
        ''', [
          row['id'],
          row['label'],
          row['platform'],
          row['created_at_ms'],
          row['last_seen_at_ms'],
          row['revoked_at_ms'],
        ]);
      }
      for (final row in sessions) {
        _db.execute('''
          INSERT INTO sessions (
            id, mode, status, filter_json, content_package_id, started_at_ms,
            ended_at_ms, elapsed_seconds, current_position, device_id,
            created_at_ms, updated_at_ms
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
          ON CONFLICT(id) DO UPDATE SET
            status = excluded.status,
            ended_at_ms = excluded.ended_at_ms,
            elapsed_seconds = excluded.elapsed_seconds,
            current_position = excluded.current_position,
            updated_at_ms = excluded.updated_at_ms
          WHERE excluded.updated_at_ms > sessions.updated_at_ms
        ''', [
          row['id'],
          row['mode'],
          row['status'],
          row['filter_json'],
          row['content_package_id'],
          row['started_at_ms'],
          row['ended_at_ms'],
          row['elapsed_seconds'],
          row['current_position'],
          row['device_id'],
          row['created_at_ms'],
          row['updated_at_ms'],
        ]);
      }
      for (final row in sessionQuestions) {
        _db.execute('''
          INSERT INTO session_questions (
            session_id, position, question_id, selected_answer_id, result,
            time_spent_seconds, marked_snapshot, submitted_at_ms
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
          ON CONFLICT(session_id, position) DO UPDATE SET
            selected_answer_id = excluded.selected_answer_id,
            result = excluded.result,
            time_spent_seconds = excluded.time_spent_seconds,
            marked_snapshot = excluded.marked_snapshot,
            submitted_at_ms = excluded.submitted_at_ms
          WHERE COALESCE(excluded.submitted_at_ms, 0) >
                COALESCE(session_questions.submitted_at_ms, 0)
        ''', [
          row['session_id'],
          row['position'],
          row['question_id'],
          row['selected_answer_id'],
          row['result'],
          row['time_spent_seconds'],
          row['marked_snapshot'],
          row['submitted_at_ms'],
        ]);
      }
      for (final row in attempts) {
        _db.execute('''
          INSERT OR IGNORE INTO attempts (
            id, question_id, session_id, selected_answer_id, correct_answer_id,
            result, answered_at_ms, time_spent_seconds, origin_device_id,
            origin_sequence, content_version
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ''', [
          row['id'],
          row['question_id'],
          row['session_id'],
          row['selected_answer_id'],
          row['correct_answer_id'],
          row['result'],
          row['answered_at_ms'],
          row['time_spent_seconds'],
          row['origin_device_id'],
          row['origin_sequence'],
          row['content_version'],
        ]);
      }
      for (final row in marks) {
        _db.execute('''
          INSERT INTO question_state (
            question_id, marked, marked_clock, marked_device_id, updated_at_ms
          ) VALUES (?, ?, ?, ?, ?)
          ON CONFLICT(question_id) DO UPDATE SET
            marked = excluded.marked,
            marked_clock = excluded.marked_clock,
            marked_device_id = excluded.marked_device_id,
            updated_at_ms = MAX(question_state.updated_at_ms, excluded.updated_at_ms)
          WHERE excluded.marked_clock > question_state.marked_clock
             OR (excluded.marked_clock = question_state.marked_clock
                 AND COALESCE(excluded.marked_device_id, '') >
                     COALESCE(question_state.marked_device_id, ''))
        ''', [
          row['question_id'],
          row['marked'],
          row['marked_clock'],
          row['marked_device_id'],
          row['updated_at_ms'],
        ]);
      }
      for (final row in notes) {
        _db.execute('''
          INSERT INTO notes (
            id, question_id, body, revision, logical_clock, device_id,
            created_at_ms, updated_at_ms, deleted_at_ms
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
          ON CONFLICT(question_id) DO UPDATE SET
            id = excluded.id,
            body = excluded.body,
            revision = excluded.revision,
            logical_clock = excluded.logical_clock,
            device_id = excluded.device_id,
            updated_at_ms = excluded.updated_at_ms,
            deleted_at_ms = excluded.deleted_at_ms
          WHERE excluded.logical_clock > notes.logical_clock
             OR (excluded.logical_clock = notes.logical_clock
                 AND excluded.device_id > notes.device_id)
        ''', [
          row['id'],
          row['question_id'],
          row['body'],
          row['revision'],
          row['logical_clock'],
          row['device_id'],
          row['created_at_ms'],
          row['updated_at_ms'],
          row['deleted_at_ms'],
        ]);
      }
      for (final row in highlights) {
        _db.execute('''
          INSERT INTO highlights (
            id, question_id, field, start_offset, end_offset,
            selected_text_hash, color_argb, logical_clock, device_id,
            created_at_ms, updated_at_ms, deleted_at_ms
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
          ON CONFLICT(id) DO UPDATE SET
            logical_clock = excluded.logical_clock,
            device_id = excluded.device_id,
            updated_at_ms = excluded.updated_at_ms,
            deleted_at_ms = excluded.deleted_at_ms
          WHERE excluded.logical_clock > highlights.logical_clock
             OR (excluded.logical_clock = highlights.logical_clock
                 AND excluded.device_id > highlights.device_id)
        ''', [
          row['id'],
          row['question_id'],
          row['field'],
          row['start_offset'],
          row['end_offset'],
          row['selected_text_hash'],
          row['color_argb'],
          row['logical_clock'],
          row['device_id'],
          row['created_at_ms'],
          row['updated_at_ms'],
          row['deleted_at_ms'],
        ]);
      }
      for (final row in settings) {
        if (row['key'] == 'local_device_id') continue;
        _db.execute('''
          INSERT INTO settings (key, value_json, logical_clock, device_id, updated_at_ms)
          VALUES (?, ?, ?, ?, ?)
          ON CONFLICT(key) DO UPDATE SET
            value_json = excluded.value_json,
            logical_clock = excluded.logical_clock,
            device_id = excluded.device_id,
            updated_at_ms = excluded.updated_at_ms
          WHERE (settings.key LIKE 'video_progress:%' AND
                 (excluded.updated_at_ms > settings.updated_at_ms OR
                  (excluded.updated_at_ms = settings.updated_at_ms AND
                   excluded.device_id > settings.device_id)))
             OR (settings.key = 'study_reset_at_ms' AND
                 CAST(excluded.value_json AS INTEGER) >
                 CAST(settings.value_json AS INTEGER))
             OR (settings.key NOT LIKE 'video_progress:%' AND
                 settings.key <> 'study_reset_at_ms' AND
                 (excluded.logical_clock > settings.logical_clock OR
                  (excluded.logical_clock = settings.logical_clock AND
                   excluded.device_id > settings.device_id)))
        ''', [
          row['key'],
          row['value_json'],
          row['logical_clock'],
          row['device_id'],
          row['updated_at_ms'],
        ]);
      }
      for (final row in outbox) {
        _db.execute('''
          INSERT OR IGNORE INTO sync_outbox (
            event_id, entity_type, entity_id, operation, logical_clock,
            payload_json, created_at_ms, attempt_count, next_attempt_at_ms,
            uploaded_at_ms
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ''', [
          row['event_id'],
          row['entity_type'],
          row['entity_id'],
          row['operation'],
          row['logical_clock'],
          row['payload_json'],
          row['created_at_ms'],
          row['attempt_count'],
          row['next_attempt_at_ms'],
          row['uploaded_at_ms'],
        ]);
      }
      for (final row in checkpoints) {
        _db.execute(
          'INSERT OR IGNORE INTO sync_checkpoint '
          '(remote_event_id, applied_at_ms) VALUES (?, ?)',
          [row['remote_event_id'], row['applied_at_ms']],
        );
      }
      _rebuildQuestionAggregates();
      final maximumSequence = _db.select('''
        SELECT COALESCE(MAX(origin_sequence), 0) AS maximum
        FROM attempts WHERE origin_device_id = ?
      ''', [deviceId]).single['maximum'] as num;
      _db.execute('''
        INSERT INTO app_counters (key, value) VALUES ('origin_sequence', ?)
        ON CONFLICT(key) DO UPDATE SET value = MAX(value, excluded.value)
      ''', [maximumSequence.toInt()]);
      final maximumClock = _db.select('''
        SELECT COALESCE(MAX(value), 0) AS maximum FROM (
          SELECT logical_clock AS value FROM notes
          UNION ALL SELECT logical_clock FROM highlights
          UNION ALL SELECT logical_clock FROM settings
          UNION ALL SELECT marked_clock FROM question_state
          UNION ALL SELECT logical_clock FROM sync_outbox
        )
      ''').single['maximum'] as num;
      _db.execute('''
        INSERT INTO app_counters (key, value) VALUES ('logical_clock', ?)
        ON CONFLICT(key) DO UPDATE SET value = MAX(value, excluded.value)
      ''', [maximumClock.toInt()]);
    });
    return BackupImportSummary(
      attemptsAdded: _scalar('SELECT COUNT(*) FROM attempts') - attemptsBefore,
      sessionsAdded: _scalar('SELECT COUNT(*) FROM sessions') - sessionsBefore,
      notesMerged: notes.length,
      marksMerged: marks.length,
    );
  }

  List<Map<String, Object?>> _backupRows(
    Map<String, Object?> tables,
    String name,
    int maximum,
  ) {
    final raw = tables[name];
    if (raw is! List) throw BackupException('Backup table $name is missing.');
    if (raw.length > maximum) {
      throw BackupException('Backup table $name exceeds the supported size.');
    }
    return [
      for (final item in raw)
        if (item is Map<String, Object?>)
          item
        else if (item is Map)
          Map<String, Object?>.from(item)
        else
          throw BackupException(
            'Backup table $name contains an invalid row.',
          ),
    ];
  }

  void _rebuildQuestionAggregates() {
    final aggregates = <int, _QuestionAggregate>{};
    for (final row in _db.select('''
      SELECT question_id, selected_answer_id, result, answered_at_ms,
             time_spent_seconds
      FROM attempts ORDER BY question_id, answered_at_ms, id
    ''')) {
      final questionId = (row['question_id'] as num).toInt();
      final aggregate =
          aggregates.putIfAbsent(questionId, _QuestionAggregate.new);
      aggregate.attempts++;
      final result = row['result'] as String;
      if (result == 'correct') {
        aggregate.correct++;
      } else if (result == 'incorrect') {
        aggregate.incorrect++;
      } else {
        aggregate.omitted++;
      }
      aggregate.lastAnswerId = (row['selected_answer_id'] as num?)?.toInt();
      aggregate.lastResult = result;
      aggregate.lastAnsweredAtMs = (row['answered_at_ms'] as num).toInt();
      aggregate.timeSpentSeconds += (row['time_spent_seconds'] as num).toInt();
    }
    for (final entry in aggregates.entries) {
      final value = entry.value;
      _db.execute('''
        INSERT INTO question_state (
          question_id, attempts, correct_count, incorrect_count, omitted_count,
          last_answer_id, last_result, last_answered_at_ms,
          time_spent_seconds, updated_at_ms
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(question_id) DO UPDATE SET
          attempts = excluded.attempts,
          correct_count = excluded.correct_count,
          incorrect_count = excluded.incorrect_count,
          omitted_count = excluded.omitted_count,
          last_answer_id = excluded.last_answer_id,
          last_result = excluded.last_result,
          last_answered_at_ms = excluded.last_answered_at_ms,
          time_spent_seconds = excluded.time_spent_seconds,
          updated_at_ms = MAX(question_state.updated_at_ms, excluded.updated_at_ms)
      ''', [
        entry.key,
        value.attempts,
        value.correct,
        value.incorrect,
        value.omitted,
        value.lastAnswerId,
        value.lastResult,
        value.lastAnsweredAtMs,
        value.timeSpentSeconds,
        value.lastAnsweredAtMs,
      ]);
    }
  }

  int _scalar(String sql) =>
      (_db.select(sql).first.values.first as num).toInt();

  Set<int> questionIdsForPool(QuestionPool pool) {
    final query = switch (pool) {
      QuestionPool.all || QuestionPool.unused => null,
      QuestionPool.incorrect =>
        "SELECT question_id FROM question_state WHERE last_result = 'incorrect'",
      QuestionPool.marked =>
        'SELECT question_id FROM question_state WHERE marked = 1',
      QuestionPool.answered =>
        'SELECT question_id FROM question_state WHERE attempts > 0',
    };
    if (query == null) return const {};
    return _db
        .select(query)
        .map((row) => (row['question_id'] as num).toInt())
        .toSet();
  }

  Set<int> answeredQuestionIds() => _db
      .select('SELECT question_id FROM question_state WHERE attempts > 0')
      .map((row) => (row['question_id'] as num).toInt())
      .toSet();

  /// Returns the last recorded result for a question, if it has been attempted.
  String? lastResultFor(int questionId) {
    final rows = _db.select(
      'SELECT last_result FROM question_state WHERE question_id = ?',
      [questionId],
    );
    if (rows.isEmpty) return null;
    return rows.single['last_result'] as String?;
  }

  String createSession({
    required TestConfiguration configuration,
    required List<int> questionIds,
    required String contentPackageId,
  }) {
    final id = _uuid.v4();
    // A session opened immediately after a reset must be newer than the
    // shared reset boundary even when both operations share one millisecond.
    final reset = (readSetting(_studyResetKey) as num?)?.toInt() ?? 0;
    final current = DateTime.now().millisecondsSinceEpoch;
    final now = current > reset ? current : reset + 1;
    _transaction(() {
      _db.execute('''
        INSERT INTO sessions (
          id, mode, status, filter_json, content_package_id, started_at_ms,
          elapsed_seconds, current_position, device_id, created_at_ms, updated_at_ms
        ) VALUES (?, ?, 'active', ?, ?, ?, 0, 0, ?, ?, ?)
      ''', [
        id,
        configuration.mode.name,
        jsonEncode(configuration.toJson()),
        contentPackageId,
        now,
        deviceId,
        now,
        now,
      ]);
      final statement = _db.prepare('''
        INSERT INTO session_questions (session_id, position, question_id)
        VALUES (?, ?, ?)
      ''');
      try {
        for (var i = 0; i < questionIds.length; i++) {
          statement.execute([id, i, questionIds[i]]);
        }
      } finally {
        statement.dispose();
      }
      _queueSessionChange(id);
    });
    return id;
  }

  StudySession loadSession(String sessionId) {
    final row = _db.select(
      'SELECT mode, status, current_position, elapsed_seconds '
      'FROM sessions WHERE id = ?',
      [sessionId],
    ).single;
    final questions = _db.select('''
      SELECT question_id, result FROM session_questions
      WHERE session_id = ? ORDER BY position
    ''', [sessionId]);
    return StudySession(
      id: sessionId,
      mode: StudyMode.values.byName(row['mode'] as String),
      status: row['status'] as String,
      questionIds: [
        for (final question in questions)
          (question['question_id'] as num).toInt(),
      ],
      currentPosition: (row['current_position'] as num).toInt(),
      elapsedSeconds: (row['elapsed_seconds'] as num).toInt(),
      submittedResults: {
        for (final question in questions)
          if (question['result'] != null)
            (question['question_id'] as num).toInt():
                question['result'] as String,
      },
    );
  }

  void updateSessionElapsed(String sessionId, int elapsedSeconds) {
    _db.execute(
      'UPDATE sessions SET elapsed_seconds = ?, updated_at_ms = ? '
      'WHERE id = ? AND status != \'completed\'',
      [elapsedSeconds, DateTime.now().millisecondsSinceEpoch, sessionId],
    );
  }

  int _nextSessionUpdateMs(String sessionId) {
    final rows = _db.select(
      'SELECT updated_at_ms FROM sessions WHERE id = ?', [sessionId],
    );
    final previous = rows.isEmpty ? 0 : (rows.single['updated_at_ms'] as num).toInt();
    final now = DateTime.now().millisecondsSinceEpoch;
    return now > previous ? now : previous + 1;
  }

  int? selectedAnswer(String sessionId, int position) {
    final value = _db.select(
      'SELECT selected_answer_id FROM session_questions '
      'WHERE session_id = ? AND position = ?',
      [sessionId, position],
    ).single['selected_answer_id'];
    return (value as num?)?.toInt();
  }

  void setSessionPosition(String sessionId, int position) {
    _transaction(() {
      final updatedAt = _nextSessionUpdateMs(sessionId);
      _db.execute(
        'UPDATE sessions SET current_position = ?, updated_at_ms = ? WHERE id = ?',
        [position, updatedAt, sessionId],
      );
      _queueSessionChange(sessionId);
    });
  }

  void submitAnswer({
    required String sessionId,
    required int position,
    required int questionId,
    required int selectedAnswerId,
    required int correctAnswerId,
    required int timeSpentSeconds,
    required String contentVersion,
  }) {
    final existing = _db.select(
      'SELECT result FROM session_questions WHERE session_id = ? AND position = ?',
      [sessionId, position],
    ).single['result'];
    if (existing != null) return;
    final reset = (readSetting(_studyResetKey) as num?)?.toInt() ?? 0;
    final current = DateTime.now().millisecondsSinceEpoch;
    final now = current > reset ? current : reset + 1;
    final updatedAt = _nextSessionUpdateMs(sessionId);
    final result =
        selectedAnswerId == correctAnswerId ? 'correct' : 'incorrect';
    _transaction(() {
      _appendAttempt(
        sessionId: sessionId,
        questionId: questionId,
        selectedAnswerId: selectedAnswerId,
        correctAnswerId: correctAnswerId,
        result: result,
        answeredAt: now,
        timeSpentSeconds: timeSpentSeconds,
        contentVersion: contentVersion,
      );
      _db.execute('''
        UPDATE session_questions SET selected_answer_id = ?, result = ?,
          time_spent_seconds = ?, submitted_at_ms = ?
        WHERE session_id = ? AND position = ?
      ''', [
        selectedAnswerId,
        result,
        timeSpentSeconds,
        now,
        sessionId,
        position
      ]);
      _db.execute('''
        UPDATE sessions SET current_position = ?, updated_at_ms = ? WHERE id = ?
      ''', [position, updatedAt, sessionId]);
    });
  }

  void finishSession({
    required String sessionId,
    required Map<int, int> correctAnswers,
    required String contentVersion,
    required int elapsedSeconds,
  }) {
    final reset = (readSetting(_studyResetKey) as num?)?.toInt() ?? 0;
    final current = DateTime.now().millisecondsSinceEpoch;
    final now = current > reset ? current : reset + 1;
    final updatedAt = _nextSessionUpdateMs(sessionId);
    _transaction(() {
      final omitted = _db.select('''
        SELECT position, question_id FROM session_questions
        WHERE session_id = ? AND result IS NULL
      ''', [sessionId]);
      for (final row in omitted) {
        final questionId = (row['question_id'] as num).toInt();
        _appendAttempt(
          sessionId: sessionId,
          questionId: questionId,
          selectedAnswerId: null,
          correctAnswerId: correctAnswers[questionId]!,
          result: 'omitted',
          answeredAt: now,
          timeSpentSeconds: 0,
          contentVersion: contentVersion,
        );
        _db.execute('''
          UPDATE session_questions SET result = 'omitted', submitted_at_ms = ?
          WHERE session_id = ? AND position = ?
        ''', [now, sessionId, (row['position'] as num).toInt()]);
      }
      _db.execute('''
        UPDATE sessions SET status = 'completed', ended_at_ms = ?,
          elapsed_seconds = ?, updated_at_ms = ? WHERE id = ?
      ''', [now, elapsedSeconds, updatedAt, sessionId]);
      _queueSessionChange(sessionId);
    });
  }

  void _queueSessionChange(String sessionId) {
    _queueEvent(
      eventId: _uuid.v4(), entityType: 'session', entityId: sessionId,
      operation: 'upsert', logicalClock: _nextCounter('logical_clock'),
      payload: {'session_id': sessionId},
    );
  }

  void _appendAttempt({
    required String sessionId,
    required int questionId,
    required int? selectedAnswerId,
    required int correctAnswerId,
    required String result,
    required int answeredAt,
    required int timeSpentSeconds,
    required String contentVersion,
  }) {
    final attemptId = _uuid.v4();
    final sequence = _nextCounter('origin_sequence');
    _db.execute('''
      INSERT INTO attempts (
        id, question_id, session_id, selected_answer_id, correct_answer_id,
        result, answered_at_ms, time_spent_seconds, origin_device_id,
        origin_sequence, content_version
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    ''', [
      attemptId,
      questionId,
      sessionId,
      selectedAnswerId,
      correctAnswerId,
      result,
      answeredAt,
      timeSpentSeconds,
      deviceId,
      sequence,
      contentVersion,
    ]);
    final correctDelta = result == 'correct' ? 1 : 0;
    final incorrectDelta = result == 'incorrect' ? 1 : 0;
    final omittedDelta = result == 'omitted' ? 1 : 0;
    _db.execute('''
      INSERT INTO question_state (
        question_id, attempts, correct_count, incorrect_count, omitted_count,
        last_answer_id, last_result, last_answered_at_ms, time_spent_seconds,
        updated_at_ms
      ) VALUES (?, 1, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(question_id) DO UPDATE SET
        attempts = attempts + 1,
        correct_count = correct_count + excluded.correct_count,
        incorrect_count = incorrect_count + excluded.incorrect_count,
        omitted_count = omitted_count + excluded.omitted_count,
        last_answer_id = excluded.last_answer_id,
        last_result = excluded.last_result,
        last_answered_at_ms = excluded.last_answered_at_ms,
        time_spent_seconds = time_spent_seconds + excluded.time_spent_seconds,
        updated_at_ms = excluded.updated_at_ms
    ''', [
      questionId,
      correctDelta,
      incorrectDelta,
      omittedDelta,
      selectedAnswerId,
      result,
      answeredAt,
      timeSpentSeconds,
      answeredAt,
    ]);
    _queueEvent(
      eventId: attemptId,
      entityType: 'attempt',
      entityId: attemptId,
      operation: 'append',
      logicalClock: sequence,
      payload: {
        'question_id': questionId,
        'result': result,
        'answered_at_ms': answeredAt,
      },
    );
  }

  bool isMarked(int questionId) {
    final rows = _db.select(
      'SELECT marked FROM question_state WHERE question_id = ?',
      [questionId],
    );
    return rows.isNotEmpty && (rows.single['marked'] as num).toInt() == 1;
  }

  bool toggleMarked(int questionId) {
    final marked = !isMarked(questionId);
    final now = DateTime.now().millisecondsSinceEpoch;
    _transaction(() {
      final clock = _nextCounter('logical_clock');
      _db.execute('''
        INSERT INTO question_state (question_id, marked, marked_clock,
          marked_device_id, updated_at_ms)
        VALUES (?, ?, ?, ?, ?)
        ON CONFLICT(question_id) DO UPDATE SET marked = excluded.marked,
          marked_clock = excluded.marked_clock,
          marked_device_id = excluded.marked_device_id,
          updated_at_ms = excluded.updated_at_ms
      ''', [questionId, marked ? 1 : 0, clock, deviceId, now]);
      _queueEvent(
        eventId: _uuid.v4(),
        entityType: 'questionState',
        entityId: questionId.toString(),
        operation: 'upsert',
        logicalClock: clock,
        payload: {'question_id': questionId, 'marked': marked},
      );
    });
    return marked;
  }

  String? noteFor(int questionId) {
    final rows = _db.select(
      'SELECT body FROM notes WHERE question_id = ? AND deleted_at_ms IS NULL',
      [questionId],
    );
    return rows.isEmpty ? null : rows.single['body'] as String;
  }

  void saveNote(int questionId, String body) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _transaction(() {
      final clock = _nextCounter('logical_clock');
      final existing = _db.select(
          'SELECT id, revision FROM notes WHERE question_id = ?', [questionId]);
      final id =
          existing.isEmpty ? _uuid.v4() : existing.single['id'] as String;
      final revision = existing.isEmpty
          ? 1
          : (existing.single['revision'] as num).toInt() + 1;
      _db.execute('''
        INSERT INTO notes (id, question_id, body, revision, logical_clock,
          device_id, created_at_ms, updated_at_ms, deleted_at_ms)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, NULL)
        ON CONFLICT(question_id) DO UPDATE SET body = excluded.body,
          revision = excluded.revision, logical_clock = excluded.logical_clock,
          device_id = excluded.device_id, updated_at_ms = excluded.updated_at_ms,
          deleted_at_ms = NULL
      ''', [id, questionId, body, revision, clock, deviceId, now, now]);
      _queueEvent(
        eventId: _uuid.v4(),
        entityType: 'note',
        entityId: id,
        operation: 'upsert',
        logicalClock: clock,
        payload: {
          'question_id': questionId,
          'revision': revision,
          'body': body
        },
      );
    });
  }

  List<NoteSummary> notes() => [
        for (final row in _db.select('''
          SELECT question_id, body, updated_at_ms FROM notes
          WHERE deleted_at_ms IS NULL ORDER BY updated_at_ms DESC
        '''))
          NoteSummary(
            questionId: (row['question_id'] as num).toInt(),
            body: row['body'] as String,
            updatedAt: DateTime.fromMillisecondsSinceEpoch(
              (row['updated_at_ms'] as num).toInt(),
            ),
          ),
      ];

  Map<int, (int correct, int incorrect)> performanceByQuestion() => {
        for (final row in _db.select('''
          SELECT question_id, correct_count, incorrect_count FROM question_state
          WHERE correct_count > 0 OR incorrect_count > 0
        '''))
          (row['question_id'] as num).toInt(): (
            (row['correct_count'] as num).toInt(),
            (row['incorrect_count'] as num).toInt(),
          ),
      };

  List<AttemptPerformance> performanceAttempts({String? sessionId}) {
    final rows = sessionId == null
        ? _db.select('''
            SELECT question_id, session_id, result
            FROM attempts ORDER BY answered_at_ms, id
          ''')
        : _db.select('''
            SELECT question_id, session_id, result
            FROM attempts WHERE session_id = ? ORDER BY answered_at_ms, id
          ''', [sessionId]);
    return [
      for (final row in rows)
        AttemptPerformance(
          questionId: (row['question_id'] as num).toInt(),
          sessionId: row['session_id'] as String?,
          result: row['result'] as String,
        ),
    ];
  }

  List<SessionSummary> sessions({int limit = 100}) => [
        for (final row in _db.select('''
          SELECT s.id, s.mode, s.status, s.started_at_ms, s.ended_at_ms,
            s.current_position, COUNT(sq.question_id) AS question_count,
            SUM(CASE WHEN sq.result = 'correct' THEN 1 ELSE 0 END) AS correct,
            SUM(CASE WHEN sq.result = 'incorrect' THEN 1 ELSE 0 END) AS incorrect,
            SUM(CASE WHEN sq.result = 'omitted' THEN 1 ELSE 0 END) AS omitted
          FROM sessions s
          JOIN session_questions sq ON sq.session_id = s.id
          GROUP BY s.id ORDER BY s.started_at_ms DESC LIMIT ?
        ''', [limit]))
          SessionSummary(
            id: row['id'] as String,
            mode: StudyMode.values.byName(row['mode'] as String),
            status: row['status'] as String,
            startedAt: DateTime.fromMillisecondsSinceEpoch(
              (row['started_at_ms'] as num).toInt(),
            ),
            endedAt: row['ended_at_ms'] == null
                ? null
                : DateTime.fromMillisecondsSinceEpoch(
                    (row['ended_at_ms'] as num).toInt(),
                  ),
            questionCount: (row['question_count'] as num).toInt(),
            correct: (row['correct'] as num?)?.toInt() ?? 0,
            incorrect: (row['incorrect'] as num?)?.toInt() ?? 0,
            omitted: (row['omitted'] as num?)?.toInt() ?? 0,
            currentPosition: (row['current_position'] as num).toInt(),
          ),
      ];

  int _nextCounter(String key) {
    _db.execute('''
      INSERT INTO app_counters (key, value) VALUES (?, 1)
      ON CONFLICT(key) DO UPDATE SET value = value + 1
    ''', [key]);
    return (_db.select('SELECT value FROM app_counters WHERE key = ?',
            [key]).single['value'] as num)
        .toInt();
  }

  void _queueEvent({
    required String eventId,
    required String entityType,
    required String entityId,
    required String operation,
    required int logicalClock,
    required Map<String, Object?> payload,
  }) {
    _db.execute('''
      INSERT OR IGNORE INTO sync_outbox (
        event_id, entity_type, entity_id, operation, logical_clock,
        payload_json, created_at_ms
      ) VALUES (?, ?, ?, ?, ?, ?, ?)
    ''', [
      eventId,
      entityType,
      entityId,
      operation,
      logicalClock,
      jsonEncode(payload),
      DateTime.now().millisecondsSinceEpoch,
    ]);
  }

  T _transaction<T>(T Function() operation) {
    _db.execute('BEGIN IMMEDIATE');
    try {
      final result = operation();
      _db.execute('COMMIT');
      return result;
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  void checkpoint() => _db.execute('PRAGMA wal_checkpoint(TRUNCATE)');

  void close() => _db.dispose();
}

class _QuestionAggregate {
  int attempts = 0;
  int correct = 0;
  int incorrect = 0;
  int omitted = 0;
  int? lastAnswerId;
  String? lastResult;
  int? lastAnsweredAtMs;
  int timeSpentSeconds = 0;
}
