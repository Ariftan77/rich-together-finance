import 'package:drift/drift.dart';
import 'item_names.dart';
import 'profiles.dart';

/// Saved price-history comparison: an anchor item plus compared items.
/// Unique on (anchor_item_name_id, compared_item_name_id).
class ItemComparisons extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get profileId => integer().references(Profiles, #id)();
  IntColumn get anchorItemNameId => integer().references(ItemNames, #id)();
  IntColumn get comparedItemNameId => integer().references(ItemNames, #id)();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get remoteId => text().nullable()();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
}
