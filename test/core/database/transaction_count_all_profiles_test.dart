import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rich_together/core/database/database.dart';
import 'package:rich_together/core/database/daos/transaction_dao.dart';
import 'package:rich_together/core/models/enums.dart';

void main() {
  late AppDatabase db;
  late TransactionDao txDao;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    txDao = TransactionDao(db);
  });

  tearDown(() async => db.close());

  Future<int> createProfileWithAccount(String name) async {
    final profileId = await db.into(db.profiles).insert(
          ProfilesCompanion.insert(name: name, createdAt: DateTime(2026, 1, 1)),
        );
    final accountId = await db.into(db.accounts).insert(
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
    return accountId;
  }

  Future<void> insertTx(int accountId, {DateTime? deletedAt}) async {
    final account = await (db.select(db.accounts)
          ..where((a) => a.id.equals(accountId)))
        .getSingle();
    await db.into(db.transactions).insert(
          TransactionsCompanion(
            profileId: Value(account.profileId),
            accountId: Value(accountId),
            type: const Value(TransactionType.expense),
            amount: const Value(1000),
            date: Value(DateTime(2026, 2, 1)),
            createdAt: Value(DateTime(2026, 2, 1)),
            deletedAt: Value(deletedAt),
          ),
        );
  }

  test('counts transactions across all profiles, excluding soft-deleted', () async {
    final personal = await createProfileWithAccount('Personal');
    final business = await createProfileWithAccount('Business');

    for (var i = 0; i < 3; i++) {
      await insertTx(personal);
    }
    for (var i = 0; i < 2; i++) {
      await insertTx(business);
    }
    await insertTx(business, deletedAt: DateTime(2026, 3, 1));

    expect(await txDao.countTransactionsAllProfiles(), 5);
  });

  test('returns 0 on an empty database', () async {
    expect(await txDao.countTransactionsAllProfiles(), 0);
  });
}
