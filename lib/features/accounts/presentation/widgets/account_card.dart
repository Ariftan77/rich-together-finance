import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../../../core/database/database.dart';
import '../../../../core/models/enums.dart';
import '../../../../core/providers/balance_privacy_provider.dart';
import '../../../../core/providers/profile_provider.dart';
import '../../../../shared/theme/colors.dart';
import '../../../../shared/theme/theme_provider_widget.dart';
import '../../../../shared/widgets/animated_money_text.dart';
import '../../../../shared/widgets/glass_card.dart';
import '../providers/balance_provider.dart';
import '../utils/credit_card_cycle.dart';

class AccountCard extends ConsumerWidget {
  final Account account;
  final double balance;
  final VoidCallback onTap;

  /// Optional precomputed cycle summary (primarily for tests/previews).
  /// When omitted on credit cards with a configured [Account.billingCycleDay],
  /// [creditCardCycleSummaryProvider] is watched automatically.
  final CreditCardCycleSummary? cycleSummary;

  const AccountCard({
    super.key,
    required this.account,
    required this.balance,
    required this.onTap,
    this.cycleSummary,
  });

  (IconData, Color) _styleFor(AccountType type, bool isLight) {
    switch (type) {
      case AccountType.cash:
        return (
          PhosphorIconsFill.moneyWavy,
          isLight ? AppColors.successLight : const Color(0xFF34D399),
        );
      case AccountType.bank:
        return (
          PhosphorIconsFill.bank,
          isLight ? AppColors.infoLight : const Color(0xFF60A5FA),
        );
      case AccountType.eWallet:
        return (
          PhosphorIconsFill.wallet,
          isLight ? const Color(0xFF7C3AED) : const Color(0xFFA78BFA),
        );
      case AccountType.investment:
        return (
          PhosphorIconsFill.chartLineUp,
          isLight ? AppColors.primaryGoldTextLight : AppColors.primaryGold,
        );
      case AccountType.creditCard:
        return (
          PhosphorIconsFill.creditCard,
          isLight ? AppColors.errorLight : const Color(0xFFFB7185),
        );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showDecimal = ref.watch(showDecimalProvider);
    final isMasked = ref.watch(balancePrivacyProvider);
    final currencySymbol = account.currency.symbol;
    final accountType = account.type;
    final isLight = AppThemeProvider.isLightMode(context);
    final (iconData, accent) = _styleFor(accountType, isLight);

    final effectiveSummary = cycleSummary ??
        ((account.type.isCreditCard && account.billingCycleDay != null)
            ? ref.watch(creditCardCycleSummaryProvider(account)).valueOrNull
            : null);

    final hasCycle = effectiveSummary != null;
    final primaryValue = hasCycle ? effectiveSummary.openBalance : balance;

    final isNegativeCredit = account.type.isCreditCard && primaryValue < 0;
    final isPositiveCredit =
        hasCycle && account.type.isCreditCard && primaryValue > 0.005;
    final balanceColor = isNegativeCredit
        ? (isLight ? AppColors.errorLight : AppColors.error)
        : isPositiveCredit
            ? (isLight ? AppColors.successLight : const Color(0xFF34D399))
            : (isLight
                ? AppColors.primaryGoldTextLight
                : AppColors.primaryGoldAccent);

    final subtextColor =
        isLight ? const Color(0xFF64748B) : Colors.white.withValues(alpha: 0.65);
    final dividerColor = isLight
        ? Colors.black.withValues(alpha: 0.06)
        : Colors.white.withValues(alpha: 0.08);
    final errorColor = isLight ? AppColors.errorLight : AppColors.error;
    final successColor =
        isLight ? AppColors.successLight : const Color(0xFF34D399);
    final goldColor =
        isLight ? AppColors.primaryGoldTextLight : AppColors.primaryGold;

    return GlassCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      margin: const EdgeInsets.only(bottom: 10),
      borderRadius: 20,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              // Themed Account Type Badge
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: isLight ? 0.12 : 0.16),
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    color: accent.withValues(alpha: isLight ? 0.24 : 0.30),
                    width: 1,
                  ),
                ),
                child: Icon(iconData, color: accent, size: 21),
              ),
              const SizedBox(width: 14),

              // Name + Type + Currency Badge
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      account.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            color: isLight
                                ? AppColors.textPrimaryLight
                                : Colors.white,
                            fontWeight: FontWeight.w600,
                            fontSize: 15,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          accountType.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: subtextColor,
                                    fontSize: 12,
                                  ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: isLight
                                ? Colors.black.withValues(alpha: 0.05)
                                : Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            account.currency.code,
                            style: TextStyle(
                              color: subtextColor,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),

              // Primary Balance (+ cycle or due label)
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * 0.40,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: AnimatedMoneyText(
                        value: primaryValue,
                        currency: account.currency,
                        symbolPrefix: currencySymbol,
                        showDecimal: showDecimal,
                        masked: isMasked,
                        style: Theme.of(context).textTheme.labelLarge!.copyWith(
                              color: balanceColor,
                              fontWeight: FontWeight.w700,
                              fontSize: 14.5,
                            ),
                      ),
                    ),
                    if (hasCycle) ...[
                      const SizedBox(height: 2),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(
                          'Current · ${effectiveSummary.dates.openRangeLabel}',
                          maxLines: 1,
                          style: TextStyle(
                            color: subtextColor,
                            fontSize: 10,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ] else if (isNegativeCredit) ...[
                      const SizedBox(height: 2),
                      Text(
                        'Outstanding',
                        style: TextStyle(
                          color: balanceColor.withValues(alpha: 0.75),
                          fontSize: 10,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (account.paymentDueDay != null)
                        Builder(builder: (context) {
                          final now = DateTime.now();
                          final dueDay = account.paymentDueDay!;
                          final DateTime dueDate;
                          if (now.day <= dueDay) {
                            dueDate = DateTime(now.year, now.month, dueDay);
                          } else {
                            final nextMonth =
                                DateTime(now.year, now.month + 1, 1);
                            dueDate = DateTime(
                                nextMonth.year, nextMonth.month, dueDay);
                          }
                          const monthNames = [
                            'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
                            'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
                          ];
                          final label =
                              'Due ${monthNames[dueDate.month - 1]} ${dueDate.day}';
                          return Text(
                            label,
                            style: TextStyle(
                              color: goldColor.withValues(
                                alpha: isLight ? 1.0 : 0.9,
                              ),
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          );
                        }),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (hasCycle) ...[
            const SizedBox(height: 10),
            Divider(height: 1, thickness: 1, color: dividerColor),
            const SizedBox(height: 8),
            // Row 1: Previous closed cycle
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Prev · ${effectiveSummary.dates.prevRangeLabel}',
                        style: TextStyle(
                          color: subtextColor,
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (effectiveSummary.hasPrevRemaining &&
                          effectiveSummary.dates.prevDueLabel != null)
                        Text(
                          effectiveSummary.dates.prevDueLabel!,
                          style: TextStyle(
                            color: goldColor.withValues(
                              alpha: isLight ? 1.0 : 0.9,
                            ),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (effectiveSummary.hasPrevRemaining)
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(context).width * 0.36,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: AnimatedMoneyText(
                        value: -effectiveSummary.prevRemaining,
                        currency: account.currency,
                        symbolPrefix: currencySymbol,
                        showDecimal: showDecimal,
                        masked: isMasked,
                        style: TextStyle(
                          color: errorColor,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  )
                else if (effectiveSummary.isPrevPaid)
                  Text(
                    'Paid',
                    style: TextStyle(
                      color: successColor,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  )
                else
                  Text(
                    'No bill',
                    style: TextStyle(
                      color: subtextColor,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 5),
            // Row 2: Full running balance
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Full balance',
                    style: TextStyle(
                      color: subtextColor,
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * 0.36,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: AnimatedMoneyText(
                      value: balance,
                      currency: account.currency,
                      symbolPrefix: currencySymbol,
                      showDecimal: showDecimal,
                      masked: isMasked,
                      style: TextStyle(
                        color: isLight
                            ? AppColors.textPrimaryLight.withValues(alpha: 0.8)
                            : Colors.white.withValues(alpha: 0.82),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
