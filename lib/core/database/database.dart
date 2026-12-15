import 'dart:ffi';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';
import 'package:sqlcipher_flutter_libs/sqlcipher_flutter_libs.dart';
import 'package:sqlite3/open.dart';

import '../services/encryption_service.dart';

import '../models/enums.dart';
import 'tables/profiles.dart';
import 'tables/user_settings.dart';
import 'tables/accounts.dart';
import 'tables/transactions.dart';
import 'tables/categories.dart';
import 'tables/holdings.dart';
import 'tables/investment_transactions.dart';
import 'tables/price_cache.dart';
import 'tables/investment_assets.dart';
import 'tables/investment_snapshots.dart';
import 'tables/budgets.dart';
import 'tables/goals.dart';
import 'tables/goal_accounts.dart';
import 'tables/goal_investments.dart';
import 'tables/budget_categories.dart';
import 'tables/debts.dart';
import 'tables/recurring.dart';
import 'tables/daily_exchange_rates.dart';
import 'tables/item_names.dart';
import 'tables/transaction_items.dart';
import 'tables/item_aliases.dart';
import 'tables/item_comparisons.dart';

part 'database.g.dart';

/// Main database class that includes all tables
@DriftDatabase(tables: [
  Profiles,
  UserSettings,
  Accounts,
  Transactions,
  Categories,
  Holdings,
  InvestmentTransactions,
  PriceCache,
  InvestmentAssets,
  InvestmentSnapshots,
  Budgets,
  BudgetCategories,
  Goals,
  GoalAccounts,
  GoalInvestments,
  Debts,
  Recurring,
  DailyExchangeRates,
  ItemNames,
  TransactionItems,
  ItemAliases,
  ItemComparisons,
])
class AppDatabase extends _$AppDatabase {
  AppDatabase(EncryptionService encryptionService)
      : super(_openConnection(encryptionService));

  /// For testing with in-memory database
  AppDatabase.forTesting(super.e);

  @override
  int get schemaVersion => 27;

  @override
  MigrationStrategy get migration {
    return MigrationStrategy(
      onCreate: (Migrator m) async {
        await m.createAll();
        await _createItemIndexes();
        // Create default profile (categories & accounts are seeded during onboarding)
        await _createDefaultProfile();
      },
      onUpgrade: (Migrator m, int from, int to) async {
        if (from < 2) {
          try {
            await m.addColumn(recurring, recurring.toAccountId);
          } catch (e) {
            // Ignore
          }
        }
        if (from < 3) {
          try {
            await m.addColumn(transactions, transactions.destinationAmount);
          } catch (e) {
            // Ignore
          }
          try {
            await m.addColumn(transactions, transactions.exchangeRate);
          } catch (e) {
            // Ignore
          }
        }
        if (from < 4) {
          try {
            await m.addColumn(transactions, transactions.title);
          } catch (e) {
            // Ignore
          }
        }
        if (from < 5) {
          // Migration for multi-profile support
          await _migrateToProfileSupport(m);
        }
        if (from < 6) {
          try {
            await m.addColumn(userSettings, userSettings.showDecimal);
          } catch (e) {
            // Ignore
          }
        }
        if (from < 7) {
          await _migrateToSyncSupport(m);
        }
        if (from < 8) {
          try {
            await m.addColumn(debts, debts.paidAmount);
          } catch (e) {
            // Ignore
          }
        }
        if (from < 10) {
          try {
            await m.createTable(dailyExchangeRates);
          } catch (e) {
            // Ignore — table may already exist
          }
        }
        if (from < 11) {
          await customStatement('DROP TABLE IF EXISTS exchange_rates');
        }
        if (from < 12) {
          // Backfill: re-type existing balance adjustment transactions from income/expense
          // to the dedicated adjustmentIn (3) / adjustmentOut (4) enum values.
          await customStatement(
            "UPDATE transactions SET type = 3 WHERE title = 'Balance Adjustment' AND type = 0",
          );
          await customStatement(
            "UPDATE transactions SET type = 4 WHERE title = 'Balance Adjustment' AND type = 1",
          );
        }
        if (from < 13) {
          // Backfill: re-type existing debt transactions from income/expense
          // to the dedicated debtIn (5) / debtOut (6) enum values.
          await customStatement(
            "UPDATE transactions SET type = 5 WHERE title LIKE 'Debt: %' AND type = 0",
          );
          await customStatement(
            "UPDATE transactions SET type = 6 WHERE title LIKE 'Debt: %' AND type = 1",
          );
        }
        if (from < 14) {
          try {
            await m.addColumn(budgets, budgets.currency);
          } catch (e) {
            // Ignore
          }
        }
        if (from < 15) {
          // Fix duplicate active profiles caused by import restoring on top of existing data.
          // Keep only the lowest-id active profile; deactivate any extras.
          await customStatement('''
            UPDATE profiles SET is_active = 0
            WHERE is_active = 1
              AND id != (SELECT MIN(id) FROM profiles WHERE is_active = 1)
          ''');
          // Fix duplicate user_settings rows for the same profile (keep lowest id).
          await customStatement('''
            DELETE FROM user_settings
            WHERE id NOT IN (
              SELECT MIN(id) FROM user_settings GROUP BY profile_id
            )
          ''');
        }
        if (from < 16) {
          try {
            await m.addColumn(accounts, accounts.lastActivityDate);
          } catch (e) {
            // Ignore
          }
          await customStatement('''
            UPDATE accounts
            SET last_activity_date = (
              SELECT MAX(date) FROM transactions
              WHERE transactions.account_id = accounts.id
                 OR transactions.to_account_id = accounts.id
            )
          ''');
        }
        if (from < 17) {
          try {
            await customStatement(
              'ALTER TABLE user_settings ADD COLUMN card_shadow INTEGER NOT NULL DEFAULT 1',
            );
          } catch (_) {}
        }
        if (from < 18) {
          try {
            await customStatement('ALTER TABLE accounts ADD COLUMN billing_cycle_day INTEGER');
          } catch (_) {}
          try {
            await customStatement('ALTER TABLE accounts ADD COLUMN payment_due_day INTEGER');
          } catch (_) {}
        }
        if (from < 19) {
          // 1. Create the new budget_categories junction table
          await m.createTable(budgetCategories);

          // 2. Migrate existing single categoryId links into the junction table
          await customStatement(
            'INSERT INTO budget_categories (budget_id, category_id) '
            'SELECT id, category_id FROM budgets WHERE category_id IS NOT NULL',
          );

          // 3. Recreate budgets table: add name column (seeded from old category name),
          //    and drop the categoryId column + unique constraint in one step.
          await m.alterTable(
            // TableMigration is Drift's supported way to rebuild a table; shipped v19 path.
            // ignore: experimental_member_use
            TableMigration(
              budgets,
              columnTransformer: {
                budgets.name: const CustomExpression(
                  '(SELECT name FROM categories WHERE categories.id = budgets.category_id)',
                ),
              },
            ),
          );
        }
        if (from < 20) {
          try {
            await m.addColumn(budgets, budgets.icon);
          } catch (_) {}
          // Seed icon from first linked category for existing budgets
          await customStatement(
            'UPDATE budgets SET icon = ('
            '  SELECT c.icon FROM budget_categories bc '
            '  JOIN categories c ON c.id = bc.category_id '
            '  WHERE bc.budget_id = budgets.id '
            '  LIMIT 1'
            ')',
          );
        }
        if (from < 21) {
          try {
            await m.addColumn(budgets, budgets.iconColor);
          } catch (_) {}
        }
        if (from < 22) {
          try {
            await m.addColumn(transactions, transactions.debtId);
          } catch (_) {}
          // Never let the backfill fail the upgrade — an exception here would
          // abort onUpgrade and leave the app unable to open its database.
          // Losing the links only costs precision: every debt lookup still has
          // a name/amount/date fallback for rows where debtId is null.
          try {
            await backfillTransactionDebtLinks();
          } catch (_) {}
        }
        if (from < 23) {
          try {
            await customStatement(
              'ALTER TABLE user_settings ADD COLUMN hide_category_icon INTEGER NOT NULL DEFAULT 0',
            );
          } catch (_) {}
        }
        if (from < 24) {
          // Snapshot-based investment tracking. Both tables start empty for
          // every user, so there is nothing to backfill.
          try {
            await m.createTable(investmentAssets);
          } catch (_) {}
          try {
            await m.createTable(investmentSnapshots);
          } catch (_) {}
        }
        if (from < 25) {
          // Optional wallet link for investment contributions. Installs coming
          // from < 24 already got the column from createTable above, so this
          // throws there and is ignored.
          try {
            await m.addColumn(investmentSnapshots, investmentSnapshots.transactionId);
          } catch (_) {}
        }
        if (from < 26) {
          // Goals can count investment assets toward their target.
          try {
            await m.createTable(goalInvestments);
          } catch (_) {}
        }
        if (from < 27) {
          // Receipt scanning: item tables, receipt columns on transactions.
          // All additive; restored backups may already have any of them.
          try {
            await m.createTable(itemNames);
          } catch (_) {}
          try {
            await m.createTable(transactionItems);
          } catch (_) {}
          try {
            await m.createTable(itemAliases);
          } catch (_) {}
          try {
            await m.createTable(itemComparisons);
          } catch (_) {}
          try {
            await m.addColumn(transactions, transactions.receiptPhotoPath);
          } catch (_) {}
          try {
            await m.addColumn(transactions, transactions.storeName);
          } catch (_) {}
          try {
            await _createItemIndexes();
          } catch (_) {}
        }
      },
    );
  }

  /// Indexes for the v27 item tables. Idempotent (IF NOT EXISTS), used by both
  /// onCreate and the v27 upgrade block.
  Future<void> _createItemIndexes() async {
    const statements = [
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_item_names_profile_norm '
          'ON item_names (profile_id, normalized_name)',
      'CREATE INDEX IF NOT EXISTS idx_transaction_items_transaction '
          'ON transaction_items (transaction_id)',
      'CREATE INDEX IF NOT EXISTS idx_transaction_items_item_name '
          'ON transaction_items (item_name_id)',
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_item_aliases_profile_store_raw '
          'ON item_aliases (profile_id, store_key, raw_key)',
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_item_comparisons_pair '
          'ON item_comparisons (anchor_item_name_id, compared_item_name_id)',
    ];
    for (final sql in statements) {
      await customStatement(sql);
    }
  }

  /// Backfill for schema v22: link existing debt transactions to their debt
  /// record now that transactions carry a real `debtId` foreign key.
  ///
  /// Before v22 the link was inferred at read time from the title prefix plus
  /// account/amount/time heuristics. This replays those heuristics once, so
  /// historic rows open and delete as precisely as newly written ones.
  ///
  /// Group payments ("Group Debt Payment: ...") are intentionally left
  /// unlinked — one row settled several debts, which a single debtId cannot
  /// express. They keep the legacy name-based reversal path.
  Future<void> backfillTransactionDebtLinks() async {
    const creationPrefix = 'Debt: ';
    const paymentPrefix = 'Debt Payment: ';

    final unlinked = await (select(transactions)
          ..where((t) =>
              t.debtId.isNull() &
              t.type.isIn([
                TransactionType.debtIn.index,
                TransactionType.debtOut.index,
                TransactionType.debtPaymentOut.index,
                TransactionType.debtPaymentIn.index,
              ])))
        .get();
    if (unlinked.isEmpty) return;

    final allDebts = await select(debts).get();
    if (allDebts.isEmpty) return;

    for (final tx in unlinked) {
      final title = tx.title ?? '';
      final isCreation = tx.type == TransactionType.debtIn ||
          tx.type == TransactionType.debtOut;

      final String personName;
      if (isCreation) {
        if (!title.startsWith(creationPrefix)) continue;
        personName = title.substring(creationPrefix.length).trim();
      } else {
        // Excludes "Group Debt Payment: " — it does not carry this prefix.
        if (!title.startsWith(paymentPrefix)) continue;
        personName = title.substring(paymentPrefix.length).trim();
      }
      if (personName.isEmpty) continue;

      final debtType = (tx.type == TransactionType.debtIn ||
              tx.type == TransactionType.debtPaymentOut)
          ? DebtType.payable
          : DebtType.receivable;

      final candidates = allDebts
          .where((d) =>
              d.profileId == tx.profileId &&
              d.personName == personName &&
              d.type == debtType)
          .toList();
      if (candidates.isEmpty) continue;

      Debt? match;
      if (isCreation) {
        // Strongest signal: the debt was created from this very account for
        // this very amount. Fall back to person + type alone when the debt
        // was edited afterwards.
        final exact = candidates
            .where((d) =>
                d.creationAccountId == tx.accountId && d.amount == tx.amount)
            .toList();
        match = _closestByCreation(exact.isNotEmpty ? exact : candidates, tx.date);
      } else {
        // A payment can only belong to a debt that already existed.
        final existing =
            candidates.where((d) => !d.createdAt.isAfter(tx.date)).toList();
        match = _closestByCreation(
            existing.isNotEmpty ? existing : candidates, tx.date);
      }

      if (match == null) continue;
      await (update(transactions)..where((t) => t.id.equals(tx.id)))
          .write(TransactionsCompanion(debtId: Value(match.id)));
    }
  }

  /// The debt whose creation date sits closest to [date].
  Debt? _closestByCreation(List<Debt> candidates, DateTime date) {
    if (candidates.isEmpty) return null;
    return candidates.reduce((a, b) =>
        a.createdAt.difference(date).abs() <= b.createdAt.difference(date).abs()
            ? a
            : b);
  }

  /// Creates default profile during migration to version 5
  Future<void> _migrateToProfileSupport(Migrator m) async {
    // Create profiles and user_settings tables
    await m.createTable(profiles);
    await m.createTable(userSettings);

    // Create default profile
    final profileId = await into(profiles).insert(
      ProfilesCompanion.insert(
        name: 'Personal',
        avatar: const Value('👤'),
        isActive: const Value(true),
        createdAt: DateTime.now(),
      ),
    );

    // Create default settings for the profile
    await into(userSettings).insert(
      UserSettingsCompanion.insert(
        profileId: profileId,
        defaultCurrency: const Value(Currency.idr),
      ),
    );

    // Add profileId columns to existing tables (nullable first for migration)
    try {
      await customStatement('ALTER TABLE accounts ADD COLUMN profile_id INTEGER REFERENCES profiles(id)');
      await customStatement('ALTER TABLE transactions ADD COLUMN profile_id INTEGER REFERENCES profiles(id)');
      await customStatement('ALTER TABLE categories ADD COLUMN profile_id INTEGER REFERENCES profiles(id)');
      await customStatement('ALTER TABLE budgets ADD COLUMN profile_id INTEGER REFERENCES profiles(id)');
      await customStatement('ALTER TABLE goals ADD COLUMN profile_id INTEGER REFERENCES profiles(id)');
      await customStatement('ALTER TABLE debts ADD COLUMN profile_id INTEGER REFERENCES profiles(id)');
      await customStatement('ALTER TABLE recurring ADD COLUMN profile_id INTEGER REFERENCES profiles(id)');
      await customStatement('ALTER TABLE holdings ADD COLUMN profile_id INTEGER REFERENCES profiles(id)');

      // Update existing data to belong to default profile
      await customStatement('UPDATE accounts SET profile_id = $profileId WHERE profile_id IS NULL');
      await customStatement('UPDATE transactions SET profile_id = $profileId WHERE profile_id IS NULL');
      await customStatement('UPDATE categories SET profile_id = $profileId WHERE profile_id IS NULL AND is_system = 0');
      await customStatement('UPDATE budgets SET profile_id = $profileId WHERE profile_id IS NULL');
      await customStatement('UPDATE goals SET profile_id = $profileId WHERE profile_id IS NULL');
      await customStatement('UPDATE debts SET profile_id = $profileId WHERE profile_id IS NULL');
      await customStatement('UPDATE recurring SET profile_id = $profileId WHERE profile_id IS NULL');
      await customStatement('UPDATE holdings SET profile_id = $profileId WHERE profile_id IS NULL');
    } catch (e) {
      debugPrint('⚠️ Profile migration partial error: $e');
    }
  }

  /// Adds sync columns to all tables
  Future<void> _migrateToSyncSupport(Migrator m) async {
    try {
      // Profiles
      await m.addColumn(profiles, profiles.remoteId);
      await m.addColumn(profiles, profiles.updatedAt);
      await m.addColumn(profiles, profiles.deletedAt);
      await m.addColumn(profiles, profiles.isSynced);

      // UserSettings
      await m.addColumn(userSettings, userSettings.remoteId);
      await m.addColumn(userSettings, userSettings.updatedAt);
      await m.addColumn(userSettings, userSettings.deletedAt);
      await m.addColumn(userSettings, userSettings.isSynced);

      // Categories
      await m.addColumn(categories, categories.remoteId);
      await m.addColumn(categories, categories.updatedAt);
      await m.addColumn(categories, categories.deletedAt);
      await m.addColumn(categories, categories.isSynced);

      // Transactions
      await m.addColumn(transactions, transactions.remoteId);
      await m.addColumn(transactions, transactions.updatedAt);
      await m.addColumn(transactions, transactions.deletedAt);
      await m.addColumn(transactions, transactions.isSynced);

      // Accounts
      await m.addColumn(accounts, accounts.remoteId);
      await m.addColumn(accounts, accounts.deletedAt);
      await m.addColumn(accounts, accounts.isSynced);

      // Recurring
      await m.addColumn(recurring, recurring.remoteId);
      await m.addColumn(recurring, recurring.updatedAt);
      await m.addColumn(recurring, recurring.deletedAt);
      await m.addColumn(recurring, recurring.isSynced);

      // Budgets
      await m.addColumn(budgets, budgets.remoteId);
      await m.addColumn(budgets, budgets.updatedAt);
      await m.addColumn(budgets, budgets.deletedAt);
      await m.addColumn(budgets, budgets.isSynced);

      // Goals
      await m.addColumn(goals, goals.remoteId);
      await m.addColumn(goals, goals.deletedAt);
      await m.addColumn(goals, goals.isSynced);

      // GoalAccounts
      await m.addColumn(goalAccounts, goalAccounts.remoteId);
      await m.addColumn(goalAccounts, goalAccounts.updatedAt);
      await m.addColumn(goalAccounts, goalAccounts.deletedAt);
      await m.addColumn(goalAccounts, goalAccounts.isSynced);

      // Debts
      await m.addColumn(debts, debts.remoteId);
      await m.addColumn(debts, debts.deletedAt);
      await m.addColumn(debts, debts.isSynced);

      // Holdings
      await m.addColumn(holdings, holdings.remoteId);
      await m.addColumn(holdings, holdings.deletedAt);
      await m.addColumn(holdings, holdings.isSynced);

      // InvestmentTransactions
      await m.addColumn(investmentTransactions, investmentTransactions.remoteId);
      await m.addColumn(investmentTransactions, investmentTransactions.updatedAt);
      await m.addColumn(investmentTransactions, investmentTransactions.deletedAt);
      await m.addColumn(investmentTransactions, investmentTransactions.isSynced);

    } catch (e) {
      debugPrint('⚠️ Sync migration error: $e');
    }
  }

  /// Creates default profile for new installations
  Future<void> _createDefaultProfile() async {
    // Guard: skip if any profile already exists (e.g. after a DB file import/restore)
    final existing = await select(profiles).get();
    if (existing.isNotEmpty) return;

    final profileId = await into(profiles).insert(
      ProfilesCompanion.insert(
        name: 'Personal',
        avatar: const Value('👤'),
        isActive: const Value(true),
        createdAt: DateTime.now(),
      ),
    );

    await into(userSettings).insert(
      UserSettingsCompanion.insert(
        profileId: profileId,
        defaultCurrency: const Value(Currency.idr),
      ),
    );
  }

  /// Deletes all data for a specific profile, then deletes the profile itself.
  /// Throws if trying to delete the last remaining profile.
  /// Returns the profile's receipt photo paths, collected inside the same DB
  /// transaction, so the caller can delete those files after the commit.
  Future<List<String>> clearAndDeleteProfile(int profileId) async {
    final profileCount = await profiles.count().getSingle();
    if (profileCount <= 1) {
      throw Exception('Cannot delete the last profile');
    }

    // If deleting the active profile, switch to another first
    final profile = await (select(profiles)..where((p) => p.id.equals(profileId))).getSingleOrNull();
    if (profile != null && profile.isActive) {
      final other = await (select(profiles)..where((p) => p.id.equals(profileId).not())).getSingle();
      await (update(profiles)..where((p) => p.isActive.equals(true)))
          .write(const ProfilesCompanion(isActive: Value(false)));
      await (update(profiles)..where((p) => p.id.equals(other.id)))
          .write(const ProfilesCompanion(isActive: Value(true)));
    }

    return transaction(() async {
      final photoRows = await (selectOnly(transactions)
            ..addColumns([transactions.receiptPhotoPath])
            ..where(transactions.profileId.equals(profileId) &
                transactions.receiptPhotoPath.isNotNull()))
          .get();
      final photoPaths = [
        for (final r in photoRows) r.read(transactions.receiptPhotoPath)!,
      ];

      // Delete children of holdings before holdings itself
      final profileHoldings = await (select(holdings)..where((h) => h.profileId.equals(profileId))).get();
      for (final h in profileHoldings) {
        await (delete(investmentTransactions)..where((it) => it.holdingId.equals(h.id))).go();
      }

      // Delete children of goals before goals itself
      final profileGoals = await (select(goals)..where((g) => g.profileId.equals(profileId))).get();
      for (final g in profileGoals) {
        await (delete(goalAccounts)..where((ga) => ga.goalId.equals(g.id))).go();
      }

      // Delete budget category links before budgets
      final profileBudgets = await (select(budgets)..where((b) => b.profileId.equals(profileId))).get();
      for (final b in profileBudgets) {
        await (delete(budgetCategories)..where((bc) => bc.budgetId.equals(b.id))).go();
      }

      await (delete(itemComparisons)..where((c) => c.profileId.equals(profileId))).go();
      await (delete(itemAliases)..where((a) => a.profileId.equals(profileId))).go();
      await (delete(transactionItems)..where((i) => i.profileId.equals(profileId))).go();
      await (delete(itemNames)..where((n) => n.profileId.equals(profileId))).go();
      await (delete(transactions)..where((t) => t.profileId.equals(profileId))).go();
      await (delete(recurring)..where((r) => r.profileId.equals(profileId))).go();
      await (delete(budgets)..where((b) => b.profileId.equals(profileId))).go();
      await (delete(debts)..where((d) => d.profileId.equals(profileId))).go();
      await (delete(goals)..where((g) => g.profileId.equals(profileId))).go();
      await (delete(holdings)..where((h) => h.profileId.equals(profileId))).go();
      await (delete(investmentSnapshots)..where((s) => s.profileId.equals(profileId))).go();
      await (delete(investmentAssets)..where((a) => a.profileId.equals(profileId))).go();
      await (delete(categories)..where((c) => c.profileId.equals(profileId))).go();
      await (delete(accounts)..where((a) => a.profileId.equals(profileId))).go();
      await (delete(userSettings)..where((s) => s.profileId.equals(profileId))).go();
      await (delete(profiles)..where((p) => p.id.equals(profileId))).go();
      return photoPaths;
    });
  }

  /// Wipes all data from the database and re-seeds default data
  Future<void> clearAllData() async {
    await transaction(() async {
      // 1. Delete all data from all tables
      // Order matters due to foreign key constraints (delete children first)
      await delete(itemComparisons).go();
      await delete(itemAliases).go();
      await delete(transactionItems).go();
      await delete(itemNames).go();
      await delete(transactions).go();
      await delete(investmentTransactions).go();
      await delete(recurring).go();
      await delete(priceCache).go();
      await delete(dailyExchangeRates).go();
      await delete(budgetCategories).go();
      await delete(budgets).go();
      await delete(goals).go();
      await delete(goalAccounts).go();
      await delete(debts).go();
      await delete(holdings).go();
      await delete(investmentSnapshots).go();
      await delete(investmentAssets).go();
      
      // Delete user-created categories (system ones are managed by seed, but let's wipe clean)
      await delete(categories).go();
      
      // Delete accounts and settings
      await delete(accounts).go();
      await delete(userSettings).go();
      
      // finally delete profiles
      await delete(profiles).go();

      // 2. Re-seed default profile (categories & accounts are seeded during onboarding)
      await _createDefaultProfile();
    });
  }

  /// Exports the encrypted database as a plain (unencrypted) SQLite file at
  /// [outputPath]. The output is importable on any device without a key.
  Future<void> exportDecrypted(String outputPath) async {
    await customStatement(
        "ATTACH DATABASE '$outputPath' AS plaintext KEY ''");
    await customStatement("SELECT sqlcipher_export('plaintext')");
    await customStatement("DETACH DATABASE plaintext");
  }
}

/// Loads the SQLCipher dynamic framework on iOS.
/// Must be a top-level function so it can be sent across isolate boundaries.
DynamicLibrary _openCipherOnIOS() {
  return DynamicLibrary.open('SQLCipher.framework/SQLCipher');
}

/// Opens an encrypted connection to the database file.
LazyDatabase _openConnection(EncryptionService enc) {
  return LazyDatabase(() async {
    final dbFolder = await getApplicationDocumentsDirectory();
    final file = File(p.join(dbFolder.path, 'rich_together.sqlite'));

    if (Platform.isAndroid) {
      // Set up libsqlcipher.so loading in the main isolate so that the direct
      // sqlite3.open() calls below (migration) use SQLCipher.
      open.overrideFor(OperatingSystem.android, openCipherOnAndroid);
      // Pre-load via Java for Android < API 23 (only needed if dlopen fails).
      await applyWorkaroundToOpenSqlCipherOnOldAndroidVersions();
    } else if (Platform.isIOS) {
      // The sqlite3 Dart package only looks for sqlite3.framework on iOS,
      // not SQLCipher.framework. Override so it loads SQLCipher explicitly.
      open.overrideFor(OperatingSystem.iOS, _openCipherOnIOS);
    }

    final key = await enc.getOrCreateKey();
    await enc.migrateToEncryptedIfNeeded(file.path, key);

    // Capture the root isolate token so the background isolate can bootstrap
    // its platform messenger (required for BackgroundIsolateBinaryMessenger).
    final rootToken = ServicesBinding.rootIsolateToken;

    // createInBackground keeps all DB operations in a background isolate,
    // so the main thread / Flutter event loop stays unblocked (critical for
    // network requests like Google Fonts, Firebase, etc.).
    // isolateSetup runs before sqlite3 opens the file in the background isolate,
    // so open.overrideFor() is in effect before the first sqlite3 call there.
    return NativeDatabase.createInBackground(
      file,
      isolateSetup: () {
        if (rootToken != null) {
          BackgroundIsolateBinaryMessenger.ensureInitialized(rootToken);
        }
        if (Platform.isAndroid) {
          open.overrideFor(OperatingSystem.android, openCipherOnAndroid);
        } else if (Platform.isIOS) {
          open.overrideFor(OperatingSystem.iOS, _openCipherOnIOS);
        }
      },
      setup: (db) => db.execute("PRAGMA key = \"x'$key'\""),
    );
  });
}
