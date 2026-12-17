import 'package:drift/drift.dart';
import 'profiles.dart';

/// Canonical item names for receipt line items. Unique per profile on
/// normalizedName (index idx_item_names_profile_norm, created in database.dart).
class ItemNames extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get profileId => integer().references(Profiles, #id)();
  TextColumn get name => text().withLength(min: 1, max: 150)();
  TextColumn get normalizedName => text()();
  TextColumn get defaultUnit => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get remoteId => text().nullable()();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
}
