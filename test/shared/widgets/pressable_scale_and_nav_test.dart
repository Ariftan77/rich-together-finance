import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rich_together/core/localization/translations_en.dart';
import 'package:rich_together/core/localization/translations_id.dart';
import 'package:rich_together/core/providers/profile_provider.dart';
import 'package:rich_together/shared/theme/app_page_transitions.dart';
import 'package:rich_together/shared/theme/app_theme.dart';
import 'package:rich_together/shared/theme/app_theme_mode.dart';
import 'package:rich_together/shared/theme/theme_provider_widget.dart';
import 'package:rich_together/shared/widgets/glass_bottom_nav.dart';
import 'package:rich_together/shared/widgets/glass_segmented_control.dart';
import 'package:rich_together/shared/widgets/pressable_scale.dart';

Widget _wrapWithTheme({
  required Widget child,
  required AppThemeMode mode,
  Brightness platformBrightness = Brightness.dark,
}) {
  return ProviderScope(
    overrides: [cardShadowProvider.overrideWithValue(false)],
    child: AppThemeProvider(
      themeMode: mode,
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: mode.toFlutterThemeMode(),
        builder: (context, appChild) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            platformBrightness: platformBrightness,
          ),
          child: appChild!,
        ),
        home: Scaffold(body: child),
      ),
    ),
  );
}

void main() {
  group('PressableScale', () {
    testWidgets('fires onTap synchronously without leaving pending timers',
        (tester) async {
      var tapped = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: PressableScale(
                onTap: () => tapped++,
                child: const Text('Tap Me'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Tap Me'));
      expect(tapped, 1);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('does not fire when disabled', (tester) async {
      var tapped = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: PressableScale(
                enabled: false,
                onTap: () => tapped++,
                child: const Text('Disabled'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Disabled'));
      expect(tapped, 0);
    });
  });

  group('GlassBottomNav across 4 themes and EN/ID locales', () {
    final locales = {
      'en': AppTranslationsEn(),
      'id': AppTranslationsId(),
    };

    for (final langEntry in locales.entries) {
      for (final mode in AppThemeMode.values) {
        final brightnesses = mode == AppThemeMode.system
            ? [Brightness.dark, Brightness.light]
            : [Brightness.dark];
        for (final brightness in brightnesses) {
          testWidgets(
            'renders and switches tabs cleanly (${langEntry.key}, $mode, $brightness)',
            (tester) async {
              tester.view.devicePixelRatio = 1.0;
              tester.view.physicalSize = const Size(360, 800);
              addTearDown(tester.view.reset);

              final trans = langEntry.value;
              var selected = 0;

              await tester.pumpWidget(
                StatefulBuilder(
                  builder: (context, setState) => _wrapWithTheme(
                    mode: mode,
                    platformBrightness: brightness,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: GlassBottomNav(
                        currentIndex: selected,
                        onTap: (i) => setState(() => selected = i),
                        items: [
                          BottomNavItem(
                            icon: Icons.receipt_long_outlined,
                            activeIcon: Icons.receipt_long,
                            label: trans.navTransactions,
                          ),
                          BottomNavItem(
                            icon: Icons.account_balance_wallet_outlined,
                            activeIcon: Icons.account_balance_wallet,
                            label: trans.navWallet,
                          ),
                          BottomNavItem(
                            icon: Icons.dashboard_outlined,
                            activeIcon: Icons.dashboard,
                            label: trans.dashboardOverview,
                          ),
                          BottomNavItem(
                            icon: Icons.trending_up_outlined,
                            activeIcon: Icons.trending_up,
                            label: trans.navWealth,
                          ),
                          BottomNavItem(
                            icon: Icons.settings_outlined,
                            activeIcon: Icons.settings,
                            label: trans.navSettings,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );

              expect(tester.takeException(), isNull);
              await tester.tap(find.text(trans.navWealth));
              await tester.pumpAndSettle();
              expect(selected, 3);
              expect(tester.takeException(), isNull);
            },
          );
        }
      }
    }
  });

  group('GlassSegmentedControl & AppRoutes.modal', () {
    for (final mode in AppThemeMode.values) {
      testWidgets('glides between segments in $mode', (tester) async {
        var value = 0;
        final en = AppTranslationsEn();
        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) => _wrapWithTheme(
              mode: mode,
              child: Center(
                child: GlassSegmentedControl<int>(
                  value: value,
                  options: const [0, 1, 2],
                  labels: [
                    en.entryTypeIncome,
                    en.entryTypeExpense,
                    en.entryTypeTransfer,
                  ],
                  onChanged: (v) => setState(() => value = v),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text(en.entryTypeTransfer));
        await tester.pumpAndSettle();
        expect(value, 2);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('AppRoutes.modal animates in and pops cleanly', (tester) async {
      var animationCompleted = false;
      await tester.pumpWidget(
        _wrapWithTheme(
          mode: AppThemeMode.defaultTheme,
          child: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () {
                Navigator.of(context).push(
                  AppRoutes.modal(
                    builder: (modalCtx) {
                      final route = ModalRoute.of(modalCtx);
                      route?.animation?.addStatusListener((status) {
                        if (status == AnimationStatus.completed) {
                          animationCompleted = true;
                        }
                      });
                      return Scaffold(
                        body: Center(
                          child: TextButton(
                            onPressed: () => Navigator.of(modalCtx).pop(),
                            child: const Text('Close Modal'),
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
              child: const Text('Open Modal'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Modal'));
      await tester.pumpAndSettle();
      expect(find.text('Close Modal'), findsOneWidget);
      expect(animationCompleted, isTrue);

      await tester.tap(find.text('Close Modal'));
      await tester.pumpAndSettle();
      expect(find.text('Close Modal'), findsNothing);
    });
  });
}
