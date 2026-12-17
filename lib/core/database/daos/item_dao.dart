import 'package:drift/drift.dart';
import '../database.dart';
import '../tables/accounts.dart';
import '../tables/categories.dart';
import '../tables/item_aliases.dart';
import '../tables/item_comparisons.dart';
import '../tables/item_names.dart';
import '../tables/transaction_items.dart';
import '../tables/transactions.dart';
import '../../models/enums.dart';
import '../../models/item_keys.dart';
import '../../models/receipt_draft.dart';
import 'transaction_dao.dart';

part 'item_dao.g.dart';

/// Latest purchase info for one canonical item.
class ItemSummary {
  final ItemName item;
  final double lastUnitPrice;
  final String? lastUnit;
  final DateTime lastDate;
  final int purchaseCount;

  /// Currency of the wallet the latest purchase was paid from.
  final Currency lastCurrency;

  const ItemSummary({
    required this.item,
    required this.lastUnitPrice,
    required this.lastUnit,
    required this.lastDate,
    required this.purchaseCount,
    this.lastCurrency = Currency.idr,
  });
}

/// One purchase of an item, for price charts.
class PricePoint {
  final DateTime date;
  final double unitPrice;
  final String? unit;
  final String? storeName;
  final int transactionId;
  final double quantity;
  final Currency currency;

  const PricePoint({
    required this.date,
    required this.unitPrice,
    required this.unit,
    required this.storeName,
    required this.transactionId,
    required this.quantity,
    required this.currency,
  });
}

/// Receipt line items, canonical names, aliases and saved comparisons.
/// Item names are never soft-deleted; upserts match on (profileId, normalizedName).
@DriftAccessor(tables: [
  ItemNames,
  TransactionItems,
  ItemAliases,
  ItemComparisons,
  Transactions,
  Accounts,
  Categories,
])
class ItemDao extends DatabaseAccessor<AppDatabase> with _$ItemDaoMixin {
  ItemDao(super.db);

  static const int maxCompared = 4;

  /// Saves the expense, its lines, names and aliases atomically.
  Future<int> saveScannedReceipt({
    required int profileId,
    required int accountId,
    required ReceiptDraft draft,
    String? receiptPhotoPath,
  }) {
    return transaction(() async {
      final account = await (select(accounts)
            ..where((a) => a.id.equals(accountId) & a.profileId.equals(profileId)))
          .getSingleOrNull();
      if (account == null) {
        throw StateError('Account $accountId not found for profile $profileId');
      }
      if (account.currency != draft.currency) {
        throw StateError('Account currency does not match receipt currency');
      }

      final now = DateTime.now();
      var categoryId = draft.categoryId;
      final newCategory = draft.newCategoryName?.trim();
      if (newCategory != null && newCategory.isNotEmpty) {
        categoryId = await into(categories).insert(CategoriesCompanion.insert(
          profileId: Value(profileId),
          name: newCategory,
          type: CategoryType.expense,
          icon: 'ph:receipt',
          parentId: Value(draft.newCategoryParentId),
        ));
      }

      final storeName = draft.storeName?.trim();
      final txId = await TransactionDao(attachedDatabase).insertTransaction(
        TransactionsCompanion(
          profileId: Value(profileId),
          accountId: Value(accountId),
          categoryId: Value(categoryId),
          type: const Value(TransactionType.expense),
          amount: Value(draft.total),
          title: Value(draft.title),
          date: Value(draft.date),
          storeName: Value(storeName == null || storeName.isEmpty ? null : storeName),
          receiptPhotoPath: Value(receiptPhotoPath),
          createdAt: Value(now),
        ),
      );

      final storeKey = storeKeyOf(draft.storeName);
      for (var i = 0; i < draft.items.length; i++) {
        final item = draft.items[i];
        final nameId = await _upsertItemName(profileId, item.name, unit: item.unit);
        await into(transactionItems).insert(TransactionItemsCompanion.insert(
          profileId: profileId,
          transactionId: txId,
          itemNameId: nameId,
          rawText: item.rawText,
          quantity: item.quantity,
          unit: Value(item.unit),
          unitPrice: item.unitPrice,
          lineTotal: item.lineTotal,
          sortOrder: Value(i),
          createdAt: now,
        ));
        await _upsertAlias(profileId, storeKey, rawKeyOf(item.rawText), nameId);
      }
      return txId;
    });
  }

  Future<int> _upsertItemName(int profileId, String name, {String? unit}) async {
    final trimmed = name.trim();
    final normalized = normalizeItemName(trimmed);
    final existing = await (select(itemNames)
          ..where((n) => n.profileId.equals(profileId) & n.normalizedName.equals(normalized)))
        .getSingleOrNull();
    if (existing != null) {
      if (existing.defaultUnit == null && unit != null) {
        await (update(itemNames)..where((n) => n.id.equals(existing.id))).write(
          ItemNamesCompanion(defaultUnit: Value(unit), updatedAt: Value(DateTime.now())),
        );
      }
      return existing.id;
    }
    return into(itemNames).insert(ItemNamesCompanion.insert(
      profileId: profileId,
      name: trimmed,
      normalizedName: normalized,
      defaultUnit: Value(unit),
      createdAt: DateTime.now(),
    ));
  }

  Future<void> _upsertAlias(int profileId, String storeKey, String rawKey, int itemNameId) async {
    final existing = await (select(itemAliases)
          ..where((a) =>
              a.profileId.equals(profileId) &
              a.storeKey.equals(storeKey) &
              a.rawKey.equals(rawKey)))
        .getSingleOrNull();
    if (existing != null) {
      await (update(itemAliases)..where((a) => a.id.equals(existing.id))).write(
        ItemAliasesCompanion(itemNameId: Value(itemNameId), updatedAt: Value(DateTime.now())),
      );
      return;
    }
    await into(itemAliases).insert(ItemAliasesCompanion.insert(
      profileId: profileId,
      storeKey: storeKey,
      rawKey: rawKey,
      itemNameId: itemNameId,
      createdAt: DateTime.now(),
    ));
  }

  /// rawKey -> itemNameId for the keys remembered at [storeKey].
  Future<Map<String, int>> aliasLookup(
      int profileId, String storeKey, List<String> rawKeys) async {
    if (rawKeys.isEmpty) return {};
    final rows = await (select(itemAliases)
          ..where((a) =>
              a.profileId.equals(profileId) &
              a.storeKey.equals(storeKey) &
              a.rawKey.isIn(rawKeys)))
        .get();
    return {for (final r in rows) r.rawKey: r.itemNameId};
  }

  /// itemNameId -> display name, for ids that belong to [profileId].
  Future<Map<int, String>> namesByIds(int profileId, List<int> ids) async {
    if (ids.isEmpty) return {};
    final rows = await (select(itemNames)
          ..where((n) => n.profileId.equals(profileId) & n.id.isIn(ids)))
        .get();
    return {for (final r in rows) r.id: r.name};
  }

  /// Item name rows for [ids] that belong to [profileId], in [ids] order.
  Future<List<ItemName>> itemNamesByIds(int profileId, List<int> ids) async {
    if (ids.isEmpty) return const [];
    final rows = await (select(itemNames)
          ..where((n) => n.profileId.equals(profileId) & n.id.isIn(ids)))
        .get();
    final byId = {for (final r in rows) r.id: r};
    return [for (final id in ids) if (byId[id] != null) byId[id]!];
  }

  /// Item names ordered by most recent purchase date (unpurchased names last).
  Future<List<ItemName>> recentItemNames(int profileId, {int limit = 200}) async {
    final lastDate = transactions.date.max();
    final query = select(itemNames).join([
      leftOuterJoin(transactionItems, transactionItems.itemNameId.equalsExp(itemNames.id)),
      leftOuterJoin(transactions, transactions.id.equalsExp(transactionItems.transactionId)),
    ])
      ..where(itemNames.profileId.equals(profileId))
      ..addColumns([lastDate])
      ..groupBy([itemNames.id])
      ..orderBy([OrderingTerm.desc(lastDate), OrderingTerm.asc(itemNames.name)])
      ..limit(limit);
    final rows = await query.get();
    return rows.map((r) => r.readTable(itemNames)).toList();
  }

  /// Whether [profileId] has any saved receipt line. Reads at most one row.
  Stream<bool> watchHasItems(int profileId) {
    final q = selectOnly(transactionItems)
      ..addColumns([transactionItems.id])
      ..where(transactionItems.profileId.equals(profileId))
      ..limit(1);
    return q.watch().map((rows) => rows.isNotEmpty);
  }

  /// Items with at least one line, filtered by [query], newest purchase first.
  Stream<List<ItemSummary>> watchItemSummaries(int profileId, String query) {
    final needle = normalizeItemName(query);
    final joined = select(transactionItems).join([
      innerJoin(itemNames, itemNames.id.equalsExp(transactionItems.itemNameId)),
      innerJoin(transactions, transactions.id.equalsExp(transactionItems.transactionId)),
      innerJoin(accounts, accounts.id.equalsExp(transactions.accountId)),
    ])
      ..where(transactionItems.profileId.equals(profileId) &
          itemNames.profileId.equals(profileId));
    return joined.watch().map((rows) {
      final byItem = <int, ItemSummary>{};
      for (final r in rows) {
        final item = r.readTable(itemNames);
        if (needle.isNotEmpty && !item.normalizedName.contains(needle)) continue;
        final line = r.readTable(transactionItems);
        final date = r.readTable(transactions).date;
        final currency = r.readTable(accounts).currency;
        final prev = byItem[item.id];
        final isNewer = prev == null || date.isAfter(prev.lastDate);
        byItem[item.id] = ItemSummary(
          item: item,
          lastUnitPrice: isNewer ? line.unitPrice : prev.lastUnitPrice,
          lastUnit: isNewer ? line.unit : prev.lastUnit,
          lastDate: isNewer ? date : prev.lastDate,
          purchaseCount: (prev?.purchaseCount ?? 0) + 1,
          lastCurrency: isNewer ? currency : prev.lastCurrency,
        );
      }
      return byItem.values.toList()..sort((a, b) => b.lastDate.compareTo(a.lastDate));
    });
  }

  /// Purchases of one item, oldest first.
  Future<List<PricePoint>> priceHistory(int profileId, int itemNameId) async {
    final query = select(transactionItems).join([
      innerJoin(transactions, transactions.id.equalsExp(transactionItems.transactionId)),
      innerJoin(accounts, accounts.id.equalsExp(transactions.accountId)),
    ])
      ..where(transactionItems.profileId.equals(profileId) &
          transactionItems.itemNameId.equals(itemNameId))
      ..orderBy([OrderingTerm.asc(transactions.date), OrderingTerm.asc(transactionItems.id)]);
    final rows = await query.get();
    return rows.map((r) {
      final line = r.readTable(transactionItems);
      final tx = r.readTable(transactions);
      return PricePoint(
        date: tx.date,
        unitPrice: line.unitPrice,
        unit: line.unit,
        storeName: tx.storeName,
        transactionId: tx.id,
        quantity: line.quantity,
        currency: r.readTable(accounts).currency,
      );
    }).toList();
  }

  Future<List<TransactionItem>> itemsForTransaction(int transactionId) =>
      (select(transactionItems)
            ..where((i) => i.transactionId.equals(transactionId))
            ..orderBy([(i) => OrderingTerm.asc(i.sortOrder), (i) => OrderingTerm.asc(i.id)]))
          .get();

  /// Edits a line; a rename repoints it (and its alias) to the new canonical name.
  /// An empty [unit] clears the line's unit.
  Future<void> updateItemLine(
    int lineId, {
    String? newName,
    double? quantity,
    String? unit,
    double? unitPrice,
  }) {
    return transaction(() async {
      final line = await (select(transactionItems)..where((i) => i.id.equals(lineId)))
          .getSingle();
      final newUnit = unit == null ? line.unit : (unit.trim().isEmpty ? null : unit.trim());
      var nameId = line.itemNameId;
      final trimmed = newName?.trim();
      if (trimmed != null && trimmed.isNotEmpty) {
        nameId = await _upsertItemName(line.profileId, trimmed, unit: newUnit);
        final tx = await (select(transactions)..where((t) => t.id.equals(line.transactionId)))
            .getSingleOrNull();
        await _upsertAlias(
            line.profileId, storeKeyOf(tx?.storeName), rawKeyOf(line.rawText), nameId);
      }
      final newQty = quantity ?? line.quantity;
      final newPrice = unitPrice ?? line.unitPrice;
      await (update(transactionItems)..where((i) => i.id.equals(lineId))).write(
        TransactionItemsCompanion(
          itemNameId: Value(nameId),
          quantity: Value(newQty),
          unit: unit != null ? Value(newUnit) : const Value.absent(),
          unitPrice: Value(newPrice),
          lineTotal: Value(newQty * newPrice),
          updatedAt: Value(DateTime.now()),
        ),
      );
    });
  }

  Future<void> deleteItemLine(int lineId) =>
      (delete(transactionItems)..where((i) => i.id.equals(lineId))).go();

  Future<List<int>> comparedItemIds(int anchorId) async {
    final rows = await (select(itemComparisons)
          ..where((c) => c.anchorItemNameId.equals(anchorId))
          ..orderBy([(c) => OrderingTerm.asc(c.sortOrder), (c) => OrderingTerm.asc(c.id)]))
        .get();
    return rows.map((r) => r.comparedItemNameId).toList();
  }

  /// Replaces the anchor's comparison set (max 4, no self, no duplicates).
  Future<void> setComparisons(int profileId, int anchorId, List<int> comparedIds) {
    if (comparedIds.length > maxCompared) {
      throw ArgumentError('At most $maxCompared compared items allowed');
    }
    if (comparedIds.contains(anchorId)) {
      throw ArgumentError('An item cannot be compared with itself');
    }
    final ids = comparedIds.toSet().toList();
    return transaction(() async {
      await (delete(itemComparisons)..where((c) => c.anchorItemNameId.equals(anchorId))).go();
      for (var i = 0; i < ids.length; i++) {
        await into(itemComparisons).insert(ItemComparisonsCompanion.insert(
          profileId: profileId,
          anchorItemNameId: anchorId,
          comparedItemNameId: ids[i],
          sortOrder: Value(i),
          createdAt: DateTime.now(),
        ));
      }
    });
  }
}
