import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:rich_together/core/database/database.dart';
import 'package:rich_together/core/localization/app_translations.dart';
import 'package:rich_together/core/localization/translations_en.dart';
import 'package:rich_together/core/localization/translations_id.dart';
import 'package:rich_together/core/models/enums.dart';
import 'package:rich_together/core/models/receipt_draft.dart';
import 'package:rich_together/core/providers/database_providers.dart';
import 'package:rich_together/core/providers/locale_provider.dart';
import 'package:rich_together/core/providers/profile_provider.dart';
import 'package:rich_together/features/accounts/presentation/providers/balance_provider.dart';
import 'package:rich_together/features/receipt_items/presentation/providers/receipt_review_controller.dart';
import 'package:rich_together/features/receipt_items/presentation/screens/receipt_review_screen.dart';
import 'package:rich_together/shared/theme/app_theme_mode.dart';
import 'package:rich_together/shared/theme/theme_provider_widget.dart';

Account _account(int id, String name, Currency c) => Account(
  id: id,
  profileId: 1,
  name: name,
  type: AccountType.cash,
  currency: c,
  initialBalance: 0,
  isActive: true,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
  isSynced: false,
);

final _idrWallets = [
  _account(1, 'Dompet Tunai', Currency.idr),
  _account(2, 'BCA Tabungan', Currency.idr),
];

ReceiptDraft _draft({
  Currency currency = Currency.idr,
  double total = 66900,
  String? newCategory,
}) => ReceiptDraft(
  storeName: 'Superindo',
  date: DateTime(2026, 12, 15),
  currency: currency,
  total: total,
  title: 'Belanja Superindo',
  newCategoryName: newCategory,
  items: const [
    DraftItem(
      rawText: 'TLR AYM NGR 10S',
      name: 'Telur Ayam Negeri 10S',
      nameIsExisting: true,
      quantity: 1,
      unitPrice: 28900,
      lineTotal: 28900,
    ),
    DraftItem(
      rawText: 'SSU UHT IDML 1L',
      name: 'Susu UHT Indomilk Full Cream Plain 1 Liter',
      quantity: 2,
      unit: 'L',
      unitPrice: 19000,
      lineTotal: 38000,
    ),
  ],
);

void main() {
  setUpAll(() => initializeDateFormatting());

  Future<void> pump(
    WidgetTester tester, {
    required ReceiptDraft draft,
    List<Account>? accounts,
    AppTranslations? trans,
    String locale = 'en',
    AppThemeMode theme = AppThemeMode.defaultTheme,
  }) async {
    final t = trans ?? AppTranslationsEn();
    final wallets =
        accounts ??
        [..._idrWallets, _account(3, 'DBS Singapore', Currency.sgd)];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          translationsProvider.overrideWithValue(t),
          localeProvider.overrideWithValue(Locale(locale)),
          activeProfileIdProvider.overrideWithValue(1),
          cardShadowProvider.overrideWithValue(false),
          showDecimalProvider.overrideWithValue(false),
          defaultCurrencyProvider.overrideWithValue(Currency.idr),
          accountsStreamProvider.overrideWith((ref) => Stream.value(wallets)),
          categoriesStreamProvider.overrideWith(
            (ref) => Stream.value(const <Category>[]),
          ),
          accountBalanceStreamProvider.overrideWith(
            (ref) => Stream.value(const <int, double>{}),
          ),
          receiptReviewSeedProvider.overrideWithValue(
            ReceiptReviewState(draft: draft),
          ),
        ],
        child: MaterialApp(
          home: AppThemeProvider(
            themeMode: theme,
            child: const ReceiptReviewScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  bool saveEnabled(WidgetTester tester) => !tester
      .widget<IgnorePointer>(find.byKey(const Key('receipt-save')))
      .ignoring;

  Future<void> openWalletPicker(WidgetTester tester) async {
    await tester.ensureVisible(find.byKey(const Key('receipt-wallet')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('receipt-wallet')));
    await tester.pumpAndSettle();
  }

  testWidgets('save disabled until wallet chosen', (tester) async {
    await pump(tester, draft: _draft(newCategory: 'Groceries'));
    expect(saveEnabled(tester), isFalse);

    await openWalletPicker(tester);
    await tester.tap(find.text('BCA Tabungan').last);
    await tester.pumpAndSettle();

    expect(saveEnabled(tester), isTrue);
  });

  testWidgets('save stays disabled without a category; the row is marked required', (
    tester,
  ) async {
    await pump(tester, draft: _draft());
    expect(find.byKey(const Key('receipt-category-required')), findsOneWidget);

    await openWalletPicker(tester);
    await tester.tap(find.text('BCA Tabungan').last);
    await tester.pumpAndSettle();

    expect(saveEnabled(tester), isFalse);
  });

  testWidgets('save disabled when no wallet matches receipt currency', (
    tester,
  ) async {
    final trans = AppTranslationsEn();
    await pump(
      tester,
      draft: _draft(currency: Currency.sgd),
      accounts: _idrWallets,
      trans: trans,
    );

    expect(find.text(trans.reviewNoWalletForCurrency('SGD')), findsOneWidget);
    expect(find.text(trans.reviewCreateWallet), findsOneWidget);
    expect(saveEnabled(tester), isFalse);
  });

  testWidgets('wallet list only shows matching currency', (tester) async {
    await pump(tester, draft: _draft());

    await openWalletPicker(tester);

    expect(find.text('Dompet Tunai'), findsWidgets);
    expect(find.text('BCA Tabungan'), findsWidgets);
    expect(find.text('DBS Singapore'), findsNothing);
  });

  testWidgets('mismatch banner shows when items don\'t add up', (tester) async {
    await pump(tester, draft: _draft(total: 70000));
    expect(find.byKey(const Key('receipt-mismatch')), findsOneWidget);
  });

  testWidgets('no mismatch banner when items add up', (tester) async {
    await pump(tester, draft: _draft(total: 66900));
    expect(find.byKey(const Key('receipt-mismatch')), findsNothing);
  });

  testWidgets('new category chip shows for suggested category', (tester) async {
    final trans = AppTranslationsEn();
    await pump(
      tester,
      draft: _draft(newCategory: 'Groceries'),
      trans: trans,
    );

    expect(find.text('Groceries'), findsOneWidget);
    expect(find.byKey(const Key('receipt-category-new')), findsOneWidget);
  });

  testWidgets('new chip marks only items whose name is not existing', (
    tester,
  ) async {
    await pump(tester, draft: _draft());
    // Item 1 is existing, item 2 is new.
    expect(find.byKey(const Key('receipt-item-new-0')), findsNothing);
    expect(find.byKey(const Key('receipt-item-new-1')), findsOneWidget);
  });

  testWidgets('removing an item updates the list', (tester) async {
    await pump(tester, draft: _draft());
    await tester.ensureVisible(find.byKey(const Key('receipt-item-remove-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('receipt-item-remove-0')));
    await tester.pumpAndSettle();
    expect(find.text('Telur Ayam Negeri 10S'), findsNothing);
  });

  for (final theme in AppThemeMode.values) {
    testWidgets(
      'Indonesian strings render without overflow at 360 px width ($theme)',
      (tester) async {
        tester.view.physicalSize = const Size(360 * 3, 740 * 3);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);

        final trans = AppTranslationsId();
        await pump(
          tester,
          draft: _draft(
            currency: Currency.sgd,
            total: 70000,
            newCategory: 'Belanja Bulanan Rumah Tangga',
          ),
          accounts: _idrWallets,
          trans: trans,
          locale: 'id',
          theme: theme,
        );

        expect(find.text(trans.reviewTitle), findsOneWidget);
        expect(find.byKey(const Key('receipt-mismatch')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  group('unusual date', () {
    testWidgets('a far-future date shows a warning and the picker still opens', (tester) async {
      await pump(tester, draft: _draft().copyWith(date: DateTime(2062, 12, 15)));
      expect(find.byKey(const Key('receipt-date-unusual')), findsOneWidget);

      await tester.tap(find.byKey(const Key('receipt-date')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(DatePickerDialog), findsOneWidget);
    });

    testWidgets('a date from before 2000 still opens the picker', (tester) async {
      await pump(tester, draft: _draft().copyWith(date: DateTime(1926, 12, 15)));
      await tester.tap(find.byKey(const Key('receipt-date')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(DatePickerDialog), findsOneWidget);
    });

    testWidgets('today shows no warning', (tester) async {
      await pump(tester, draft: _draft().copyWith(date: DateTime.now()));
      expect(find.byKey(const Key('receipt-date-unusual')), findsNothing);
    });
  });

  for (final trans in <AppTranslations>[AppTranslationsEn(), AppTranslationsId()]) {
    for (final theme in AppThemeMode.values) {
      testWidgets('date warning and discard dialog fit: ${trans.runtimeType} $theme', (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await pump(
          tester,
          draft: _draft().copyWith(date: DateTime(2062, 12, 15)),
          trans: trans,
          theme: theme,
        );
        expect(find.text(trans.reviewDateUnusual), findsOneWidget);
        await tester.tap(find.byIcon(Icons.arrow_back));
        await tester.pumpAndSettle();
        expect(find.text(trans.reviewDiscardTitle), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  group('edit item dialog', () {
    const weighed = DraftItem(
      rawText: 'TOMAT 0.535 KG',
      name: 'Tomat',
      nameIsExisting: true,
      quantity: 0.535,
      unit: 'kg',
      unitPrice: 19000,
      lineTotal: 10165,
    );

    ReceiptReviewState state(WidgetTester tester) => ProviderScope.containerOf(
          tester.element(find.byType(ReceiptReviewScreen)),
        ).read(receiptReviewControllerProvider);

    Future<void> openEdit(WidgetTester tester) async {
      await tester.ensureVisible(find.byKey(const Key('receipt-item-edit-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('receipt-item-edit-0')));
      await tester.pumpAndSettle();
    }

    Future<void> saveEdit(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('item-edit-save')));
      await tester.pumpAndSettle();
    }

    testWidgets('saving a weighed item unchanged keeps qty and line total', (tester) async {
      await pump(tester, draft: _draft().copyWith(total: 10165, items: const [weighed]));
      await openEdit(tester);
      await saveEdit(tester);

      final item = state(tester).draft.items.single;
      expect(item.quantity, 0.535);
      expect(item.unitPrice, 19000);
      expect(item.lineTotal, closeTo(10165, 0.001));
    });

    testWidgets('typing a comma decimal quantity is read as a decimal', (tester) async {
      await pump(tester, draft: _draft().copyWith(total: 10165, items: const [weighed]));
      await openEdit(tester);
      await tester.enterText(find.descendant(of: find.byKey(const Key('item-edit-qty')), matching: find.byType(TextField)), '1,25');
      await saveEdit(tester);

      final item = state(tester).draft.items.single;
      expect(item.quantity, 1.25);
      expect(item.lineTotal, closeTo(23750, 0.001));
    });

    testWidgets('typing an IDR price with thousands dots is read as thousands', (tester) async {
      await pump(tester, draft: _draft().copyWith(total: 10165, items: const [weighed]));
      await openEdit(tester);
      await tester.enterText(find.descendant(of: find.byKey(const Key('item-edit-price')), matching: find.byType(TextField)), '21.500');
      await saveEdit(tester);

      expect(state(tester).draft.items.single.unitPrice, 21500);
    });

    Finder field(String key) => find.descendant(
          of: find.byKey(Key(key)),
          matching: find.byType(TextField),
        );

    for (final (label, key, value, errorKey) in [
      ('empty name', 'item-edit-name', '  ', 'item-edit-name-error'),
      ('zero quantity', 'item-edit-qty', '0', 'item-edit-qty-error'),
      ('unparseable quantity', 'item-edit-qty', 'abc', 'item-edit-qty-error'),
      ('empty price', 'item-edit-price', '', 'item-edit-price-error'),
    ]) {
      testWidgets('saving with $label shows an inline error and keeps the dialog', (tester) async {
        final trans = AppTranslationsEn();
        await pump(tester, draft: _draft().copyWith(total: 10165, items: const [weighed]));
        await openEdit(tester);
        await tester.enterText(field(key), value);
        await saveEdit(tester);

        expect(find.byKey(Key(errorKey)), findsOneWidget);
        expect(find.byKey(const Key('item-edit-save')), findsOneWidget);
        final message = switch (errorKey) {
          'item-edit-name-error' => trans.itemNameRequired,
          'item-edit-qty-error' => trans.itemQtyInvalid,
          _ => trans.itemPriceInvalid,
        };
        expect(find.text(message), findsOneWidget);
        expect(state(tester).draft.items.single.name, 'Tomat');
      });
    }

    testWidgets('an SGD price with cents survives an unchanged save', (tester) async {
      const sgd = DraftItem(
        rawText: 'KOPI',
        name: 'Kopi',
        nameIsExisting: true,
        quantity: 2,
        unitPrice: 3.45,
        lineTotal: 6.9,
      );
      await pump(tester, draft: _draft(currency: Currency.sgd, total: 6.9).copyWith(items: const [sgd]));
      await openEdit(tester);
      await saveEdit(tester);

      final item = state(tester).draft.items.single;
      expect(item.unitPrice, 3.45);
      expect(item.lineTotal, closeTo(6.9, 0.0001));
    });
  });
}
