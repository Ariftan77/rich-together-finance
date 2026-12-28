import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/daos/item_dao.dart';
import '../../../../core/database/database.dart';
import '../../../../core/providers/database_providers.dart';
import '../../../../core/providers/locale_provider.dart';
import '../../../../core/providers/profile_provider.dart';
import '../../../../shared/theme/app_page_transitions.dart';
import '../../../../shared/widgets/premium_gate_modal.dart';
import '../../../transactions/presentation/screens/transaction_entry_screen.dart';
import 'receipt_providers.dart';

/// Whether the active profile has any saved receipt line.
final hasAnyItemsProvider = StreamProvider.autoDispose<bool>((ref) {
  final profileId = ref.watch(activeProfileIdProvider);
  if (profileId == null) return Stream.value(false);
  return ref.watch(itemDaoProvider).watchHasItems(profileId);
});

/// Item entry points (the Items button, the backup note) show while the
/// `receipt_scan_enabled` switch is on, or when the profile already has items,
/// so turning the switch off later never hides a user's price history.
final itemsFeatureVisibleProvider = Provider.autoDispose<bool>((ref) {
  if (ref.watch(receiptScanFlagProvider)) return true;
  return ref.watch(hasAnyItemsProvider).value ?? false;
});

/// Items with at least one purchase whose name contains [query].
final itemSummariesProvider = StreamProvider.autoDispose
    .family<List<ItemSummary>, String>((ref, query) {
      final profileId = ref.watch(activeProfileIdProvider);
      if (profileId == null) return Stream.value(const []);
      return ref.watch(itemDaoProvider).watchItemSummaries(profileId, query);
    });

/// One line on the price chart: an item and its purchases, oldest first.
class ItemSeries {
  final ItemName item;
  final List<PricePoint> points;

  /// First-to-latest unit price change in percent; null with fewer than two
  /// purchases, a zero first price, or purchases in different currencies.
  final double? changePct;

  ItemSeries({required this.item, required this.points})
    : changePct = _changePct(points);

  static double? _changePct(List<PricePoint> points) {
    if (points.length < 2) return null;
    final first = points.first;
    final last = points.last;
    if (first.unitPrice == 0 || first.currency != last.currency) return null;
    return (last.unitPrice - first.unitPrice) / first.unitPrice * 100;
  }
}

/// The anchor item followed by up to [ItemDao.maxCompared] compared items.
final comparisonSeriesProvider = FutureProvider.autoDispose
    .family<List<ItemSeries>, int>((ref, anchorId) async {
      final profileId = ref.watch(activeProfileIdProvider);
      if (profileId == null) return const [];
      final dao = ref.watch(itemDaoProvider);
      final compared = (await dao.comparedItemIds(
        anchorId,
      )).where((id) => id != anchorId).toSet().take(ItemDao.maxCompared);
      final names = await dao.itemNamesByIds(profileId, [
        anchorId,
        ...compared,
      ]);
      // Unknown anchor (deleted or another profile's): never promote a
      // compared item into the anchor slot.
      if (names.isEmpty || names.first.id != anchorId) return const [];
      return [
        for (final name in names)
          ItemSeries(
            item: name,
            points: await dao.priceHistory(profileId, name.id),
          ),
      ];
    });

/// A saved receipt line with its current canonical name.
class TransactionItemLine {
  final TransactionItem line;
  final String name;

  const TransactionItemLine({required this.line, required this.name});
}

/// Lines of one transaction, in receipt order.
final transactionItemsProvider = FutureProvider.autoDispose
    .family<List<TransactionItemLine>, int>((ref, transactionId) async {
      final profileId = ref.watch(activeProfileIdProvider);
      if (profileId == null) return const [];
      final dao = ref.watch(itemDaoProvider);
      final lines = (await dao.itemsForTransaction(
        transactionId,
      )).where((l) => l.profileId == profileId).toList();
      final names = await dao.namesByIds(
        profileId,
        lines.map((l) => l.itemNameId).toSet().toList(),
      );
      return [
        for (final l in lines)
          TransactionItemLine(line: l, name: names[l.itemNameId] ?? l.rawText),
      ];
    });

/// Names offered when renaming a line, most recently bought first.
final recentItemNamesProvider = FutureProvider.autoDispose<List<ItemName>>((
  ref,
) {
  final profileId = ref.watch(activeProfileIdProvider);
  if (profileId == null) return Future.value(const []);
  return ref.watch(itemDaoProvider).recentItemNames(profileId);
});

/// Shows the premium gate for item prices; resolves true after a purchase.
final itemsPremiumGateProvider =
    Provider<Future<bool> Function(BuildContext, WidgetRef)>(
      (ref) => (context, widgetRef) {
        final trans = widgetRef.read(translationsProvider);
        return showPremiumGateModal(
          context,
          widgetRef,
          title: trans.itemsPremiumTitle,
          description: trans.itemsPremiumDesc,
          icon: Icons.show_chart,
        );
      },
    );

/// Edit-mode route for the transaction a purchase belongs to.
Route<void> transactionEntryRoute(int transactionId) => AppRoutes.modal<void>(
  builder: (_) => TransactionEntryScreen(transactionId: transactionId),
);

/// Opens a purchase's transaction; overridable in tests.
final itemTransactionOpenerProvider =
    Provider<Future<void> Function(BuildContext, int)>(
      (ref) =>
          (context, transactionId) =>
              Navigator.of(context).push(transactionEntryRoute(transactionId)),
    );
