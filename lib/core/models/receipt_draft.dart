import 'enums.dart';

/// `item_names.name` column limit.
const kItemNameMaxLength = 150;

/// `categories.name` column limit.
const kCategoryNameMaxLength = 100;

/// `transactions.title` has no column limit; this keeps receipt titles sane.
const kReceiptTitleMaxLength = 100;

/// Cuts [text] to at most [max] UTF-16 units (what Drift's length check
/// counts) without splitting a surrogate pair, then trims trailing spaces.
String clampText(String text, int max) {
  if (text.length <= max) return text;
  var end = max;
  final last = text.codeUnitAt(end - 1);
  if (last >= 0xD800 && last <= 0xDBFF) end--; // high surrogate left alone
  return text.substring(0, end).trimRight();
}

/// One editable receipt line before it is saved.
class DraftItem {
  final String rawText;
  final String name;
  final bool nameIsExisting;
  final double quantity;
  final String? unit;
  final double unitPrice;
  final double lineTotal;

  const DraftItem({
    required this.rawText,
    required this.name,
    this.nameIsExisting = false,
    required this.quantity,
    this.unit,
    required this.unitPrice,
    required this.lineTotal,
  });

  DraftItem copyWith({
    String? rawText,
    String? name,
    bool? nameIsExisting,
    double? quantity,
    Object? unit = _unset,
    double? unitPrice,
    double? lineTotal,
  }) =>
      DraftItem(
        rawText: rawText ?? this.rawText,
        name: name ?? this.name,
        nameIsExisting: nameIsExisting ?? this.nameIsExisting,
        quantity: quantity ?? this.quantity,
        unit: identical(unit, _unset) ? this.unit : unit as String?,
        unitPrice: unitPrice ?? this.unitPrice,
        lineTotal: lineTotal ?? this.lineTotal,
      );
}

/// An AI-filled expense awaiting user review.
class ReceiptDraft {
  final String? storeName;
  final DateTime date;
  final Currency currency;
  final double total;
  final String title;
  final bool titleIsExisting;
  final int? categoryId;
  final String? newCategoryName;
  final int? newCategoryParentId;
  final List<DraftItem> items;

  const ReceiptDraft({
    this.storeName,
    required this.date,
    required this.currency,
    required this.total,
    required this.title,
    this.titleIsExisting = false,
    this.categoryId,
    this.newCategoryName,
    this.newCategoryParentId,
    this.items = const [],
  });

  ReceiptDraft copyWith({
    Object? storeName = _unset,
    DateTime? date,
    Currency? currency,
    double? total,
    String? title,
    bool? titleIsExisting,
    Object? categoryId = _unset,
    Object? newCategoryName = _unset,
    Object? newCategoryParentId = _unset,
    List<DraftItem>? items,
  }) =>
      ReceiptDraft(
        storeName: identical(storeName, _unset) ? this.storeName : storeName as String?,
        date: date ?? this.date,
        currency: currency ?? this.currency,
        total: total ?? this.total,
        title: title ?? this.title,
        titleIsExisting: titleIsExisting ?? this.titleIsExisting,
        categoryId: identical(categoryId, _unset) ? this.categoryId : categoryId as int?,
        newCategoryName:
            identical(newCategoryName, _unset) ? this.newCategoryName : newCategoryName as String?,
        newCategoryParentId: identical(newCategoryParentId, _unset)
            ? this.newCategoryParentId
            : newCategoryParentId as int?,
        items: items ?? this.items,
      );
}

const Object _unset = Object();
