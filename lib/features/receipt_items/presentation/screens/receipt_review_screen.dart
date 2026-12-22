import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/database/database.dart';
import '../../../../core/models/enums.dart';
import '../../../../core/providers/database_providers.dart';
import '../../../../core/providers/locale_provider.dart';
import '../../../../core/providers/profile_provider.dart';
import '../../../../core/services/analytics_service.dart';
import '../../../../shared/theme/colors.dart';
import '../../../../shared/theme/theme_provider_widget.dart';
import '../../../../shared/utils/formatters.dart';
import '../../../../shared/widgets/calculator_bottom_sheet.dart';
import '../../../../shared/widgets/currency_picker_field.dart';
import '../../../../shared/widgets/glass_button.dart';
import '../../../../shared/widgets/glass_card.dart';
import '../../../../shared/widgets/glass_input.dart';
import '../../../transactions/presentation/widgets/account_selector.dart';
import '../../../transactions/presentation/widgets/add_account_dialog.dart';
import '../../../transactions/presentation/widgets/category_selector.dart';
import '../../domain/receipt_parsing.dart';
import '../providers/receipt_review_controller.dart';
import '../widgets/review_item_tile.dart';
import '../../../../core/models/receipt_draft.dart';

/// Lets the user correct an AI-filled receipt, pick a wallet and save it.
/// Pops with the new transaction id after a successful save.
class ReceiptReviewScreen extends ConsumerStatefulWidget {
  const ReceiptReviewScreen({super.key});

  /// Route that seeds the review controller with [seed].
  static Route<int> route(ReceiptReviewState seed) => MaterialPageRoute<int>(
    builder: (_) => ProviderScope(
      overrides: [receiptReviewSeedProvider.overrideWithValue(seed)],
      child: const ReceiptReviewScreen(),
    ),
  );

  @override
  ConsumerState<ReceiptReviewScreen> createState() =>
      _ReceiptReviewScreenState();
}

class _ReceiptReviewScreenState extends ConsumerState<ReceiptReviewScreen> {
  bool _saving = false;

  ReceiptReviewController get _ctrl =>
      ref.read(receiptReviewControllerProvider.notifier);

  String _money(double v, Currency c) =>
      '${c.symbol} ${Formatters.formatCurrency(v, currency: c, showDecimal: ref.read(showDecimalProvider))}';

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final trans = ref.read(translationsProvider);
    final itemCount = ref
        .read(receiptReviewControllerProvider)
        .draft
        .items
        .length;
    setState(() => _saving = true);
    try {
      final id = await _ctrl.save();
      if (id == null) {
        if (mounted) setState(() => _saving = false);
        return;
      }
      AnalyticsService.trackScanSaved(itemCount: itemCount);
      navigator.pop(id);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(SnackBar(content: Text(trans.reviewSaveFailed)));
    }
  }

  Future<void> _pickDate(DateTime current) async {
    final isLight = AppThemeProvider.isLightMode(context);
    final firstDate = DateTime(2000);
    final lastDate = DateTime.now().add(const Duration(days: 1));
    final picked = await showDatePicker(
      context: context,
      // A misread date outside the range would stop the picker from opening.
      initialDate: current.isBefore(firstDate) || current.isAfter(lastDate)
          ? DateTime.now()
          : current,
      firstDate: firstDate,
      lastDate: lastDate,
      builder: (context, child) => Theme(
        data: isLight
            ? ThemeData.light().copyWith(
                colorScheme: const ColorScheme.light(
                  primary: AppColors.primaryGoldTextLight,
                ),
              )
            : ThemeData.dark().copyWith(
                colorScheme: ColorScheme.dark(
                  primary: AppColors.primaryGold,
                  surface: AppColors.themed3(
                    context,
                    defaultTheme: AppColors.bgDarkEnd,
                    dark: AppColors.surfaceDark,
                    light: AppColors.surfaceLight,
                  ),
                ),
              ),
        child: child!,
      ),
    );
    if (picked != null && mounted) {
      // Keep the receipt's time of day, if any.
      _ctrl.setDate(
        DateTime(
          picked.year,
          picked.month,
          picked.day,
          current.hour,
          current.minute,
        ),
      );
    }
  }

  /// The scan is already spent, so leaving without saving needs a yes.
  Future<void> _confirmDiscard() async {
    final trans = ref.read(translationsProvider);
    final navigator = Navigator.of(context);
    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final secondary = AppColors.adaptiveText(
          ctx,
          darkText: AppColors.textSecondary,
          lightText: AppColors.textSecondaryLight,
        );
        return AlertDialog(
          backgroundColor: AppColors.themed3(
            ctx,
            defaultTheme: AppColors.bgDarkEnd,
            dark: AppColors.surfaceDark,
            light: AppColors.surfaceLight,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Text(
            trans.reviewDiscardTitle,
            style: TextStyle(color: AppColors.adaptiveText(ctx)),
          ),
          content: Text(
            trans.reviewDiscardBody,
            style: TextStyle(color: secondary),
          ),
          actions: [
            TextButton(
              key: const Key('receipt-discard-keep'),
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(
                trans.reviewDiscardKeep,
                style: TextStyle(color: secondary),
              ),
            ),
            TextButton(
              key: const Key('receipt-discard-confirm'),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(
                trans.reviewDiscardConfirm,
                style: TextStyle(
                  color: AppColors.themed3(
                    ctx,
                    defaultTheme: AppColors.error,
                    dark: AppColors.error,
                    light: AppColors.errorLight,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
    if (discard == true && mounted) navigator.pop();
  }

  Future<void> _editTitle(String current) async {
    final trans = ref.read(translationsProvider);
    final controller = TextEditingController(text: current);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.themed3(
          ctx,
          defaultTheme: AppColors.bgDarkEnd,
          dark: AppColors.surfaceDark,
          light: AppColors.surfaceLight,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          trans.reviewTitleField,
          style: TextStyle(color: AppColors.adaptiveText(ctx)),
        ),
        content: GlassInput(
          controller: controller,
          hintText: trans.reviewTitleField,
          autofocus: true,
          maxLength: kReceiptTitleMaxLength,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(trans.cancel),
          ),
          GlassButton(
            text: trans.save,
            size: GlassButtonSize.small,
            onPressed: () => Navigator.pop(ctx, controller.text),
          ),
        ],
      ),
    );
    controller.dispose();
    if (result != null && mounted) _ctrl.setTitle(result);
  }

  Future<void> _editTotal(double current, Currency currency) async {
    final result = await CalculatorBottomSheet.show(
      context,
      initialValue: current > 0 ? current : null,
      currency: currency,
      showDecimal: ref.read(showDecimalProvider),
    );
    if (result != null && result > 0 && mounted) _ctrl.setTotal(result);
  }

  void _pickCategory(List<Category> categories, int? selectedId) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (modalContext) => Padding(
        padding: EdgeInsets.only(
          bottom: math.max(
            MediaQuery.of(modalContext).viewInsets.bottom,
            MediaQuery.of(modalContext).viewPadding.bottom,
          ),
        ),
        child: CategorySelector(
          categories: categories,
          selectedCategoryId: selectedId,
          onCategorySelected: (id) {
            if (id != null) _ctrl.setCategory(id);
          },
          onAddNew: _ctrl.setNewCategory,
        ),
      ),
    );
  }

  void _pickWallet(List<Account> wallets, int? selectedId) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (modalContext) => Padding(
        padding: EdgeInsets.only(
          bottom: math.max(
            MediaQuery.of(modalContext).viewInsets.bottom,
            MediaQuery.of(modalContext).viewPadding.bottom,
          ),
        ),
        child: AccountSelector(
          accounts: wallets,
          selectedAccountId: selectedId,
          showDecimal: ref.read(showDecimalProvider),
          onAccountSelected: _ctrl.setAccount,
        ),
      ),
    );
  }

  Future<void> _createWallet(Currency currency) async {
    final newId = await showDialog<int>(
      context: context,
      builder: (_) => AddAccountDialog(initialCurrency: currency),
    );
    // canSave re-checks the currency, so a wallet created in another
    // currency simply stays unusable here.
    if (newId != null && mounted) _ctrl.setAccount(newId);
  }

  @override
  Widget build(BuildContext context) {
    final trans = ref.watch(translationsProvider);
    final state = ref.watch(receiptReviewControllerProvider);
    final draft = state.draft;
    final locale = ref.watch(localeProvider).languageCode;
    final accounts =
        ref.watch(accountsStreamProvider).valueOrNull ?? const <Account>[];
    final categories =
        (ref.watch(categoriesStreamProvider).valueOrNull ?? const <Category>[])
            .where((c) => c.type == CategoryType.expense)
            .toList();
    final wallets = walletsForCurrency(draft.currency, accounts);
    final wallet = wallets.where((a) => a.id == state.accountId).firstOrNull;
    final category = categories
        .where((c) => c.id == draft.categoryId)
        .firstOrNull;
    final enabled = canSave(state, accounts) && !_saving;

    final text = AppColors.adaptiveText(context);
    final secondary = AppColors.adaptiveText(
      context,
      darkText: AppColors.textSecondary,
      lightText: AppColors.textSecondaryLight,
    );
    final warning = AppColors.themed3(
      context,
      defaultTheme: AppColors.warning,
      dark: AppColors.warning,
      light: AppColors.warningLight,
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_saving) _confirmDiscard();
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Container(
          decoration: BoxDecoration(
            gradient: AppColors.backgroundGradient(context),
          ),
          child: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 16, 0),
                  child: Row(
                    children: [
                      IconButton(
                        icon: Icon(Icons.arrow_back, color: text),
                        onPressed: _saving ? null : _confirmDiscard,
                      ),
                      Expanded(
                        child: Text(
                          trans.reviewTitle,
                          style: TextStyle(
                            color: text,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    children: [
                      GlassCard(
                        padding: const EdgeInsets.all(12),
                        borderRadius: 20,
                        child: Row(
                          children: [
                            if (state.photo != null) ...[
                              ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: Image.memory(
                                  state.photo!,
                                  width: 56,
                                  height: 56,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => Icon(
                                    Icons.receipt_long,
                                    size: 40,
                                    color: secondary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                            ] else ...[
                              Icon(
                                Icons.receipt_long,
                                size: 32,
                                color: secondary,
                              ),
                              const SizedBox(width: 12),
                            ],
                            Expanded(
                              child: Text(
                                draft.storeName ?? draft.title,
                                style: TextStyle(
                                  color: text,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w600,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      GlassCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 4,
                        ),
                        borderRadius: 20,
                        child: Column(
                          children: [
                            _FieldRow(
                              key: const Key('receipt-date'),
                              label: trans.reviewDate,
                              value: DateFormat.yMMMd(locale).format(draft.date),
                              onTap: () => _pickDate(draft.date),
                            ),
                            if (isUnusualReceiptDate(draft.date, DateTime.now()))
                              Padding(
                                key: const Key('receipt-date-unusual'),
                                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    trans.reviewDateUnusual,
                                    style: TextStyle(
                                      color: warning,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                              ),
                            _FieldRow(
                              key: const Key('receipt-title'),
                              label: trans.reviewTitleField,
                              value: draft.title,
                              onTap: () => _editTitle(draft.title),
                            ),
                            _FieldRow(
                              key: const Key('receipt-category'),
                              label: trans.reviewCategory,
                              requiredKey: const Key('receipt-category-required'),
                              value:
                                  draft.newCategoryName ??
                                  category?.name ??
                                  trans.reviewChooseCategory,
                              muted:
                                  draft.newCategoryName == null &&
                                  category == null,
                              chip: draft.newCategoryName != null
                                  ? NewChip(
                                      key: const Key('receipt-category-new'),
                                      label: trans.reviewNewChip,
                                    )
                                  : null,
                              onTap: () =>
                                  _pickCategory(categories, draft.categoryId),
                            ),
                            _FieldRow(
                              key: const Key('receipt-wallet'),
                              label: trans.reviewWallet,
                              value: wallet?.name ?? trans.reviewChooseWallet,
                              muted: wallet == null,
                              icon: Icons.expand_more,
                              onTap: wallets.isEmpty
                                  ? null
                                  : () => _pickWallet(wallets, state.accountId),
                            ),
                            if (wallets.isEmpty)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      trans.reviewNoWalletForCurrency(
                                        draft.currency.code,
                                      ),
                                      style: TextStyle(
                                        color: warning,
                                        fontSize: 13,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    GlassButton(
                                      key: const Key('receipt-create-wallet'),
                                      text: trans.reviewCreateWallet,
                                      icon: Icons.add,
                                      size: GlassButtonSize.small,
                                      isPrimary: false,
                                      onPressed: () =>
                                          _createWallet(draft.currency),
                                    ),
                                  ],
                                ),
                              ),
                            _FieldRow(
                              key: const Key('receipt-total'),
                              label: trans.reviewTotal,
                              value: _money(draft.total, draft.currency),
                              onTap: () =>
                                  _editTotal(draft.total, draft.currency),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Padding(
                        padding: const EdgeInsets.only(left: 4, bottom: 8),
                        child: Text(
                          trans.reviewCurrency.toUpperCase(),
                          style: TextStyle(
                            color: secondary,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1.2,
                          ),
                        ),
                      ),
                      CurrencyPickerField(
                        value: draft.currency,
                        onChanged: _ctrl.setCurrency,
                      ),
                      const SizedBox(height: 16),
                      if (draft.items.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.only(left: 4, bottom: 8),
                          child: Text(
                            trans
                                .reviewItemsHeader(draft.items.length)
                                .toUpperCase(),
                            style: TextStyle(
                              color: secondary,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 1.2,
                            ),
                          ),
                        ),
                        GlassCard(
                          padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
                          borderRadius: 20,
                          child: Column(
                            children: [
                              for (var i = 0; i < draft.items.length; i++)
                                ReviewItemTile(
                                  key: ObjectKey(draft.items[i]),
                                  index: i,
                                  item: draft.items[i],
                                  currency: draft.currency,
                                  showDecimal: ref.watch(showDecimalProvider),
                                  onChanged: (item) => _ctrl.updateItem(i, item),
                                  onRemove: () => _ctrl.removeItem(i),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (totalMismatch(draft))
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Container(
                      key: const Key('receipt-mismatch'),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: warning.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: warning.withValues(alpha: 0.5)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.warning_amber_rounded, color: warning, size: 20),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              trans.reviewMismatch(
                                _money(itemsSum(draft), draft.currency),
                                _money(draft.total, draft.currency),
                              ),
                              style: TextStyle(color: text, fontSize: 13),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: IgnorePointer(
                    key: const Key('receipt-save'),
                    ignoring: !enabled,
                    child: Opacity(
                      opacity: enabled || _saving ? 1 : 0.4,
                      child: GlassButton(
                        text: trans.reviewSave,
                        isFullWidth: true,
                        isLoading: _saving,
                        onPressed: _save,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FieldRow extends StatelessWidget {
  final String label;
  final String value;
  final bool muted;
  final Widget? chip;
  final IconData icon;
  final VoidCallback? onTap;

  /// Non-null marks the field as required (an asterisk after the label).
  final Key? requiredKey;

  const _FieldRow({
    super.key,
    required this.label,
    required this.value,
    this.requiredKey,
    this.muted = false,
    this.chip,
    this.icon = Icons.edit_outlined,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.adaptiveText(
      context,
      darkText: AppColors.textSecondary,
      lightText: AppColors.textSecondaryLight,
    );
    final tertiary = AppColors.adaptiveText(
      context,
      darkText: AppColors.textTertiary,
      lightText: AppColors.textTertiaryLight,
    );
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: Row(
          children: [
            SizedBox(
              width: 92,
              child: Text.rich(
                TextSpan(
                  text: label,
                  children: [
                    if (requiredKey != null)
                      WidgetSpan(
                        alignment: PlaceholderAlignment.baseline,
                        baseline: TextBaseline.alphabetic,
                        child: Text(
                          ' *',
                          key: requiredKey,
                          style: TextStyle(
                            color: AppColors.themed3(
                              context,
                              defaultTheme: AppColors.warning,
                              dark: AppColors.warning,
                              light: AppColors.warningLight,
                            ),
                            fontSize: 13,
                          ),
                        ),
                      ),
                  ],
                ),
                style: TextStyle(color: secondary, fontSize: 13),
              ),
            ),
            Expanded(
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    value,
                    style: TextStyle(
                      color: muted ? tertiary : AppColors.adaptiveText(context),
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  ?chip,
                ],
              ),
            ),
            if (onTap != null) Icon(icon, size: 18, color: tertiary),
          ],
        ),
      ),
    );
  }
}
