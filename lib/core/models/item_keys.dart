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

final RegExp _trailingPriceToken = RegExp(r'\s+(?:\d+[.,][\d.,]*|[\d.,]*[x×@][\d.,x×@]*)$');
final RegExp _trailingQuantity = RegExp(r'\s+\d{1,2}$');

/// Key for a raw receipt line with trailing price/quantity tokens removed.
/// Bare size numbers ('Aqua 600') are kept; a lone 1-2 digit quantity is
/// stripped only when a price token was stripped before it.
String rawKeyOf(String raw) {
  var key = normalizeItemName(raw);
  var strippedPrice = false;
  while (_trailingPriceToken.hasMatch(key)) {
    key = key.replaceFirst(_trailingPriceToken, '');
    strippedPrice = true;
  }
  if (strippedPrice) key = key.replaceFirst(_trailingQuantity, '');
  return key;
}
