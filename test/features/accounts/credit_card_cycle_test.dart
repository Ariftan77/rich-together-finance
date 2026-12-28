import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rich_together/core/database/database.dart';
import 'package:rich_together/core/models/enums.dart';
import 'package:rich_together/core/providers/balance_privacy_provider.dart';
import 'package:rich_together/core/providers/profile_provider.dart';
import 'package:rich_together/features/accounts/presentation/utils/credit_card_cycle.dart';
import 'package:rich_together/features/accounts/presentation/widgets/account_card.dart';
import 'package:rich_together/shared/theme/app_theme.dart';
import 'package:rich_together/shared/theme/app_theme_mode.dart';
import 'package:rich_together/shared/theme/theme_provider_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

Transaction _tx({
  required int id,
  required int accountId,
  int? toAccountId,
  required TransactionType type,
  required double amount,
  double? destinationAmount,
  required DateTime date,
  DateTime? deletedAt,
}) {
  return Transaction(
    id: id,
    profileId: 1,
    accountId: accountId,
    toAccountId: toAccountId,
    type: type,
    amount: amount,
    destinationAmount: destinationAmount,
    date: date,
    title: 'tx $id',
    createdAt: date,
    deletedAt: deletedAt,
    isSynced: false,
  );
}

Account _creditCard({
  int? billingCycleDay = 14,
  int? paymentDueDay = 2,
}) {
  return Account(
    id: 10,
    profileId: 1,
    name: 'BCA Visa Infinite',
    type: AccountType.creditCard,
    currency: Currency.idr,
    initialBalance: 0,
    isActive: true,
    billingCycleDay: billingCycleDay,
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

  group('CreditCardCycleDates', () {
    test('now.day >= billingCycleDay with due date in next month', () {
      final dates = CreditCardCycleDates.forAccount(
        billingCycleDay: 14,
        paymentDueDay: 2,
        now: DateTime(2026, 12, 28),
      );

      expect(dates.prevStart, DateTime(2026, 11, 14));
      expect(dates.prevEnd, DateTime(2026, 12, 13));
      expect(dates.currentStart, DateTime(2026, 12, 14));
      expect(dates.nextStart, DateTime(2027, 1, 14));
      expect(dates.prevDueDate, DateTime(2027, 1, 2));
      expect(dates.prevRangeLabel, '14 Nov–13 Dec');
      expect(dates.openRangeLabel, '14 Dec–now');
      expect(dates.prevDueLabel, 'Due Jan 2');
    });

    test('now.day >= billingCycleDay with due date in same month', () {
      final dates = CreditCardCycleDates.forAccount(
        billingCycleDay: 8,
        paymentDueDay: 27,
        now: DateTime(2026, 12, 28),
      );

      expect(dates.prevStart, DateTime(2026, 11, 8));
      expect(dates.prevEnd, DateTime(2026, 12, 7));
      expect(dates.currentStart, DateTime(2026, 12, 8));
      expect(dates.prevDueDate, DateTime(2026, 12, 27));
      expect(dates.prevDueLabel, 'Due Dec 27');
    });

    test('now.day < billingCycleDay rolls back across year boundary', () {
      final dates = CreditCardCycleDates.forAccount(
        billingCycleDay: 14,
        paymentDueDay: 2,
        now: DateTime(2027, 1, 5),
      );

      expect(dates.prevStart, DateTime(2026, 11, 14));
      expect(dates.prevEnd, DateTime(2026, 12, 13));
      expect(dates.currentStart, DateTime(2026, 12, 14));
      expect(dates.nextStart, DateTime(2027, 1, 14));
      expect(dates.prevDueDate, DateTime(2027, 1, 2));
    });

    test('billingCycleDay == 1 resolves previous month end accurately', () {
      final dates = CreditCardCycleDates.forAccount(
        billingCycleDay: 1,
        paymentDueDay: 18,
        now: DateTime(2026, 12, 20),
      );

      expect(dates.prevStart, DateTime(2026, 11, 1));
      expect(dates.prevEnd, DateTime(2026, 11, 30));
      expect(dates.currentStart, DateTime(2026, 12, 1));
      expect(dates.prevDueDate, DateTime(2026, 12, 18));
    });
  });

  group('CreditCardCycleSummary waterfall allocation', () {
    final dates = CreditCardCycleDates.forAccount(
      billingCycleDay: 14,
      paymentDueDay: 2,
      now: DateTime(2026, 12, 28),
    );

    test('no payment leaves prev remaining and open negative', () {
      final s = CreditCardCycleSummary.compute(
        dates: dates,
        prevSpending: 3000000,
        openSpending: 1200000,
        paymentsInOpenCycle: 0,
      );

      expect(s.prevRemaining, 3000000);
      expect(s.openBalance, -1200000);
      expect(s.hasPrevBill, isTrue);
      expect(s.hasPrevRemaining, isTrue);
      expect(s.isPrevPaid, isFalse);
    });

    test('partial payment reduces prev only', () {
      final s = CreditCardCycleSummary.compute(
        dates: dates,
        prevSpending: 3000000,
        openSpending: 1200000,
        paymentsInOpenCycle: 2000000,
      );

      expect(s.prevRemaining, 1000000);
      expect(s.excessPayment, 0);
      expect(s.openBalance, -1200000);
    });

    test('exact payment marks prev paid and leaves open untouched', () {
      final s = CreditCardCycleSummary.compute(
        dates: dates,
        prevSpending: 3000000,
        openSpending: 1200000,
        paymentsInOpenCycle: 3000000,
      );

      expect(s.prevRemaining, 0);
      expect(s.isPrevPaid, isTrue);
      expect(s.openBalance, -1200000);
    });

    test('slight overpayment overflows into open cycle', () {
      final s = CreditCardCycleSummary.compute(
        dates: dates,
        prevSpending: 3000000,
        openSpending: 1200000,
        paymentsInOpenCycle: 3500000,
      );

      expect(s.prevRemaining, 0);
      expect(s.isPrevPaid, isTrue);
      expect(s.openBalance, -700000);
    });

    test('large overpayment turns open cycle positive (+800k)', () {
      final s = CreditCardCycleSummary.compute(
        dates: dates,
        prevSpending: 3000000,
        openSpending: 1200000,
        paymentsInOpenCycle: 5000000,
      );

      expect(s.prevRemaining, 0);
      expect(s.isPrevPaid, isTrue);
      expect(s.excessPayment, 2000000);
      expect(s.openBalance, 800000);
    });

    test('no prev bill reports hasPrevBill false', () {
      final s = CreditCardCycleSummary.compute(
        dates: dates,
        prevSpending: 0,
        openSpending: 500000,
        paymentsInOpenCycle: 0,
      );

      expect(s.hasPrevBill, isFalse);
      expect(s.isPrevPaid, isFalse);
      expect(s.openBalance, -500000);
    });

    test('fromTransactions handles cross-currency transfer, deleted, and out-of-range rows', () {
      const ccId = 10;
      const bankId = 1;
      final txs = [
        // Prev cycle spending
        _tx(
          id: 1,
          accountId: ccId,
          type: TransactionType.expense,
          amount: 3000000,
          date: DateTime(2026, 11, 20),
        ),
        // Prior-cycle payment (should NOT reduce prevSpending)
        _tx(
          id: 2,
          accountId: bankId,
          toAccountId: ccId,
          type: TransactionType.transfer,
          amount: 1000000,
          date: DateTime(2026, 11, 25),
        ),
        // Soft-deleted expense (ignored)
        _tx(
          id: 3,
          accountId: ccId,
          type: TransactionType.expense,
          amount: 999999,
          date: DateTime(2026, 12, 1),
          deletedAt: DateTime(2026, 12, 2),
        ),
        // Open cycle spending
        _tx(
          id: 4,
          accountId: ccId,
          type: TransactionType.expense,
          amount: 1200000,
          date: DateTime(2026, 12, 16),
        ),
        // Cross-currency payment in open cycle (destinationAmount used)
        _tx(
          id: 5,
          accountId: bankId,
          toAccountId: ccId,
          type: TransactionType.transfer,
          amount: 312.5,
          destinationAmount: 5000000,
          date: DateTime(2026, 12, 20),
        ),
        // Out-of-range future transaction (ignored)
        _tx(
          id: 6,
          accountId: ccId,
          type: TransactionType.expense,
          amount: 400000,
          date: DateTime(2027, 1, 20),
        ),
      ];

      final s = CreditCardCycleSummary.fromTransactions(
        dates: dates,
        accountId: ccId,
        transactions: txs,
      );

      expect(s.prevSpending, 3000000);
      expect(s.openSpending, 1200000);
      expect(s.paymentsInOpenCycle, 5000000);
      expect(s.prevRemaining, 0);
      expect(s.openBalance, 800000);
    });
  });

  group('AccountCard credit card cycle display', () {
    testWidgets('shows current cycle, prev cycle, and full balance without overflow at 320pt 1.3x', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(320, 900);
      addTearDown(tester.view.reset);

      final dates = CreditCardCycleDates.forAccount(
        billingCycleDay: 14,
        paymentDueDay: 2,
        now: DateTime(2026, 12, 28),
      );
      final summary = CreditCardCycleSummary.compute(
        dates: dates,
        prevSpending: 3000000,
        openSpending: 1200000,
        paymentsInOpenCycle: 0,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            showDecimalProvider.overrideWithValue(false),
            balancePrivacyProvider.overrideWith((_) => BalancePrivacyNotifier()..state = false),
          ],
          child: AppThemeProvider(
            themeMode: AppThemeMode.dark,
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: MediaQuery(
                data: const MediaQueryData(
                  size: Size(320, 900),
                  textScaler: TextScaler.linear(1.3),
                ),
                child: Scaffold(
                  body: Padding(
                    padding: const EdgeInsets.all(16),
                    child: AccountCard(
                      account: _creditCard(),
                      balance: -4200000,
                      cycleSummary: summary,
                      onTap: () {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Current · 14 Dec–now'), findsOneWidget);
      expect(find.text('Prev · 14 Nov–13 Dec'), findsOneWidget);
      expect(find.text('Due Jan 2'), findsOneWidget);
      expect(find.text('Full balance'), findsOneWidget);
    });

    testWidgets('shows Paid when previous closed bill is settled and positive credit on overpayment', (tester) async {
      final dates = CreditCardCycleDates.forAccount(
        billingCycleDay: 14,
        paymentDueDay: 2,
        now: DateTime(2026, 12, 28),
      );
      final summary = CreditCardCycleSummary.compute(
        dates: dates,
        prevSpending: 3000000,
        openSpending: 1200000,
        paymentsInOpenCycle: 5000000,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            showDecimalProvider.overrideWithValue(false),
            balancePrivacyProvider.overrideWith((_) => BalancePrivacyNotifier()..state = false),
          ],
          child: AppThemeProvider(
            themeMode: AppThemeMode.light,
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: Scaffold(
                body: Padding(
                  padding: const EdgeInsets.all(16),
                  child: AccountCard(
                    account: _creditCard(),
                    balance: 800000,
                    cycleSummary: summary,
                    onTap: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Paid'), findsOneWidget);
      expect(find.text('Due Jan 2'), findsNothing);
      expect(find.text('Full balance'), findsOneWidget);
    });
  });
}
