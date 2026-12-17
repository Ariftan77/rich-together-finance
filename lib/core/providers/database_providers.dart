import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../database/database.dart';
import 'service_providers.dart';
import 'currency_exchange_providers.dart';
import '../database/daos/account_dao.dart';
import '../database/daos/transaction_dao.dart';
import '../database/daos/category_dao.dart';
import '../database/daos/holding_dao.dart';
import '../database/daos/investment_dao.dart';
import '../database/daos/budget_dao.dart';
import '../database/daos/goal_dao.dart';
import '../database/daos/debt_dao.dart';
import '../database/daos/recurring_dao.dart';
import '../database/daos/item_dao.dart';
import '../services/export_service.dart';
import 'profile_provider.dart';

/// Database provider - singleton instance
final databaseProvider = Provider<AppDatabase>((ref) {
  final enc = ref.read(encryptionServiceProvider);
  final db = AppDatabase(enc);
  ref.onDispose(() => db.close());
  return db;
});

/// Account DAO provider
final accountDaoProvider = Provider<AccountDao>((ref) {
  final db = ref.watch(databaseProvider);
  return AccountDao(db);
});

/// Transaction DAO provider
final transactionDaoProvider = Provider<TransactionDao>((ref) {
  final db = ref.watch(databaseProvider);
  return TransactionDao(db);
});

/// Category DAO provider
final categoryDaoProvider = Provider<CategoryDao>((ref) {
  final db = ref.watch(databaseProvider);
  return CategoryDao(db);
});

/// Holding DAO provider
final holdingDaoProvider = Provider<HoldingDao>((ref) {
  final db = ref.watch(databaseProvider);
  return HoldingDao(db);
});

/// Investment DAO provider (snapshot-based investment tracking)
final investmentDaoProvider = Provider<InvestmentDao>((ref) {
  final db = ref.watch(databaseProvider);
  return InvestmentDao(db);
});

/// Budget DAO provider
final budgetDaoProvider = Provider<BudgetDao>((ref) {
  final db = ref.watch(databaseProvider);
  return BudgetDao(db);
});

/// Goal DAO provider
final goalDaoProvider = Provider<GoalDao>((ref) {
  final db = ref.watch(databaseProvider);
  return GoalDao(db);
});

/// Debt DAO provider
final debtDaoProvider = Provider<DebtDao>((ref) {
  final db = ref.watch(databaseProvider);
  return DebtDao(db);
});

/// Recurring DAO provider
final recurringDaoProvider = Provider<RecurringDao>((ref) {
  final db = ref.watch(databaseProvider);
  return RecurringDao(db);
});

/// Export service provider
final exportServiceProvider = Provider<ExportService>((ref) {
  return ExportService(
    ref.watch(transactionDaoProvider),
    ref.watch(accountDaoProvider),
    ref.watch(categoryDaoProvider),
    ref.watch(recurringDaoProvider),
    ref.watch(budgetDaoProvider),
    ref.watch(goalDaoProvider),
    ref.watch(debtDaoProvider),
    ref.watch(holdingDaoProvider),
    ref.watch(investmentDaoProvider),
    () => ref.read(todayRatesProvider),
  );
});

// ============================================
// Stream Providers for reactive data
// These now filter by active profile
// ============================================

/// All accounts stream (filtered by active profile)
final accountsStreamProvider = StreamProvider<List<Account>>((ref) {
  final profileId = ref.watch(activeProfileIdProvider);
  if (profileId == null) return Stream.value([]);
  
  final accountDao = ref.watch(accountDaoProvider);
  return accountDao.watchAllAccounts(profileId);
});

/// All transactions stream (filtered by active profile)
final transactionsStreamProvider = StreamProvider<List<Transaction>>((ref) {
  final profileId = ref.watch(activeProfileIdProvider);
  if (profileId == null) return Stream.value([]);
  
  final transactionDao = ref.watch(transactionDaoProvider);
  return transactionDao.watchAllTransactions(profileId);
});

/// All categories stream (filtered by active profile + system categories)
final categoriesStreamProvider = StreamProvider<List<Category>>((ref) {
  final profileId = ref.watch(activeProfileIdProvider);
  if (profileId == null) return Stream.value([]);

  final categoryDao = ref.watch(categoryDaoProvider);
  return categoryDao.watchCategoriesByProfile(profileId);
});

/// All holdings stream
final holdingsStreamProvider = StreamProvider<List<Holding>>((ref) {
  final holdingDao = ref.watch(holdingDaoProvider);
  return holdingDao.watchAllHoldings();
});

/// Active investment assets stream (filtered by active profile)
final investmentAssetsStreamProvider =
    StreamProvider<List<InvestmentAsset>>((ref) {
  final profileId = ref.watch(activeProfileIdProvider);
  if (profileId == null) return Stream.value([]);

  final investmentDao = ref.watch(investmentDaoProvider);
  return investmentDao.watchActiveAssets(profileId);
});

/// All budgets stream (filtered by active profile)
final budgetsStreamProvider = StreamProvider<List<Budget>>((ref) {
  final profileId = ref.watch(activeProfileIdProvider);
  if (profileId == null) return Stream.value([]);

  final budgetDao = ref.watch(budgetDaoProvider);
  return budgetDao.watchAllBudgets(profileId);
});

/// Active goals stream (filtered by active profile)
final goalsStreamProvider = StreamProvider<List<Goal>>((ref) {
  final profileId = ref.watch(activeProfileIdProvider);
  if (profileId == null) return Stream.value([]);

  final goalDao = ref.watch(goalDaoProvider);
  return goalDao.watchActiveGoals(profileId);
});

/// Unsettled debts stream (filtered by active profile)
final debtsStreamProvider = StreamProvider<List<Debt>>((ref) {
  final profileId = ref.watch(activeProfileIdProvider);
  if (profileId == null) return Stream.value([]);

  final debtDao = ref.watch(debtDaoProvider);
  return debtDao.watchUnsettledDebts(profileId);
});

/// All recurring stream (filtered by active profile, active + inactive)
final recurringStreamProvider = StreamProvider<List<RecurringData>>((ref) {
  final profileId = ref.watch(activeProfileIdProvider);
  if (profileId == null) return Stream.value([]);

  final recurringDao = ref.watch(recurringDaoProvider);
  return recurringDao.watchAllRecurringIncludingInactive(profileId);
});

/// Item DAO provider (receipt line items, price history)
final itemDaoProvider = Provider<ItemDao>((ref) {
  final db = ref.watch(databaseProvider);
  return ItemDao(db);
});
