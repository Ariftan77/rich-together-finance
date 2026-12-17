import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:rich_together/core/database/database.dart';
import 'package:rich_together/core/localization/translations_en.dart';
import 'package:rich_together/core/localization/translations_id.dart';
import 'package:rich_together/core/models/enums.dart';
import 'package:rich_together/core/providers/service_providers.dart';
import 'package:rich_together/features/receipt_items/presentation/providers/item_providers.dart';
import 'package:rich_together/features/receipt_items/presentation/providers/receipt_providers.dart';
import 'package:rich_together/features/receipt_items/presentation/screens/item_detail_screen.dart';
import 'package:rich_together/features/receipt_items/presentation/screens/items_screen.dart';

import 'item_test_helpers.dart';

void main() {
  setUpAll(() => initializeDateFormatting());

  late AppDatabase db;
  late FakeItemDao dao;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    dao = FakeItemDao(
      db,
      names: [
        itemName(1, 'Telur Ayam Negeri 10S'),
        itemName(2, 'Susu UHT Indomilk 1L', unit: 'L'),
        itemName(3, 'Kopi Kapal Api'),
        itemName(4, 'Orphan'),
      ],
      history: {
        1: [
          point(DateTime(2026, 11, 1), 27500),
          point(DateTime(2026, 12, 10), 28900),
        ],
        2: [point(DateTime(2026, 12, 12), 19000, unit: 'L')],
        3: [point(DateTime(2026, 12, 1), 3.5, currency: Currency.sgd)],
      },
    );
  });

  tearDown(() => db.close());

  Future<void> search(WidgetTester tester, String text) async {
    await tester.enterText(find.byKey(const Key('items-search')), text);
    await tester.pumpAndSettle();
  }

  testWidgets('search filters items and shows last price (EN)', (tester) async {
    await pumpItemApp(tester, child: const ItemsScreen(), dao: dao);

    expect(find.text('Items'), findsOneWidget);
    expect(find.text('Telur Ayam Negeri 10S'), findsOneWidget);
    expect(find.text('Susu UHT Indomilk 1L'), findsOneWidget);
    expect(find.text('Orphan'), findsNothing);
    expect(find.text('Rp 28.900'), findsOneWidget);
    expect(find.text('Rp 19.000 / L'), findsOneWidget);
    expect(find.text('S\$ 3.50'), findsOneWidget);
    expect(find.textContaining('2 purchases'), findsOneWidget);
    expect(find.textContaining('Last bought'), findsNWidgets(3));

    await search(tester, 'telur');
    expect(find.text('Telur Ayam Negeri 10S'), findsOneWidget);
    expect(find.text('Susu UHT Indomilk 1L'), findsNothing);

    await search(tester, 'zzz');
    expect(find.text('No items match your search'), findsOneWidget);
  });

  testWidgets('search filters items and shows last price (ID)', (tester) async {
    await pumpItemApp(
      tester,
      child: const ItemsScreen(),
      dao: dao,
      trans: AppTranslationsId(),
      locale: 'id',
    );

    expect(find.text('Harga Barang'), findsOneWidget);
    await search(tester, 'susu');
    expect(find.text('Susu UHT Indomilk 1L'), findsOneWidget);
    expect(find.text('Telur Ayam Negeri 10S'), findsNothing);
    expect(find.text('Rp 19.000 / L'), findsOneWidget);
    expect(find.textContaining('1 pembelian'), findsOneWidget);
    expect(find.textContaining('Terakhir dibeli'), findsOneWidget);
  });

  testWidgets('empty state when no items yet', (tester) async {
    final empty = FakeItemDao(db, names: const [], history: const {});
    await pumpItemApp(tester, child: const ItemsScreen(), dao: empty);
    expect(find.text(AppTranslationsEn().itemsEmpty), findsOneWidget);
  });

  testWidgets('tapping a row opens the item detail', (tester) async {
    await pumpItemApp(tester, child: const ItemsScreen(), dao: dao);
    await tester.tap(find.byKey(const Key('item-row-2')));
    await tester.pumpAndSettle();
    final detail = tester.widget<ItemDetailScreen>(
      find.byType(ItemDetailScreen),
    );
    expect(detail.itemId, 2);
  });

  group('ItemsEntryButton gate', () {
    late int gateCalls;
    late bool gateBuys;

    Future<void> pumpButton(
      WidgetTester tester, {
      required bool premium,
      required FakeItemDao itemDao,
    }) async {
      gateCalls = 0;
      await pumpItemApp(
        tester,
        dao: itemDao,
        child: const Scaffold(body: Center(child: ItemsEntryButton())),
        overrides: [
          receiptScanFlagProvider.overrideWith((ref) => true),
          premiumStatusProvider.overrideWithValue(premium),
          itemsPremiumGateProvider.overrideWithValue((context, ref) async {
            gateCalls++;
            return gateBuys;
          }),
        ],
      );
      await tester.tap(find.byKey(const Key('items-entry')));
      await tester.pumpAndSettle();
    }

    testWidgets('premium user opens items without the gate', (tester) async {
      gateBuys = false;
      final empty = FakeItemDao(db, names: const [], history: const {});
      await pumpButton(tester, premium: true, itemDao: empty);
      expect(gateCalls, 0);
      expect(find.byType(ItemsScreen), findsOneWidget);
    });

    testWidgets('expired premium with items still opens without the gate', (
      tester,
    ) async {
      gateBuys = false;
      await pumpButton(tester, premium: false, itemDao: dao);
      expect(gateCalls, 0);
      expect(find.byType(ItemsScreen), findsOneWidget);
    });

    testWidgets('free user without items sees the gate', (tester) async {
      gateBuys = false;
      final empty = FakeItemDao(db, names: const [], history: const {});
      await pumpButton(tester, premium: false, itemDao: empty);
      expect(gateCalls, 1);
      expect(find.byType(ItemsScreen), findsNothing);
    });

    testWidgets('free user who buys at the gate opens items', (tester) async {
      gateBuys = true;
      final empty = FakeItemDao(db, names: const [], history: const {});
      await pumpButton(tester, premium: false, itemDao: empty);
      expect(gateCalls, 1);
      expect(find.byType(ItemsScreen), findsOneWidget);
    });
  });
  group('ItemsEntryButton visibility', () {
    Future<void> pumpVisibility(
      WidgetTester tester, {
      required bool flagOn,
      required bool hasItems,
    }) async {
      await pumpItemApp(
        tester,
        dao: FakeItemDao(db, names: const [], history: const {}),
        child: const Scaffold(body: Center(child: ItemsEntryButton())),
        overrides: [
          receiptScanFlagProvider.overrideWith((ref) => flagOn),
          hasAnyItemsProvider.overrideWith((ref) => Stream.value(hasItems)),
          premiumStatusProvider.overrideWithValue(true),
        ],
      );
      await tester.pumpAndSettle();
    }

    testWidgets('hidden while the switch is off and there are no items', (
      tester,
    ) async {
      await pumpVisibility(tester, flagOn: false, hasItems: false);
      expect(find.byKey(const Key('items-entry')), findsNothing);
    });

    testWidgets('shown when the switch is on', (tester) async {
      await pumpVisibility(tester, flagOn: true, hasItems: false);
      expect(find.byKey(const Key('items-entry')), findsOneWidget);
    });

    testWidgets('still shown after the switch is turned off if items exist', (
      tester,
    ) async {
      await pumpVisibility(tester, flagOn: false, hasItems: true);
      expect(find.byKey(const Key('items-entry')), findsOneWidget);
    });
  });
}
