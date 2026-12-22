import 'package:flutter_test/flutter_test.dart';
import 'package:rich_together/core/models/enums.dart';
import 'package:rich_together/core/models/item_keys.dart';
import 'package:rich_together/core/models/receipt_draft.dart';
import 'package:rich_together/features/receipt_items/domain/receipt_parsing.dart';

DraftItem _item(String raw, double qty, double unit, double total) => DraftItem(
      rawText: raw,
      name: raw,
      quantity: qty,
      unitPrice: unit,
      lineTotal: total,
    );

Map<String, dynamic> _json({
  Object? date = '2026-12-10',
  Object? currency = 'IDR',
  Object? total = 287500,
  List<Object?>? items,
}) =>
    {
      'store_name': 'Indomaret',
      'date': date,
      'currency': currency,
      'total': total,
      'title_suggestion': 'Belanja Indomaret',
      'title_is_existing': false,
      'category': {'existing_id': 3},
      'items': items ??
          [
            {
              'raw_text': 'TLR AYM NGR 10S 1 28.900',
              'name': 'Telur Ayam',
              'name_is_existing': false,
              'quantity': 1,
              'unit_price': '28.900',
              'line_total': '28.900',
            },
          ],
    };

final _today = DateTime(2026, 12, 15);

ReceiptDraft? _parse(Map<String, dynamic> j) =>
    draftFromAiJson(j, fallbackCurrency: Currency.idr, today: _today);

void main() {
  group('parseAmount', () {
    final cases = <(Object?, double?)>[
      (28900, 28900),
      (12.5, 12.5),
      ('28.900', 28900),
      ('28,900', 28900),
      ('28.900,50', 28900.5),
      ('28,900.50', 28900.5),
      ('Rp 28.900', 28900),
      ('12.5', 12.5),
      ('1.234.567', 1234567),
      ('12', 12),
      ('-5.000', -5000),
      ('Rp. 28.900', 28900),
      ('Rp.5.000', 5000),
      ('28.900,-', 28900),
      ('Rp 28.900,-', 28900),
      ('5.000,-', 5000),
      ('5.000.-', 5000),
      ('5.000-', -5000),
      ('Rp 5.000-', -5000),
      ('5.000 -', -5000),
      ('2.500,50-', -2500.5),
      ('abc', null),
      ('', null),
      (null, null),
      (true, null),
      (double.nan, null),
    ];
    for (final (input, expected) in cases) {
      test('parses $input -> $expected', () {
        expect(parseAmount(input), expected);
      });
    }
  });

  test('rawKeyOf strips trailing qty and price', () {
    expect(rawKeyOf('TLR AYM NGR 10S 1 28.900'), 'tlr aym ngr 10s');
  });

  group('foldDiscounts', () {
    test('discount after item is subtracted and removed', () {
      final out = foldDiscounts([
        _item('A', 2, 10000, 20000),
        _item('DISC A', 1, -5000, -5000),
      ]);
      expect(out, hasLength(1));
      expect(out.first.lineTotal, 15000);
      expect(out.first.unitPrice, 7500);
    });

    test('raw text prefix DISKON is treated as discount', () {
      final out = foldDiscounts([
        _item('A', 1, 10000, 10000),
        _item('DISKON member', 1, 2000, 2000),
      ]);
      expect(out, hasLength(1));
      expect(out.first.lineTotal, 8000);
    });

    test('positive POTONGAN HARGA line folds into the item above', () {
      final out = foldDiscounts([
        _item('A', 1, 10000, 10000),
        _item('POTONGAN HARGA 2.000', 1, 2000, 2000),
      ]);
      expect(out, hasLength(1));
      expect(out.first.lineTotal, 8000);
    });

    test('positive DISCOUNT line folds into the item above', () {
      final out = foldDiscounts([
        _item('A', 1, 10000, 10000),
        _item('DISCOUNT 5000', 1, 5000, 5000),
      ]);
      expect(out, hasLength(1));
      expect(out.first.lineTotal, 5000);
    });

    test('POTATO CHIPS is not a discount', () {
      final out = foldDiscounts([
        _item('A', 1, 10000, 10000),
        _item('POTATO CHIPS', 1, 9000, 9000),
      ]);
      expect(out, hasLength(2));
    });

    for (final raw in ['POT PIE 25.000', 'POT BUNGA', 'POTPOURRI 1', 'POT']) {
      test('positive "$raw" stays an item', () {
        final out = foldDiscounts([
          _item('A', 1, 10000, 10000),
          _item(raw, 1, 25000, 25000),
        ]);
        expect(out, hasLength(2));
        expect(out.last.rawText, raw);
      });
    }

    for (final raw in [
      'POT 2.000',
      'pot  2000',
      'POT HARGA 2.000',
      'Pot Member 2.000',
      'POT PROMO',
      'DISC 2.000',
      'POTONGAN 2.000',
    ]) {
      test('positive "$raw" is a discount', () {
        final out = foldDiscounts([
          _item('A', 1, 10000, 10000),
          _item(raw, 1, 2000, 2000),
        ]);
        expect(out, hasLength(1));
        expect(out.first.lineTotal, 8000);
      });
    }

    test('leading discount is dropped', () {
      final out = foldDiscounts([
        _item('POT harga', 1, -1000, -1000),
        _item('B', 1, 5000, 5000),
      ]);
      expect(out, hasLength(1));
      expect(out.first.rawText, 'B');
      expect(out.first.lineTotal, 5000);
    });
  });

  group('draftFromAiJson', () {
    test('maps the happy path', () {
      final d = _parse(_json())!;
      expect(d.storeName, 'Indomaret');
      expect(d.date, DateTime(2026, 12, 10));
      expect(d.currency, Currency.idr);
      expect(d.total, 287500);
      expect(d.title, 'Belanja Indomaret');
      expect(d.categoryId, 3);
      expect(d.items.single.lineTotal, 28900);
    });

    test('missing date falls back to today', () {
      expect(_parse(_json(date: null))!.date, _today);
      expect(_parse(_json(date: 'garbage'))!.date, _today);
    });

    test('unknown currency falls back', () {
      expect(_parse(_json(currency: 'XXX'))!.currency, Currency.idr);
      expect(_parse(_json(currency: 'sgd'))!.currency, Currency.sgd);
    });

    test('zero quantity becomes 1', () {
      final d = _parse(_json(items: [
        {'raw_text': 'X', 'name': 'X', 'quantity': 0, 'unit_price': 5000, 'line_total': 5000},
      ]))!;
      expect(d.items.single.quantity, 1);
    });

    test('fromAiJson drops malformed lines', () {
      final d = _parse(_json(items: [
        {'raw_text': 'bad', 'name': 'bad', 'quantity': 1, 'unit_price': 'n/a', 'line_total': null},
        'not a map',
        {'raw_text': 'ok', 'name': 'ok', 'quantity': 2, 'unit_price': 1000},
      ]))!;
      expect(d.items, hasLength(1));
      expect(d.items.single.lineTotal, 2000);
    });

    test('missing unit price derives from line total', () {
      final d = _parse(_json(items: [
        {'raw_text': 'ok', 'name': 'ok', 'quantity': 2, 'line_total': 3000},
      ]))!;
      expect(d.items.single.unitPrice, 1500);
    });

    test('missing title uses store name, else empty', () {
      final j = _json()..remove('title_suggestion');
      expect(_parse(j)!.title, 'Indomaret');
      j.remove('store_name');
      expect(_parse(j)!.title, '');
    });

    test('null when no total and no items', () {
      expect(_parse(_json(total: null, items: [])), isNull);
    });

    test('folds discount lines', () {
      final d = _parse(_json(items: [
        {'raw_text': 'A', 'name': 'A', 'quantity': 1, 'unit_price': 10000, 'line_total': 10000},
        {'raw_text': 'DISC', 'name': 'Disc', 'quantity': 1, 'unit_price': -2000, 'line_total': -2000},
      ]))!;
      expect(d.items.single.lineTotal, 8000);
    });
  });

  group('unit price is what was paid', () {
    DraftItem one(Object qty, Object unit, Object line) => _parse(_json(items: [
          {'raw_text': 'A', 'name': 'A', 'quantity': qty, 'unit_price': unit, 'line_total': line},
        ]))!.items.single;

    test('a discount folded into the line total lowers the unit price', () {
      final i = one(2, 18500, 33000);
      expect(i.unitPrice, 16500);
      expect(i.lineTotal, 33000);
    });

    test('a printed price is kept when the line total is only rounded', () {
      expect(one(0.535, 18990, 10160).unitPrice, 18990);
    });

    test('a free line has a unit price of zero', () {
      expect(one(1, 5000, 0).unitPrice, 0);
    });
  });

  group('isUnusualReceiptDate', () {
    final today = DateTime(2026, 12, 22, 9);
    for (final (date, unusual) in [
      (DateTime(2026, 12, 22), false),
      (DateTime(2026, 12, 23), false),
      (DateTime(2026, 12, 24), true),
      (DateTime(2062, 12, 15), true),
      (DateTime(2025, 12, 22), false),
      (DateTime(2025, 12, 21), true),
      (DateTime(1926, 12, 15), true),
    ]) {
      test('$date -> $unusual', () => expect(isUnusualReceiptDate(date, today), unusual));
    }
  });

  group('applyAliases', () {
    test('alias overrides AI name', () {
      final d = _parse(_json())!;
      final out = applyAliases(d, {'tlr aym ngr 10s': 'Telur 10 butir'});
      expect(out.items.single.name, 'Telur 10 butir');
      expect(out.items.single.nameIsExisting, isTrue);
    });

    test('unmatched lines are untouched', () {
      final d = _parse(_json())!;
      final out = applyAliases(d, {'other': 'Z'});
      expect(out.items.single.name, 'Telur Ayam');
      expect(out.items.single.nameIsExisting, isFalse);
    });
  });

  group('totals', () {
    ReceiptDraft draft(double total, List<DraftItem> items) => ReceiptDraft(
          date: _today,
          currency: Currency.idr,
          total: total,
          title: 't',
          items: items,
        );

    test('totalMismatch true at 285000 vs 287500', () {
      final d = draft(287500, [_item('A', 1, 285000, 285000)]);
      expect(itemsSum(d), 285000);
      expect(totalMismatch(d), isTrue);
    });

    test('totalMismatch false within Rp 1', () {
      expect(totalMismatch(draft(285000.5, [_item('A', 1, 285000, 285000)])), isFalse);
    });

    test('totalMismatch true for a 50 cent gap in SGD', () {
      final d = draft(10.5, [_item('A', 1, 10, 10)]).copyWith(currency: Currency.sgd);
      expect(totalMismatch(d), isTrue);
    });

    test('totalMismatch false for 5 cent cash rounding in SGD', () {
      final d = draft(10.05, [_item('A', 1, 10, 10)]).copyWith(currency: Currency.sgd);
      expect(totalMismatch(d), isFalse);
    });

    test('totalMismatch false with no items', () {
      expect(totalMismatch(draft(1000, [])), isFalse);
    });
  });

  group('parseQuantity', () {
    test('decimal point string stays fractional', () {
      expect(parseQuantity('0.535'), 0.535);
    });
    test('decimal comma string is read as a decimal', () {
      expect(parseQuantity('1,25'), 1.25);
    });
    test('num is converted to double', () {
      expect(parseQuantity(2), 2.0);
    });
    test('trims whitespace and rejects junk', () {
      expect(parseQuantity(' 3 '), 3.0);
      expect(parseQuantity('abc'), isNull);
      expect(parseQuantity(null), isNull);
    });
  });

  test('draftFromAiJson keeps a weighed quantity string as a fraction', () {
    final d = _parse({
      'total': 10165,
      'items': [
        {
          'raw_text': 'TOMAT 0.535 KG',
          'name': 'Tomat',
          'quantity': '0.535',
          'unit': 'kg',
          'unit_price': 19000,
          'line_total': 10165,
        },
      ],
    })!;
    expect(d.items.single.quantity, 0.535);
    expect(d.items.single.lineTotal, 10165);
  });
  group('length limits', () {
    test('Given a 400-char AI item name Then it is clamped to the item-name limit', () {
      final d = _parse(_json(items: [
        {
          'raw_text': 'X',
          'name': 'A' * 400,
          'quantity': 1,
          'unit_price': 1000,
          'line_total': 1000,
        },
      ]))!;
      expect(d.items.single.name.length, kItemNameMaxLength);
      expect(kItemNameMaxLength, 150);
    });

    test('Given an overlong new category and title Then both are clamped', () {
      final j = _json()
        ..['category'] = {'new_name': 'C' * 300}
        ..['title_suggestion'] = 'T' * 500;
      final d = _parse(j)!;
      expect(d.newCategoryName!.length, kCategoryNameMaxLength);
      expect(kCategoryNameMaxLength, 100);
      expect(d.title.length, kReceiptTitleMaxLength);
    });

    test('Given an emoji on the cut Then the surrogate pair is not split', () {
      final clamped = clampText('${'A' * 149}\u{1F600}', 150);
      expect(clamped, 'A' * 149);
    });

    test('Given text within the limit Then it is unchanged', () {
      expect(clampText('Telur', 150), 'Telur');
    });
  });
}
