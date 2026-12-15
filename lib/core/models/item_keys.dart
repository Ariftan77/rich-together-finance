/// Lowercased, trimmed, whitespace-collapsed form used to match item names.
String normalizeItemName(String name) =>
    name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// Stable key for a store name; blank or null yields ''.
String storeKeyOf(String? store) {
  if (store == null) return '';
  final normalized = normalizeItemName(store);
  if (normalized.isEmpty) return '';
  return normalized.replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), '');
}

final RegExp _trailingPriceQty = RegExp(r'\s+[\d.,x×@]+$');

/// Key for a raw receipt line with trailing price/quantity tokens removed.
String rawKeyOf(String raw) {
  var key = normalizeItemName(raw);
  var previous = '';
  while (key != previous) {
    previous = key;
    key = key.replaceFirst(_trailingPriceQty, '');
  }
  return key;
}
