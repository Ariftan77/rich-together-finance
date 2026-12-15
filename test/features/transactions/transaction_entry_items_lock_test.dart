import 'package:drift/native.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:rich_together/core/database/daos/account_dao.dart';
import 'package:rich_together/core/database/daos/transaction_dao.dart';
import 'package:rich_together/core/database/database.dart';
import 'package:rich_together/core/localization/translations_en.dart';
import 'package:rich_together/core/models/enums.dart';
import 'package:rich_together/core/providers/database_providers.dart';
import 'package:rich_together/core/providers/locale_provider.dart';
import 'package:rich_together/core/providers/profile_provider.dart';
import 'package:rich_together/features/accounts/presentation/providers/balance_provider.dart';
import 'package:rich_together/features/receipt_items/presentation/providers/item_providers.dart';
import 'package:rich_together/features/transactions/presentation/screens/transaction_entry_screen.dart';
import 'package:rich_together/shared/theme/app_theme_mode.dart';
import 'package:rich_together/shared/theme/theme_provider_widget.dart';
import 'package:rich_together/shared/widgets/glass_segmented_control.dart';
import 'package:shared_preferences/shared_preferences.dart';

Account _account(int id, String name, Currency currency) => Account(
  id: id,
  profileId: 1,
  name: name,
  type: AccountType.cash,
  currency: currency,
  initialBalance: 0,
  isActive: true,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
  isSynced: false,
);

final _accounts = [
  _account(1, 'Cash IDR', Currency.idr),
  _account(2, 'Bank IDR', Currency.idr),
  _account(3, 'Wallet USD', Currency.usd),
];

final _tx = Transaction(
  id: 5,
  profileId: 1,
  accountId: 1,
  type: TransactionType.expense,
  amount: 28900,
  date: DateTime(2026, 12, 15, 10),
  title: 'Belanja',
  storeName: 'Superindo',
  createdAt: DateTime(2026, 12, 15),
  isSynced: false,
);

final _line = TransactionItemLine(
  line: TransactionItem(
    id: 1,
    profileId: 1,
    transactionId: 5,
    itemNameId: 7,
    rawText: 'TLR AYM NGR 10S',
    quantity: 1,
    unitPrice: 28900,
    lineTotal: 28900,
    sortOrder: 0,
    createdAt: DateTime(2026, 12, 15),
    isSynced: false,
  ),
  name: 'Telur',
);

class _FakeTransactionDao extends TransactionDao {
  _FakeTransactionDao(super.db);

  @override
  Future<Transaction?> getTransactionById(int id) async => _tx;

  @override
  Future<List<String>> getMostFrequentTitlesByType(
    TransactionType type,
    int limit, {
    int? profileId,
  }) async => const [];
}

class _FakeAccountDao extends AccountDao {
  _FakeAccountDao(super.db);

  @override
  Future<Account?> getAccountById(int id) async =>
      _accounts.where((a) => a.id == id).firstOrNull;
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting();
    setupFirebaseCoreMocks();
    await Firebase.initializeApp();
  });

  late AppDatabase db;
  final trans = AppTranslationsEn();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });
  tearDown(() => db.close());

  Future<void> pumpEdit(
    WidgetTester tester, {
    required List<TransactionItemLine> items,
  }) async {
    tester.view.physicalSize = const Size(1000, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          translationsProvider.overrideWithValue(trans),
          localeProvider.overrideWithValue(const Locale('en')),
          activeProfileIdProvider.overrideWithValue(1),
          cardShadowProvider.overrideWithValue(false),
          showDecimalProvider.overrideWithValue(false),
          defaultCurrencyProvider.overrideWithValue(Currency.idr),
          transactionDaoProvider.overrideWithValue(_FakeTransactionDao(db)),
          accountDaoProvider.overrideWithValue(_FakeAccountDao(db)),
          accountsStreamProvider.overrideWith((ref) => Stream.value(_accounts)),
          categoriesStreamProvider.overrideWith(
            (ref) => Stream.value(const <Category>[]),
          ),
          accountBalanceStreamProvider.overrideWith(
            (ref) => Stream.value(const <int, double>{}),
          ),
          transactionItemsProvider.overrideWith((ref, id) async => items),
        ],
        child: MaterialApp(
          builder: (context, nav) => AppThemeProvider(
            themeMode: AppThemeMode.defaultTheme,
            child: nav!,
          ),
          home: const TransactionEntryScreen(transactionId: 5),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  TransactionType selectedType(WidgetTester tester) => tester
      .widget<GlassSegmentedControl<TransactionType>>(
        find.byType(GlassSegmentedControl<TransactionType>),
      )
      .value;

  Future<void> openWalletPicker(WidgetTester tester) async {
    await tester.tap(find.text('Cash IDR'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Given a scanned transaction with items When opening the wallet picker Then only same-currency wallets are offered',
    (tester) async {
      await pumpEdit(tester, items: [_line]);

      await openWalletPicker(tester);

      expect(find.text('Bank IDR'), findsOneWidget);
      expect(find.text('Wallet USD'), findsNothing);
      expect(find.text(trans.itemsWalletCurrencyLocked('IDR')), findsOneWidget);
    },
  );

  testWidgets(
    'Given a scanned transaction with items When switching to income Then it stays an expense with an explanation',
    (tester) async {
      await pumpEdit(tester, items: [_line]);

      await tester.tap(find.text(trans.entryTypeIncome));
      await tester.pumpAndSettle();

      expect(selectedType(tester), TransactionType.expense);
      expect(find.text(trans.itemsTypeLocked), findsOneWidget);
    },
  );

  testWidgets(
    'Given a transaction without items When editing Then wallets and type are not restricted',
    (tester) async {
      await pumpEdit(tester, items: const []);

      await openWalletPicker(tester);
      expect(find.text('Wallet USD'), findsOneWidget);
      expect(find.text(trans.itemsWalletCurrencyLocked('IDR')), findsNothing);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      await tester.tap(find.text(trans.entryTypeIncome));
      await tester.pumpAndSettle();
      expect(selectedType(tester), TransactionType.income);
    },
  );
}
