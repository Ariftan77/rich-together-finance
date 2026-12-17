import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:rich_together/core/database/daos/item_dao.dart';
import 'package:rich_together/core/database/database.dart';
import 'package:rich_together/core/models/enums.dart';
import 'package:rich_together/core/models/receipt_draft.dart';
import 'package:rich_together/features/receipt_items/data/receipt_photo_store.dart';
import 'package:rich_together/features/receipt_items/presentation/providers/item_providers.dart';
import 'package:rich_together/features/receipt_items/presentation/providers/receipt_providers.dart';
import 'package:rich_together/features/receipt_items/presentation/screens/item_detail_screen.dart';
import 'package:rich_together/features/receipt_items/presentation/widgets/transaction_items_section.dart';
import 'package:rich_together/core/localization/translations_en.dart';
import 'package:rich_together/core/localization/translations_id.dart';
import 'package:rich_together/features/receipt_items/presentation/screens/items_screen.dart';
import 'package:rich_together/features/transactions/presentation/screens/transaction_entry_screen.dart';
import 'package:rich_together/shared/theme/app_theme_mode.dart';

import 'item_test_helpers.dart';

/// Photo store whose files never exist (e.g. restored on a new phone).
class _MissingPhotoStore extends ReceiptPhotoStore {
  _MissingPhotoStore() : super(docsDir: () async => Directory.systemTemp);

  @override
  Future<File?> resolve(String relPath) async => null;
}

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
        for (var i = 2; i <= 6; i++) itemName(i, 'Barang $i'),
      ],
      history: {
        1: [
          point(DateTime(2026, 9, 1), 75000, txId: 11, store: 'Superindo'),
          point(
            DateTime(2026, 11, 1),
            41000,
            txId: 12,
            store: 'Indomaret',
            quantity: 2,
          ),
        ],
        for (var i = 2; i <= 6; i++)
          i: [point(DateTime(2026, 10, i), 1000.0 * i, txId: 20 + i)],
      },
    );
  });

  tearDown(() => db.close());

  LineChartData chartData(WidgetTester tester) =>
      tester.widget<LineChart>(find.byType(LineChart)).data;

  testWidgets('detail shows anchor + compared series, max 5', (tester) async {
    // A stale set of 5 (more than the cap) must still chart only 5 lines.
    dao.comparisons[1] = [2, 3, 4, 5, 6];
    await pumpItemApp(
      tester,
      dao: dao,
      child: const ItemDetailScreen(itemId: 1),
    );

    expect(chartData(tester).lineBarsData, hasLength(5));
    for (final id in [1, 2, 3, 4, 5]) {
      expect(find.byKey(Key('series-summary-$id')), findsOneWidget);
    }
    expect(find.byKey(const Key('series-summary-6')), findsNothing);
    expect(find.text('Rp 75.000 → Rp 41.000'), findsOneWidget);
  });

  testWidgets('unknown anchor never shows a compared item as the anchor', (
    tester,
  ) async {
    // 99 was deleted (or belongs to another profile) but its saved set
    // still points at item 2.
    dao.comparisons[99] = [2];
    await pumpItemApp(
      tester,
      dao: dao,
      child: const ItemDetailScreen(itemId: 99),
    );

    expect(find.byType(LineChart), findsNothing);
    expect(find.text('Barang 2'), findsNothing);
    expect(find.text(AppTranslationsEn().itemsEmpty), findsOneWidget);
  });

  testWidgets('picker disables after 4 selections', (tester) async {
    await pumpItemApp(
      tester,
      dao: dao,
      child: const ItemDetailScreen(itemId: 1),
    );
    expect(chartData(tester).lineBarsData, hasLength(1));

    await tester.tap(find.byKey(const Key('item-compare')));
    await tester.pumpAndSettle();

    // The anchor is never offered.
    expect(find.byKey(const Key('compare-option-1')), findsNothing);
    for (final id in [2, 3, 4, 5]) {
      await tester.tap(find.byKey(Key('compare-option-$id')));
      await tester.pump();
    }
    final fifth = tester.widget<CheckboxListTile>(
      find.byKey(const Key('compare-option-6')),
    );
    expect(fifth.onChanged, isNull);
    expect(fifth.value, isFalse);

    await tester.tap(find.byKey(const Key('compare-save')));
    await tester.pumpAndSettle();

    expect(dao.setCalls.single.$1, 1);
    expect(dao.setCalls.single.$2, [2, 3, 4, 5]);
    expect(chartData(tester).lineBarsData, hasLength(5));
  });

  testWidgets('removing a compared chip saves the smaller set', (tester) async {
    dao.comparisons[1] = [2, 3];
    await pumpItemApp(
      tester,
      dao: dao,
      child: const ItemDetailScreen(itemId: 1),
    );
    await tester.tap(find.byKey(const Key('compare-chip-remove-2')));
    await tester.pumpAndSettle();

    expect(dao.setCalls.single.$1, 1);
    expect(dao.setCalls.single.$2, [3]);
    expect(chartData(tester).lineBarsData, hasLength(2));
  });

  testWidgets('tapping a purchase row opens its transaction', (tester) async {
    final opened = <int>[];
    await pumpItemApp(
      tester,
      dao: dao,
      child: const ItemDetailScreen(itemId: 1),
      overrides: [
        itemTransactionOpenerProvider.overrideWithValue(
          (context, id) async => opened.add(id),
        ),
      ],
    );

    // Newest purchase first: 2 × Rp 41.000 at Indomaret.
    final row = find.byKey(const Key('purchase-row-0'));
    await tester.ensureVisible(row);
    expect(
      find.descendant(of: row, matching: find.text('2 × Rp 41.000')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row, matching: find.text('Indomaret')),
      findsOneWidget,
    );
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(opened, [12]);
  });

  testWidgets('the default opener routes to the transaction in edit mode', (
    tester,
  ) async {
    await pumpItemApp(tester, dao: dao, child: const SizedBox());
    final route = transactionEntryRoute(42) as MaterialPageRoute;
    final screen =
        route.builder(tester.element(find.byType(SizedBox)))
            as TransactionEntryScreen;
    expect(screen.transactionId, 42);
  });

  group('narrow phone, every theme and language', () {
    for (final theme in AppThemeMode.values) {
      for (final lang in ['en', 'id']) {
        testWidgets('items, detail and picker render in ${theme.name} $lang', (
          tester,
        ) async {
          tester.view.physicalSize = const Size(360, 690);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          tester.platformDispatcher.platformBrightnessTestValue =
              Brightness.light;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          dao.comparisons[1] = [2, 3, 4, 5];
          final trans = lang == 'id'
              ? AppTranslationsId()
              : AppTranslationsEn();

          await pumpItemApp(
            tester,
            dao: dao,
            trans: trans,
            locale: lang,
            theme: theme,
            child: const ItemsScreen(),
          );
          expect(tester.takeException(), isNull);

          await tester.tap(find.byKey(const Key('item-row-1')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(chartData(tester).lineBarsData, hasLength(5));

          await tester.scrollUntilVisible(
            find.byKey(const Key('item-compare')),
            200,
            scrollable: find
                .descendant(
                  of: find.byType(ItemDetailScreen),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await tester.tap(find.byKey(const Key('item-compare')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text(trans.comparePickerTitle), findsOneWidget);
        });
      }
    }
  });

  group('TransactionItemsSection', () {
    late ItemDao realDao;
    late int profileId;
    late int txId;

    Future<void> seed(WidgetTester tester) async {
      await tester.runAsync(() async {
        realDao = ItemDao(db);
        profileId = await db
            .into(db.profiles)
            .insert(
              ProfilesCompanion.insert(
                name: 'Me',
                createdAt: DateTime(2026, 1, 1),
              ),
            );
        final acc = await db
            .into(db.accounts)
            .insert(
              AccountsCompanion.insert(
                profileId: profileId,
                name: 'Dompet',
                type: AccountType.cash,
                currency: Currency.idr,
                initialBalance: const Value(0),
                createdAt: DateTime(2026, 1, 1),
                updatedAt: DateTime(2026, 1, 1),
              ),
            );
        txId = await realDao.saveScannedReceipt(
          profileId: profileId,
          accountId: acc,
          receiptPhotoPath: 'receipts/gone.jpg',
          draft: ReceiptDraft(
            storeName: 'Superindo',
            date: DateTime(2026, 12, 15),
            currency: Currency.idr,
            total: 28900,
            title: 'Belanja',
            items: const [
              DraftItem(
                rawText: 'TLR AYM NGR 10S',
                name: 'Telur Ayam',
                quantity: 1,
                unitPrice: 28900,
                lineTotal: 28900,
              ),
            ],
          ),
        );
      });
    }

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pumpAndSettle();
      }
    }

    Future<void> pumpSection(
      WidgetTester tester, {
      String? photo,
      AppThemeMode theme = AppThemeMode.defaultTheme,
      String lang = 'en',
    }) async {
      await pumpItemApp(
        tester,
        dao: realDao,
        profileId: profileId,
        settle: false,
        theme: theme,
        locale: lang,
        trans: lang == 'id' ? AppTranslationsId() : AppTranslationsEn(),
        overrides: [
          receiptPhotoStoreProvider.overrideWithValue(_MissingPhotoStore()),
        ],
        child: Scaffold(
          body: SingleChildScrollView(
            child: TransactionItemsSection(
              transactionId: txId,
              currency: Currency.idr,
              photoPath: photo,
            ),
          ),
        ),
      );
      await settle(tester);
    }

    testWidgets('edit line save with invalid input shows inline errors', (tester) async {
      await seed(tester);
      await pumpSection(tester);
      final trans = AppTranslationsEn();

      final line = (await tester.runAsync(
        () => realDao.itemsForTransaction(txId),
      ))!.single;
      await tester.tap(find.byKey(Key('tx-item-edit-${line.id}')));
      await settle(tester);
      await tester.enterText(find.byKey(const Key('item-edit-name')), ' ');
      await tester.enterText(find.byKey(const Key('item-edit-qty')), '-1');
      await tester.enterText(find.byKey(const Key('item-edit-price')), '');
      await tester.tap(find.byKey(const Key('item-edit-save')));
      await settle(tester);

      expect(find.text(trans.itemNameRequired), findsOneWidget);
      expect(find.text(trans.itemQtyInvalid), findsOneWidget);
      expect(find.text(trans.itemPriceInvalid), findsOneWidget);
      expect(find.byKey(const Key('item-edit-save')), findsOneWidget);
      final unchanged = (await tester.runAsync(
        () => realDao.itemsForTransaction(txId),
      ))!.single;
      expect(unchanged.quantity, 1);
    });

    testWidgets('edit line rename updates history', (tester) async {
      await seed(tester);
      await pumpSection(tester);

      expect(find.text('Items (1)'), findsOneWidget);
      expect(find.text('Telur Ayam'), findsOneWidget);

      final line = (await tester.runAsync(
        () => realDao.itemsForTransaction(txId),
      ))!.single;
      await tester.tap(find.byKey(Key('tx-item-edit-${line.id}')));
      await settle(tester);
      await tester.enterText(
        find.byKey(const Key('item-edit-name')),
        'Telur Ayam Negeri 10 Butir',
      );
      await tester.enterText(find.byKey(const Key('item-edit-qty')), '0.535');
      await tester.tap(find.byKey(const Key('item-edit-save')));
      await settle(tester);

      expect(find.text('Telur Ayam Negeri 10 Butir'), findsOneWidget);
      final (names, history, updated) = (await tester.runAsync(() async {
        final names = await db.select(db.itemNames).get();
        final renamed = names.firstWhere(
          (n) => n.name == 'Telur Ayam Negeri 10 Butir',
        );
        return (
          names,
          await realDao.priceHistory(profileId, renamed.id),
          (await realDao.itemsForTransaction(txId)).single,
        );
      }))!;
      expect(names, hasLength(2));
      expect(history.single.unitPrice, 28900);
      expect(history.single.transactionId, txId);
      expect(updated.quantity, 0.535);
      final old = names.firstWhere((n) => n.name == 'Telur Ayam');
      expect(
        await tester.runAsync(() => realDao.priceHistory(profileId, old.id)),
        isEmpty,
      );
    });

    testWidgets('delete line removes it from history', (tester) async {
      await seed(tester);
      await pumpSection(tester);
      final line = (await tester.runAsync(
        () => realDao.itemsForTransaction(txId),
      ))!.single;

      await tester.tap(find.byKey(Key('tx-item-edit-${line.id}')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('item-line-delete')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('item-line-delete-confirm')));
      await settle(tester);

      expect(
        await tester.runAsync(() => realDao.itemsForTransaction(txId)),
        isEmpty,
      );
      expect(find.text('Telur Ayam'), findsNothing);
    });

    for (final theme in AppThemeMode.values) {
      testWidgets(
        'section and edit sheet render in ${theme.name} (ID, narrow)',
        (tester) async {
          tester.view.physicalSize = const Size(360, 690);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await seed(tester);
          await pumpSection(
            tester,
            photo: 'receipts/gone.jpg',
            theme: theme,
            lang: 'id',
          );
          expect(find.text('Barang (1)'), findsOneWidget);
          expect(find.text('Foto tidak ada di perangkat ini'), findsOneWidget);
          final line = (await tester.runAsync(
            () => realDao.itemsForTransaction(txId),
          ))!.single;
          await tester.tap(find.byKey(Key('tx-item-edit-${line.id}')));
          await settle(tester);
          expect(tester.takeException(), isNull);
          expect(find.byKey(const Key('item-edit-save')), findsOneWidget);
        },
      );
    }

    testWidgets('missing photo shows a note instead of the thumbnail', (
      tester,
    ) async {
      await seed(tester);
      await pumpSection(tester, photo: 'receipts/gone.jpg');
      expect(find.text('Photo not on this device'), findsOneWidget);
      expect(find.byKey(const Key('receipt-photo-thumb')), findsNothing);
    });
  });
}
