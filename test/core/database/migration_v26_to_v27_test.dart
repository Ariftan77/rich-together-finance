import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:rich_together/core/database/database.dart';
import 'package:rich_together/core/database/daos/settings_dao.dart';
import 'package:rich_together/core/models/enums.dart';

/// Store-update path for schema v27: a v26 file holding real user data is
/// opened by the v27 app, which must add the receipt item tables and columns
/// without touching existing rows.
void main() {
  late Directory tempDir;
  late File dbFile;

  const itemTables = [
    'item_names',
    'transaction_items',
    'item_aliases',
    'item_comparisons',
  ];

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('rt_migration_v27_');
    dbFile = File('${tempDir.path}/rich_together.sqlite');
  });

  tearDown(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  /// Seeds a file with profile, account and 3 transactions. When [asV26] the
  /// v27 additions are dropped to mimic a real v26 install; otherwise the full
  /// v27 schema is kept with user_version forced back to 26 (restore shape).
  Future<int> seed({required bool asV26}) async {
    final db = AppDatabase.forTesting(NativeDatabase(dbFile));
    final profileId = await db
        .into(db.profiles)
        .insert(
          ProfilesCompanion.insert(name: 'Me', createdAt: DateTime(2026, 1, 1)),
        );
    await SettingsDao(db).createDefaultSettings(profileId);
    final accountId = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            profileId: profileId,
            name: 'Wallet',
            type: AccountType.cash,
            currency: Currency.idr,
            initialBalance: const Value(500000),
            createdAt: DateTime(2026, 1, 1),
            updatedAt: DateTime(2026, 1, 1),
          ),
        );
    for (var i = 1; i <= 3; i++) {
      await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              profileId: profileId,
              accountId: accountId,
              type: TransactionType.expense,
              amount: 10000.0 * i,
              title: Value('Tx $i'),
              date: DateTime(2026, 2, i),
              createdAt: DateTime(2026, 2, i),
            ),
          );
    }
    if (asV26) {
      await db.customStatement('DROP TABLE transaction_items');
      await db.customStatement('DROP TABLE item_aliases');
      await db.customStatement('DROP TABLE item_comparisons');
      await db.customStatement('DROP TABLE item_names');
      await db.customStatement(
        'ALTER TABLE transactions DROP COLUMN receipt_photo_path',
      );
      await db.customStatement(
        'ALTER TABLE transactions DROP COLUMN store_name',
      );
    }
    await db.customStatement('PRAGMA user_version = 26');
    await db.close();
    return profileId;
  }

  Future<Set<String>> tableNames(AppDatabase db) async {
    final rows = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
        .get();
    return rows.map((r) => r.data['name'] as String).toSet();
  }

  Future<int> userVersion(AppDatabase db) => db
      .customSelect('PRAGMA user_version')
      .getSingle()
      .then((r) => r.data.values.first as int);

  Future<void> expectSeededTransactionsIntact(AppDatabase db) async {
    final txs = await (db.select(
      db.transactions,
    )..orderBy([(t) => OrderingTerm.asc(t.id)])).get();
    expect(txs.map((t) => t.amount).toList(), [10000, 20000, 30000]);
    expect(txs.map((t) => t.title).toList(), ['Tx 1', 'Tx 2', 'Tx 3']);
    expect(txs.map((t) => t.date).toList(), [
      DateTime(2026, 2, 1),
      DateTime(2026, 2, 2),
      DateTime(2026, 2, 3),
    ]);
  }

  test('v26 database upgrades to v27 without touching existing rows', () async {
    await seed(asV26: true);

    // Raw driver so opening does not migrate the file.
    final raw = sqlite3.open(dbFile.path);
    try {
      final tables = raw
          .select("SELECT name FROM sqlite_master WHERE type = 'table'")
          .map((r) => r['name'] as String)
          .toSet();
      for (final t in itemTables) {
        expect(tables, isNot(contains(t)));
      }
      expect(raw.select('PRAGMA user_version').first.values.first, 26);
    } finally {
      raw.dispose();
    }

    final db = AppDatabase.forTesting(NativeDatabase(dbFile));
    expect(await userVersion(db), 27);
    final tables = await tableNames(db);
    for (final t in itemTables) {
      expect(tables, contains(t));
      final count = await db
          .customSelect('SELECT COUNT(*) c FROM $t')
          .getSingle();
      expect(count.data['c'], 0);
    }
    await expectSeededTransactionsIntact(db);
    final txs = await db.select(db.transactions).get();
    expect(txs.every((t) => t.receiptPhotoPath == null), isTrue);
    expect(txs.every((t) => t.storeName == null), isTrue);
    final accounts = await db.select(db.accounts).get();
    expect(accounts.single.initialBalance, 500000);

    // Indexes come from the upgrade block, not only from onCreate.
    final idx = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'index'")
        .get();
    expect(
      idx.map((r) => r.data['name']),
      contains('idx_item_names_profile_norm'),
    );
    await db.close();
  });

  test('upgrade block is idempotent when tables already exist', () async {
    await seed(asV26: false);

    final db = AppDatabase.forTesting(NativeDatabase(dbFile));
    expect(await userVersion(db), 27);
    final tables = await tableNames(db);
    for (final t in itemTables) {
      expect(tables, contains(t));
    }
    await expectSeededTransactionsIntact(db);
    await db.close();
  });

  test('fresh install creates unique index on item names', () async {
    final db = AppDatabase.forTesting(NativeDatabase(dbFile));
    final profileId = await db
        .into(db.profiles)
        .insert(
          ProfilesCompanion.insert(name: 'Me', createdAt: DateTime(2026, 1, 1)),
        );
    Future<int> insertName() => db
        .into(db.itemNames)
        .insert(
          ItemNamesCompanion.insert(
            profileId: profileId,
            name: 'Milk',
            normalizedName: 'milk',
            createdAt: DateTime(2026, 1, 1),
          ),
        );
    await insertName();
    await expectLater(insertName(), throwsA(anything));
    await db.close();
  });
}
