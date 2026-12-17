import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rich_together/core/database/daos/item_dao.dart';
import 'package:rich_together/core/database/daos/transaction_dao.dart';
import 'package:rich_together/core/database/database.dart';
import 'package:rich_together/core/models/enums.dart';
import 'package:rich_together/core/models/receipt_draft.dart';
import 'package:rich_together/features/receipt_items/domain/receipt_parsing.dart';

void main() {
  late AppDatabase db;
  late ItemDao dao;
  late int profileId;
  late int accountId;

  Future<int> addProfile(String name) => db
      .into(db.profiles)
      .insert(ProfilesCompanion.insert(name: name, createdAt: DateTime(2026, 1, 1)));

  Future<int> addAccount(int pid, Currency c) => db.into(db.accounts).insert(
        AccountsCompanion.insert(
          profileId: pid,
          name: 'Wallet',
          type: AccountType.cash,
          currency: c,
          initialBalance: const Value(0),
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        ),
      );

  ReceiptDraft draft({
    DateTime? date,
    String? store = 'Indomaret',
    String? newCategory,
    Currency currency = Currency.idr,
    List<DraftItem>? items,
  }) =>
      ReceiptDraft(
        storeName: store,
        date: date ?? DateTime(2026, 3, 1),
        currency: currency,
        total: 66900,
        title: 'Belanja',
        newCategoryName: newCategory,
        items: items ??
            const [
              DraftItem(
                  rawText: 'TLR AYM NGR 10S 1 28.900',
                  name: 'Telur Ayam Negeri 10S',
                  quantity: 1,
                  unitPrice: 28900,
                  lineTotal: 28900),
              DraftItem(
                  rawText: 'SUSU UHT INDOMILK 1L 2 37.000',
                  name: 'Susu UHT Indomilk 1L',
                  quantity: 2,
                  unit: 'L',
                  unitPrice: 18500,
                  lineTotal: 37000),
            ],
      );

  Future<int> save(ReceiptDraft d, {int? pid, int? acc}) => dao.saveScannedReceipt(
      profileId: pid ?? profileId, accountId: acc ?? accountId, draft: d);

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    dao = ItemDao(db);
    profileId = await addProfile('Test');
    accountId = await addAccount(profileId, Currency.idr);
  });

  tearDown(() async => db.close());

  Future<void> expectItemTablesEmpty() async {
    expect(await db.select(db.transactionItems).get(), isEmpty);
    expect(await db.select(db.itemNames).get(), isEmpty);
    expect(await db.select(db.itemAliases).get(), isEmpty);
    expect(await db.select(db.itemComparisons).get(), isEmpty);
  }

  test('watchHasItems is false until a receipt is saved, scoped to profile', () async {
    expect(await dao.watchHasItems(profileId).first, isFalse);
    await save(draft());
    expect(await dao.watchHasItems(profileId).first, isTrue);
    final other = await addProfile('Other');
    expect(await dao.watchHasItems(other).first, isFalse);
  });

  test('saveScannedReceipt creates transaction, items, names, aliases', () async {
    final txId = await save(draft());

    final txs = await db.select(db.transactions).get();
    expect(txs, hasLength(1));
    expect(txs.single.id, txId);
    expect(txs.single.amount, 66900);
    expect(txs.single.type, TransactionType.expense);
    expect(txs.single.accountId, accountId);
    expect(txs.single.storeName, 'Indomaret');
    final lines = await dao.itemsForTransaction(txId);
    expect(lines.map((l) => l.sortOrder), [0, 1]);
    expect(await db.select(db.itemNames).get(), hasLength(2));
    expect(await db.select(db.itemAliases).get(), hasLength(2));
    final found = await dao.aliasLookup(profileId, 'indomaret', ['tlr aym ngr 10s', 'nope']);
    expect(found.keys, ['tlr aym ngr 10s']);
  });

  test('same name twice reuses one ItemName', () async {
    DraftItem item(String n) =>
        DraftItem(rawText: n, name: n, quantity: 1, unitPrice: 100, lineTotal: 100);
    await save(draft(items: [item('Telur Ayam  negeri 10s')]));
    await save(draft(items: [item('Telur Ayam Negeri 10S')]));
    expect(await db.select(db.itemNames).get(), hasLength(1));
    expect(await db.select(db.transactionItems).get(), hasLength(2));
  });

  test('new category created only on save, scoped to profile', () async {
    expect(await db.select(db.categories).get(), isEmpty);
    final txId = await save(draft(newCategory: 'Groceries'));
    final cats = await db.select(db.categories).get();
    expect(cats, hasLength(1));
    expect(cats.single.profileId, profileId);
    expect(cats.single.type, CategoryType.expense);
    expect(cats.single.icon, 'ph:receipt');
    final tx = await TransactionDao(db).getTransactionById(txId);
    expect(tx!.categoryId, cats.single.id);
  });

  test('failure rolls back everything', () async {
    await expectLater(save(draft(newCategory: 'X'), acc: 9999), throwsStateError);
    expect(await db.select(db.transactions).get(), isEmpty);
    expect(await db.select(db.categories).get(), isEmpty);
    await expectItemTablesEmpty();
  });

  test('save rejects account in a different currency', () async {
    await expectLater(save(draft(currency: Currency.sgd, newCategory: 'X')), throwsStateError);
    expect(await db.select(db.transactions).get(), isEmpty);
    expect(await db.select(db.categories).get(), isEmpty);
    await expectItemTablesEmpty();
  });

  test('priceHistory is ascending and scoped by profile', () async {
    final other = await addProfile('Other');
    final otherAcc = await addAccount(other, Currency.idr);
    DraftItem egg(double p) =>
        DraftItem(rawText: 'egg', name: 'Egg', quantity: 1, unitPrice: p, lineTotal: p);
    await save(draft(date: DateTime(2026, 3, 5), items: [egg(30)]));
    await save(draft(date: DateTime(2026, 3, 1), items: [egg(28)]));
    await save(draft(items: [egg(99)]), pid: other, acc: otherAcc);

    final eggId = (await (db.select(db.itemNames)
              ..where((n) => n.profileId.equals(profileId)))
            .getSingle())
        .id;
    final history = await dao.priceHistory(profileId, eggId);
    expect(history.map((p) => p.unitPrice), [28, 30]);
    expect(history.first.currency, Currency.idr);
    expect(history.first.storeName, 'Indomaret');
    expect(await dao.priceHistory(other, eggId), isEmpty);
  });

  test('watchItemSummaries filters by query and hides names with no lines', () async {
    await save(draft(date: DateTime(2026, 3, 1)));
    await save(draft(date: DateTime(2026, 3, 9), items: const [
      DraftItem(
          rawText: 'tlr',
          name: 'Telur Ayam Negeri 10S',
          quantity: 1,
          unitPrice: 30000,
          lineTotal: 30000),
    ]));
    await db.into(db.itemNames).insert(ItemNamesCompanion.insert(
        profileId: profileId,
        name: 'Orphan',
        normalizedName: 'orphan',
        createdAt: DateTime(2026, 1, 1)));

    final all = await dao.watchItemSummaries(profileId, '').first;
    expect(all.map((s) => s.item.name), ['Telur Ayam Negeri 10S', 'Susu UHT Indomilk 1L']);
    expect(all.first.lastUnitPrice, 30000);
    expect(all.first.purchaseCount, 2);
    expect(all.first.lastDate, DateTime(2026, 3, 9));

    final filtered = await dao.watchItemSummaries(profileId, ' SUSU ').first;
    expect(filtered.map((s) => s.item.name), ['Susu UHT Indomilk 1L']);
  });

  test('watchItemSummaries carries the latest purchase currency', () async {
    final sgd = await addAccount(profileId, Currency.sgd);
    await save(draft(date: DateTime(2026, 3, 1)));
    await save(
      draft(date: DateTime(2026, 3, 9), currency: Currency.sgd),
      acc: sgd,
    );

    final all = await dao.watchItemSummaries(profileId, 'telur').first;
    expect(all.single.lastCurrency, Currency.sgd);
  });

  test('updateItemLine with an empty unit clears it', () async {
    final txId = await save(draft());
    final milk = (await dao.itemsForTransaction(txId))[1];
    expect(milk.unit, 'L');

    await dao.updateItemLine(milk.id, unit: '  ');

    expect((await dao.itemsForTransaction(txId))[1].unit, isNull);
  });

  test('itemNamesByIds keeps the requested order and profile scope', () async {
    await save(draft());
    final other = await addProfile('Other');
    final otherAcc = await addAccount(other, Currency.idr);
    await save(draft(), pid: other, acc: otherAcc);
    final mine = await (db.select(db.itemNames)
          ..where((n) => n.profileId.equals(profileId)))
        .get();
    final theirs = await (db.select(db.itemNames)
          ..where((n) => n.profileId.equals(other)))
        .get();
    final ids = [mine[1].id, theirs[0].id, mine[0].id];

    final names = await dao.itemNamesByIds(profileId, ids);

    expect(names.map((n) => n.id), [mine[1].id, mine[0].id]);
    expect(await dao.itemNamesByIds(profileId, const []), isEmpty);
  });

  test('updateItemLine rename repoints line and alias', () async {
    final txId = await save(draft());
    final line = (await dao.itemsForTransaction(txId)).first;

    await dao.updateItemLine(line.id, newName: 'Telur Ayam', quantity: 2, unitPrice: 15000);

    final updated = (await dao.itemsForTransaction(txId)).first;
    final newName = await (db.select(db.itemNames)
          ..where((n) => n.id.equals(updated.itemNameId)))
        .getSingle();
    expect(newName.name, 'Telur Ayam');
    expect(updated.itemNameId, isNot(line.itemNameId));
    expect(updated.lineTotal, 30000);
    final alias = await dao.aliasLookup(profileId, 'indomaret', ['tlr aym ngr 10s']);
    expect(alias['tlr aym ngr 10s'], updated.itemNameId);
  });

  test('setComparisons rejects more than 4 and self', () async {
    expect(() => dao.setComparisons(profileId, 1, [2, 3, 4, 5, 6]), throwsArgumentError);
    expect(() => dao.setComparisons(profileId, 1, [2, 1]), throwsArgumentError);
  });

  test('setComparisons replaces the saved set', () async {
    await save(draft());
    final ids = (await db.select(db.itemNames).get()).map((n) => n.id).toList();
    await dao.setComparisons(profileId, ids[0], [ids[1]]);
    expect(await dao.comparedItemIds(ids[0]), [ids[1]]);
    await dao.setComparisons(profileId, ids[0], []);
    expect(await dao.comparedItemIds(ids[0]), isEmpty);
  });

  test('deleteTransaction removes its items', () async {
    final keep = await save(draft());
    final gone = await save(draft());
    await TransactionDao(db).deleteTransaction(gone);
    expect(await dao.itemsForTransaction(gone), isEmpty);
    expect(await dao.itemsForTransaction(keep), hasLength(2));
    expect(await TransactionDao(db).getTransactionById(gone), isNull);
  });

  test('deleteTransactionsByDebt removes items', () async {
    final txId = await save(draft());
    final debtId = await db.into(db.debts).insert(DebtsCompanion(
          profileId: Value(profileId),
          type: const Value(DebtType.payable),
          personName: const Value('Budi'),
          amount: const Value(100),
          paidAmount: const Value(0),
          creationAccountId: Value(accountId),
          currency: const Value(Currency.idr),
          createdAt: Value(DateTime(2026, 3, 1)),
          updatedAt: Value(DateTime(2026, 3, 1)),
        ));
    await (db.update(db.transactions)..where((t) => t.id.equals(txId)))
        .write(TransactionsCompanion(debtId: Value(debtId)));
    final untouched = await save(draft());

    await TransactionDao(db).deleteTransactionsByDebt(debtId);

    expect(await dao.itemsForTransaction(txId), isEmpty);
    expect(await dao.itemsForTransaction(untouched), hasLength(2));
  });

  test('profile delete removes its item tables', () async {
    final other = await addProfile('Other');
    final otherAcc = await addAccount(other, Currency.idr);
    final names = await save(draft());
    final ids = (await db.select(db.itemNames).get()).map((n) => n.id).toList();
    await dao.setComparisons(profileId, ids[0], [ids[1]]);
    await save(draft(), pid: other, acc: otherAcc);
    expect(names, isNonZero);

    await db.clearAndDeleteProfile(profileId);

    expect(await (db.select(db.itemNames)..where((n) => n.profileId.equals(profileId))).get(),
        isEmpty);
    expect(
        await (db.select(db.transactionItems)..where((n) => n.profileId.equals(profileId)))
            .get(),
        isEmpty);
    expect(await (db.select(db.itemAliases)..where((n) => n.profileId.equals(profileId))).get(),
        isEmpty);
    expect(await db.select(db.itemComparisons).get(), isEmpty);
    expect(await db.select(db.itemNames).get(), hasLength(2));
    expect(await db.select(db.transactionItems).get(), hasLength(2));
  });

  test('clearAllData clears item tables', () async {
    final ids0 = await save(draft());
    expect(ids0, isNonZero);
    final ids = (await db.select(db.itemNames).get()).map((n) => n.id).toList();
    await dao.setComparisons(profileId, ids[0], [ids[1]]);

    await db.clearAllData();

    await expectItemTablesEmpty();
  });

  test('a 400-char AI item name is saved, clamped to 150', () async {
    final parsed = draftFromAiJson(
      {
        'total': 1000,
        'title_suggestion': 'T' * 500,
        'category': {'new_name': 'C' * 300},
        'items': [
          {'raw_text': 'X', 'name': 'A' * 400, 'quantity': 1, 'unit_price': 1000},
        ],
      },
      fallbackCurrency: Currency.idr,
      today: DateTime(2026, 12, 15),
    )!;

    final txId = await save(parsed);

    final names = await db.select(db.itemNames).get();
    expect(names.single.name, 'A' * 150);
    final tx = await db.select(db.transactions).getSingle();
    expect(tx.id, txId);
    final cat = await (db.select(db.categories)..where((c) => c.id.equals(tx.categoryId!))).getSingle();
    expect(cat.name.length, 100);
  });

  test('recentItemNames orders by latest purchase', () async {
    await save(draft(date: DateTime(2026, 3, 1)));
    await save(draft(date: DateTime(2026, 4, 1), items: const [
      DraftItem(rawText: 's', name: 'Susu UHT Indomilk 1L', quantity: 1, unitPrice: 1, lineTotal: 1),
    ]));
    final names = await dao.recentItemNames(profileId);
    expect(names.first.name, 'Susu UHT Indomilk 1L');
    expect(names, hasLength(2));
  });
}
