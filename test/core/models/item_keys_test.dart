import 'package:flutter_test/flutter_test.dart';
import 'package:rich_together/core/models/item_keys.dart';

void main() {
  group('normalizeItemName', () {
    test('trims, lowercases and collapses whitespace', () {
      expect(normalizeItemName('  Telur Ayam  Negeri\t10S '), 'telur ayam negeri 10s');
    });
    test('empty input stays empty', () {
      expect(normalizeItemName('   '), '');
    });
  });

  group('storeKeyOf', () {
    test('strips punctuation after normalizing', () {
      expect(storeKeyOf("  Indo-Maret, Batam. "), 'indomaret batam');
    });
    test('null and blank give empty key', () {
      expect(storeKeyOf(null), '');
      expect(storeKeyOf('  '), '');
    });
  });

  group('rawKeyOf', () {
    test('strips trailing qty and price tokens', () {
      expect(rawKeyOf('TLR AYM NGR 10S 1 28.900'), 'tlr aym ngr 10s');
    });
    test('strips x and @ tokens', () {
      expect(rawKeyOf('Susu UHT 1L 2 x 18,500'), 'susu uht 1l');
      expect(rawKeyOf('Susu UHT 1L @ 18.500'), 'susu uht 1l');
    });
    test('leaves name without trailing numbers untouched', () {
      expect(rawKeyOf('Roti Tawar'), 'roti tawar');
    });
  });
}
