import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rich_together/core/database/database.dart';
import 'package:rich_together/core/models/enums.dart';
import 'package:rich_together/core/providers/balance_privacy_provider.dart';
import 'package:rich_together/core/providers/profile_provider.dart';
import 'package:rich_together/features/accounts/presentation/widgets/account_card.dart';
import 'package:rich_together/shared/theme/app_theme.dart';
import 'package:rich_together/shared/theme/app_theme_mode.dart';
import 'package:rich_together/shared/theme/theme_provider_widget.dart';
import 'package:rich_together/shared/widgets/animated_money_text.dart';
import 'package:rich_together/shared/widgets/glass_shimmer.dart';
import 'package:shared_preferences/shared_preferences.dart';

Account _makeAccount({
  required int id,
  required String name,
  required AccountType type,
  Currency currency = Currency.idr,
  int? paymentDueDay,
}) {
  return Account(
    id: id,
    profileId: 1,
    name: name,
    type: type,
    currency: currency,
    initialBalance: 0,
    isActive: true,
    paymentDueDay: paymentDueDay,
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
    isSynced: false,
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('AccountCard visual hierarchy & layout safety across 4 themes', () {
    for (final mode in AppThemeMode.values) {
      for (final scale in [1.0, 1.3]) {
        testWidgets(
          'renders all 5 AccountTypes without overflow ($mode, scale $scale, 320pt)',
          (tester) async {
            tester.view.devicePixelRatio = 1.0;
            tester.view.physicalSize = const Size(320, 900);
            addTearDown(tester.view.reset);

            final accounts = [
              (
                _makeAccount(
                  id: 1,
                  name: 'Dompet Tunai Harian Panjang',
                  type: AccountType.cash,
                ),
                1250000.0,
              ),
              (
                _makeAccount(
                  id: 2,
                  name: 'BCA Prioritas Utama',
                  type: AccountType.bank,
                ),
                1250000000.0,
              ),
              (
                _makeAccount(
                  id: 3,
                  name: 'GoPay & OVO Digital',
                  type: AccountType.eWallet,
                ),
                485000.0,
              ),
              (
                _makeAccount(
                  id: 4,
                  name: 'Interactive Brokers USD',
                  type: AccountType.investment,
                  currency: Currency.usd,
                ),
                42890.50,
              ),
              (
                _makeAccount(
                  id: 5,
                  name: 'Visa Infinite Kartu Kredit',
                  type: AccountType.creditCard,
                  paymentDueDay: 20,
                ),
                -8750000.0,
              ),
            ];

            await tester.pumpWidget(
              ProviderScope(
                overrides: [
                  cardShadowProvider.overrideWithValue(false),
                  showDecimalProvider.overrideWithValue(false),
                ],
                child: AppThemeProvider(
                  themeMode: mode,
                  child: MaterialApp(
                    theme: AppTheme.lightTheme,
                    darkTheme: AppTheme.darkTheme,
                    themeMode: mode.toFlutterThemeMode(),
                    builder: (context, child) => MediaQuery(
                      data: MediaQuery.of(context).copyWith(
                        textScaler: TextScaler.linear(scale),
                      ),
                      child: child!,
                    ),
                    home: Scaffold(
                      body: ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          for (final (acc, bal) in accounts)
                            AccountCard(
                              account: acc,
                              balance: bal,
                              onTap: () {},
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );

            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            expect(find.text('Outstanding'), findsOneWidget);
            expect(find.text('USD'), findsOneWidget);
          },
        );
      }
    }
  });

  group('AnimatedMoneyText & BalancePrivacyNotifier', () {
    testWidgets('animates count-up and masks when privacy toggle is active',
        (tester) async {
      final container = ProviderContainer(
        overrides: [
          cardShadowProvider.overrideWithValue(false),
          showDecimalProvider.overrideWithValue(false),
        ],
      );
      addTearDown(container.dispose);

      final acc = _makeAccount(
        id: 1,
        name: 'Main Bank',
        type: AccountType.bank,
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: AppThemeProvider(
            themeMode: AppThemeMode.defaultTheme,
            child: MaterialApp(
              home: Scaffold(
                body: AccountCard(
                  account: acc,
                  balance: 500000,
                  onTap: () {},
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.textContaining('500'), findsOneWidget);
      expect(find.textContaining('••••••'), findsNothing);

      await container.read(balancePrivacyProvider.notifier).toggle();
      await tester.pumpAndSettle();

      expect(find.textContaining('••••••'), findsOneWidget);
      expect(find.textContaining('500'), findsNothing);
    });
  });

  group('AnimatedProgressBar & GlassShimmerBox', () {
    for (final mode in AppThemeMode.values) {
      testWidgets('renders progress fill and reduced-motion shimmer ($mode)',
          (tester) async {
        await tester.pumpWidget(
          AppThemeProvider(
            themeMode: mode,
            child: MaterialApp(
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: true),
                child: child!,
              ),
              home: const Scaffold(
                body: Column(
                  children: [
                    GlassShimmerBox(width: 140, height: 20),
                    SizedBox(height: 12),
                    AnimatedProgressBar(value: 0.72, color: Colors.amber),
                  ],
                ),
              ),
            ),
          ),
        );

        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });
}
