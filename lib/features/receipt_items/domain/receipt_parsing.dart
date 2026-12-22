import '../../../core/models/enums.dart';
import '../../../core/models/item_keys.dart';
import '../../../core/models/receipt_draft.dart';

/// Parses a number the AI may send as a num or a localized string
/// ("28.900", "28,900.50", "Rp 28.900"). Returns null when unparseable.
double? parseAmount(Object? v) {
  if (v is num) return v.isFinite ? v.toDouble() : null;
  if (v is! String) return null;
  // A trailing ",-" / ".-" is the Indonesian "no cents" idiom, but a minus
  // straight after a digit ("5.000-") is how receipts print a negative line.
  final trailingMinus = !RegExp(r'[.,]\s*-\s*$').hasMatch(v) &&
      RegExp(r'\d\s*-\s*$').hasMatch(v);
  // Drop the currency prefix ("Rp.", "Rp "), the trailing ",-" / ".-" idiom
  // and dangling separators before interpreting the digits.
  final cleaned = v
      .replaceFirst(RegExp(r'[.,]?\s*-\s*$'), '')
      .replaceAll(RegExp(r'[^\d.,\-]'), '')
      .replaceFirstMapped(RegExp(r'^(-?)[.,]+'), (m) => m.group(1)!)
      .replaceFirst(RegExp(r'[.,]+$'), '');
  final negative = cleaned.startsWith('-') || trailingMinus;
  final s = cleaned.replaceAll('-', '');
  if (!RegExp(r'\d').hasMatch(s)) return null;

  final lastDot = s.lastIndexOf('.');
  final lastComma = s.lastIndexOf(',');
  String normalized;
  if (lastDot >= 0 && lastComma >= 0) {
    final decimalSep = lastDot > lastComma ? '.' : ',';
    final groupSep = decimalSep == '.' ? ',' : '.';
    normalized = s.replaceAll(groupSep, '').replaceAll(decimalSep, '.');
  } else if (lastDot >= 0 || lastComma >= 0) {
    final sep = lastDot >= 0 ? '.' : ',';
    final parts = s.split(sep);
    final isThousands = parts.length > 2 || parts.last.length == 3;
    normalized = isThousands ? parts.join() : '${parts.first}.${parts.last}';
  } else {
    normalized = s;
  }
  if (normalized.startsWith('.')) normalized = '0$normalized';
  final result = double.tryParse(normalized);
  if (result == null) return null;
  return negative ? -result : result;
}

/// Parses a quantity, where a separator is always a decimal point
/// ("0.535" kg, "1,25"). Unlike [parseAmount] there is no thousands guess.
double? parseQuantity(Object? v) {
  if (v is num) return v.isFinite ? v.toDouble() : null;
  if (v is! String) return null;
  final d = double.tryParse(v.trim().replaceAll(',', '.'));
  return d != null && d.isFinite ? d : null;
}

/// A positive line is a discount only by an explicit prefix. The short "pot"
/// counts only before an amount or harga/member/promo, so "POT PIE" stays an
/// item.
final RegExp _discountPrefix = RegExp(
  r'^\s*(?:(?:disc(?:ount)?|diskon|potongan)(?![a-z])'
  r'|pot\s+(?:\d|(?:harga|member|promo)(?![a-z])))',
  caseSensitive: false,
);

bool _isDiscount(DraftItem i) => i.lineTotal < 0 || _discountPrefix.hasMatch(i.rawText);

/// Subtracts discount lines from the preceding item and removes them.
/// A leading discount with no previous item is dropped.
List<DraftItem> foldDiscounts(List<DraftItem> items) {
  final out = <DraftItem>[];
  for (final item in items) {
    if (!_isDiscount(item)) {
      out.add(item);
      continue;
    }
    if (out.isEmpty) continue;
    final prev = out.removeLast();
    final newTotal = prev.lineTotal - item.lineTotal.abs();
    out.add(prev.copyWith(
      lineTotal: newTotal,
      unitPrice: prev.quantity > 0 ? newTotal / prev.quantity : newTotal,
    ));
  }
  return out;
}

String? _str(Object? v) {
  if (v is! String) return null;
  final t = v.trim();
  return t.isEmpty ? null : t;
}

bool _bool(Object? v) => v == true;

int? _int(Object? v) => parseAmount(v)?.toInt();

DateTime _parseDate(Object? v, DateTime today) {
  final m = v is String ? RegExp(r'^\s*(\d{4})-(\d{2})-(\d{2})\s*$').firstMatch(v) : null;
  if (m == null) return today;
  final y = int.parse(m.group(1)!);
  final mo = int.parse(m.group(2)!);
  final d = int.parse(m.group(3)!);
  final date = DateTime(y, mo, d);
  return date.year == y && date.month == mo && date.day == d ? date : today;
}

Currency _parseCurrency(Object? v, Currency fallback) {
  final code = _str(v)?.toLowerCase();
  if (code == null) return fallback;
  for (final c in Currency.values) {
    // Not Enum.name: CurrencyX.name shadows it with the display name.
    if (c.code.toLowerCase() == code) return c;
  }
  return fallback;
}

/// Price history tracks what was paid, so a discount already folded into
/// [lineTotal] must lower the unit price too. The printed price is kept when
/// the two differ only by rounding (weighed goods).
double _paidUnitPrice(double? printed, double quantity, double lineTotal) {
  if (printed != null &&
      (quantity * printed - lineTotal).abs() <= lineTotal.abs() * 0.005) {
    return printed;
  }
  return lineTotal / quantity;
}

DraftItem? _parseItem(Object? raw) {
  if (raw is! Map) return null;
  final qtyParsed = parseQuantity(raw['quantity']);
  final quantity = (qtyParsed == null || qtyParsed <= 0) ? 1.0 : qtyParsed;
  var unitPrice = parseAmount(raw['unit_price']);
  var lineTotal = parseAmount(raw['line_total']);
  if (unitPrice == null && lineTotal == null) return null;
  lineTotal ??= quantity * unitPrice!;
  unitPrice = _paidUnitPrice(unitPrice, quantity, lineTotal);

  final rawText = _str(raw['raw_text']) ?? _str(raw['name']);
  final name = _str(raw['name']) ?? rawText;
  if (rawText == null || name == null) return null;
  return DraftItem(
    rawText: rawText,
    name: clampText(name, kItemNameMaxLength),
    nameIsExisting: _bool(raw['name_is_existing']),
    quantity: quantity,
    unit: _str(raw['unit']),
    unitPrice: unitPrice,
    lineTotal: lineTotal,
  );
}

/// Maps the scan-receipt AI response to a draft; null when it carries
/// neither a total nor any usable line.
ReceiptDraft? draftFromAiJson(
  Map<String, dynamic> json, {
  required Currency fallbackCurrency,
  required DateTime today,
}) {
  final rawItems = json['items'];
  final parsed = <DraftItem>[
    if (rawItems is List)
      for (final r in rawItems)
        ?_parseItem(r),
  ];
  final items = foldDiscounts(parsed);
  final parsedTotal = parseAmount(json['total']);
  if (parsedTotal == null && items.isEmpty) return null;

  final store = _str(json['store_name']);
  final category = json['category'];
  final cat = category is Map ? category : const <String, dynamic>{};
  return ReceiptDraft(
    storeName: store,
    date: _parseDate(json['date'], today),
    currency: _parseCurrency(json['currency'], fallbackCurrency),
    total: parsedTotal ?? items.fold<double>(0, (s, i) => s + i.lineTotal),
    title: clampText(_str(json['title_suggestion']) ?? store ?? '', kReceiptTitleMaxLength),
    titleIsExisting: _bool(json['title_is_existing']),
    categoryId: _int(cat['existing_id']),
    newCategoryName: switch (_str(cat['new_name'])) {
      final n? => clampText(n, kCategoryNameMaxLength),
      null => null,
    },
    newCategoryParentId: _int(cat['new_parent_id']),
    items: items,
  );
}

/// Replaces item names with remembered aliases keyed by [rawKeyOf].
ReceiptDraft applyAliases(ReceiptDraft d, Map<String, String> rawKeyToName) {
  return d.copyWith(
    items: [
      for (final i in d.items)
        if (rawKeyToName[rawKeyOf(i.rawText)] case final alias?)
          i.copyWith(name: alias, nameIsExisting: true)
        else
          i,
    ],
  );
}

double itemsSum(ReceiptDraft d) => d.items.fold<double>(0, (s, i) => s + i.lineTotal);

/// Rounding slack: 1 unit where cents aren't used in practice, otherwise
/// 0.05 (5-cent cash rounding) plus a little for floating point.
double _mismatchTolerance(Currency c) => switch (c) {
  Currency.idr ||
  Currency.jpy ||
  Currency.krw ||
  Currency.khr ||
  Currency.vnd ||
  Currency.huf => 1.0,
  _ => 0.0501,
};

bool totalMismatch(ReceiptDraft d) =>
    d.items.isNotEmpty &&
    (itemsSum(d) - d.total).abs() > _mismatchTolerance(d.currency);

/// Whether a receipt date is probably a misread and worth a second look.
/// Tomorrow is allowed for time-zone differences; older than a year is not.
bool isUnusualReceiptDate(DateTime date, DateTime today) {
  final day = DateTime(date.year, date.month, date.day);
  return day.isAfter(DateTime(today.year, today.month, today.day + 1)) ||
      day.isBefore(DateTime(today.year - 1, today.month, today.day));
}
