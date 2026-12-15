import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rich_together/core/database/database.dart';
import 'package:rich_together/core/database/daos/debt_dao.dart';
import 'package:rich_together/core/database/daos/transaction_dao.dart';
import 'package:rich_together/core/models/enums.dart';

void main() {
  late AppDatabase db;
  late DebtDao debtDao;
  late TransactionDao txDao;
  late int profileId;
  late int accountId;
  late int categoryId;
  late int debtId;

  final date = DateTime(2026, 12, 15, 9, 0);

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    debtDao = DebtDao(db);
    txDao = TransactionDao(db);

    profileId = await db
        .into(db.profiles)
        .insert(
          ProfilesCompanion.insert(
            name: 'Test',
            createdAt: DateTime(2026, 1, 1),
          ),
        );
    accountId = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            profileId: profileId,
            name: 'Wallet',
            type: AccountType.cash,
            currency: Currency.idr,
            initialBalance: const Value(0),
            createdAt: DateTime(2026, 1, 1),
            updatedAt: DateTime(2026, 1, 1),
          ),
        );
    categoryId = await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            profileId: Value(profileId),
            name: 'Food Test',
            type: CategoryType.expense,
            icon: 'restaurant',
          ),
        );

    // GIVEN an "I owe" debt with its debtIn creation row on the account
    debtId = await debtDao.createDebt(
      DebtsCompanion(
        profileId: Value(profileId),
        type: const Value(DebtType.payable),
        personName: const Value('Andi'),
        amount: const Value(50000),
        creationAccountId: Value(accountId),
        currency: const Value(Currency.idr),
        createdAt: Value(date),
        updatedAt: Value(date),
      ),
    );
    await txDao.insertTransaction(
      TransactionsCompanion(
        profileId: Value(profileId),
        accountId: Value(accountId),
        type: const Value(TransactionType.debtIn),
        amount: const Value(50000),
        title: const Value('Debt: Andi'),
        date: Value(date),
        createdAt: Value(date),
        debtId: Value(debtId),
      ),
    );
  });

  tearDown(() async => db.close());

  Future<void> save({required String? title, double amount = 50000}) =>
      txDao.saveDebtPurchaseExpense(
        debtId: debtId,
        profileId: profileId,
        accountId: accountId,
        amount: amount,
        date: date,
        title: title,
        categoryId: categoryId,
      );

  Future<List<Transaction>> expenseRows() async =>
      (await txDao.getTransactionsByDebt(
        debtId,
      )).where((t) => t.type == TransactionType.expense).toList();

  test('creates expense linked to debt', () async {
    await save(title: 'Nasi Padang');

    final tx = await txDao.getDebtPurchaseExpense(debtId);
    expect(tx, isNotNull);
    expect(tx!.type, TransactionType.expense);
    expect(tx.amount, 50000);
    expect(tx.title, 'Nasi Padang');
    expect(tx.categoryId, categoryId);
    expect(tx.accountId, accountId);
    expect(tx.profileId, profileId);
    expect(tx.date, date);
  });

  test('whitespace title creates nothing', () async {
    await save(title: '   ');

    expect(await txDao.getDebtPurchaseExpense(debtId), isNull);
  });

  test('updates expense amount when debt amount changes', () async {
    await save(title: 'Nasi Padang');
    await save(title: 'Nasi Padang', amount: 75000);

    final rows = await expenseRows();
    expect(rows, hasLength(1));
    expect(rows.single.amount, 75000);
  });

  test('deletes expense when title is null', () async {
    await save(title: 'Nasi Padang');
    await save(title: null);

    expect(await txDao.getDebtPurchaseExpense(debtId), isNull);
    final creation = await txDao.getDebtCreationTransaction(debtId);
    expect(creation, isNotNull);
    expect(creation!.amount, 50000);
  });

  test('expense row is ignored by getDebtCreationTransaction', () async {
    await save(title: 'Nasi Padang');

    final creation = await txDao.getDebtCreationTransaction(debtId);
    expect(creation!.type, TransactionType.debtIn);
  });

  test('deleteTransactionsByDebt removes purchase expense', () async {
    await save(title: 'Nasi Padang');

    await txDao.deleteTransactionsByDebt(debtId);

    expect(await txDao.getTransactionsByDebt(debtId), isEmpty);
  });

  test('account balance nets to zero', () async {
    await save(title: 'Nasi Padang');

    expect(await txDao.calculateAccountBalance(accountId), 0);
  });
}
