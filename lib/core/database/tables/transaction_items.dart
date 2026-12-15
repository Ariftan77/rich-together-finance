import 'package:drift/drift.dart';
import 'item_names.dart';
import 'profiles.dart';
import 'transactions.dart';

/// One receipt line belonging to a transaction.
class TransactionItems extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get profileId => integer().references(Profiles, #id)();
  IntColumn get transactionId => integer().references(Transactions, #id)();
  IntColumn get itemNameId => integer().references(ItemNames, #id)();
  TextColumn get rawText => text()();
  RealColumn get quantity => real()();
  TextColumn get unit => text().nullable()();
  RealColumn get unitPrice => real()();
  RealColumn get lineTotal => real()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get remoteId => text().nullable()();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
}
