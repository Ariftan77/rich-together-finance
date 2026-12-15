import 'dart:math' as math;

import 'package:drift/drift.dart' as drift;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/database.dart';
import '../../../../core/localization/app_translations.dart';
import '../../../../core/models/enums.dart';
import '../../../../core/providers/database_providers.dart';
import '../../../../core/providers/locale_provider.dart';
import '../../../../core/providers/profile_provider.dart';
import '../../../../shared/theme/colors.dart';
import '../../../../shared/theme/theme_provider_widget.dart';
import '../../../../shared/widgets/category_icon_widget.dart';
import '../../../../shared/widgets/glass_input.dart';
import '../../../transactions/presentation/widgets/category_selector.dart';

/// Optional "What did you buy?" block on the "I owe" debt form.
///
/// A borrowed purchase is recorded as an expense next to the debt so it shows
/// in category reports and budgets. Leaving the title field auto-picks the
/// category most used for that title, like the transaction entry screen.
class DebtPurchaseSection extends ConsumerStatefulWidget {
  const DebtPurchaseSection({
    super.key,
    required this.titleController,
    required this.categoryId,
    required this.onCategoryChanged,
    this.initiallyExpanded = false,
  });

  final TextEditingController titleController;
  final int? categoryId;
  final ValueChanged<int?> onCategoryChanged;
  final bool initiallyExpanded;

  @override
  ConsumerState<DebtPurchaseSection> createState() =>
      _DebtPurchaseSectionState();
}

class _DebtPurchaseSectionState extends ConsumerState<DebtPurchaseSection> {
  late bool _expanded = widget.initiallyExpanded;
  List<String> _frequentTitles = [];

  @override
  void initState() {
    super.initState();
    _loadFrequentTitles();
  }

  @override
  void didUpdateWidget(DebtPurchaseSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Edit mode prefills asynchronously, after the first build.
    if (widget.initiallyExpanded && !oldWidget.initiallyExpanded) {
      _expanded = true;
    }
  }

  Future<void> _loadFrequentTitles() async {
    final profileId = ref.read(activeProfileIdProvider);
    if (profileId == null) return;
    final titles = await ref
        .read(transactionDaoProvider)
        .getMostFrequentTitlesByType(
          TransactionType.expense,
          8,
          profileId: profileId,
        );
    if (mounted) setState(() => _frequentTitles = titles);
  }

  Future<void> _autoSelectCategory() async {
    final title = widget.titleController.text.trim();
    if (title.isEmpty || widget.categoryId != null) return;
    final profileId = ref.read(activeProfileIdProvider);
    final categoryId = await ref
        .read(transactionDaoProvider)
        .getMostUsedCategoryForTitle(
          title,
          TransactionType.expense,
          profileId: profileId,
        );
    if (categoryId != null && mounted && widget.categoryId == null) {
      widget.onCategoryChanged(categoryId);
    }
  }

  Future<void> _createCategory(String name) async {
    final trimmed = name.trim();
    final profileId = ref.read(activeProfileIdProvider);
    if (trimmed.isEmpty || profileId == null) return;
    final dao = ref.read(categoryDaoProvider);
    final existing = (await dao.getCategoriesByType(CategoryType.expense))
        .where(
          (c) =>
              (c.profileId == null || c.profileId == profileId) &&
              c.name.toLowerCase() == trimmed.toLowerCase(),
        )
        .firstOrNull;
    final id =
        existing?.id ??
        await dao.createCategory(
          CategoriesCompanion(
            profileId: drift.Value(profileId),
            name: drift.Value(trimmed),
            type: const drift.Value(CategoryType.expense),
            icon: const drift.Value('📦'),
          ),
        );
    if (mounted) widget.onCategoryChanged(id);
  }

  void _openCategoryPicker(List<Category> categories) {
    showModalBottomSheet(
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
          selectedCategoryId: widget.categoryId,
          onCategorySelected: widget.onCategoryChanged,
          onAddNew: _createCategory,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final trans = ref.watch(translationsProvider);
    final isLight = AppThemeProvider.isLightMode(context);
    final textColor = AppColors.adaptiveText(context);
    final mutedColor = isLight
        ? AppColors.textSecondaryLight
        : AppColors.textSecondary;
    final accent = isLight
        ? AppColors.primaryGoldTextLight
        : AppColors.primaryGold;
    final borderColor = AppColors.themed3<Color>(
      context,
      defaultTheme: Colors.white.withValues(alpha: 0.1),
      dark: Colors.white.withValues(alpha: 0.1),
      light: Colors.black.withValues(alpha: 0.08),
    );

    return Container(
      decoration: BoxDecoration(
        color: isLight
            ? AppColors.glassBackgroundLight
            : AppColors.glassBackground,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              child: Row(
                children: [
                  Icon(Icons.shopping_bag_outlined, color: accent, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      trans.debtPurchaseSection,
                      style: TextStyle(
                        color: textColor,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  AnimatedRotation(
                    turns: _expanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Icon(Icons.expand_more, color: mutedColor, size: 20),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            alignment: Alignment.topCenter,
            child: _expanded
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    child: _buildBody(trans, textColor, mutedColor, accent),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(
    AppTranslations trans,
    Color textColor,
    Color mutedColor,
    Color accent,
  ) {
    final categoriesAsync = ref.watch(categoriesStreamProvider);
    final expenseCategories =
        categoriesAsync.valueOrNull
            ?.where((c) => c.type == CategoryType.expense)
            .toList() ??
        const <Category>[];
    final pillColor = AppThemeProvider.isLightMode(context)
        ? Colors.black.withValues(alpha: 0.08)
        : Colors.white.withValues(alpha: 0.1);
    final selected = expenseCategories
        .where((c) => c.id == widget.categoryId)
        .firstOrNull;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Focus(
          onFocusChange: (hasFocus) {
            if (!hasFocus) _autoSelectCategory();
          },
          child: GlassInput(
            controller: widget.titleController,
            hintText: trans.debtPurchaseTitleHint,
            prefixIcon: Icons.edit_outlined,
            textInputAction: TextInputAction.done,
          ),
        ),
        if (_frequentTitles.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: _frequentTitles
                .map(
                  (t) => GestureDetector(
                    key: ValueKey('purchase-title-chip-$t'),
                    onTap: () {
                      widget.titleController.text = t;
                      _autoSelectCategory();
                    },
                    // Same pill as the "Who?" name suggestions on this screen.
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                        color: pillColor,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: pillColor),
                      ),
                      child: Text(
                        t,
                        style: TextStyle(
                          color: textColor,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
        ],
        const SizedBox(height: 12),
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _openCategoryPicker(expenseCategories),
          child: Container(
            height: 50,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: accent.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                if (selected != null)
                  CategoryIconWidget(
                    iconString: selected.icon,
                    size: 18,
                    color: accent,
                  )
                else
                  Icon(Icons.category_outlined, color: accent, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    selected?.name ?? trans.entrySelectCategory,
                    style: TextStyle(
                      color: selected != null ? textColor : mutedColor,
                      fontSize: 14,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Icon(Icons.expand_more, color: mutedColor, size: 18),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          trans.debtPurchaseHelper,
          style: TextStyle(color: mutedColor, fontSize: 12),
        ),
      ],
    );
  }
}
