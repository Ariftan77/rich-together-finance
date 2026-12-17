import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/database.dart';
import '../../../../core/models/enums.dart';
import '../../../../core/providers/locale_provider.dart';
import '../../../../core/providers/profile_provider.dart';
import '../../../../core/models/item_keys.dart';
import '../../../../shared/theme/colors.dart';
import '../../../../shared/utils/currency_input_formatter.dart';
import '../../../../shared/widgets/glass_button.dart';
import '../../../../shared/widgets/glass_input.dart';
import '../../domain/receipt_parsing.dart';
import '../providers/item_providers.dart';
import 'review_item_tile.dart';
import '../../../../core/models/receipt_draft.dart';

/// What the user chose in [showEditItemLineSheet].
sealed class ItemLineEdit {
  const ItemLineEdit();
}

class ItemLineUpdate extends ItemLineEdit {
  /// Null when the name was left unchanged.
  final String? newName;
  final double quantity;

  /// Empty clears the unit.
  final String unit;
  final double unitPrice;

  const ItemLineUpdate({
    required this.newName,
    required this.quantity,
    required this.unit,
    required this.unitPrice,
  });
}

class ItemLineDelete extends ItemLineEdit {
  const ItemLineDelete();
}

/// Edits a saved receipt line (rename to an existing or new name, quantity,
/// unit, unit price) or deletes it; null when dismissed.
Future<ItemLineEdit?> showEditItemLineSheet(
  BuildContext context, {
  required TransactionItem line,
  required String name,
  required Currency currency,
}) {
  return showModalBottomSheet<ItemLineEdit>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) =>
        _EditItemLineSheet(line: line, name: name, currency: currency),
  );
}

class _EditItemLineSheet extends ConsumerStatefulWidget {
  final TransactionItem line;
  final String name;
  final Currency currency;

  const _EditItemLineSheet({
    required this.line,
    required this.name,
    required this.currency,
  });

  @override
  ConsumerState<_EditItemLineSheet> createState() => _EditItemLineSheetState();
}

class _EditItemLineSheetState extends ConsumerState<_EditItemLineSheet> {
  late final _name = TextEditingController(text: widget.name);
  late final _qty = TextEditingController(text: _plain(widget.line.quantity));
  late final _unit = TextEditingController(text: widget.line.unit ?? '');
  late final bool _priceDecimals = priceInputKeepsDecimals(
    widget.line.unitPrice,
    widget.currency,
    ref.read(showDecimalProvider),
  );
  late final _price = TextEditingController(
    text: priceInputText(
      widget.line.unitPrice,
      widget.currency,
      _priceDecimals,
    ),
  );

  static String _plain(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  @override
  void dispose() {
    _name.dispose();
    _qty.dispose();
    _unit.dispose();
    _price.dispose();
    super.dispose();
  }

  // Errors show only after the first Save tap, then follow the typing.
  bool _showErrors = false;

  ItemInputErrors _errors() => ItemInputErrors.check(
    name: _name.text,
    quantity: parseQuantity(_qty.text),
    price: parsePriceInput(_price.text, widget.currency),
    trans: ref.read(translationsProvider),
  );

  void _revalidate(String _) {
    if (_showErrors) setState(() {});
  }

  ItemLineUpdate? _result() {
    if (!_errors().isValid) return null;
    final name = _name.text.trim();
    final qty = parseQuantity(_qty.text)!;
    final price = parsePriceInput(_price.text, widget.currency)!;
    return ItemLineUpdate(
      newName: name == widget.name ? null : name,
      quantity: qty,
      unit: _unit.text.trim(),
      unitPrice: price,
    );
  }

  Future<void> _confirmDelete() async {
    final trans = ref.read(translationsProvider);
    final navigator = Navigator.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.themed3(
          dialogContext,
          defaultTheme: AppColors.bgDarkEnd,
          dark: AppColors.surfaceDark,
          light: AppColors.surfaceLight,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        content: Text(
          trans.itemLineDeleteConfirm,
          style: TextStyle(color: AppColors.adaptiveText(dialogContext)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(
              trans.cancel,
              style: TextStyle(
                color: AppColors.adaptiveText(
                  dialogContext,
                  darkText: AppColors.textSecondary,
                  lightText: AppColors.textSecondaryLight,
                ),
              ),
            ),
          ),
          TextButton(
            key: const Key('item-line-delete-confirm'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(
              trans.delete,
              style: TextStyle(
                color: AppColors.themed3(
                  dialogContext,
                  defaultTheme: AppColors.error,
                  dark: AppColors.error,
                  light: AppColors.errorLight,
                ),
              ),
            ),
          ),
        ],
      ),
    );
    if (ok == true) navigator.pop(const ItemLineDelete());
  }

  @override
  Widget build(BuildContext context) {
    final trans = ref.watch(translationsProvider);
    final text = AppColors.adaptiveText(context);
    final muted = AppColors.adaptiveText(
      context,
      darkText: AppColors.textSecondary,
      lightText: AppColors.textSecondaryLight,
    );
    final number = const TextInputType.numberWithOptions(decimal: true);
    final errors = _showErrors ? _errors() : const ItemInputErrors();
    final typed = normalizeItemName(_name.text);
    final suggestions =
        (ref.watch(recentItemNamesProvider).valueOrNull ?? const <ItemName>[])
            .where(
              (n) =>
                  n.name != _name.text.trim() &&
                  (typed.isEmpty || n.normalizedName.contains(typed)),
            )
            .take(6)
            .toList();

    return Container(
      decoration: BoxDecoration(
        color: AppColors.themed3(
          context,
          defaultTheme: AppColors.bgDarkEnd,
          dark: AppColors.surfaceDark,
          light: AppColors.surfaceLight,
        ),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                trans.reviewEditItem,
                style: TextStyle(
                  color: text,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                widget.line.rawText,
                style: TextStyle(color: muted, fontSize: 11),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 12),
              GlassInput(
                key: const Key('item-edit-name'),
                controller: _name,
                hintText: trans.reviewItemName,
                maxLength: kItemNameMaxLength,
                onChanged: (_) => setState(() {}),
              ),
              if (errors.name case final e?)
                ItemInputError(e, key: const Key('item-edit-name-error')),
              if (suggestions.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  trans.itemExistingNames,
                  style: TextStyle(color: muted, fontSize: 12),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final n in suggestions)
                      ActionChip(
                        key: Key('item-name-suggestion-${n.id}'),
                        label: Text(n.name, style: TextStyle(color: text)),
                        backgroundColor: AppColors.adaptiveText(
                          context,
                          darkText: AppColors.glassBackground,
                          lightText: AppColors.glassBackgroundLight,
                        ),
                        side: BorderSide.none,
                        onPressed: () => setState(() => _name.text = n.name),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: GlassInput(
                      key: const Key('item-edit-qty'),
                      controller: _qty,
                      hintText: trans.reviewItemQty,
                      keyboardType: number,
                      onChanged: _revalidate,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: GlassInput(
                      key: const Key('item-edit-unit'),
                      controller: _unit,
                      hintText: trans.reviewItemUnit,
                    ),
                  ),
                ],
              ),
              if (errors.quantity case final e?)
                ItemInputError(e, key: const Key('item-edit-qty-error')),
              const SizedBox(height: 8),
              GlassInput(
                key: const Key('item-edit-price'),
                controller: _price,
                hintText: trans.reviewItemUnitPrice,
                prefixText: '${widget.currency.symbol} ',
                keyboardType: number,
                onChanged: _revalidate,
                inputFormatters: [
                  CurrencyInputFormatter(
                    currency: widget.currency,
                    showDecimal: _priceDecimals,
                  ),
                ],
              ),
              if (errors.price case final e?)
                ItemInputError(e, key: const Key('item-edit-price-error')),
              const SizedBox(height: 8),
              Text(
                trans.transactionItemsAmountNote,
                style: TextStyle(color: muted, fontSize: 12),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: TextButton.icon(
                      key: const Key('item-line-delete'),
                      onPressed: _confirmDelete,
                      icon: Icon(
                        Icons.delete_outline,
                        color: AppColors.themed3(
                          context,
                          defaultTheme: AppColors.error,
                          dark: AppColors.error,
                          light: AppColors.errorLight,
                        ),
                      ),
                      label: Text(
                        trans.reviewRemoveItem,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.themed3(
                            context,
                            defaultTheme: AppColors.error,
                            dark: AppColors.error,
                            light: AppColors.errorLight,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GlassButton(
                    key: const Key('item-edit-save'),
                    text: trans.save,
                    size: GlassButtonSize.small,
                    onPressed: () {
                      final result = _result();
                      if (result != null) {
                        Navigator.pop(context, result);
                      } else {
                        setState(() => _showErrors = true);
                      }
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
}
