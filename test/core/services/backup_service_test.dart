import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:rich_together/core/services/backup_service.dart';
import 'package:rich_together/core/services/google_sign_in_coordinator.dart';
import 'package:rich_together/core/services/premium_auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Simulates the native Android `GoogleSignInPlugin.Delegate`:
/// - Single global `requestedScopes` overwritten by each `init` call.
/// - Single `pendingOperation` slot that throws `PlatformException` with
///   `Concurrent operations detected` if two calls overlap.
class _FakeAndroidGoogleSignInChannel {
  static const MethodChannel _channel = MethodChannel(
    'plugins.flutter.io/google_sign_in',
  );

  List<String> requestedScopes = <String>[];
  String? pendingOperation;
  int initCalls = 0;
  int signInSilentlyCalls = 0;
  int getTokensCalls = 0;
  int concurrentCollisions = 0;
  Duration signInLatency;
  bool signedIn = true;
  bool driveScopeGranted = true;
  final List<List<String>> scopesAtSignInSilently = <List<String>>[];
  final List<List<String>> scopesAtGetTokens = <List<String>>[];

  _FakeAndroidGoogleSignInChannel({
    this.signInLatency = const Duration(milliseconds: 25),
  });

  void install() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, _handle);
  }

  void uninstall() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  }

  Future<Object?> _handle(MethodCall call) async {
    if (call.method == 'init') {
      initCalls++;
      final args = Map<String, dynamic>.from(call.arguments as Map);
      requestedScopes = List<String>.from(args['scopes'] as List? ?? const []);
      return null;
    }

    if (pendingOperation != null) {
      concurrentCollisions++;
      throw PlatformException(
        code: 'exception',
        message:
            'Concurrent operations detected: $pendingOperation, ${call.method}',
      );
    }

    pendingOperation = call.method;
    try {
      if (signInLatency > Duration.zero) {
        await Future<void>.delayed(signInLatency);
      }

      switch (call.method) {
        case 'signInSilently':
        case 'signIn':
          if (call.method == 'signInSilently') signInSilentlyCalls++;
          scopesAtSignInSilently.add(List<String>.from(requestedScopes));
          if (!signedIn) return null;
          if (requestedScopes.contains(drive.DriveApi.driveAppdataScope) &&
              !driveScopeGranted) {
            throw PlatformException(
              code: 'sign_in_required',
              message: 'Drive scope not granted',
            );
          }
          return <String, dynamic>{
            'displayName': 'Richer User',
            'email': 'user@example.com',
            'id': 'google-uid-123',
            'photoUrl': null,
            'idToken': 'fake-id-token',
            'serverAuthCode': null,
          };
        case 'getTokens':
          getTokensCalls++;
          scopesAtGetTokens.add(List<String>.from(requestedScopes));
          if (!requestedScopes.contains(drive.DriveApi.driveAppdataScope)) {
            throw PlatformException(
              code: 'exception',
              message: 'Missing driveAppdataScope in native requestedScopes',
            );
          }
          return <String, dynamic>{
            'idToken': 'fake-id-token',
            'accessToken': 'fake-drive-access-token',
            'serverAuthCode': null,
          };
        case 'signOut':
        case 'disconnect':
        case 'clearAuthCache':
          return null;
        case 'isSignedIn':
          return signedIn;
        case 'requestScopes':
          driveScopeGranted = true;
          return true;
        default:
          return null;
      }
    } finally {
      pendingOperation = null;
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeAndroidGoogleSignInChannel fakeChannel;

  setUp(() {
    GoogleSignInCoordinator.instance.resetForTesting();
    PremiumAuthService().resetForTesting();
    fakeChannel = _FakeAndroidGoogleSignInChannel()..install();
  });

  tearDown(() {
    fakeChannel.uninstall();
    GoogleSignInCoordinator.instance.resetForTesting();
    PremiumAuthService().resetForTesting();
  });

  group('BackupService.isAutoBackupDue', () {
    test('returns true when never backed up (lastBackupMs <= 0)', () {
      expect(
        BackupService.isAutoBackupDue(
          lastBackupMs: 0,
          now: DateTime(2026, 12, 27, 9, 0),
        ),
        isTrue,
      );
    });

    test('returns false when already backed up earlier on the same calendar day', () {
      final morning = DateTime(2026, 12, 27, 7, 30);
      final lateNight = DateTime(2026, 12, 27, 23, 45);
      expect(
        BackupService.isAutoBackupDue(
          lastBackupMs: morning.millisecondsSinceEpoch,
          now: lateNight,
        ),
        isFalse,
      );
    });

    test('returns true next morning even if < 24 hours since late-night backup', () {
      // Manual/auto backup at 10:45 PM yesterday; user opens app at 7:15 AM today (8.5h later)
      final lastNight = DateTime(2026, 12, 26, 22, 45);
      final nextMorning = DateTime(2026, 12, 27, 7, 15);
      expect(
        BackupService.isAutoBackupDue(
          lastBackupMs: lastNight.millisecondsSinceEpoch,
          now: nextMorning,
        ),
        isTrue,
      );
    });

    test('returns true when >= 24h elapsed even if calendar date has not advanced', () {
      final base = DateTime(2026, 12, 27, 1, 0);
      final plus24h = base.add(const Duration(hours: 24));
      expect(
        BackupService.isAutoBackupDue(
          lastBackupMs: base.millisecondsSinceEpoch,
          now: plus24h,
        ),
        isTrue,
      );
    });
  });

  group('Android GoogleSignIn collision & scope synchronization', () {
    test(
      'serializes concurrent cold-start PremiumAuthService restore and BackupService auto-backup without collision',
      () async {
        final now = DateTime(2026, 12, 27, 10, 0);
        SharedPreferences.setMockInitialValues({
          'auth_provider': 'google',
          'premium_cache_ts': now.millisecondsSinceEpoch,
          BackupService.cloudBackupEnabledKey: true,
          BackupService.lastDriveBackupMsKey: 0,
        });

        var uploadCount = 0;
        bool? uploadedInteractiveFlag;

        final backupService = BackupService(
          null,
          clock: () => now,
          uploadOverride: ({required bool interactive}) async {
            uploadCount++;
            uploadedInteractiveFlag = interactive;
          },
        );

        // Simulate SplashScreen firing PremiumAuthService.triggerSessionRestore()
        // at the exact same moment DashboardShell triggers auto-backup.
        PremiumAuthService().triggerSessionRestore();
        final ran = await backupService.triggerAutoBackupIfDue();

        expect(ran, isTrue);
        expect(fakeChannel.concurrentCollisions, 0);
        expect(PremiumAuthService().email, 'user@example.com');
        expect(uploadCount, 1);
        expect(uploadedInteractiveFlag, isFalse);

        // Verify PremiumAuthService used [] scopes first, and BackupService
        // re-initialized native scopes to [driveAppdataScope].
        expect(fakeChannel.scopesAtSignInSilently.first, isEmpty);
        expect(
          fakeChannel.scopesAtSignInSilently.last,
          equals([drive.DriveApi.driveAppdataScope]),
        );

        final prefs = await SharedPreferences.getInstance();
        expect(
          prefs.getInt(BackupService.lastDriveBackupMsKey),
          now.millisecondsSinceEpoch,
        );
        expect(
          backupService.lastBackupMsListenable.value,
          now.millisecondsSinceEpoch,
        );
      },
    );

    test(
      're-applies driveAppdataScope on next-day resume even after PremiumAuthService initialized with empty scopes',
      () async {
        var currentNow = DateTime(2026, 12, 26, 21, 0);
        SharedPreferences.setMockInitialValues({
          BackupService.cloudBackupEnabledKey: true,
          BackupService.lastDriveBackupMsKey: 0,
        });

        var uploadCount = 0;
        late BackupService backupService;
        backupService = BackupService(
          null,
          clock: () => currentNow,
          uploadOverride: ({required bool interactive}) async {
            // Also exercise Drive authenticated token retrieval via MethodChannel
            final account = await backupService.signInSilently();
            expect(account, isNotNull);
            final auth = await account!.authentication;
            expect(auth.accessToken, 'fake-drive-access-token');
            uploadCount++;
          },
        );

        // Day 1 evening: initial auto-backup runs
        expect(await backupService.triggerAutoBackupIfDue(), isTrue);
        expect(uploadCount, 1);

        // Same evening: re-triggering on same calendar day is skipped
        currentNow = DateTime(2026, 12, 26, 23, 30);
        expect(await backupService.triggerAutoBackupIfDue(), isFalse);
        expect(uploadCount, 1);

        // Meanwhile, PremiumAuthService runs with empty scopes ([]), overwriting
        // the native plugin's global requestedScopes to [].
        await GoogleSignInCoordinator.instance.runExclusive(
          const <String>[],
          (client) => client.signInSilently(),
        );
        expect(fakeChannel.requestedScopes, isEmpty);

        // Day 2 morning (only 9 hours later, app resumed from background):
        // auto-backup must run AND restore driveAppdataScope before getTokens!
        currentNow = DateTime(2026, 12, 27, 8, 30);
        expect(await backupService.triggerAutoBackupIfDue(), isTrue);
        expect(uploadCount, 2);
        expect(
          fakeChannel.scopesAtGetTokens.last,
          equals([drive.DriveApi.driveAppdataScope]),
        );
      },
    );
  });

  group('Failure cooldown and in-flight deduplication', () {
    test(
      'throttles retries for 5 minutes after a failed auto-backup, then succeeds once online',
      () async {
        var currentNow = DateTime(2026, 12, 27, 7, 30);
        SharedPreferences.setMockInitialValues({
          BackupService.cloudBackupEnabledKey: true,
          BackupService.lastDriveBackupMsKey: 0,
        });

        var shouldFail = true;
        var attempts = 0;

        final backupService = BackupService(
          null,
          clock: () => currentNow,
          waitForPendingAuthRestore: () async {},
          uploadOverride: ({required bool interactive}) async {
            attempts++;
            if (shouldFail) {
              throw Exception('Network unreachable');
            }
          },
        );

        // First attempt while offline fails
        expect(await backupService.triggerAutoBackupIfDue(), isFalse);
        expect(attempts, 1);

        // Resuming 2 minutes later is throttled by cooldown
        shouldFail = false;
        currentNow = currentNow.add(const Duration(minutes: 2));
        expect(await backupService.triggerAutoBackupIfDue(), isFalse);
        expect(attempts, 1);

        // Resuming after 5+ minutes retries and succeeds
        currentNow = currentNow.add(const Duration(minutes: 4));
        expect(await backupService.triggerAutoBackupIfDue(), isTrue);
        expect(attempts, 2);
      },
    );

    test('deduplicates overlapping triggerAutoBackupIfDue calls', () async {
      final now = DateTime(2026, 12, 27, 9, 0);
      SharedPreferences.setMockInitialValues({
        BackupService.cloudBackupEnabledKey: true,
        BackupService.lastDriveBackupMsKey: 0,
      });

      final uploadCompleter = Completer<void>();
      var uploadStarts = 0;

      final backupService = BackupService(
        null,
        clock: () => now,
        waitForPendingAuthRestore: () async {},
        uploadOverride: ({required bool interactive}) async {
          uploadStarts++;
          await uploadCompleter.future;
        },
      );

      final first = backupService.triggerAutoBackupIfDue();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final second = await backupService.triggerAutoBackupIfDue();
      expect(second, isFalse);

      uploadCompleter.complete();
      expect(await first, isTrue);
      expect(uploadStarts, 1);
    });
  });
}
