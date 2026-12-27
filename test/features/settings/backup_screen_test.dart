import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rich_together/core/localization/app_translations.dart';
import 'package:rich_together/core/localization/translations_en.dart';
import 'package:rich_together/core/localization/translations_id.dart';
import 'package:rich_together/core/providers/locale_provider.dart';
import 'package:rich_together/core/providers/profile_provider.dart';
import 'package:rich_together/core/providers/service_providers.dart';
import 'package:rich_together/core/services/backup_service.dart';
import 'package:rich_together/core/services/google_sign_in_coordinator.dart';
import 'package:rich_together/features/receipt_items/presentation/providers/item_providers.dart';
import 'package:rich_together/features/settings/presentation/screens/backup_screen.dart';
import 'package:rich_together/shared/theme/app_theme_mode.dart';
import 'package:rich_together/shared/theme/theme_provider_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setupFirebaseCoreMocks();

  const googleSignInChannel = MethodChannel(
    'plugins.flutter.io/google_sign_in',
  );

  setUpAll(() async {
    await Firebase.initializeApp();
  });

  setUp(() {
    GoogleSignInCoordinator.instance.resetForTesting();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(googleSignInChannel, (call) async {
          switch (call.method) {
            case 'init':
              return null;
            case 'signInSilently':
            case 'signIn':
              return <String, dynamic>{
                'displayName': 'Richer Tester',
                'email': 'tester@example.com',
                'id': 'uid-tester',
                'photoUrl': null,
                'idToken': 'token',
                'serverAuthCode': null,
              };
            default:
              return null;
          }
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(googleSignInChannel, null);
    GoogleSignInCoordinator.instance.resetForTesting();
  });

  final locales = <(String, AppTranslations)>[
    ('en', AppTranslationsEn()),
    ('id', AppTranslationsId()),
  ];

  final themes = <(String, AppThemeMode, Brightness)>[
    ('default', AppThemeMode.defaultTheme, Brightness.dark),
    ('dark', AppThemeMode.dark, Brightness.dark),
    ('light', AppThemeMode.light, Brightness.light),
    ('system-dark', AppThemeMode.system, Brightness.dark),
    ('system-light', AppThemeMode.system, Brightness.light),
  ];

  Future<void> pumpUntilIdle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    await tester.pumpAndSettle();
  }

  for (final (langCode, trans) in locales) {
    for (final (themeName, themeMode, platformBrightness) in themes) {
      testWidgets(
        'BackupScreen renders localized status & updates live on auto-backup ($langCode / $themeName)',
        (tester) async {
          final now = DateTime(2026, 12, 27, 14, 0);
          SharedPreferences.setMockInitialValues({
            BackupService.cloudBackupEnabledKey: false,
            BackupService.lastDriveBackupMsKey: 0,
          });

          var uploadRuns = 0;
          final backupService = BackupService(
            null,
            clock: () => now,
            waitForPendingAuthRestore: () async {},
            uploadOverride: ({required bool interactive}) async {
              uploadRuns++;
            },
          );

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                translationsProvider.overrideWithValue(trans),
                localeProvider.overrideWithValue(Locale(langCode)),
                cardShadowProvider.overrideWithValue(false),
                backupServiceProvider.overrideWithValue(backupService),
                premiumEnabledProvider.overrideWithValue(false),
                iapEnabledProvider.overrideWithValue(false),
                premiumStatusProvider.overrideWithValue(true),
                itemsFeatureVisibleProvider.overrideWithValue(false),
              ],
              child: MediaQuery(
                data: MediaQueryData(platformBrightness: platformBrightness),
                child: MaterialApp(
                  builder: (context, nav) =>
                      AppThemeProvider(themeMode: themeMode, child: nav!),
                  home: const BackupScreen(),
                ),
              ),
            ),
          );
          await pumpUntilIdle(tester);

          expect(find.text(trans.backupCloudEnable), findsOneWidget);

          // Toggle Cloud Backup ON while signed in — triggers immediate due
          // auto-backup and updates status from "Never backed up" to "just now".
          await tester.tap(find.byType(SwitchListTile));
          await pumpUntilIdle(tester);

          expect(uploadRuns, 1);
          expect(find.byKey(const Key('backup-last-status-text')), findsOneWidget);
          expect(find.text(trans.backupLastJustNow), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets(
    'AppLifecycleState.resumed triggers due auto-backup on the next calendar day',
    (tester) async {
      var currentNow = DateTime(2026, 12, 26, 22, 0);
      SharedPreferences.setMockInitialValues({
        BackupService.cloudBackupEnabledKey: true,
        BackupService.lastDriveBackupMsKey: currentNow.millisecondsSinceEpoch,
      });

      var uploads = 0;
      final backupService = BackupService(
        null,
        clock: () => currentNow,
        waitForPendingAuthRestore: () async {},
        uploadOverride: ({required bool interactive}) async {
          uploads++;
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [backupServiceProvider.overrideWithValue(backupService)],
          child: const MaterialApp(home: _LifecycleAutoBackupHarness()),
        ),
      );
      await pumpUntilIdle(tester);

      // Same calendar day on launch -> no upload
      expect(uploads, 0);

      // Advance clock to next morning (only 9 hours later) and resume app
      currentNow = DateTime(2026, 12, 27, 7, 0);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await pumpUntilIdle(tester);

      expect(uploads, 1);

      // Resuming again later the same day does not re-upload
      currentNow = DateTime(2026, 12, 27, 18, 0);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await pumpUntilIdle(tester);

      expect(uploads, 1);
    },
  );
}

/// Minimal harness matching DashboardShell's lifecycle auto-backup wiring.
class _LifecycleAutoBackupHarness extends ConsumerStatefulWidget {
  const _LifecycleAutoBackupHarness();

  @override
  ConsumerState<_LifecycleAutoBackupHarness> createState() =>
      _LifecycleAutoBackupHarnessState();
}

class _LifecycleAutoBackupHarnessState
    extends ConsumerState<_LifecycleAutoBackupHarness>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(backupServiceProvider).triggerAutoBackupIfDue();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(backupServiceProvider).triggerAutoBackupIfDue();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const Scaffold(body: SizedBox());
}
