import 'package:drift/drift.dart';
import 'item_names.dart';
import 'profiles.dart';

/// Remembers that a store's raw receipt text maps to a canonical item.
/// Unique on (profile_id, store_key, raw_key).
class ItemAliases extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get profileId => integer().references(Profiles, #id)();
  TextColumn get storeKey => text()();
  TextColumn get rawKey => text()();
  IntColumn get itemNameId => integer().references(ItemNames, #id)();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get remoteId => text().nullable()();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
}
