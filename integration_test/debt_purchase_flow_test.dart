import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:integration_test/integration_test.dart';
import 'package:rich_together/firebase_options.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:rich_together/core/database/daos/debt_dao.dart';
import 'package:rich_together/core/database/daos/transaction_dao.dart';
import 'package:rich_together/core/database/database.dart';
import 'package:rich_together/core/localization/app_translations.dart';
import 'package:rich_together/core/localization/translations_en.dart';
import 'package:rich_together/core/localization/translations_id.dart';
import 'package:rich_together/core/models/enums.dart';
import 'package:rich_together/core/providers/database_providers.dart';
import 'package:rich_together/core/providers/locale_provider.dart';
import 'package:rich_together/features/debts/presentation/screens/debt_entry_screen.dart';
import 'package:rich_together/features/debts/presentation/widgets/debt_purchase_section.dart';
import 'package:rich_together/features/transactions/presentation/screens/transaction_entry_screen.dart';
import 'package:rich_together/shared/theme/app_theme_mode.dart';
import 'package:rich_together/shared/theme/theme_provider_widget.dart';

/// Drives the real debt entry screen on a device/simulator against a seeded
/// database (an "existing user", not a fresh install) and checks the rows
/// written for every edge case of the "What did you buy?" purchase expense.
/// The binding enables semantics when the test runs as an app (launched via
/// `flutter run`), which then fails the end-of-test handle check; these flows
/// don't assert on semantics, so run them with it off.
void qaTest(String description, WidgetTesterCallback body) =>
    testWidgets(description, body, semanticsEnabled: false);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // main.dart does this at startup; screens format dates with intl.
  setUpAll(() async {
    await initializeDateFormatting();
    // Screens log analytics in initState, as in the real app. Start Firebase
    // the way main.dart does, but never send events from QA runs.
    await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform);
    await FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(false);
  });

  late AppDatabase db;
  late TransactionDao txDao;
  late DebtDao debtDao;
  late int profileId;
  late int walletId;
  late int foodId;
  const walletStart = 1000000.0;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    txDao = TransactionDao(db);
    debtDao = DebtDao(db);
    // Use the default profile the database creates on first open, as a real
    // install would (a second active profile would break the active lookup).
    profileId = (await (db.select(db.profiles)
              ..where((p) => p.isActive.equals(true)))
            .getSingle())
        .id;
    walletId = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            profileId: profileId,
            name: 'Wallet QA',
            type: AccountType.cash,
            currency: Currency.idr,
            initialBalance: const Value(walletStart),
          isActive: const Value(true),
            createdAt: DateTime(2026, 1, 1),
            updatedAt: DateTime(2026, 1, 1),
          ),
        );
    foodId = await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            profileId: Value(profileId),
            name: 'Food QA',
            type: CategoryType.expense,
            icon: '🍜',
          ),
        );
    // History so the title → category auto-pick has something to learn from.
    for (var i = 0; i < 3; i++) {
      await txDao.insertTransaction(
        TransactionsCompanion(
          profileId: Value(profileId),
          accountId: Value(walletId),
          categoryId: Value(foodId),
          type: const Value(TransactionType.expense),
          amount: const Value(0),
          title: const Value('Nasi Padang'),
          date: Value(DateTime(2026, 11, 1 + i)),
          createdAt: Value(DateTime(2026, 11, 1 + i)),
        ),
      );
    }
  });

  tearDown(() async => db.close());

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  Future<void> settle(WidgetTester tester, [int frames = 12]) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> open(
    WidgetTester tester,
    Widget screen, {
    AppTranslations? trans,
    AppThemeMode theme = AppThemeMode.defaultTheme,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          translationsProvider.overrideWithValue(trans ?? AppTranslationsEn()),
        ],
        child: MaterialApp(
          builder: (context, child) =>
              AppThemeProvider(themeMode: theme, child: child!),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => Navigator.of(
                    context,
                  ).push(MaterialPageRoute(builder: (_) => screen)),
                  child: const Text('open-screen'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await settle(tester);
    await tester.tap(find.text('open-screen'));
    await settle(tester);
  }

  AppTranslations en() => AppTranslationsEn();

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await settle(tester, 4);
    await tester.tap(finder);
    await settle(tester);
  }

  Future<void> enterAmount(WidgetTester tester, List<String> keys) async {
    await tapVisible(tester, find.byIcon(Icons.monetization_on));
    await tester.tap(find.text('C').last);
    await settle(tester, 2);
    for (final k in keys) {
      await tester.tap(find.text(k).last);
      await settle(tester, 2);
    }
    await tester.tap(find.text('OK').last);
    await settle(tester);
  }

  Future<void> pickAccount(WidgetTester tester, String name) async {
    await tapVisible(tester, find.text(en().entrySelectAccount));
    await tester.tap(find.text(name).last);
    await settle(tester);
  }

  Future<void> enterPerson(WidgetTester tester, String name) async {
    await tester.enterText(
      find.widgetWithText(TextField, en().debtPersonNameHint),
      name,
    );
    await settle(tester, 3);
  }

  Future<void> expandPurchase(WidgetTester tester) =>
      tapVisible(tester, find.text(en().debtPurchaseSection));

  Future<void> enterPurchaseTitle(WidgetTester tester, String title) async {
    final field = find.widgetWithText(TextField, en().debtPurchaseTitleHint);
    await tester.ensureVisible(field);
    await tester.enterText(field, title);
    // "Done" unfocuses the field, which triggers the category auto-pick.
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
  }

  Future<void> save(WidgetTester tester) =>
      tapVisible(tester, find.text(en().save));

  Future<Debt> onlyDebt() async =>
      (await debtDao.getAllDebts(profileId)).single;

  Future<List<Transaction>> linked(int debtId) =>
      txDao.getTransactionsByDebt(debtId);

  Future<Transaction?> expenseOf(int debtId) =>
      txDao.getDebtPurchaseExpense(debtId);

  Future<double> walletBalance() => txDao.calculateAccountBalance(walletId);

  /// Creates "I owe Andi 50.000" on Wallet with purchase "Nasi Padang".
  Future<Debt> createDebtWithPurchase(WidgetTester tester) async {
    await open(tester, const DebtEntryScreen(initialType: DebtType.payable));
    await enterPerson(tester, 'Andi');
    await enterAmount(tester, ['5', '0', '000']);
    await pickAccount(tester, 'Wallet QA');
    await expandPurchase(tester);
    await enterPurchaseTitle(tester, 'Nasi Padang');
    await save(tester);
    return onlyDebt();
  }

  Future<void> screenshot(WidgetTester tester, String name) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find
          .ancestor(
            of: find.byType(DebtEntryScreen),
            matching: find.byType(RepaintBoundary),
          )
          .first,
    );
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory('${Directory.systemTemp.path}/debt_ui');
    await dir.create(recursive: true);
    await File(
      '${dir.path}/$name.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
    // ignore: avoid_print
    print('SCREENSHOT ${dir.path}/$name.png');
  }

  // The host platform turns on accessibility once the first frame is up, which
  // trips flutter_test's end-of-test SemanticsHandle check exactly once. Let a
  // no-assertion test absorb it so real cases report cleanly.
  testWidgets('0. warm-up (absorbs platform semantics handle)', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(seconds: 2));
  });

  // ---------------------------------------------------------------------------
  // Create flow
  // ---------------------------------------------------------------------------

  qaTest('1. I owe + account + title: auto-picks category, writes '
      'debtIn + expense, balance unchanged', (tester) async {
    final debt = await createDebtWithPurchase(tester);

    final rows = await linked(debt.id);
    expect(
      rows.map((r) => r.type),
      unorderedEquals([TransactionType.debtIn, TransactionType.expense]),
    );
    final expense = (await expenseOf(debt.id))!;
    expect(expense.amount, 50000);
    expect(expense.title, 'Nasi Padang');
    expect(expense.categoryId, foodId, reason: 'auto-picked from title');
    expect(expense.accountId, walletId);
    expect(await walletBalance(), walletStart);
  });

  qaTest('2. section hidden until an account is picked', (tester) async {
    await open(tester, const DebtEntryScreen(initialType: DebtType.payable));
    expect(find.byType(DebtPurchaseSection), findsNothing);

    await pickAccount(tester, 'Wallet QA');
    expect(find.byType(DebtPurchaseSection), findsOneWidget);
  });

  qaTest('3. section hidden for "Owed to me"', (tester) async {
    await open(tester, const DebtEntryScreen(initialType: DebtType.receivable));
    await pickAccount(tester, 'Wallet QA');
    expect(find.byType(DebtPurchaseSection), findsNothing);
  });

  qaTest('4. section left collapsed/empty: only debtIn is written', (
    tester,
  ) async {
    await open(tester, const DebtEntryScreen(initialType: DebtType.payable));
    await enterPerson(tester, 'Budi');
    await enterAmount(tester, ['2', '0', '000']);
    await pickAccount(tester, 'Wallet QA');
    await save(tester);

    final debt = await onlyDebt();
    expect((await linked(debt.id)).map((r) => r.type), [
      TransactionType.debtIn,
    ]);
    expect(await walletBalance(), walletStart + 20000);
  });

  qaTest('5. whitespace-only title creates no expense', (tester) async {
    await open(tester, const DebtEntryScreen(initialType: DebtType.payable));
    await enterPerson(tester, 'Citra');
    await enterAmount(tester, ['1', '0', '000']);
    await pickAccount(tester, 'Wallet QA');
    await expandPurchase(tester);
    await enterPurchaseTitle(tester, '    ');
    await save(tester);

    expect(await expenseOf((await onlyDebt()).id), isNull);
  });

  qaTest('6. title typed, then switched to "Owed to me" before save: '
      'no expense', (tester) async {
    await open(tester, const DebtEntryScreen(initialType: DebtType.payable));
    await enterPerson(tester, 'Dewi');
    await enterAmount(tester, ['3', '0', '000']);
    await pickAccount(tester, 'Wallet QA');
    await expandPurchase(tester);
    await enterPurchaseTitle(tester, 'Nasi Padang');
    await tapVisible(tester, find.text(en().debtReceivable));
    expect(find.byType(DebtPurchaseSection), findsNothing);
    await save(tester);

    final debt = await onlyDebt();
    expect(debt.type, DebtType.receivable);
    expect(await expenseOf(debt.id), isNull);
  });

  qaTest('7. frequent-title chip fills title and category', (
    tester,
  ) async {
    await open(tester, const DebtEntryScreen(initialType: DebtType.payable));
    await enterPerson(tester, 'Eka');
    await enterAmount(tester, ['1', '5', '000']);
    await pickAccount(tester, 'Wallet QA');
    await expandPurchase(tester);
    await tapVisible(tester, find.byKey(const ValueKey('purchase-title-chip-Nasi Padang')));
    expect(find.text('Food QA'), findsOneWidget);
    await save(tester);

    final expense = (await expenseOf((await onlyDebt()).id))!;
    expect(expense.title, 'Nasi Padang');
    expect(expense.categoryId, foodId);
  });

  qaTest('7b. new title with no category: save is blocked with a '
      'message, nothing written', (tester) async {
    await open(tester, const DebtEntryScreen(initialType: DebtType.payable));
    await enterPerson(tester, 'Gita');
    await enterAmount(tester, ['4', '0', '000']);
    await pickAccount(tester, 'Wallet QA');
    await expandPurchase(tester);
    await enterPurchaseTitle(tester, 'Concert tickets');
    await save(tester);

    expect(find.text(en().debtPurchaseCategoryRequired), findsOneWidget);
    expect(find.byType(DebtEntryScreen), findsOneWidget, reason: 'stays open');
    expect(await debtDao.getAllDebts(profileId), isEmpty);
  });

  // ---------------------------------------------------------------------------
  // Edit flow
  // ---------------------------------------------------------------------------

  qaTest('8. edit: section prefilled + expanded; amount change updates '
      'expense', (tester) async {
    final debt = await createDebtWithPurchase(tester);

    await open(tester, DebtEntryScreen(debt: debt));
    expect(
      find.text(en().debtPurchaseHelper),
      findsOneWidget,
      reason: 'expanded because an expense exists',
    );
    expect(find.text('Nasi Padang'), findsWidgets);
    expect(find.text('Food QA'), findsOneWidget);

    await enterAmount(tester, ['7', '5', '000']);
    await save(tester);

    final rows = await linked(debt.id);
    expect(rows, hasLength(2));
    expect(rows.every((r) => r.amount == 75000), isTrue);
    expect(await walletBalance(), walletStart);
  });

  qaTest('9. edit: clearing the title deletes the expense', (
    tester,
  ) async {
    final debt = await createDebtWithPurchase(tester);

    await open(tester, DebtEntryScreen(debt: debt));
    await enterPurchaseTitle(tester, '');
    await save(tester);

    expect(await expenseOf(debt.id), isNull);
    expect((await linked(debt.id)).single.type, TransactionType.debtIn);
    expect(await walletBalance(), walletStart + 50000);
  });

  qaTest('10. edit: switching to "Owed to me" deletes the expense', (
    tester,
  ) async {
    final debt = await createDebtWithPurchase(tester);

    await open(tester, DebtEntryScreen(debt: debt));
    await tapVisible(tester, find.text(en().debtReceivable));
    expect(find.byType(DebtPurchaseSection), findsNothing);
    await save(tester);

    expect(await expenseOf(debt.id), isNull);
    expect((await linked(debt.id)).single.type, TransactionType.debtOut);
  });

  qaTest('11. edit: debt created without account shows no section', (
    tester,
  ) async {
    await open(tester, const DebtEntryScreen(initialType: DebtType.payable));
    await enterPerson(tester, 'Fajar');
    await enterAmount(tester, ['1', '0', '000']);
    await save(tester);
    final debt = await onlyDebt();
    expect(await linked(debt.id), isEmpty);

    await open(tester, DebtEntryScreen(debt: debt));
    expect(find.byType(DebtPurchaseSection), findsNothing);
  });

  // ---------------------------------------------------------------------------
  // Delete flows
  // ---------------------------------------------------------------------------

  qaTest('12. deleting the debt removes debtIn and expense', (
    tester,
  ) async {
    final debt = await createDebtWithPurchase(tester);

    await open(tester, DebtEntryScreen(debt: debt));
    await tapVisible(tester, find.text('Delete Debt'));
    await tester.tap(find.text(en().delete).last);
    await settle(tester);

    expect(await debtDao.getDebtById(debt.id), isNull);
    expect(await linked(debt.id), isEmpty);
    expect(await walletBalance(), walletStart);
  });

  qaTest('13. deleting only the expense from the transaction screen '
      'keeps the debt and its paid amount', (tester) async {
    final debt = await createDebtWithPurchase(tester);
    final expense = (await expenseOf(debt.id))!;

    await open(tester, TransactionEntryScreen(transactionId: expense.id));
    await tester.tap(find.byIcon(Icons.delete_outline));
    await settle(tester);
    await tester.tap(find.text('Delete').last);
    await settle(tester);

    final after = (await debtDao.getDebtById(debt.id))!;
    expect(after.paidAmount, 0);
    expect(after.amount, 50000);
    expect((await linked(debt.id)).single.type, TransactionType.debtIn);
    expect(await walletBalance(), walletStart + 50000);
  });

  // ---------------------------------------------------------------------------
  // Themes × languages: renders without overflow; screenshots for review
  // ---------------------------------------------------------------------------

  for (final theme in AppThemeMode.values) {
    for (final lang in ['en', 'id']) {
      qaTest('14. renders in ${theme.name} / $lang', (tester) async {
        final AppTranslations t = lang == 'id'
            ? AppTranslationsId()
            : AppTranslationsEn();
        await open(
          tester,
          const DebtEntryScreen(initialType: DebtType.payable),
          trans: t,
          theme: theme,
        );
        await tapVisible(tester, find.text(t.entrySelectAccount));
        await tester.tap(find.text('Wallet QA').last);
        await settle(tester);
        await tapVisible(tester, find.text(t.debtPurchaseSection));
        await tester.enterText(
          find.widgetWithText(TextField, t.debtPurchaseTitleHint),
          'Nasi Padang',
        );
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await settle(tester);
        await tester.ensureVisible(find.text(t.debtPurchaseHelper));
        await settle(tester, 4);

        expect(tester.takeException(), isNull);
        expect(find.text('Food QA'), findsOneWidget);
        await screenshot(tester, 'purchase_${theme.name}_$lang');
      });
    }
  }
}
