import 'dart:async';
import 'dart:io';
import 'package:extension_google_sign_in_as_googleapis_auth/extension_google_sign_in_as_googleapis_auth.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis_auth/googleapis_auth.dart' as gapis;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../providers/database_providers.dart';
import '../providers/service_providers.dart';
import 'google_sign_in_coordinator.dart';
import 'premium_auth_service.dart';

final backupServiceProvider = Provider<BackupService>((ref) {
  return BackupService(ref);
});

class BackupService {
  static const String cloudBackupEnabledKey = 'cloud_backup_enabled';
  static const String lastDriveBackupMsKey = 'last_drive_backup_ms';
  static const List<String> driveScopes = [drive.DriveApi.driveAppdataScope];

  /// Minimum interval before retrying after a failed silent auto-backup
  /// attempt (e.g. while offline), avoiding repeated retries on quick app switches.
  static const Duration autoBackupFailureRetryCooldown = Duration(minutes: 5);

  final Ref? _ref;
  final GoogleSignInCoordinator _coordinator;
  final DateTime Function() _clock;
  final Future<void> Function() _waitForPendingAuthRestore;
  final Future<void> Function({required bool interactive})? _uploadOverride;

  final StreamController<GoogleSignInAccount?> _currentUserController =
      StreamController<GoogleSignInAccount?>.broadcast();
  final ValueNotifier<int> _lastBackupMsNotifier = ValueNotifier<int>(0);

  Future<void>? _activeUpload;
  bool _isAutoBackupRunning = false;
  DateTime? _lastFailedAutoAttemptAt;

  BackupService(
    this._ref, {
    GoogleSignInCoordinator? coordinator,
    DateTime Function()? clock,
    Future<void> Function()? waitForPendingAuthRestore,
    Future<void> Function({required bool interactive})? uploadOverride,
  }) : _coordinator = coordinator ?? GoogleSignInCoordinator.instance,
       _clock = clock ?? DateTime.now,
       _waitForPendingAuthRestore =
           waitForPendingAuthRestore ??
           PremiumAuthService().waitForPendingRestore,
       _uploadOverride = uploadOverride;

  /// Current timestamp according to the service clock (injectable for tests).
  DateTime get now => _clock();

  /// Notifies listeners (such as `BackupScreen`) whenever a Google Drive
  /// backup completes and updates `last_drive_backup_ms`.
  ValueListenable<int> get lastBackupMsListenable => _lastBackupMsNotifier;

  /// Clears any failure cooldown so the next [triggerAutoBackupIfDue] call can
  /// attempt immediately (used after user connects Google Drive or enables backup).
  void resetAutoBackupCooldown() {
    _lastFailedAutoAttemptAt = null;
  }

  /// Returns `true` when an automatic daily backup is due at [now].
  ///
  /// Uses local calendar day comparison so a late-night manual or automatic
  /// backup (e.g. 10 PM) does not block the next morning's backup (e.g. 8 AM),
  /// with a 24-hour fallback if the device travelled westward across timezones.
  static bool isAutoBackupDue({
    required int lastBackupMs,
    required DateTime now,
  }) {
    if (lastBackupMs <= 0) return true;
    final last = DateTime.fromMillisecondsSinceEpoch(lastBackupMs);
    final todayDay = DateTime(now.year, now.month, now.day);
    final lastDay = DateTime(last.year, last.month, last.day);
    if (todayDay.isAfter(lastDay)) return true;
    return now.difference(last) >= const Duration(hours: 24);
  }

  Ref get _requireRef {
    final ref = _ref;
    if (ref == null) {
      throw StateError('Ref is required for database operations');
    }
    return ref;
  }

  Future<String> get _dbPath async {
    final dbFolder = await getApplicationDocumentsDirectory();
    return p.join(dbFolder.path, 'rich_together.sqlite');
  }

  void _emitUser(GoogleSignInAccount? user) {
    if (!_currentUserController.isClosed) {
      _currentUserController.add(user);
    }
  }

  // ==========================================
  // Manual Backup (Export/Import)
  // ==========================================

  Future<void> exportDatabase() async {
    final tempDir = await getTemporaryDirectory();
    final now = _clock();
    final fileName =
        'rich_together_backup_${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}.sqlite';
    final tempPath = p.join(tempDir.path, fileName);
    try {
      final db = _requireRef.read(databaseProvider);
      await db.exportDecrypted(tempPath);

      await Share.shareXFiles(
        [XFile(tempPath)],
        text: 'Rich Together Database Backup',
      );
    } finally {
      try {
        await File(tempPath).delete();
      } catch (_) {}
    }
  }

  Future<void> importDatabase() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.any);
    if (result == null || result.files.isEmpty) return;

    final path = result.files.single.path;
    if (path == null) return;

    final ref = _requireRef;
    final enc = ref.read(encryptionServiceProvider);
    if (!await enc.isPlainSqlite(path)) {
      throw Exception('Selected file is not a valid plain SQLite backup');
    }

    final key = await enc.getOrCreateKey();
    final tempDir = await getTemporaryDirectory();
    final tempEncPath = p.join(tempDir.path, 'import_enc_temp.sqlite');
    try {
      await enc.encryptPlainDatabase(path, tempEncPath, key);

      final currentDbPath = await _dbPath;
      final db = ref.read(databaseProvider);
      // Wipe existing data first so the migration on re-open won't try to
      // seed a second default "Personal" profile on top of the restored data.
      await db.clearAllData();
      await db.close();
      await File(tempEncPath).copy(currentDbPath);
      // Remove stale WAL/SHM files so the restored DB opens cleanly.
      for (final suffix in ['-wal', '-shm']) {
        final f = File('$currentDbPath$suffix');
        if (await f.exists()) await f.delete();
      }

      // Force Riverpod to recreate the database instance and cascade to all DAO/Stream providers
      ref.invalidate(databaseProvider);
    } finally {
      try {
        await File(tempEncPath).delete();
      } catch (_) {}
    }
  }

  // ==========================================
  // Google Drive Backup
  // ==========================================

  Future<GoogleSignInAccount?> signInWithGoogle() async {
    final account = await _coordinator.runExclusive(driveScopes, (client) async {
      if (client.currentUser != null) {
        await client.signOut();
      }
      return await client.signIn();
    });
    _emitUser(account);
    if (account != null) {
      resetAutoBackupCooldown();
    }
    return account;
  }

  Future<GoogleSignInAccount?> signInSilently({
    bool reAuthenticate = false,
  }) async {
    try {
      final account = await _coordinator.runExclusive(
        driveScopes,
        (client) => client.signInSilently(reAuthenticate: reAuthenticate),
      );
      _emitUser(account);
      return account;
    } catch (e) {
      debugPrint('[BackupService] signInSilently error: $e');
      return null;
    }
  }

  Future<void> signOutFromGoogle() async {
    await _coordinator.runExclusive(
      driveScopes,
      (client) => client.signOut(),
    );
    _emitUser(null);
  }

  Stream<GoogleSignInAccount?> get currentUserStream =>
      _currentUserController.stream;

  Future<gapis.AuthClient> _getAuthenticatedClient({
    bool interactive = true,
  }) {
    return _coordinator.runExclusive(driveScopes, (client) async {
      if (client.currentUser == null) {
        final restored = await client.signInSilently(reAuthenticate: true);
        _emitUser(restored);
      }

      if (client.currentUser == null) {
        if (!interactive) {
          throw StateError('User not signed in');
        }
        final account = await client.signIn();
        _emitUser(account);
        if (account == null) throw Exception('Sign in was cancelled');
      }

      var authClient = await client.authenticatedClient();
      if (authClient == null) {
        if (!interactive) {
          throw StateError('Could not get authenticated client silently');
        }
        await client.signOut();
        final account = await client.signIn();
        _emitUser(account);
        if (account == null) throw Exception('Sign in was cancelled');
        authClient = await client.authenticatedClient();
        if (authClient == null) {
          throw Exception('Could not get authenticated client');
        }
      }
      return authClient;
    });
  }

  Future<void> _clearCachedAccessToken() async {
    await _coordinator.runExclusive(driveScopes, (client) async {
      try {
        await client.currentUser?.clearAuthCache();
      } catch (_) {}
    });
  }

  Future<bool> _requestDriveScopesInteractively() {
    return _coordinator.runExclusive(driveScopes, (client) async {
      try {
        return await client.requestScopes(driveScopes);
      } catch (_) {
        return false;
      }
    });
  }

  Future<T> _runWithDriveApi<T>({
    required bool interactive,
    required Future<T> Function(drive.DriveApi driveApi) action,
  }) async {
    Future<T> attempt() async {
      final httpClient = await _getAuthenticatedClient(
        interactive: interactive,
      );
      try {
        return await action(drive.DriveApi(httpClient));
      } finally {
        httpClient.close();
      }
    }

    try {
      return await attempt();
    } on drive.DetailedApiRequestError catch (e) {
      if (e.status == 401) {
        await _clearCachedAccessToken();
        return await attempt();
      }
      if (e.status == 403 && interactive) {
        final granted = await _requestDriveScopesInteractively();
        if (granted) {
          await _clearCachedAccessToken();
          return await attempt();
        }
      }
      rethrow;
    }
  }

  Future<void> _recordBackupCompleted() async {
    final completedMs = _clock().millisecondsSinceEpoch;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(lastDriveBackupMsKey, completedMs);
    _lastBackupMsNotifier.value = completedMs;
    _lastFailedAutoAttemptAt = null;
  }

  /// Checks whether daily cloud backup is enabled and due today, and silently
  /// uploads a backup to Google Drive if so.
  ///
  /// Safe to call from both `initState` and `AppLifecycleState.resumed`:
  /// concurrent calls are ignored while a check or upload is already running.
  Future<bool> triggerAutoBackupIfDue() async {
    if (_isAutoBackupRunning || _activeUpload != null) {
      debugPrint('[AutoBackup] Skipped — backup check/upload already running');
      return false;
    }

    _isAutoBackupRunning = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final cloudEnabled = prefs.getBool(cloudBackupEnabledKey) ?? false;
      debugPrint('[AutoBackup] Gate 1 — cloud_backup_enabled: $cloudEnabled');
      if (!cloudEnabled) return false;

      final now = _clock();
      final lastBackupMs = prefs.getInt(lastDriveBackupMsKey) ?? 0;
      _lastBackupMsNotifier.value = lastBackupMs;
      final isDue = isAutoBackupDue(lastBackupMs: lastBackupMs, now: now);
      debugPrint(
        '[AutoBackup] Gate 2 — last_drive_backup_ms: $lastBackupMs, isDue: $isDue',
      );
      if (!isDue) {
        debugPrint('[AutoBackup] Gate 2 BLOCKED — already backed up today');
        return false;
      }

      if (_lastFailedAutoAttemptAt != null &&
          now.difference(_lastFailedAutoAttemptAt!) <
              autoBackupFailureRetryCooldown) {
        debugPrint('[AutoBackup] Cooldown active after recent failed attempt');
        return false;
      }

      // Let any in-flight startup PremiumAuthService restore finish first so
      // both GoogleSignIn flows run cleanly in sequence.
      await _waitForPendingAuthRestore();

      // Re-check gates in case settings changed or a manual backup completed
      // while waiting for session restore.
      if (!(prefs.getBool(cloudBackupEnabledKey) ?? false)) return false;
      final refreshedLastMs = prefs.getInt(lastDriveBackupMsKey) ?? 0;
      if (!isAutoBackupDue(lastBackupMs: refreshedLastMs, now: _clock())) {
        return false;
      }

      final account = await signInSilently(reAuthenticate: true);
      debugPrint(
        '[AutoBackup] Gate 3 — signInSilently result: ${account?.email ?? 'NULL'}',
      );
      if (account == null) {
        _lastFailedAutoAttemptAt = _clock();
        return false;
      }

      debugPrint('[AutoBackup] Starting uploadToDrive...');
      await uploadToDrive(interactive: false);
      debugPrint('[AutoBackup] SUCCESS — backup completed');
      return true;
    } catch (e) {
      _lastFailedAutoAttemptAt = _clock();
      debugPrint('[AutoBackup] FAILED — $e');
      return false;
    } finally {
      _isAutoBackupRunning = false;
    }
  }

  Future<void> uploadToDrive({bool interactive = true}) {
    final existing = _activeUpload;
    if (existing != null) return existing;

    final future = _performUploadToDrive(interactive: interactive);
    _activeUpload = future;
    return future.whenComplete(() {
      if (identical(_activeUpload, future)) {
        _activeUpload = null;
      }
    });
  }

  Future<void> _performUploadToDrive({required bool interactive}) async {
    final override = _uploadOverride;
    if (override != null) {
      await override(interactive: interactive);
      await _recordBackupCompleted();
      return;
    }

    final tempDir = await getTemporaryDirectory();
    final tempPath = p.join(tempDir.path, 'drive_export_temp.sqlite');
    try {
      final db = _requireRef.read(databaseProvider);
      await db.exportDecrypted(tempPath);

      final file = File(tempPath);
      final fileSize = await file.length();
      final now = _clock();
      final fileName =
          'rich_together_backup_${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}.sqlite';

      await _runWithDriveApi<void>(
        interactive: interactive,
        action: (driveApi) async {
          final driveFile = drive.File()
            ..name = fileName
            ..parents = ['appDataFolder'];

          await driveApi.files.create(
            driveFile,
            uploadMedia: drive.Media(file.openRead(), fileSize),
          );

          // Rotate: keep only the latest 14 backups
          final allFiles = await driveApi.files.list(
            q: "name contains 'rich_together_backup_' and 'appDataFolder' in parents and trashed = false",
            spaces: 'appDataFolder',
            $fields: 'files(id, name, createdTime)',
            orderBy: 'createdTime desc',
          );
          final files = allFiles.files ?? [];
          if (files.length > 14) {
            for (final old in files.sublist(14)) {
              if (old.id != null) {
                try {
                  await driveApi.files.delete(old.id!);
                } catch (_) {}
              }
            }
          }
        },
      );

      await _recordBackupCompleted();
    } finally {
      try {
        await File(tempPath).delete();
      } catch (_) {}
    }
  }

  Future<List<drive.File>> listBackups() {
    return _runWithDriveApi<List<drive.File>>(
      interactive: true,
      action: (driveApi) async {
        final fileList = await driveApi.files.list(
          q: "name contains 'rich_together_backup_' and 'appDataFolder' in parents and trashed = false",
          spaces: 'appDataFolder',
          $fields: 'files(id, name, createdTime, size)',
          orderBy: 'createdTime desc',
        );
        return fileList.files ?? [];
      },
    );
  }

  Future<void> restoreFromDrive(String fileId) async {
    final tempDir = await getTemporaryDirectory();
    final tempPlainPath = p.join(tempDir.path, 'restore_plain_temp.sqlite');
    final tempEncPath = p.join(tempDir.path, 'restore_enc_temp.sqlite');
    try {
      await _runWithDriveApi<void>(
        interactive: true,
        action: (driveApi) async {
          final drive.Media media =
              await driveApi.files.get(
                    fileId,
                    downloadOptions: drive.DownloadOptions.fullMedia,
                  )
                  as drive.Media;

          final List<int> dataStore = [];
          await for (final data in media.stream) {
            dataStore.addAll(data);
          }
          await File(tempPlainPath).writeAsBytes(dataStore);
        },
      );

      final ref = _requireRef;
      final enc = ref.read(encryptionServiceProvider);
      final key = await enc.getOrCreateKey();
      await enc.encryptPlainDatabase(tempPlainPath, tempEncPath, key);

      final currentDbPath = await _dbPath;
      final db = ref.read(databaseProvider);
      await db.clearAllData();
      await db.close();
      await File(tempEncPath).copy(currentDbPath);
      // Remove stale WAL/SHM files so the restored DB opens cleanly.
      for (final suffix in ['-wal', '-shm']) {
        final f = File('$currentDbPath$suffix');
        if (await f.exists()) await f.delete();
      }

      // Force Riverpod to recreate the database instance and cascade to all DAO/Stream providers
      ref.invalidate(databaseProvider);
    } finally {
      try {
        await File(tempPlainPath).delete();
      } catch (_) {}
      try {
        await File(tempEncPath).delete();
      } catch (_) {}
    }
  }
}
