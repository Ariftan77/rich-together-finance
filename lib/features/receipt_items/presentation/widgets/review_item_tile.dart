import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/localization/app_translations.dart';
import '../../../../core/models/enums.dart';
import '../../../../core/models/receipt_draft.dart';
import '../../../../core/providers/locale_provider.dart';
import '../../../../shared/theme/colors.dart';
import '../../../../core/providers/profile_provider.dart';
import '../../../../shared/utils/currency_input_formatter.dart';
import '../../../../shared/utils/formatters.dart';
import '../../../../shared/widgets/glass_button.dart';
import '../../../../shared/widgets/glass_input.dart';
import '../../domain/receipt_parsing.dart';

/// One scanned line: raw receipt text, the name it will be saved as, and price.
class ReviewItemTile extends ConsumerWidget {
  final int index;
  final DraftItem item;
  final Currency currency;
  final bool showDecimal;
  final ValueChanged<DraftItem> onChanged;
  final VoidCallback onRemove;

  const ReviewItemTile({
    super.key,
    required this.index,
    required this.item,
    required this.currency,
    required this.showDecimal,
    required this.onChanged,
    required this.onRemove,
  });

  String _money(double v) =>
      '${currency.symbol} ${Formatters.formatCurrency(v, currency: currency, showDecimal: showDecimal)}';

  String _qty(double q) => q == q.roundToDouble()
      ? q.toInt().toString()
      : Formatters.formatNumber(q);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trans = ref.watch(translationsProvider);
    final text = AppColors.adaptiveText(context);
    final subtle = AppColors.adaptiveText(
      context,
      darkText: AppColors.textTertiary,
      lightText: AppColors.textTertiaryLight,
    );
    final secondary = AppColors.adaptiveText(
      context,
      darkText: AppColors.textSecondary,
      lightText: AppColors.textSecondaryLight,
    );
    final unit = item.unit == null ? '' : ' ${item.unit}';
    final priceLine = item.quantity == 1
        ? '1$unit × ${_money(item.unitPrice)}'
        : '${_qty(item.quantity)}$unit × ${_money(item.unitPrice)} = ${_money(item.lineTotal)}';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.rawText,
                  style: TextStyle(
                    color: subtle,
                    fontSize: 11,
                    letterSpacing: 0.5,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    Text(
                      item.name,
                      style: TextStyle(
                        color: text,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (!item.nameIsExisting)
                      NewChip(
                        key: Key('receipt-item-new-$index'),
                        label: trans.reviewNewChip,
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  priceLine,
                  style: TextStyle(color: secondary, fontSize: 13),
                ),
              ],
            ),
          ),
          IconButton(
            key: Key('receipt-item-edit-$index'),
            tooltip: trans.reviewEditItem,
            icon: Icon(Icons.edit_outlined, size: 20, color: secondary),
            onPressed: () async {
              final edited = await showEditItemDialog(
                context,
                item: item,
                currency: currency,
              );
              if (edited != null) onChanged(edited);
            },
          ),
          IconButton(
            key: Key('receipt-item-remove-$index'),
            tooltip: trans.reviewRemoveItem,
            icon: Icon(
              Icons.delete_outline,
              size: 20,
              color: AppColors.themed3(
                context,
                defaultTheme: AppColors.error,
                dark: AppColors.error,
                light: AppColors.errorLight,
              ),
            ),
            onPressed: onRemove,
          ),
        ],
      ),
    );
  }
}

/// Small "(new)" marker for names and categories that don't exist yet.
class NewChip extends StatelessWidget {
  final String label;

  const NewChip({super.key, required this.label});

  @override
  Widget build(BuildContext context) {
    final color = AppColors.themed3(
      context,
      defaultTheme: AppColors.primaryGold,
      dark: AppColors.primaryGold,
      light: AppColors.primaryGoldTextLight,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.6)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// Whether a unit-price field keeps cents: non-IDR currencies, the user's
/// decimal setting, or a price that has cents, so saving unchanged never
/// rounds the price.
bool priceInputKeepsDecimals(
  double price,
  Currency currency,
  bool showDecimal,
) => currency != Currency.idr || showDecimal || price != price.roundToDouble();

/// [price] as the editable text a [CurrencyInputFormatter] field expects.
String priceInputText(double price, Currency currency, bool decimals) =>
    Formatters.formatCurrency(
      price,
      currency: currency,
      showDecimal: decimals,
    ).replaceAll(RegExp(r'[^\d.,]'), '');

/// A price typed through [CurrencyInputFormatter] (IDR 1.000,50; others
/// 1,000.50); null when empty. Never use `parseAmount` for typed input.
double? parsePriceInput(String text, Currency currency) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return null;
  return Formatters.parseCurrency(trimmed, currency: currency);
}

/// What is wrong with a typed item form, field by field; all null when valid.
class ItemInputErrors {
  final String? name;
  final String? quantity;
  final String? price;

  const ItemInputErrors({this.name, this.quantity, this.price});

  bool get isValid => name == null && quantity == null && price == null;

  /// Name must be non-blank, quantity above 0, price parseable and not
  /// negative. [quantity] and [price] are the already-parsed values.
  factory ItemInputErrors.check({
    required String name,
    required double? quantity,
    required double? price,
    required AppTranslations trans,
  }) => ItemInputErrors(
    name: name.trim().isEmpty ? trans.itemNameRequired : null,
    quantity: quantity == null || quantity <= 0 ? trans.itemQtyInvalid : null,
    price: price == null || price < 0 ? trans.itemPriceInvalid : null,
  );
}

/// Inline error under an item form field.
class ItemInputError extends StatelessWidget {
  final String message;

  const ItemInputError(this.message, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 16, top: 4),
    child: Text(
      message,
      style: TextStyle(
        color: AppColors.themed3(
          context,
          defaultTheme: AppColors.error,
          dark: AppColors.error,
          light: AppColors.errorLight,
        ),
        fontSize: 12,
      ),
    ),
  );
}

/// Edits name, quantity, unit and unit price; null when cancelled.
Future<DraftItem?> showEditItemDialog(
  BuildContext context, {
  required DraftItem item,
  required Currency currency,
}) {
  return showDialog<DraftItem>(
    context: context,
    builder: (_) => _EditItemDialog(item: item, currency: currency),
  );
}

class _EditItemDialog extends ConsumerStatefulWidget {
  final DraftItem item;
  final Currency currency;

  const _EditItemDialog({required this.item, required this.currency});

  @override
  ConsumerState<_EditItemDialog> createState() => _EditItemDialogState();
}

class _EditItemDialogState extends ConsumerState<_EditItemDialog> {
  late final _name = TextEditingController(text: widget.item.name);
  late final _qty = TextEditingController(text: _plain(widget.item.quantity));
  late final _unit = TextEditingController(text: widget.item.unit ?? '');
  // Cents are kept for non-IDR currencies and for any price that has them,
  // so saving unchanged never rounds the price.
  late final bool _priceDecimals = priceInputKeepsDecimals(
    widget.item.unitPrice,
    widget.currency,
    ref.read(showDecimalProvider),
  );
  late final _price = TextEditingController(
    text: priceInputText(
      widget.item.unitPrice,
      widget.currency,
      _priceDecimals,
    ),
  );

  static String _plain(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  double? _typedPrice() => parsePriceInput(_price.text, widget.currency);

  // Errors show only after the first Save tap, then follow the typing.
  bool _showErrors = false;

  ItemInputErrors _errors() => ItemInputErrors.check(
    name: _name.text,
    quantity: parseQuantity(_qty.text),
    price: _typedPrice(),
    trans: ref.read(translationsProvider),
  );

  void _revalidate(String _) {
    if (_showErrors) setState(() {});
  }

  @override
  void dispose() {
    _name.dispose();
    _qty.dispose();
    _unit.dispose();
    _price.dispose();
    super.dispose();
  }

  DraftItem? _result() {
    if (!_errors().isValid) return null;
    final name = _name.text.trim();
    final qty = parseQuantity(_qty.text)!;
    final price = _typedPrice()!;
    final unit = _unit.text.trim();
    final renamed = name != widget.item.name;
    return widget.item.copyWith(
      name: name,
      // A typed name is treated as new until saved; the DAO matches it anyway.
      nameIsExisting: renamed ? false : widget.item.nameIsExisting,
      quantity: qty,
      unit: unit.isEmpty ? null : unit,
      unitPrice: price,
      lineTotal: qty * price,
    );
  }

  @override
  Widget build(BuildContext context) {
    final trans = ref.watch(translationsProvider);
    final number = const TextInputType.numberWithOptions(decimal: true);
    final errors = _showErrors ? _errors() : const ItemInputErrors();
    return AlertDialog(
      backgroundColor: AppColors.themed3(
        context,
        defaultTheme: AppColors.bgDarkEnd,
        dark: AppColors.surfaceDark,
        light: AppColors.surfaceLight,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(
        trans.reviewEditItem,
        style: TextStyle(color: AppColors.adaptiveText(context)),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GlassInput(
              key: const Key('item-edit-name'),
              controller: _name,
              hintText: trans.reviewItemName,
              maxLength: kItemNameMaxLength,
              onChanged: _revalidate,
            ),
            if (errors.name case final e?)
              ItemInputError(e, key: const Key('item-edit-name-error')),
            const SizedBox(height: 8),
            GlassInput(
              key: const Key('item-edit-qty'),
              controller: _qty,
              hintText: trans.reviewItemQty,
              keyboardType: number,
              onChanged: _revalidate,
            ),
            if (errors.quantity case final e?)
              ItemInputError(e, key: const Key('item-edit-qty-error')),
            const SizedBox(height: 8),
            GlassInput(
              key: const Key('item-edit-unit'),
              controller: _unit,
              hintText: trans.reviewItemUnit,
            ),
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
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            trans.cancel,
            style: TextStyle(
              color: AppColors.adaptiveText(
                context,
                darkText: AppColors.textSecondary,
                lightText: AppColors.textSecondaryLight,
              ),
            ),
          ),
        ),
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
    );
  }
}
