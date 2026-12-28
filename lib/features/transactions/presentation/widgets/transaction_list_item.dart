import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/database/database.dart';
import '../../../../core/models/enums.dart';
import '../../../../core/providers/database_providers.dart';
import '../../../../core/providers/locale_provider.dart';
import '../../../../core/providers/profile_provider.dart';
import '../../../../shared/theme/app_page_transitions.dart';
import '../../../../shared/theme/app_theme_mode.dart';
import '../../../../shared/theme/colors.dart';
import '../../../../shared/theme/theme_provider_widget.dart';
import '../../../../shared/utils/color_utils.dart';
import '../../../../shared/utils/formatters.dart';
import '../../../../shared/widgets/category_icon_widget.dart';
import '../../../../shared/widgets/glass_card.dart';
import '../../../../shared/widgets/pressable_scale.dart';
import '../../../receipt_items/presentation/providers/receipt_providers.dart';
import '../providers/highlight_provider.dart';
import '../../../debts/presentation/screens/debt_entry_screen.dart';
import '../../../debts/presentation/screens/debt_payment_view_screen.dart';
import '../../../investments/presentation/screens/investment_asset_detail_screen.dart';
import '../screens/transaction_entry_screen.dart';

/// A single transaction row used by the transaction history list and the
/// full-history search screen. Tapping opens the matching editor/viewer.
///
/// [showFullDate] swaps the "time • category" subtitle for
/// "date • time • category" — search results span years, so the day matters.
class TransactionListItem extends ConsumerWidget {
  final Transaction transaction;
  final Category? category;
  final Account? account;
  final bool showFullDate;

  /// Enables the long-press menu (duplicate / delete) for plain income,
  /// expense and transfer rows. Debt- and investment-linked rows never get
  /// it: their lifecycle belongs to the debt / asset screens.
  final bool enableQuickActions;

  const TransactionListItem({
    super.key,
    required this.transaction,
    this.category,
    this.account,
    this.showFullDate = false,
    this.enableQuickActions = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isLight = AppThemeProvider.isLightMode(context);
    final showDecimal = ref.watch(showDecimalProvider);
    final hideCategoryIcon = ref.watch(hideCategoryIconProvider);
    final trans = ref.watch(translationsProvider);
    final isExpense = transaction.type == TransactionType.expense;
    final isIncome = transaction.type == TransactionType.income;
    final isAdjustmentIn = transaction.type == TransactionType.adjustmentIn;
    final isAdjustmentOut = transaction.type == TransactionType.adjustmentOut;
    final isDebtIn = transaction.type == TransactionType.debtIn;
    final isDebtOut = transaction.type == TransactionType.debtOut;
    final isDebtPaymentOut = transaction.type == TransactionType.debtPaymentOut;
    final isDebtPaymentIn = transaction.type == TransactionType.debtPaymentIn;
    final isInvestmentOut = transaction.type == TransactionType.investmentOut;
    final isInvestmentIn = transaction.type == TransactionType.investmentIn;

    // Localized transaction type name
    String localizedTypeName(TransactionType type) {
      switch (type) {
        case TransactionType.income: return trans.entryTypeIncome;
        case TransactionType.expense: return trans.entryTypeExpense;
        case TransactionType.transfer: return trans.entryTypeTransfer;
        case TransactionType.adjustmentIn: return trans.entryTypeAdjustmentIn;
        case TransactionType.adjustmentOut: return trans.entryTypeAdjustmentOut;
        case TransactionType.debtIn: return trans.entryTypeDebtIn;
        case TransactionType.debtOut: return trans.entryTypeDebtOut;
        case TransactionType.debtPaymentOut: return trans.entryTypeDebtPaymentOut;
        case TransactionType.debtPaymentIn: return trans.entryTypeDebtPaymentIn;
        case TransactionType.investmentOut: return trans.entryTypeInvestmentOut;
        case TransactionType.investmentIn: return trans.entryTypeInvestmentIn;
      }
    }

    final color = (isInvestmentOut || isInvestmentIn)
        ? (isLight ? AppColors.primaryGoldTextLight : AppColors.primaryGold)
        : isExpense
        ? const Color(0xFFFB7185)
        : isIncome
            ? const Color(0xFF34D399)
            : (isAdjustmentIn || isAdjustmentOut)
                ? Colors.amber
                : isDebtIn
                    ? Colors.orange   // borrowed (I owe) — matches overview orange
                    : isDebtOut
                        ? const Color(0xFF60A5FA) // lent (owed to me) — matches overview blue
                        : isDebtPaymentOut
                            ? const Color(0xFFFB7185) // debt payment out — red (money leaving)
                            : isDebtPaymentIn
                                ? const Color(0xFF34D399) // debt payment in — green (money returning)
                                : const Color(0xFF60A5FA);
    final prefix = isExpense || isAdjustmentOut || isDebtOut || isDebtPaymentOut || isInvestmentOut ? '-' : (isIncome || isAdjustmentIn || isDebtIn || isDebtPaymentIn || isInvestmentIn ? '+' : '');
    
    // Data is now passed in, no need for Futures

    final highlight = ref.watch(transactionHighlightProvider
        .select((h) => h?.id == transaction.id ? h : null));
    final highlighted = highlight != null && highlight.isFresh;

    final isPlain = transaction.debtId == null;
    final canDuplicate = enableQuickActions && isPlain && (isIncome || isExpense);
    final canDelete = enableQuickActions &&
        isPlain &&
        (isIncome || isExpense || transaction.type == TransactionType.transfer);

    return Padding(
      // Hiding the icon also tightens the row: without the 44px icon the
      // text column sets the height, so the padding is what's left to trim.
      padding: EdgeInsets.only(bottom: hideCategoryIcon ? 8.0 : 12.0),
      child: _HighlightFlash(
        active: highlighted,
        child: GlassCard(
        onLongPress: (canDuplicate || canDelete)
            ? () => _showQuickActions(
                  context,
                  ref,
                  canDuplicate: canDuplicate,
                  canDelete: canDelete,
                )
            : null,
        onTap: () async {
          if (isInvestmentOut || isInvestmentIn) {
            // Owned by an investment snapshot — changes go through the asset.
            await openInvestmentTransaction(context, transaction.id);
          } else if (isDebtIn || isDebtOut) {
            // Debt creation transactions — open the debt record they belong to.
            final navigator = Navigator.of(context);

            // Precise path: follow the debtId link straight to the record.
            if (transaction.debtId != null) {
              final debt = await ref.read(debtDaoProvider).getDebtById(transaction.debtId!);
              if (!context.mounted) return;
              if (debt != null) {
                navigator.push(
                  AppRoutes.modal(
                    builder: (context) => DebtEntryScreen(debt: debt),
                  ),
                );
                return;
              }
            }

            // Legacy fallback for rows the v22 backfill could not link:
            // parse the person name from title "Debt: <name>" and match on
            // name + type + account/amount/date.
            final title = transaction.title ?? '';
            final personName = title.startsWith('Debt: ')
                ? title.substring(6).trim()
                : title.trim();

            final debtType = isDebtIn ? DebtType.payable : DebtType.receivable;
            final profileId = ref.read(activeProfileIdProvider);

            if (profileId != null && personName.isNotEmpty) {
              final debt = await ref.read(debtDaoProvider).findDebtByNameAndType(
                profileId,
                personName,
                debtType,
                accountId: transaction.accountId,
                date: transaction.date,
                amount: transaction.amount,
              );
              if (!context.mounted) return;
              if (debt != null) {
                navigator.push(
                  AppRoutes.modal(
                    builder: (context) => DebtEntryScreen(debt: debt),
                  ),
                );
                return;
              }
            }
            // Fallback: debt record not found — open normal transaction editor.
            navigator.push(
              (transaction.type == TransactionType.debtPaymentOut ||
                      transaction.type == TransactionType.debtPaymentIn)
                  ? MaterialPageRoute(
                      builder: (context) => DebtPaymentViewScreen(transactionId: transaction.id),
                    )
                  : AppRoutes.modal(
                      builder: (context) => TransactionEntryScreen(
                        transactionId: transaction.id,
                        transactionType: transaction.type,
                      ),
                    ),
            );
          } else {
            // Navigate to edit page
            Navigator.push(
              context,
              (transaction.type == TransactionType.debtPaymentOut ||
                      transaction.type == TransactionType.debtPaymentIn)
                  ? MaterialPageRoute(
                      builder: (context) => DebtPaymentViewScreen(transactionId: transaction.id),
                    )
                  : AppRoutes.modal(
                      builder: (context) => TransactionEntryScreen(
                        transactionId: transaction.id,
                        transactionType: transaction.type,
                      ),
                    ),
            );
          }
        },
        padding: hideCategoryIcon
            ? const EdgeInsets.symmetric(horizontal: 16, vertical: 10)
            : const EdgeInsets.all(16),
        child: Row(
          children: [
            // Icon with colored background — dropped entirely when the
            // "hide category icon" setting is on (text starts at the edge).
            if (!hideCategoryIcon) ...[
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: (isIncome || isExpense) && category != null
                      ? _categoryBgColor(category!.color)
                      : color.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: color.withValues(alpha: 0.3),
                    width: 1,
                  ),
                ),
                child: (isIncome || isExpense) && category != null && category!.icon.isNotEmpty
                    ? Center(child: CategoryIconWidget(iconString: category!.icon, size: 20, color: color))
                    : Icon(_getIcon(transaction.type), color: color, size: 24),
              ),
              const SizedBox(width: 16),
            ],
            // Transaction details
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Transaction title (or fallback to type)
                  Text(
                    transaction.title != null && transaction.title!.isNotEmpty 
                      ? transaction.title! 
                      : localizedTypeName(transaction.type),
                    style: Theme.of(context).textTheme.bodyMedium!.copyWith(
                      color: isLight ? AppColors.textPrimaryLight : Colors.white,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 4),
                  // Time and category
                  Builder(
                    builder: (context) {
                      final categoryName = category?.name ?? localizedTypeName(transaction.type);
                      final timeStr = _formatTime(transaction.date);
                      final prefixStr = showFullDate
                          ? '${DateFormat('d MMM yyyy').format(transaction.date)} • '
                          : '';
                      return Text(
                        '$prefixStr$timeStr • $categoryName',
                        style: Theme.of(context).textTheme.bodySmall!.copyWith(
                          color: isLight ? const Color(0xFF94A3B8) : Colors.white.withValues(alpha: 0.4),
                          fontSize: 11,
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            // Amount and Account
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Builder(
                  builder: (context) {
                    final currencySymbol = account?.currency.code ?? 'IDR';
                    return Text(
                      '$currencySymbol $prefix${Formatters.formatCurrency(transaction.amount, showDecimal: showDecimal)}',
                      style: Theme.of(context).textTheme.bodyMedium!.copyWith(
                        color: color,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    );
                  },
                ),
                const SizedBox(height: 4),
                Builder(
                  builder: (context) {
                    final accountName = account?.name ?? trans.loading;
                    return Text(
                      accountName,
                      style: Theme.of(context).textTheme.bodySmall!.copyWith(
                        color: isLight ? const Color(0xFF94A3B8) : Colors.white.withValues(alpha: 0.4),
                        fontSize: 11,
                      ),
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      ),
      ),
    );
  }

  Future<void> _showQuickActions(
    BuildContext context,
    WidgetRef ref, {
    required bool canDuplicate,
    required bool canDelete,
  }) async {
    HapticFeedback.mediumImpact();
    final trans = ref.read(translationsProvider);
    final action = await showModalBottomSheet<_QuickAction>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => _QuickActionsSheet(
        title: transaction.title ?? '',
        duplicateLabel: canDuplicate ? trans.txnActionDuplicate : null,
        deleteLabel: canDelete ? trans.delete : null,
      ),
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case _QuickAction.duplicate:
        Navigator.push(
          context,
          AppRoutes.modal(
            builder: (_) => TransactionEntryScreen(
              initialType: transaction.type,
              initialAccountId: transaction.accountId,
              initialCategoryId: transaction.categoryId,
              initialAmount: transaction.amount.toString(),
              initialNote: transaction.note,
              initialTitle: transaction.title,
            ),
          ),
        );
      case _QuickAction.delete:
        await _confirmAndDelete(context, ref);
    }
  }

  Future<void> _confirmAndDelete(BuildContext context, WidgetRef ref) async {
    // Everything that needs `ref` is read up front: the row unmounts as soon
    // as the delete reaches the stream, after which `ref` is unusable.
    final trans = ref.read(translationsProvider);
    final dao = ref.read(transactionDaoProvider);
    final photoStore = ref.read(receiptPhotoStoreProvider);
    final messenger = ScaffoldMessenger.of(context);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final themeMode = AppThemeProvider.of(dialogContext);
        final isLight = AppThemeProvider.isLightMode(dialogContext);
        final isDefault = themeMode == AppThemeMode.defaultTheme;
        final muted = isLight
            ? const Color(0xFF64748B)
            : Colors.white.withValues(alpha: 0.7);
        return AlertDialog(
          backgroundColor: isDefault
              ? const Color(0xFF2D2416)
              : isLight
                  ? Colors.white
                  : const Color(0xFF0A0A0A),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text(
            trans.txnDeleteConfirmTitle,
            style: TextStyle(
              color: isLight ? AppColors.textPrimaryLight : Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          content: Text(trans.txnDeleteConfirmBody, style: TextStyle(color: muted)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(trans.cancel, style: TextStyle(color: muted)),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.error,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(
                trans.delete,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        );
      },
    );
    if (confirmed != true) return;

    try {
      await dao.deleteTransaction(transaction.id);
      // Only after the row (and its items) are gone; a missing file is fine.
      try {
        await photoStore.delete(transaction.receiptPhotoPath);
      } catch (_) {}
      HapticFeedback.mediumImpact();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(trans.txnDeleted)));
    } catch (_) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(trans.txnDeleteFailed),
          backgroundColor: AppColors.error,
        ));
    }
  }

  String _formatTime(DateTime date) {
    final hour = date.hour > 12 ? date.hour - 12 : (date.hour == 0 ? 12 : date.hour);
    final minute = date.minute.toString().padLeft(2, '0');
    final period = date.hour >= 12 ? 'PM' : 'AM';
    return '$hour:$minute $period';
  }

  Color _categoryBgColor(String? hex) =>
      parseHexColor(hex).withValues(alpha: 0.25);

  IconData _getIcon(TransactionType type) {
    switch (type) {
      case TransactionType.income: return Icons.arrow_downward;
      case TransactionType.expense: return Icons.arrow_upward;
      case TransactionType.transfer: return Icons.swap_horiz;
      case TransactionType.adjustmentIn: return Icons.tune;
      case TransactionType.adjustmentOut: return Icons.tune;
      case TransactionType.debtIn: return Icons.people_outline;
      case TransactionType.debtOut: return Icons.people_outline;
      case TransactionType.debtPaymentOut:
      case TransactionType.debtPaymentIn:
        return Icons.handshake_outlined;
      case TransactionType.investmentOut:
      case TransactionType.investmentIn:
        return Icons.show_chart;
    }
  }
}

enum _QuickAction { duplicate, delete }

/// Briefly glows (and pops in) a freshly saved row so the user can see where
/// their transaction landed. Keeps the same widget structure whether or not
/// it is active so toggling never remounts the row.
class _HighlightFlash extends StatefulWidget {
  final bool active;
  final Widget child;

  const _HighlightFlash({required this.active, required this.child});

  @override
  State<_HighlightFlash> createState() => _HighlightFlashState();
}

class _HighlightFlashState extends State<_HighlightFlash>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
      value: widget.active ? 0.0 : 1.0,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _maybeStart();
  }

  @override
  void didUpdateWidget(covariant _HighlightFlash oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.active && widget.active) {
      _started = false;
      _controller.value = 0.0;
    }
    _maybeStart();
  }

  void _maybeStart() {
    if (!widget.active || _started) return;
    _started = true;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) {
      _controller.value = 1.0;
    } else {
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        final t = _controller.value;
        final glow = 1.0 - Curves.easeOut.transform(t);
        final popT = Curves.easeOutBack.transform((t * 4).clamp(0.0, 1.0));
        final scale = 0.97 + 0.03 * popT;
        return Transform.scale(
          scale: scale,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              boxShadow: glow > 0.01
                  ? [
                      BoxShadow(
                        color: AppColors.primaryGold
                            .withValues(alpha: 0.45 * glow),
                        blurRadius: 6 + 16 * glow,
                        spreadRadius: 1.5 * glow,
                      ),
                    ]
                  : const [],
            ),
            child: child,
          ),
        );
      },
    );
  }
}

class _QuickActionsSheet extends StatelessWidget {
  final String title;
  final String? duplicateLabel;
  final String? deleteLabel;

  const _QuickActionsSheet({
    required this.title,
    required this.duplicateLabel,
    required this.deleteLabel,
  });

  @override
  Widget build(BuildContext context) {
    final themeMode = AppThemeProvider.of(context);
    final isLight = AppThemeProvider.isLightMode(context);
    final isDefault = themeMode == AppThemeMode.defaultTheme;
    final bg = isDefault
        ? const Color(0xFF1A1A2E)
        : isLight
            ? const Color(0xFFF8FAFC)
            : const Color(0xFF0A0A0A);
    final textColor = isLight ? AppColors.textPrimaryLight : Colors.white;
    final bottomInset = MediaQuery.of(context).viewPadding.bottom;

    return Container(
      padding: EdgeInsets.fromLTRB(20, 12, 20, bottomInset + 16),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: isLight
                    ? Colors.black.withValues(alpha: 0.15)
                    : Colors.white.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          if (title.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: textColor,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          const SizedBox(height: 16),
          if (duplicateLabel != null)
            _QuickActionTile(
              icon: Icons.content_copy_rounded,
              label: duplicateLabel!,
              color: isLight
                  ? AppColors.primaryGoldTextLight
                  : AppColors.primaryGold,
              isLight: isLight,
              onTap: () => Navigator.pop(context, _QuickAction.duplicate),
            ),
          if (duplicateLabel != null && deleteLabel != null)
            const SizedBox(height: 10),
          if (deleteLabel != null)
            _QuickActionTile(
              icon: Icons.delete_outline_rounded,
              label: deleteLabel!,
              color: isLight ? AppColors.errorLight : AppColors.error,
              isLight: isLight,
              onTap: () => Navigator.pop(context, _QuickAction.delete),
            ),
        ],
      ),
    );
  }
}

class _QuickActionTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final bool isLight;
  final VoidCallback onTap;

  const _QuickActionTile({
    required this.icon,
    required this.label,
    required this.color,
    required this.isLight,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      pressedScale: 0.97,
      haptic: PressHaptic.selection,
      onTap: onTap,
      child: Container(
        height: 56,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: color.withValues(alpha: isLight ? 0.08 : 0.12),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Row(
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
