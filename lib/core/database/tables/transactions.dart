import 'package:drift/drift.dart';
import '../../../core/models/enums.dart';
import 'accounts.dart';
import 'categories.dart';
import 'recurring.dart';
import 'profiles.dart';
import 'debts.dart';

/// Transactions table definition
class Transactions extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get profileId => integer().references(Profiles, #id)();
  IntColumn get accountId => integer().references(Accounts, #id)();
  IntColumn get categoryId => integer().nullable().references(Categories, #id)();
  IntColumn get type => intEnum<TransactionType>()();
  RealColumn get amount => real()();
  IntColumn get toAccountId => integer().nullable().references(Accounts, #id)();
  RealColumn get destinationAmount => real().nullable()();
  RealColumn get exchangeRate => real().nullable()();
  DateTimeColumn get date => dateTime()();
  TextColumn get title => text().nullable()();  // Transaction title
  TextColumn get note => text().nullable()();
  IntColumn get recurringId => integer().nullable().references(Recurring, #id)();
  /// Links this transaction to the debt it belongs to (creation or payment).
  /// Null for non-debt transactions and legacy rows that could not be matched.
  IntColumn get debtId => integer().nullable().references(Debts, #id)();
  /// Local path of the scanned receipt photo, if any.
  TextColumn get receiptPhotoPath => text().nullable()();
  TextColumn get storeName => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  TextColumn get remoteId => text().nullable()();
  DateTimeColumn get updatedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
}

