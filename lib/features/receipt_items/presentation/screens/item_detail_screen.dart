import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/database/daos/item_dao.dart';
import '../../../../core/providers/database_providers.dart';
import '../../../../core/providers/locale_provider.dart';
import '../../../../core/providers/profile_provider.dart';
import '../../../../shared/theme/colors.dart';
import '../../../../shared/utils/formatters.dart';
import '../../../../shared/widgets/glass_button.dart';
import '../../../../shared/widgets/glass_card.dart';
import '../providers/item_providers.dart';
import '../widgets/compare_picker_sheet.dart';
import '../widgets/item_price_chart.dart';

/// Price history of one item, optionally charted against up to 4 others.
class ItemDetailScreen extends ConsumerWidget {
  final int itemId;

  const ItemDetailScreen({super.key, required this.itemId});

  Future<void> _removeCompared(
    BuildContext context,
    WidgetRef ref,
    List<ItemSeries> series,
    int removeId,
  ) async {
    final profileId = ref.read(activeProfileIdProvider);
    if (profileId == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final trans = ref.read(translationsProvider);
    final remaining = [
      for (final s in series.skip(1))
        if (s.item.id != removeId) s.item.id,
    ];
    try {
      await ref
          .read(itemDaoProvider)
          .setComparisons(profileId, itemId, remaining);
      if (context.mounted) ref.invalidate(comparisonSeriesProvider(itemId));
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(trans.compareSaveFailed)));
    }
  }

  Future<void> _pickCompared(
    BuildContext context,
    WidgetRef ref,
    List<ItemSeries> series,
  ) async {
    final saved = await showComparePickerSheet(
      context,
      anchorId: itemId,
      selected: [for (final s in series.skip(1)) s.item.id],
    );
    if (saved && context.mounted) {
      ref.invalidate(comparisonSeriesProvider(itemId));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trans = ref.watch(translationsProvider);
    final text = AppColors.adaptiveText(context);
    final muted = AppColors.adaptiveText(
      context,
      darkText: AppColors.textSecondary,
      lightText: AppColors.textSecondaryLight,
    );
    final async = ref.watch(comparisonSeriesProvider(itemId));
    final series = async.valueOrNull;
    final anchor = series != null && series.isNotEmpty ? series.first : null;
    final palette = AppColors.chartSeriesFor(context);

    Widget body;
    if (async.hasError && series == null) {
      body = Center(
        child: Text(trans.itemsLoadFailed, style: TextStyle(color: muted)),
      );
    } else if (series == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (anchor == null || anchor.points.isEmpty) {
      body = Center(
        child: Text(trans.itemsEmpty, style: TextStyle(color: muted)),
      );
    } else {
      final purchases = anchor.points.reversed.toList();
      body = ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          GlassCard(
            padding: const EdgeInsets.fromLTRB(8, 16, 16, 12),
            borderRadius: 20,
            child: ItemPriceChart(series: series),
          ),
          const SizedBox(height: 12),
          GlassCard(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            borderRadius: 20,
            child: Column(
              children: [
                for (var i = 0; i < series.length; i++)
                  ItemSeriesSummaryRow(
                    key: Key('series-summary-${series[i].item.id}'),
                    series: series[i],
                    color: palette[i % palette.length],
                    removeTooltip: trans.itemRemoveCompare,
                    onRemove: i == 0
                        ? null
                        : () => _removeCompared(
                            context,
                            ref,
                            series,
                            series[i].item.id,
                          ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: GlassButton(
              key: const Key('item-compare'),
              text: trans.itemCompareWith,
              icon: Icons.add,
              size: GlassButtonSize.small,
              isPrimary: false,
              onPressed: () => _pickCompared(context, ref, series),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            trans.itemPurchases,
            style: TextStyle(
              color: text,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < purchases.length; i++) ...[
            _PurchaseRow(
              key: Key('purchase-row-$i'),
              point: purchases[i],
              onTap: () async {
                await ref.read(itemTransactionOpenerProvider)(
                  context,
                  purchases[i].transactionId,
                );
                if (context.mounted) {
                  ref.invalidate(comparisonSeriesProvider(itemId));
                }
              },
            ),
            const SizedBox(height: 8),
          ],
        ],
      );
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Container(
        decoration: BoxDecoration(
          gradient: AppColors.backgroundGradient(context),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 16, 0),
                child: Row(
                  children: [
                    IconButton(
                      icon: Icon(Icons.arrow_back, color: text),
                      onPressed: () => Navigator.pop(context),
                    ),
                    Expanded(
                      child: Text(
                        anchor?.item.name ?? trans.itemsTitle,
                        style: TextStyle(
                          color: text,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(child: body),
            ],
          ),
        ),
      ),
    );
  }
}

class _PurchaseRow extends ConsumerWidget {
  final PricePoint point;
  final VoidCallback onTap;

  const _PurchaseRow({super.key, required this.point, required this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = ref.watch(localeProvider).languageCode;
    final showDecimal = ref.watch(showDecimalProvider);
    final text = AppColors.adaptiveText(context);
    final muted = AppColors.adaptiveText(
      context,
      darkText: AppColors.textSecondary,
      lightText: AppColors.textSecondaryLight,
    );
    final q = point.quantity;
    final qty = q == q.roundToDouble()
        ? q.toInt().toString()
        : Formatters.formatNumber(q);
    final unit = point.unit == null || point.unit!.isEmpty
        ? ''
        : ' ${point.unit}';
    final store = point.storeName;

    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      borderRadius: 16,
      onTap: onTap,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  DateFormat.yMMMd(locale).format(point.date),
                  style: TextStyle(
                    color: text,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (store != null && store.isNotEmpty)
                  Text(
                    store,
                    style: TextStyle(color: muted, fontSize: 12),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            '$qty$unit × ${formatItemPrice(point.unitPrice, point.currency, showDecimal)}',
            style: TextStyle(color: text, fontSize: 13),
          ),
          Icon(Icons.chevron_right, size: 18, color: muted),
        ],
      ),
    );
  }
}
