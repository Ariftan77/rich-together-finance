import 'dart:math' as math;

import '../../../../core/database/database.dart';
import '../../../../core/models/enums.dart';

const double _kCycleEpsilon = 0.005;

const List<String> _kMonthNames = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// Date boundaries for a credit card's previous closed cycle and current open cycle.
class CreditCardCycleDates {
  final int billingCycleDay;
  final int? paymentDueDay;

  /// Inclusive start of the previous closed cycle (00:00:00 local).
  final DateTime prevStart;

  /// Inclusive start of the current open cycle / exclusive end of previous closed cycle.
  final DateTime currentStart;

  /// Inclusive last calendar day of the previous closed cycle (for display).
  final DateTime prevEnd;

  /// Exclusive end of the current open cycle (start of the next cycle).
  final DateTime nextStart;

  /// Due date for the previous closed cycle, when [paymentDueDay] is configured.
  final DateTime? prevDueDate;

  const CreditCardCycleDates({
    required this.billingCycleDay,
    required this.paymentDueDay,
    required this.prevStart,
    required this.currentStart,
    required this.prevEnd,
    required this.nextStart,
    required this.prevDueDate,
  });

  /// Computes cycle boundaries relative to [now] (defaults to `DateTime.now()`).
  ///
  /// [billingCycleDay] is clamped to `1..28` to avoid invalid calendar dates in
  /// shorter months (e.g., February).
  factory CreditCardCycleDates.forAccount({
    required int billingCycleDay,
    int? paymentDueDay,
    DateTime? now,
  }) {
    final safeCycleDay = billingCycleDay.clamp(1, 28);
    final safeDueDay = paymentDueDay?.clamp(1, 28);
    final ref = now ?? DateTime.now();

    final DateTime currentStart;
    final DateTime prevStart;
    final DateTime nextStart;

    if (ref.day >= safeCycleDay) {
      currentStart = DateTime(ref.year, ref.month, safeCycleDay);
      prevStart = DateTime(ref.year, ref.month - 1, safeCycleDay);
      nextStart = DateTime(ref.year, ref.month + 1, safeCycleDay);
    } else {
      currentStart = DateTime(ref.year, ref.month - 1, safeCycleDay);
      prevStart = DateTime(ref.year, ref.month - 2, safeCycleDay);
      nextStart = DateTime(ref.year, ref.month, safeCycleDay);
    }

    final prevEnd = DateTime(
      currentStart.year,
      currentStart.month,
      currentStart.day - 1,
    );

    DateTime? prevDueDate;
    if (safeDueDay != null) {
      // Statement closes at currentStart:
      // - If dueDay > billingCycleDay (e.g. cycle 8, due 27), due is in the same month as currentStart.
      // - If dueDay <= billingCycleDay (e.g. cycle 14, due 2), due is in the next month after currentStart.
      prevDueDate = safeDueDay > safeCycleDay
          ? DateTime(currentStart.year, currentStart.month, safeDueDay)
          : DateTime(currentStart.year, currentStart.month + 1, safeDueDay);
    }

    return CreditCardCycleDates(
      billingCycleDay: safeCycleDay,
      paymentDueDay: safeDueDay,
      prevStart: prevStart,
      currentStart: currentStart,
      prevEnd: prevEnd,
      nextStart: nextStart,
      prevDueDate: prevDueDate,
    );
  }

  /// Short label for the previous closed cycle, e.g. `14 Nov–13 Dec`.
  String get prevRangeLabel =>
      '${prevStart.day} ${_kMonthNames[prevStart.month - 1]}–${prevEnd.day} ${_kMonthNames[prevEnd.month - 1]}';

  /// Short label for the current open cycle, e.g. `14 Dec–now`.
  String get openRangeLabel =>
      '${currentStart.day} ${_kMonthNames[currentStart.month - 1]}–now';

  /// Short label for the previous cycle's due date, e.g. `Due Jan 2`.
  String? get prevDueLabel {
    final due = prevDueDate;
    if (due == null) return null;
    return 'Due ${_kMonthNames[due.month - 1]} ${due.day}';
  }
}

/// Waterfall-allocated credit card balances for the previous closed cycle
/// and the current open cycle.
///
/// Sign convention matches the rest of the app:
/// - [openBalance]: negative = owed, 0 = settled, positive = credit / overpayment.
/// - [prevRemaining]: always >= 0 (owed amount remaining on the previous closed bill).
class CreditCardCycleSummary {
  final CreditCardCycleDates dates;
  final double prevSpending;
  final double openSpending;
  final double paymentsInOpenCycle;
  final double paidToPrev;
  final double prevRemaining;
  final double excessPayment;
  final double openBalance;

  const CreditCardCycleSummary({
    required this.dates,
    required this.prevSpending,
    required this.openSpending,
    required this.paymentsInOpenCycle,
    required this.paidToPrev,
    required this.prevRemaining,
    required this.excessPayment,
    required this.openBalance,
  });

  bool get hasPrevBill => prevSpending > _kCycleEpsilon;
  bool get hasPrevRemaining => prevRemaining > _kCycleEpsilon;
  bool get isPrevPaid => hasPrevBill && !hasPrevRemaining;

  /// Pure waterfall calculation (oldest bill first):
  /// 1. Incoming payments/credits in the open cycle pay off [prevSpending] first.
  /// 2. Any leftover overflows into the current open cycle.
  factory CreditCardCycleSummary.compute({
    required CreditCardCycleDates dates,
    required double prevSpending,
    required double openSpending,
    required double paymentsInOpenCycle,
  }) {
    final safePrev = math.max(0.0, prevSpending);
    final safeOpen = math.max(0.0, openSpending);
    final safePayments = math.max(0.0, paymentsInOpenCycle);

    final paidToPrev = math.min(safePrev, safePayments);
    final prevRemaining = safePrev - paidToPrev;
    final excessPayment = safePayments - paidToPrev;
    final openBalance = excessPayment - safeOpen;

    return CreditCardCycleSummary(
      dates: dates,
      prevSpending: safePrev,
      openSpending: safeOpen,
      paymentsInOpenCycle: safePayments,
      paidToPrev: paidToPrev,
      prevRemaining: prevRemaining,
      excessPayment: excessPayment,
      openBalance: openBalance,
    );
  }

  /// Aggregates [transactions] touching [accountId] into a [CreditCardCycleSummary].
  ///
  /// Mirrors the sign rules in `TransactionDao.watchAllAccountBalanceDeltas`,
  /// including `COALESCE(destinationAmount, amount)` for cross-currency transfers.
  factory CreditCardCycleSummary.fromTransactions({
    required CreditCardCycleDates dates,
    required int accountId,
    required List<Transaction> transactions,
  }) {
    double prevSpending = 0;
    double openSpending = 0;
    double paymentsInOpenCycle = 0;

    for (final tx in transactions) {
      if (tx.deletedAt != null) continue;

      final isPrev = !tx.date.isBefore(dates.prevStart) &&
          tx.date.isBefore(dates.currentStart);
      final isOpen = !tx.date.isBefore(dates.currentStart) &&
          tx.date.isBefore(dates.nextStart);

      if (!isPrev && !isOpen) continue;

      // Source-account leg
      if (tx.accountId == accountId) {
        final isInflow = _isSourceInflow(tx.type);
        if (isInflow) {
          if (isOpen) paymentsInOpenCycle += tx.amount;
        } else {
          if (isPrev) prevSpending += tx.amount;
          if (isOpen) openSpending += tx.amount;
        }
      }

      // Destination-account leg (transfers only)
      if (tx.type == TransactionType.transfer && tx.toAccountId == accountId) {
        final inflowAmount = tx.destinationAmount ?? tx.amount;
        if (isOpen) paymentsInOpenCycle += inflowAmount;
      }
    }

    return CreditCardCycleSummary.compute(
      dates: dates,
      prevSpending: prevSpending,
      openSpending: openSpending,
      paymentsInOpenCycle: paymentsInOpenCycle,
    );
  }

  static bool _isSourceInflow(TransactionType type) {
    switch (type) {
      case TransactionType.income:
      case TransactionType.adjustmentIn:
      case TransactionType.debtIn:
      case TransactionType.debtPaymentIn:
      case TransactionType.investmentIn:
        return true;
      case TransactionType.expense:
      case TransactionType.transfer:
      case TransactionType.adjustmentOut:
      case TransactionType.debtOut:
      case TransactionType.debtPaymentOut:
      case TransactionType.investmentOut:
        return false;
    }
  }
}
