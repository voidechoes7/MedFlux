import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qynx_qbank/src/data/app_paths.dart';
import 'package:qynx_qbank/src/data/app_lock.dart';
import 'package:qynx_qbank/src/data/content_importer.dart';
import 'package:qynx_qbank/src/data/content_source.dart';
import 'package:qynx_qbank/src/data/cloud_crypto.dart';
import 'package:qynx_qbank/src/data/encrypted_backup.dart';
import 'package:qynx_qbank/src/data/legacy_content_database.dart';
import 'package:qynx_qbank/src/data/user_database.dart';
import 'package:qynx_qbank/src/data/video_library.dart';
import 'package:qynx_qbank/src/data/supabase_gateway.dart';
import 'package:qynx_qbank/src/domain/backup_models.dart';
import 'package:qynx_qbank/src/domain/activation_models.dart';
import 'package:qynx_qbank/src/domain/content_models.dart';
import 'package:qynx_qbank/src/domain/library_catalog.dart';
import 'package:qynx_qbank/src/domain/study_models.dart';
import 'package:qynx_qbank/src/domain/study_activity.dart';
import 'package:qynx_qbank/src/presentation/theme.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

final appControllerProvider =
    StateNotifierProvider<AppController, AppState>((ref) => AppController());

enum BootstrapStatus { loading, ready, failure }

/// Keep assessment question IDs disjoint from the original Step 1 QBank and
/// from each other in user.db and the encrypted progress payload.
const assessmentQuestionStride = 100000000;

class AssessmentPack {
  const AssessmentPack({
    required this.slot,
    required this.packageId,
    required this.contentVersion,
    required this.path,
    required this.database,
    required this.mediaIndex,
    required this.questionCount,
  });

  final int slot;
  final String packageId;
  final String contentVersion;
  final String path;
  final LegacyContentDatabase database;
  final Map<String, String> mediaIndex;
  final int questionCount;

  int questionId(int rawId) => slot * assessmentQuestionStride + rawId;
}

class AppState {
  const AppState({
    this.status = BootstrapStatus.loading,
    this.contentReady = false,
    this.importing = false,
    this.importProgress = 0,
    this.importLabel = '',
    this.error,
    this.contentVersion,
    this.contentPath,
    this.questionCount = 0,
    this.mediaCount = 0,
    this.activeSlot = 0,
    this.stats = const DashboardStats.empty(),
    this.themeMode = ThemeMode.system,
    this.palette = NeoPalette.neon,
    this.textScale = 1,
    this.appLockEnabled = false,
    this.appUnlocked = true,
    this.activation = const ActivationSnapshot.notConfigured(),
    this.cloudBusy = false,
    this.syncConfigured = false,
    this.lastSyncAt,
    this.cloudError,
    this.syncWaitingForContent = false,
    this.newSyncRecoveryKey,
  });

  final BootstrapStatus status;
  final bool contentReady;
  final bool importing;
  final double importProgress;
  final String importLabel;
  final String? error;
  final String? contentVersion;
  final String? contentPath;
  final int questionCount;
  final int mediaCount;
  final int activeSlot;
  final DashboardStats stats;
  final ThemeMode themeMode;
  final NeoPalette palette;
  final double textScale;
  final bool appLockEnabled;
  final bool appUnlocked;
  final ActivationSnapshot activation;
  final bool cloudBusy;
  final bool syncConfigured;
  final DateTime? lastSyncAt;
  final String? cloudError;
  final bool syncWaitingForContent;
  final String? newSyncRecoveryKey;

  AppState copyWith({
    BootstrapStatus? status,
    bool? contentReady,
    bool? importing,
    double? importProgress,
    String? importLabel,
    String? error,
    bool clearError = false,
    String? contentVersion,
    String? contentPath,
    int? questionCount,
    int? mediaCount,
    int? activeSlot,
    DashboardStats? stats,
    ThemeMode? themeMode,
    NeoPalette? palette,
    double? textScale,
    bool? appLockEnabled,
    bool? appUnlocked,
    ActivationSnapshot? activation,
    bool? cloudBusy,
    bool? syncConfigured,
    DateTime? lastSyncAt,
    String? cloudError,
    bool? syncWaitingForContent,
    bool clearCloudError = false,
    String? newSyncRecoveryKey,
    bool clearNewSyncRecoveryKey = false,
  }) {
    return AppState(
      status: status ?? this.status,
      contentReady: contentReady ?? this.contentReady,
      importing: importing ?? this.importing,
      importProgress: importProgress ?? this.importProgress,
      importLabel: importLabel ?? this.importLabel,
      error: clearError ? null : error ?? this.error,
      contentVersion: contentVersion ?? this.contentVersion,
      contentPath: contentPath ?? this.contentPath,
      questionCount: questionCount ?? this.questionCount,
      mediaCount: mediaCount ?? this.mediaCount,
      activeSlot: activeSlot ?? this.activeSlot,
      stats: stats ?? this.stats,
      themeMode: themeMode ?? this.themeMode,
      palette: palette ?? this.palette,
      textScale: textScale ?? this.textScale,
      appLockEnabled: appLockEnabled ?? this.appLockEnabled,
      appUnlocked: appUnlocked ?? this.appUnlocked,
      activation: activation ?? this.activation,
      cloudBusy: cloudBusy ?? this.cloudBusy,
      syncConfigured: syncConfigured ?? this.syncConfigured,
      lastSyncAt: lastSyncAt ?? this.lastSyncAt,
      cloudError:
          clearCloudError ? null : cloudError ?? this.cloudError,
      syncWaitingForContent:
          syncWaitingForContent ?? this.syncWaitingForContent,
      newSyncRecoveryKey: clearNewSyncRecoveryKey
          ? null
          : newSyncRecoveryKey ?? this.newSyncRecoveryKey,
    );
  }
}

class AppController extends StateNotifier<AppState> {
  AppController() : super(const AppState()) {
    Future<void>.microtask(_bootstrap);
  }

  /// Skips platform initialization for deterministic UI and controller tests.
  AppController.forTesting(super.initialState);

  AppPaths? _paths;
  UserDatabase? _user;
  LegacyContentDatabase? _content;
  final Map<int, AssessmentPack> _assessments = {};
  Map<String, String> _mediaIndex = const {};
  final SupabaseGateway _cloud = SupabaseGateway();
  static const _syncKeyStore = SyncKeyStore();
  static const _cloudCipher = CloudSyncCipher();
  static const _uuid = Uuid();
  Timer? _syncDebounce;
  Future<void>? _activeSync;
  static const _appLockKey = 'app_lock_v1';
  static const _appLockService = AppLockService();

  UserDatabase get userDatabase =>
      _user ?? (throw StateError('User database has not initialized.'));
  LegacyContentDatabase get contentDatabase =>
      state.activeSlot == 0
          ? (_content ?? (throw StateError('No Step 1 package is active.')))
          : (_assessments[state.activeSlot]?.database ??
              (throw StateError('Selected package is not installed.')));
  Map<int, AssessmentPack> get assessments => Map.unmodifiable(_assessments);
  AssessmentPack? installedPackage(int slot) => _assessments[slot];
  LegacyContentDatabase databaseForSlot(int slot) {
    if (slot == 0) {
      return _content ?? (throw StateError('Step 1 is not installed.'));
    }
    return _assessments[slot]?.database ??
        (throw StateError('Selected package is not installed.'));
  }

  List<LibraryPackage> installedPackages() {
    final installed = <int>{};
    if (_content != null && userDatabase.activeContent() != null) installed.add(0);
    installed.addAll(_assessments.keys);
    return [
      for (final package in LibraryCatalog.packages)
        if (installed.contains(package.slot)) package,
    ];
  }
  LibraryPackage? get activeLibraryPackage => LibraryCatalog.forSlot(state.activeSlot);
  String? get activePackageId => state.activeSlot == 0
      ? (userDatabase.activeContent()?['package_id'] as String?)
      : _assessments[state.activeSlot]?.packageId;
  DashboardStats _currentStats() => userDatabase.dashboardStats(
      state.questionCount, slot: state.activeSlot,
      packageId: state.activeSlot == 0 ? null : activePackageId);

  Future<void> _bootstrap() async {
    try {
      if (Platform.isIOS) {
        final temporaryDirectory = await getTemporaryDirectory();
        await temporaryDirectory.create(recursive: true);
        sqlite3.tempDirectory = temporaryDirectory.path;
      }
      _paths = await AppPaths.create();
      _user = await UserDatabase.open(_paths!.userDatabase.path);
      final lockEnabled = _lockRecord() != null;
      final themeName = _user!.readSetting('theme_mode') as String?;
      final paletteName = _user!.readSetting('palette') as String?;
      final storedScale = _user!.readSetting('text_scale') as num?;
      for (final item in LibraryCatalog.packages.where((item) => item.slot > 0)) {
        final slot = item.slot;
        final installed = _user!.activeContentForKind(item.contentKind);
        if (installed != null) {
          // A broken optional assessment should not prevent the main QBank
          // and the activation screen from opening.
          try {
            await _openAssessment(slot, installed);
          } catch (_) { /* It can be imported again from the local folder. */ }
        }
      }
      final active = _user!.activeContent();
      if (active != null) {
        final storedPath = active['installed_path'] as String;
        final contentVersion = active['content_version'] as String;
        final installedPath = await _paths!.resolveInstalledContentPath(
          storedPath: storedPath,
          contentVersion: contentVersion,
        );
        if (installedPath != storedPath) {
          _user!.repairActiveContentPath(
            packageId: active['package_id'] as String,
            installedPath: installedPath,
          );
        }
        final databasePath = p.join(installedPath, 'content.db');
        final content = LegacyContentDatabase.openReadOnly(databasePath);
        final summary = content.inspect();
        if (!summary.isBlockingValid) {
          content.close();
          throw StateError(
              'The active content package failed its integrity check.');
        }
        _content = content;
        _mediaIndex = _loadMediaIndex(installedPath);
        state = state.copyWith(
          status: BootstrapStatus.ready,
          contentReady: true,
          contentVersion: contentVersion,
          contentPath: installedPath,
          questionCount: summary.questionCount,
          mediaCount: _mediaCount(installedPath),
          stats: _user!.dashboardStats(summary.questionCount),
          themeMode: _enumOr(themeName, ThemeMode.values, ThemeMode.system),
          palette: _enumOr(paletteName, NeoPalette.values, NeoPalette.neon),
          textScale: storedScale?.toDouble() ?? 1,
          appLockEnabled: lockEnabled,
          appUnlocked: !lockEnabled,
          activation: _user!.activationSnapshot(),
          lastSyncAt: _user!.lastCloudSyncAt(),
          clearError: true,
        );
      } else {
        final firstPackage = _assessments.isEmpty ? null : _assessments.values.first;
        state = state.copyWith(
          status: BootstrapStatus.ready,
          contentReady: firstPackage != null,
          activeSlot: firstPackage?.slot ?? 0,
          contentVersion: firstPackage?.contentVersion,
          contentPath: firstPackage?.path,
          questionCount: firstPackage?.questionCount ?? 0,
          mediaCount: firstPackage == null ? 0 : _mediaCount(firstPackage.path),
          stats: firstPackage == null
              ? const DashboardStats.empty()
              : _user!.dashboardStats(firstPackage.questionCount,
                  slot: firstPackage.slot, packageId: firstPackage.packageId),
          themeMode: _enumOr(themeName, ThemeMode.values, ThemeMode.system),
          palette: _enumOr(paletteName, NeoPalette.values, NeoPalette.neon),
          textScale: storedScale?.toDouble() ?? 1,
          appLockEnabled: lockEnabled,
          appUnlocked: !lockEnabled,
          activation: _user!.activationSnapshot(),
          lastSyncAt: _user!.lastCloudSyncAt(),
          clearError: true,
        );
      }
      unawaited(_refreshCloudAfterBootstrap());
    } catch (error) {
      state = state.copyWith(
        status: BootstrapStatus.failure,
        error: error.toString(),
      );
    }
  }

  Map<String, Object?>? _lockRecord() {
    final value = _user?.readLocalSecurity(_appLockKey);
    return value is Map ? Map<String, Object?>.from(value) : null;
  }

  Future<String> setAppPasscode(String passcode) async {
    final setup = await _appLockService.create(passcode);
    userDatabase.writeLocalSecurity(_appLockKey, setup.record);
    state = state.copyWith(appLockEnabled: true, appUnlocked: true);
    return setup.recoveryCode;
  }

  Future<bool> unlockApp(String passcode) async {
    final record = _lockRecord();
    if (record == null) {
      state = state.copyWith(appLockEnabled: false, appUnlocked: true);
      return true;
    }
    final valid = await _appLockService.verifyPasscode(passcode, record);
    if (valid) state = state.copyWith(appUnlocked: true);
    return valid;
  }

  Future<String?> recoverAppLock({
    required String recoveryCode,
    required String newPasscode,
  }) async {
    final record = _lockRecord();
    if (record == null ||
        !await _appLockService.verifyRecoveryCode(recoveryCode, record)) {
      return null;
    }
    return setAppPasscode(newPasscode);
  }

  Future<bool> disableAppLock(String passcode) async {
    final record = _lockRecord();
    if (record != null &&
        !await _appLockService.verifyPasscode(passcode, record)) {
      return false;
    }
    userDatabase.deleteLocalSecurity(_appLockKey);
    state = state.copyWith(appLockEnabled: false, appUnlocked: true);
    return true;
  }

  void lockApp() {
    if (state.appLockEnabled && state.appUnlocked) {
      state = state.copyWith(appUnlocked: false);
    }
  }

  Future<void> _refreshCloudAfterBootstrap() async {
    final recoveryKey = await _syncKeyStore.read();
    state = state.copyWith(syncConfigured: recoveryKey != null);
    final cached = state.activation;
    if (cached.status == ActivationStatus.notConfigured) return;
    await refreshCloudStatus();
  }

  Future<ActivationSetupResult> activateCloud({
    required String activationCode,
    String? syncRecoveryKey,
  }) async {
    if (activationCode.trim().isEmpty) {
      throw const BackupException('Enter the activation code.');
    }
    state = state.copyWith(cloudBusy: true, clearCloudError: true);
    try {
      final supplied = syncRecoveryKey?.trim() ?? '';
      final generated = supplied.isEmpty;
      final recoveryKey = generated
          ? _cloudCipher.generateRecoveryKey()
          : _cloudCipher.normalizeRecoveryKey(supplied);
      final fingerprint = _cloudCipher.fingerprint(recoveryKey);
      final remote = await _cloud.activate(
        activationCode: activationCode,
        deviceId: userDatabase.deviceId,
        platform: _platformName(),
      );
      if (remote.status != 'active' || remote.licenseId == null) {
        throw const BackupException('This activation is not active.');
      }
      final accepted = await _cloud.configureSync(
        deviceId: userDatabase.deviceId,
        fingerprint: fingerprint,
      );
      if (!accepted) {
        throw const BackupException(
          'That sync recovery key does not match this license.',
        );
      }
      await _syncKeyStore.write(recoveryKey);
      final snapshot = _snapshotFromRemote(remote);
      userDatabase.writeActivationSnapshot(snapshot);
      state = state.copyWith(
        activation: snapshot,
        syncConfigured: true,
        cloudBusy: false,
        newSyncRecoveryKey: generated ? recoveryKey : null,
        clearCloudError: true,
      );
      unawaited(syncNow());
      return ActivationSetupResult(
        recoveryKey: recoveryKey,
        generatedRecoveryKey: generated,
      );
    } on Object catch (error) {
      state = state.copyWith(
        cloudBusy: false,
        cloudError: _friendlyCloudError(error),
      );
      rethrow;
    }
  }

  Future<void> refreshCloudStatus() async {
    if (state.cloudBusy) return;
    state = state.copyWith(cloudBusy: true, clearCloudError: true);
    try {
      final usable = await _checkActivationRemote();
      state = state.copyWith(cloudBusy: false, clearCloudError: true);
      if (usable && state.syncConfigured) await syncNow();
    } on Object catch (error) {
      _applyOfflineGrace(error);
    }
  }

  Future<bool> _checkActivationRemote() async {
    final remote = await _cloud.checkActivation(userDatabase.deviceId);
    final snapshot = _snapshotFromRemote(remote);
    userDatabase.writeActivationSnapshot(snapshot);
    state = state.copyWith(activation: snapshot);
    return snapshot.isUsable;
  }

  ActivationSnapshot _snapshotFromRemote(CloudActivationResult remote) {
    final verified = remote.verifiedAt.toUtc();
    final status = switch (remote.status) {
      'active' => ActivationStatus.active,
      'revoked' => ActivationStatus.revoked,
      'suspended' => ActivationStatus.suspended,
      'not_activated' => ActivationStatus.notConfigured,
      _ => ActivationStatus.expired,
    };
    return ActivationSnapshot(
      status: status,
      licenseId: remote.licenseId,
      licenseLabel: remote.licenseId == null ? null : 'Licensed installation',
      deviceId: remote.deviceId,
      lastVerifiedAt: verified,
      nextVerificationAt:
          verified.add(Duration(hours: remote.nextCheckHours)),
      graceEndsAt: verified.add(Duration(days: remote.offlineGraceDays)),
    );
  }

  void _applyOfflineGrace(Object error) {
    final cached = state.activation;
    final now = DateTime.now().toUtc();
    if (cached.isUsable &&
        cached.graceEndsAt != null &&
        cached.graceEndsAt!.isAfter(now)) {
      final grace = ActivationSnapshot(
        status: ActivationStatus.grace,
        licenseId: cached.licenseId,
        licenseLabel: cached.licenseLabel,
        deviceId: cached.deviceId,
        lastVerifiedAt: cached.lastVerifiedAt,
        nextVerificationAt: cached.nextVerificationAt,
        graceEndsAt: cached.graceEndsAt,
      );
      userDatabase.writeActivationSnapshot(grace);
      state = state.copyWith(
        activation: grace,
        cloudBusy: false,
        cloudError: 'Cloud check unavailable. Local access remains available during the grace period. ${_friendlyCloudError(error)}',
      );
      return;
    }
    final expired = ActivationSnapshot(
        status: ActivationStatus.expired,
        licenseId: cached.licenseId,
        licenseLabel: cached.licenseLabel,
        deviceId: cached.deviceId,
        lastVerifiedAt: cached.lastVerifiedAt,
        nextVerificationAt: cached.nextVerificationAt,
        graceEndsAt: cached.graceEndsAt,
      );
    userDatabase.writeActivationSnapshot(expired);
    state = state.copyWith(
      activation: expired,
      cloudBusy: false,
      cloudError: _friendlyCloudError(error),
    );
  }

  void acknowledgeSyncRecoveryKey() {
    state = state.copyWith(clearNewSyncRecoveryKey: true);
  }

  Future<String?> readSyncRecoveryKey() => _syncKeyStore.read();

  Future<void> syncNow() {
    final existing = _activeSync;
    if (existing != null) return existing;
    final future = _performSync();
    _activeSync = future;
    return future.whenComplete(() => _activeSync = null);
  }

  Future<void> _performSync() async {
    final activation = state.activation;
    if (!activation.isUsable || activation.licenseId == null) {
      state = state.copyWith(
        cloudError: 'This device needs an active activation before progress can sync. Open Backup & sync to check its status.',
      );
      return;
    }
    final recoveryKey = await _syncKeyStore.read();
    if (recoveryKey == null) {
      state = state.copyWith(
        syncConfigured: false,
        cloudError: 'The sync recovery key is missing on this device. Restore it with your original key before syncing.',
      );
      return;
    }
    state = state.copyWith(cloudBusy: true, clearCloudError: true);
    try {
      final videos = VideoLibrary(_paths!);
      await reconcileVideoProgress(videos);
      await _cloud.ensureAnonymousSession();
      final records = await _cloud.pull(licenseId: activation.licenseId!);
      var waitingForContent = false;
      for (final record in records) {
        if (userDatabase.hasSyncCheckpoint(record.id)) continue;
        if (record.deviceId != userDatabase.deviceId) {
          final payload = await _cloudCipher.decrypt(
            nonce: record.nonce,
            ciphertext: record.ciphertext,
            recoveryKey: recoveryKey,
          );
          final fullyApplied = userDatabase.importCompatibleCloudSyncPayload(payload);
          if (!fullyApplied) {
            waitingForContent = true;
            continue;
          }
        }
        userDatabase.recordSyncCheckpoint(record.id);
      }

      await reconcileVideoProgress(videos);

      if (userDatabase.pendingSyncCount > 0) {
        final uploadedEventIds = userDatabase.pendingSyncEventIds();
        final encrypted = await _cloudCipher.encrypt(
          payload: userDatabase.exportCloudSyncPayload(),
          recoveryKey: recoveryKey,
        );
        final id = _uuid.v4();
        await _cloud.push(
          id: id,
          licenseId: activation.licenseId!,
          deviceId: userDatabase.deviceId,
          sequence: userDatabase.nextCloudSequence(),
          nonce: encrypted.nonce,
          ciphertext: encrypted.ciphertext,
          clientCreatedAt: DateTime.now().toUtc(),
        );
        userDatabase.markPendingSyncUploaded(uploadedEventIds);
        userDatabase.recordSyncCheckpoint(id);
      }
      final completedAt = DateTime.now().toUtc();
      userDatabase.recordCloudSyncAt(completedAt);
      state = state.copyWith(
        stats: _currentStats(),
        lastSyncAt: completedAt,
        cloudBusy: false,
        clearCloudError: true,
        syncWaitingForContent: waitingForContent,
      );
    } on Object catch (error) {
      state = state.copyWith(
        cloudBusy: false,
        cloudError: _friendlyCloudError(error),
      );
    }
  }

  void _scheduleCloudSync({Duration delay = const Duration(minutes: 2)}) {
    if (!state.activation.isUsable || !state.syncConfigured) return;
    _syncDebounce?.cancel();
    _syncDebounce = Timer(delay, () => unawaited(syncNow()));
  }

  /// Also imports playback saved by older app versions before cloud sync.
  Future<Map<String, dynamic>> reconcileVideoProgress(VideoLibrary library) async {
    final local = await library.playback();
    for (final entry in local.entries) {
      if (entry.value is Map) {
        final row = Map<String, dynamic>.from(entry.value as Map);
        if (userDatabase.saveVideoProgress(entry.key, row)) {
          _scheduleCloudSync();
        }
      }
    }
    final combined = userDatabase.videoProgress();
    await library.mergePlayback(combined);
    return library.playback();
  }

  void recordVideoProgress(String videoId, Duration position, Duration duration) {
    if (duration <= Duration.zero) return;
    final row = <String, dynamic>{
      'position': position.inSeconds.clamp(0, duration.inSeconds),
      'duration': duration.inSeconds,
      'updatedAt': DateTime.now().toUtc().toIso8601String(),
    };
    if (userDatabase.saveVideoProgress(videoId, row)) _scheduleCloudSync();
  }

  Future<void> handleAppResumed() async {
    if (state.activation.status != ActivationStatus.notConfigured) {
      await refreshCloudStatus();
    }
  }

  String _friendlyCloudError(Object error) {
    final value = error.toString();
    if (value.toLowerCase().contains('anonymous') &&
        value.toLowerCase().contains('disabled')) {
      return 'Anonymous device activation is not enabled on the server yet.';
    }
    if (value.contains('Device limit reached')) return 'Device limit reached.';
    if (value.contains('Activation failed')) {
      return 'The activation code is invalid, expired, or already used.';
    }
    if (error is BackupException) return error.message;
    if (error is SocketException || error is TimeoutException ||
        value.toLowerCase().contains('connection') ||
        value.toLowerCase().contains('timeout')) {
      return 'This device could not reach the sync server. Your local progress is safe; check the connection and retry.';
    }
    if (value.toLowerCase().contains('permission denied') ||
        value.contains('42501') || value.contains('401') ||
        value.contains('403')) {
      return 'The server refused this device’s sync request. Check activation and retry.';
    }
    if (value.toLowerCase().contains('auth') ||
        value.toLowerCase().contains('jwt')) {
      return 'The cloud session needs to reconnect. Retry sync or reopen the app.';
    }
    return 'Sync stopped before completion. Your local progress is safe; retry from Backup & sync.';
  }

  static String _platformName() {
    if (Platform.isAndroid) return 'android';
    if (Platform.isIOS) return 'ios';
    if (Platform.isWindows) return 'windows';
    return 'other';
  }

  T _enumOr<T extends Enum>(String? name, List<T> values, T fallback) {
    if (name == null) return fallback;
    for (final value in values) {
      if (value.name == name) return value;
    }
    return fallback;
  }

  int _mediaCount(String installedPath) {
    final media = Directory(p.join(installedPath, 'media'));
    if (!media.existsSync()) return 0;
    return media
        .listSync(recursive: true, followLinks: false)
        .whereType<File>()
        .length;
  }

  Future<void> _openAssessment(int slot, Map<String, Object?> installed) async {
    final version = installed['content_version'] as String;
    final storedPath = installed['installed_path'] as String;
    final path = await _paths!.resolveInstalledContentPath(
      storedPath: storedPath,
      contentVersion: version,
      contentKind: LibraryCatalog.forSlot(slot)!.contentKind,
    );
    final database = LegacyContentDatabase.openReadOnly(p.join(path, 'content.db'));
    final summary = database.inspect();
    final canOpenIncomplete = slot >= 12 && slot <= 14 &&
        summary.integrityCheck.toLowerCase() == 'ok' &&
        summary.missingRequiredTableCount == 0 &&
        summary.missingCorrectAnswerCount == 0 &&
        summary.missingStemCount == 0 &&
        summary.missingAnswerTextCount == 0;
    if ((!summary.isBlockingValid && !canOpenIncomplete) ||
        database.questionIds().any((id) => id <= 0 || id >= assessmentQuestionStride)) {
      database.close();
      throw StateError('Assessment $slot failed its integrity check.');
    }
    if (path != storedPath) {
      _user!.repairActiveContentPath(
        packageId: installed['package_id'] as String,
        installedPath: path,
      );
    }
    final old = _assessments[slot];
    _assessments[slot] = AssessmentPack(
      slot: slot,
      packageId: installed['package_id'] as String,
      contentVersion: version,
      path: path,
      database: database,
      mediaIndex: _loadMediaIndex(path),
      questionCount: summary.questionCount,
    );
    old?.database.close();
  }

  Future<bool> chooseAndImportAssessment(int slot) async {
    if (slot < 1 || slot > 3 || state.importing || _paths == null || _user == null) {
      return false;
    }
    state = state.copyWith(importing: true, importProgress: 0,
        importLabel: 'Choose the extracted assessment $slot folder', clearError: true);
    ContentSource? source;
    try {
      if (Platform.isAndroid) {
        source = await AndroidContentSource.pick();
      } else if (Platform.isIOS) {
        source = await IosContentSource.pick();
      } else {
        final selected = await FilePicker.getDirectoryPath(
          dialogTitle: 'Select one extracted assessment folder',
        );
        if (selected != null) source = LocalContentSource(Directory(selected));
      }
      if (source == null) return false;
      final result = await ContentImporter(paths: _paths!, userDatabase: _user!)
          .importSource(source, assessmentSlot: slot,
              onProgress: (progress, label) => state = state.copyWith(
                  importProgress: progress, importLabel: label));
      await _openAssessment(slot, _user!.assessmentContent(slot)!);
      state = state.copyWith(importing: false, importProgress: 1,
          importLabel: 'Assessment $slot ready (${result.questionCount} questions)',
          clearError: true);
      _scheduleCloudSync(delay: Duration.zero);
      return true;
    } catch (error) {
      state = state.copyWith(error: _importError(error));
      return false;
    } finally {
      try {
        await source?.close();
      } catch (_) { /* The temporary document grant has expired. */ }
      state = state.copyWith(importing: false);
    }
  }

  /// Imports one extracted bank/form folder. Each catalog slot has its own
  /// private content copy and a disjoint range of progress IDs.
  Future<bool> chooseAndImportLibraryPackage(int slot) async {
    final item = LibraryCatalog.forSlot(slot);
    if (item == null || slot < 4 || state.importing || _paths == null || _user == null) {
      return false;
    }
    state = state.copyWith(importing: true, importProgress: 0,
        importLabel: 'Choose the extracted ${item.title} folder', clearError: true);
    ContentSource? source;
    try {
      if (Platform.isAndroid) {
        source = await AndroidContentSource.pick();
      } else if (Platform.isIOS) {
        source = await IosContentSource.pick();
      } else {
        final selected = await FilePicker.getDirectoryPath(
          dialogTitle: 'Select one extracted ${item.title} folder',
        );
        if (selected != null) source = LocalContentSource(Directory(selected));
      }
      if (source == null) return false;
      final result = await ContentImporter(paths: _paths!, userDatabase: _user!)
          .importSource(source, librarySlot: slot,
              onProgress: (progress, label) => state = state.copyWith(
                  importProgress: progress, importLabel: label));
      await _openAssessment(slot, _user!.activeContentForKind(item.contentKind)!);
      selectLibraryPackage(slot);
      state = state.copyWith(importProgress: 1,
          importLabel: '${item.title} ready (${result.questionCount} questions)',
          clearError: true);
      _scheduleCloudSync(delay: Duration.zero);
      return true;
    } catch (error) {
      state = state.copyWith(error: _importError(error));
      return false;
    } finally {
      try {
        await source?.close();
      } catch (_) { /* The temporary document grant has expired. */ }
      state = state.copyWith(importing: false);
    }
  }

  void selectLibraryPackage(int slot) {
    if (slot == 0) {
      final active = userDatabase.activeContent();
      if (active == null || _content == null) {
        throw StateError('Import your Step 1 folder first.');
      }
      final root = active['installed_path'] as String;
      state = state.copyWith(activeSlot: 0,
          questionCount: (active['question_count'] as num).toInt(),
          contentVersion: active['content_version'] as String,
          contentPath: root, mediaCount: _mediaCount(root),
          stats: userDatabase.dashboardStats((active['question_count'] as num).toInt()),
          clearError: true);
      return;
    }
    final pack = _assessments[slot];
    if (pack == null) throw StateError('Import this package on this device first.');
    state = state.copyWith(contentReady: true, activeSlot: slot,
        questionCount: pack.questionCount, contentVersion: pack.contentVersion,
        contentPath: pack.path, mediaCount: _mediaCount(pack.path),
        stats: userDatabase.dashboardStats(pack.questionCount,
            slot: slot, packageId: pack.packageId), clearError: true);
  }

  Future<bool> chooseAndImportContent() async {
    if (state.importing || _paths == null || _user == null) return false;
    state = state.copyWith(
        importing: true,
        importProgress: 0,
        importLabel: 'Choose the folder, then tap Use this folder and Allow',
        clearError: true);
    ContentSource? source;
    try {
      if (Platform.isAndroid) {
        source = await AndroidContentSource.pick();
      } else if (Platform.isIOS) {
        source = await IosContentSource.pick();
      } else {
        final selected = await FilePicker.getDirectoryPath(
          dialogTitle: 'Select the extracted Step 1 content folder',
        );
        if (selected != null) source = LocalContentSource(Directory(selected));
      }
      if (source == null) return false;
      return await _importContentSource(source);
    } catch (error) {
      state = state.copyWith(error: _importError(error));
      return false;
    } finally {
      try {
        await source?.close();
      } catch (_) {/* Temporary OS grant expires with the activity. */}
      state = state.copyWith(importing: false);
    }
  }

  Future<bool> importContentDirectory(Directory source) =>
      _importContentSource(LocalContentSource(source));

  static String _importError(Object error) {
    if (error is! PlatformException) {
      return error.toString().replaceFirst('Bad state: ', '');
    }
    if (Platform.isIOS) {
      return error.message ??
          'iPhone could not read that folder. Keep the app open, select the extracted Step 1 folder again, and allow access.';
    }
    return error.message ??
        'Android could not read that folder. Select it again and allow access.';
  }

  Future<bool> _importContentSource(ContentSource source) async {
    if (_paths == null || _user == null) return false;
    state = state.copyWith(
      importing: true,
      importProgress: 0,
      importLabel: 'Preparing import',
      clearError: true,
    );
    try {
      final result = await ContentImporter(
        paths: _paths!,
        userDatabase: _user!,
      ).importSource(
        source,
        onProgress: (progress, label) {
          state = state.copyWith(importProgress: progress, importLabel: label);
        },
      );
      _content?.close();
      _content = LegacyContentDatabase.openReadOnly(result.contentDatabasePath);
      _mediaIndex = _loadMediaIndex(p.dirname(result.contentDatabasePath));
      state = state.copyWith(
        status: BootstrapStatus.ready,
        contentReady: true,
        activeSlot: 0,
        importing: false,
        importProgress: 1,
        importLabel: 'Import complete',
        contentVersion: result.contentVersion,
        contentPath: p.dirname(result.contentDatabasePath),
        questionCount: result.questionCount,
        mediaCount: _mediaCount(p.dirname(result.contentDatabasePath)),
        stats: _user!.dashboardStats(result.questionCount),
        clearError: true,
      );
      _scheduleCloudSync(delay: Duration.zero);
      return true;
    } catch (error) {
      state = state.copyWith(
        importing: false,
        error: _importError(error),
      );
      return false;
    }
  }

  List<TaxonomyItem> subjects() => contentDatabase.subjects();
  List<TaxonomyItem> systems({int? subjectId}) =>
      contentDatabase.systems(subjectId: subjectId);
  List<TaxonomyItem> subjectsForSlot(int slot) =>
      databaseForSlot(slot).subjects();

  List<TaxonomyItem> systemsForSlot(int slot, {int? subjectId}) =>
      databaseForSlot(slot).systems(subjectId: subjectId);

  String questionStatus(int questionId) {
    if (userDatabase.isMarked(questionId)) return 'Marked';
    final result = userDatabase.lastResultFor(questionId);
    if (result == 'correct') return 'Answered · correct';
    if (result == 'incorrect') return 'Answered · incorrect';
    if (result == 'omitted') return 'Answered · omitted';
    return 'Unanswered';
  }


  int availableQuestionCount(TestConfiguration configuration) {
    return _selectQuestionIds(configuration, randomize: false).length;
  }

  String createTest(TestConfiguration configuration) {
    final selectedSlot = configuration.packageSlot ?? state.activeSlot;
    if (selectedSlot != state.activeSlot) selectLibraryPackage(selectedSlot);
    final candidates = _selectQuestionIds(
      configuration,
      randomize: configuration.randomize,
    );
    if (candidates.isEmpty) {
      throw StateError('No questions match these filters.');
    }
    final selected = candidates
        .take(min(configuration.questionCount, candidates.length))
        .toList();
    final pack = _assessments[selectedSlot];
    final packageId = pack?.packageId ??
        (userDatabase.activeContent()!['package_id'] as String);
    final sessionId = userDatabase.createSession(
      configuration: configuration,
      questionIds: selected,
      contentPackageId: packageId,
    );
    _scheduleCloudSync();
    return sessionId;
  }

  String createAssessmentBlock(int slot, int block) {
    final pack = _assessments[slot];
    if (pack == null) throw StateError('Import assessment $slot first.');
    if (block < 1 || block > 4) throw ArgumentError.value(block, 'block');
    final ids = pack.database.questionIds(subjectId: block);
    if (ids.isEmpty) throw StateError('Assessment $slot has no questions in block $block.');
    final sessionId = userDatabase.createSession(
      configuration: TestConfiguration(
        mode: StudyMode.test,
        pool: QuestionPool.all,
        subjectId: block,
        questionCount: ids.length,
        randomize: false,
      ),
      questionIds: [for (final id in ids) pack.questionId(id)],
      contentPackageId: pack.packageId,
    );
    _scheduleCloudSync();
    return sessionId;
  }

  List<SessionSummary> assessmentSessions(int slot) => [
        for (final item in sessions())
          if (session(item.id).questionIds.any(
              (id) => id ~/ assessmentQuestionStride == slot))
            item,
      ];

  int assessmentSlotForSession(String sessionId) {
    final ids = session(sessionId).questionIds;
    return ids.isEmpty ? 0 : ids.first ~/ assessmentQuestionStride;
  }

  List<int> _selectQuestionIds(
    TestConfiguration configuration, {
    required bool randomize,
  }) {
    final slot = configuration.packageSlot ?? state.activeSlot;
    final database = databaseForSlot(slot);
    final candidates = database.questionIds(
      subjectId: configuration.subjectId,
      systemId: configuration.systemId,
      systemIds: configuration.systemIds,
    ).map((id) => slot * assessmentQuestionStride + id).toList();
    final answered = userDatabase.answeredQuestionIds();
    final poolIds = userDatabase.questionIdsForPool(configuration.pool);
    final filtered = switch (configuration.pool) {
      QuestionPool.all => candidates,
      QuestionPool.unused =>
        candidates.where((id) => !answered.contains(id)).toList(),
      _ => candidates.where(poolIds.contains).toList(),
    };
    if (randomize) filtered.shuffle(Random.secure());
    return filtered;
  }

  StudySession session(String id) => userDatabase.loadSession(id);
  Question question(int id) {
    if (id < assessmentQuestionStride) {
      return (_content ?? (throw StateError('Step 1 is not installed.')))
          .getQuestion(id);
    }
    final slot = id ~/ assessmentQuestionStride;
    final pack = _assessments[slot];
    if (pack == null) throw StateError('Import assessment $slot on this device to review this session.');
    final raw = pack.database.getQuestion(id % assessmentQuestionStride);
    return Question(
      id: id,
      stemHtml: raw.stemHtml,
      explanationHtml: raw.explanationHtml,
      correctAnswerId: raw.correctAnswerId,
      subjectId: raw.subjectId,
      systemId: raw.systemId,
      title: raw.title,
      questionType: raw.questionType,
      questionFormatType: raw.questionFormatType,
      mediaName: raw.mediaName,
      otherMediaNames: raw.otherMediaNames,
      parentQuestionId: raw.parentQuestionId == null
          ? null : pack.questionId(raw.parentQuestionId!),
      answers: raw.answers,
    );
  }

  String displayQuestionId(int id) => id < assessmentQuestionStride
      ? '$id'
      : '${LibraryCatalog.forSlot(id ~/ assessmentQuestionStride)?.displayName ?? 'Package'} · ${id % assessmentQuestionStride}';

  String _versionForQuestion(int id) => id < assessmentQuestionStride
      ? (_user!.activeContent()?['content_version'] as String)
      : (_assessments[id ~/ assessmentQuestionStride]?.contentVersion ??
          (throw StateError('The assessment is not installed on this device.')));
  int? selectedAnswer(String sessionId, int position) =>
      userDatabase.selectedAnswer(sessionId, position);

  void setSessionPosition(String sessionId, int position) {
    userDatabase.setSessionPosition(sessionId, position);
    _scheduleCloudSync();
  }

  void updateSessionElapsed(String sessionId, int elapsedSeconds) =>
      userDatabase.updateSessionElapsed(sessionId, elapsedSeconds);

  void submitAnswer({
    required String sessionId,
    required int position,
    required Question question,
    required int answerId,
    required int timeSpentSeconds,
  }) {
    userDatabase.submitAnswer(
      sessionId: sessionId,
      position: position,
      questionId: question.id,
      selectedAnswerId: answerId,
      correctAnswerId: question.correctAnswerId,
      timeSpentSeconds: timeSpentSeconds,
      contentVersion: _versionForQuestion(question.id),
    );
    refreshStats();
    _scheduleCloudSync();
  }

  void finishSession(String sessionId, int elapsedSeconds) {
    final current = session(sessionId);
    final correctAnswers = {
      for (final id in current.questionIds) id: question(id).correctAnswerId,
    };
    userDatabase.finishSession(
      sessionId: sessionId,
      correctAnswers: correctAnswers,
      contentVersion: _versionForQuestion(current.questionIds.first),
      elapsedSeconds: elapsedSeconds,
    );
    refreshStats();
    _scheduleCloudSync(delay: Duration.zero);
  }

  bool isMarked(int questionId) => userDatabase.isMarked(questionId);
  bool toggleMarked(int questionId) {
    final result = userDatabase.toggleMarked(questionId);
    refreshStats();
    _scheduleCloudSync();
    return result;
  }

  String? noteFor(int questionId) => userDatabase.noteFor(questionId);
  void saveNote(int questionId, String body) {
    userDatabase.saveNote(questionId, body.trim());
    _scheduleCloudSync();
  }
  List<NoteSummary> notes() => userDatabase.notes();
  StudyActivity studyActivity() => userDatabase.studyActivity();

  int get dailyQuestionGoal {
    final stored = userDatabase.readSetting('daily_question_goal');
    return stored is num ? stored.toInt().clamp(5, 160).toInt() : 20;
  }

  void setDailyQuestionGoal(int goal) {
    userDatabase.writeSetting('daily_question_goal', goal.clamp(5, 160));
    state = state.copyWith();
    _scheduleCloudSync();
  }

  List<SessionSummary> sessions() => userDatabase.sessions();

  Future<void> exportEncryptedBackup({
    required String path,
    required String password,
  }) async {
    userDatabase.checkpoint();
    await const EncryptedBackup().write(
      destination: File(path),
      password: password,
      payload: userDatabase.exportBackupPayload(),
    );
  }

  Future<Uint8List> exportEncryptedBackupBytes({
    required String password,
  }) async {
    userDatabase.checkpoint();
    return const EncryptedBackup().encode(
      password: password,
      payload: userDatabase.exportBackupPayload(),
    );
  }

  Future<BackupImportSummary> importEncryptedBackup({
    required String path,
    required String password,
  }) async {
    final payload = await const EncryptedBackup().read(
      source: File(path),
      password: password,
    );
    return _applyBackupPayload(payload);
  }

  Future<BackupImportSummary> importEncryptedBackupBytes({
    required List<int> bytes,
    required String password,
  }) async {
    final payload = await const EncryptedBackup().decode(
      bytes: bytes,
      password: password,
    );
    return _applyBackupPayload(payload);
  }

  BackupImportSummary _applyBackupPayload(Map<String, Object?> payload) {
    final summary = userDatabase.importBackupPayload(payload);
    final themeName = userDatabase.readSetting('theme_mode') as String?;
    final paletteName = userDatabase.readSetting('palette') as String?;
    final storedScale = userDatabase.readSetting('text_scale') as num?;
    state = state.copyWith(
      stats: _currentStats(),
      themeMode: _enumOr(themeName, ThemeMode.values, state.themeMode),
      palette: _enumOr(paletteName, NeoPalette.values, state.palette),
      textScale: storedScale?.toDouble() ?? state.textScale,
    );
    return summary;
  }

  List<PerformanceItem> systemPerformance({String? sessionId, int? slot}) =>
      _taxonomyPerformance(bySystem: true, sessionId: sessionId, slot: slot);

  List<PerformanceItem> subjectPerformance({String? sessionId, int? slot}) =>
      _taxonomyPerformance(bySystem: false, sessionId: sessionId, slot: slot);

  List<PerformanceItem> _taxonomyPerformance({
    required bool bySystem,
    String? sessionId,
    int? slot,
  }) {
    final sessionIds = sessionId == null ? const <int>[] : session(sessionId).questionIds;
    final selectedSlot = sessionIds.isEmpty
        ? (slot ?? state.activeSlot) : sessionIds.first ~/ assessmentQuestionStride;
    final pack = _assessments[selectedSlot];
    final database = pack?.database ??
        (_content ?? (throw StateError('Step 1 is not installed.')));
    final taxonomy = bySystem ? database.systems() : database.subjects();
    final labels = {for (final item in taxonomy) item.id: item.label};
    final questionTaxonomy = {
      for (final item in database.questionTaxonomy())
        (pack == null ? item.questionId : pack.questionId(item.questionId)): item,
    };
    final totals = <int, _PerformanceAccumulator>{};
    for (final attempt in
        userDatabase.performanceAttempts(sessionId: sessionId)) {
      final question = questionTaxonomy[attempt.questionId];
      if (question == null) continue;
      final categoryId = bySystem ? question.systemId : question.subjectId;
      final total = totals.putIfAbsent(categoryId, _PerformanceAccumulator.new);
      total.questionIds.add(attempt.questionId);
      if (attempt.sessionId != null) total.sessionIds.add(attempt.sessionId!);
      switch (attempt.result) {
        case 'correct':
          total.correct++;
          break;
        case 'incorrect':
          total.incorrect++;
          break;
        case 'omitted':
          total.omitted++;
          break;
      }
    }
    return [
      for (final entry in totals.entries)
        PerformanceItem(
          id: entry.key,
          label: labels[entry.key] ??
              '${bySystem ? 'System' : 'Discipline'} ${entry.key}',
          correct: entry.value.correct,
          incorrect: entry.value.incorrect,
          omitted: entry.value.omitted,
          uniqueQuestions: entry.value.questionIds.length,
          blocks: entry.value.sessionIds.length,
        ),
    ];
  }

  List<QuestionBrief> searchQuestions(String query, {int limit = 80}) {
    final slot = state.activeSlot;
    return [
      for (final item in contentDatabase.searchQuestionBriefs(query, limit: limit))
        QuestionBrief(
          id: slot * assessmentQuestionStride + item.id,
          title: item.title,
          subjectId: item.subjectId,
          systemId: item.systemId,
        ),
    ];
  }

  Question? findQuestionById(int id) {
    if (id <= 0) return null;
    try {
      return question(id < assessmentQuestionStride
          ? state.activeSlot * assessmentQuestionStride + id : id);
    } on StateError {
      return null;
    }
  }

  String subjectLabel(int id) {
    for (final item in subjects()) {
      if (item.id == id) return item.label;
    }
    return 'Discipline $id';
  }

  String systemLabel(int id) {
    for (final item in contentDatabase.systems()) {
      if (item.id == id) return item.label;
    }
    return 'System $id';
  }

  List<QuestionBrief> questionList(
    QuestionPool pool, {
    int limit = 250,
    int? subjectId,
    int? systemId,
  }) {
    final slot = state.activeSlot;
    final database = contentDatabase;
    final answered = userDatabase.answeredQuestionIds();
    final globalIds = database
        .questionIds(subjectId: subjectId, systemId: systemId)
        .map((id) => slot * assessmentQuestionStride + id);
    final ids = pool == QuestionPool.unused
        ? globalIds.where((id) => !answered.contains(id))
        : pool == QuestionPool.all
            ? globalIds
            : userDatabase.questionIdsForPool(pool);
    final filtered = ids
        .where((id) => id ~/ assessmentQuestionStride == slot)
        .map((id) => id % assessmentQuestionStride);
    return [
      for (final item in database.questionBriefs(filtered, limit: limit))
        QuestionBrief(
          id: slot * assessmentQuestionStride + item.id,
          title: item.title,
          subjectId: item.subjectId,
          systemId: item.systemId,
        ),
    ];
  }

  String? resolveMedia(String name, {int? questionId}) {
    final slot = questionId == null
        ? state.activeSlot : questionId ~/ assessmentQuestionStride;
    final pack = _assessments[slot];
    final root = pack?.path ?? state.contentPath;
    if (root == null) return null;
    final relative = (pack?.mediaIndex ?? _mediaIndex)[p.basename(name).toLowerCase()];
    if (relative == null) return null;
    final resolved = p.join(root, 'media', relative);
    return File(resolved).existsSync() ? resolved : null;
  }

  Map<String, String> _loadMediaIndex(String root) {
    final indexPath = p.join(root, 'media_index.db');
    if (!File(indexPath).existsSync()) return const {};
    final database = sqlite3.open(indexPath, mode: OpenMode.readOnly);
    try {
      return {
        for (final row in database.select(
          'SELECT canonical_name, relative_path FROM media_index',
        ))
          row['canonical_name'] as String: row['relative_path'] as String,
      };
    } finally {
      database.dispose();
    }
  }

  void refreshStats() {
    if (_user == null) return;
    state = state.copyWith(stats: _currentStats());
  }

  void resetStudyHistory() {
    final user = _user;
    if (user == null) return;
    user.resetStudyHistory();
    state = state.copyWith(
      stats: _currentStats(),
      clearError: true,
    );
    _scheduleCloudSync(delay: Duration.zero);
  }

  void setThemeMode(ThemeMode mode) {
    _user?.writeSetting('theme_mode', mode.name);
    state = state.copyWith(themeMode: mode);
    _scheduleCloudSync();
  }

  void setPalette(NeoPalette palette) {
    _user?.writeSetting('palette', palette.name);
    if (palette.darkOnly) _user?.writeSetting('theme_mode', ThemeMode.dark.name);
    state = state.copyWith(palette: palette,
        themeMode: palette.darkOnly ? ThemeMode.dark : state.themeMode);
    _scheduleCloudSync();
  }

  void setQuestionLayout(String layout) {
    if (layout != 'modern' && layout != 'classic') return;
    _user?.writeSetting('question_layout', layout);
    state = state.copyWith();
    _scheduleCloudSync();
  }

  void setExplanationStyle(String style) {
    if (style != 'clear' && style != 'tinted') return;
    _user?.writeSetting('explanation_style', style);
    state = state.copyWith();
    _scheduleCloudSync();
  }

  void setTextScale(double scale) {
    final safe = scale.clamp(.85, 1.4);
    _user?.writeSetting('text_scale', safe);
    state = state.copyWith(textScale: safe);
    _scheduleCloudSync();
  }

  @override
  void dispose() {
    _syncDebounce?.cancel();
    _content?.close();
    for (final pack in _assessments.values) {
      pack.database.close();
    }
    _user?.close();
    super.dispose();
  }
}

class _PerformanceAccumulator {
  int correct = 0;
  int incorrect = 0;
  int omitted = 0;
  final questionIds = <int>{};
  final sessionIds = <String>{};
}
