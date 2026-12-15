import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/models/enums.dart';
import '../../../../core/providers/database_providers.dart';
import '../../../../core/providers/locale_provider.dart';
import '../../../../core/providers/profile_provider.dart';
import '../../../../shared/theme/colors.dart';
import '../../../../shared/utils/formatters.dart';
import '../../../../shared/widgets/glass_card.dart';
import '../providers/item_providers.dart';
import '../providers/receipt_providers.dart';
import 'edit_item_line_sheet.dart';
import 'item_price_chart.dart';

/// Receipt photo and line items of a saved transaction, editable in place.
/// Renders nothing for transactions without items or a photo. Editing items
/// never changes the transaction amount.
class TransactionItemsSection extends ConsumerWidget {
  final int transactionId;
  final Currency currency;
  final String? photoPath;

  const TransactionItemsSection({
    super.key,
    required this.transactionId,
    required this.currency,
    this.photoPath,
  });

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    TransactionItemLine item,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final trans = ref.read(translationsProvider);
    final dao = ref.read(itemDaoProvider);
    final result = await showEditItemLineSheet(
      context,
      line: item.line,
      name: item.name,
      currency: currency,
    );
    if (result == null) return;
    try {
      switch (result) {
        case ItemLineUpdate():
          await dao.updateItemLine(
            item.line.id,
            newName: result.newName,
            quantity: result.quantity,
            unit: result.unit,
            unitPrice: result.unitPrice,
          );
        case ItemLineDelete():
          await dao.deleteItemLine(item.line.id);
      }
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(trans.itemLineSaveFailed)));
    }
    if (!context.mounted) return;
    ref.invalidate(transactionItemsProvider(transactionId));
    ref.invalidate(comparisonSeriesProvider);
    ref.invalidate(recentItemNamesProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trans = ref.watch(translationsProvider);
    final showDecimal = ref.watch(showDecimalProvider);
    final items =
        ref.watch(transactionItemsProvider(transactionId)).valueOrNull ??
        const <TransactionItemLine>[];
    if (items.isEmpty && photoPath == null) return const SizedBox.shrink();

    final text = AppColors.adaptiveText(context);
    final muted = AppColors.adaptiveText(
      context,
      darkText: AppColors.textSecondary,
      lightText: AppColors.textSecondaryLight,
    );

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: GlassCard(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        borderRadius: 16,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (photoPath != null) _ReceiptPhoto(relPath: photoPath!),
            if (items.isNotEmpty) ...[
              if (photoPath != null) const SizedBox(height: 12),
              Text(
                trans.reviewItemsHeader(items.length),
                style: TextStyle(
                  color: text,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              for (final item in items)
                _LineRow(
                  key: Key('tx-item-${item.line.id}'),
                  item: item,
                  priceLine: _priceLine(item, showDecimal),
                  textColor: text,
                  mutedColor: muted,
                  editTooltip: trans.reviewEditItem,
                  onEdit: () => _edit(context, ref, item),
                ),
              Padding(
                padding: const EdgeInsets.only(right: 8, bottom: 4),
                child: Text(
                  trans.transactionItemsAmountNote,
                  style: TextStyle(color: muted, fontSize: 11),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _priceLine(TransactionItemLine item, bool showDecimal) {
    final l = item.line;
    final q = l.quantity;
    final qty = q == q.roundToDouble()
        ? q.toInt().toString()
        : Formatters.formatNumber(q);
    final unit = l.unit == null || l.unit!.isEmpty ? '' : ' ${l.unit}';
    final unitPrice = formatItemPrice(l.unitPrice, currency, showDecimal);
    if (q == 1) return '1$unit × $unitPrice';
    return '$qty$unit × $unitPrice = ${formatItemPrice(l.lineTotal, currency, showDecimal)}';
  }
}

class _LineRow extends StatelessWidget {
  final TransactionItemLine item;
  final String priceLine;
  final Color textColor;
  final Color mutedColor;
  final String editTooltip;
  final VoidCallback onEdit;

  const _LineRow({
    super.key,
    required this.item,
    required this.priceLine,
    required this.textColor,
    required this.mutedColor,
    required this.editTooltip,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  style: TextStyle(
                    color: textColor,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  priceLine,
                  style: TextStyle(color: mutedColor, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
        IconButton(
          key: Key('tx-item-edit-${item.line.id}'),
          tooltip: editTooltip,
          icon: Icon(Icons.edit_outlined, size: 18, color: mutedColor),
          onPressed: onEdit,
        ),
      ],
    );
  }
}

/// Thumbnail of the receipt photo; tap for full screen. Photos live only on
/// the device that scanned them, so a restored backup shows a note instead.
class _ReceiptPhoto extends ConsumerStatefulWidget {
  final String relPath;

  const _ReceiptPhoto({required this.relPath});

  @override
  ConsumerState<_ReceiptPhoto> createState() => _ReceiptPhotoState();
}

class _ReceiptPhotoState extends ConsumerState<_ReceiptPhoto> {
  late Future<File?> _file = _resolve();

  Future<File?> _resolve() =>
      ref.read(receiptPhotoStoreProvider).resolve(widget.relPath);

  @override
  void didUpdateWidget(covariant _ReceiptPhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.relPath != widget.relPath) _file = _resolve();
  }

  @override
  Widget build(BuildContext context) {
    final trans = ref.watch(translationsProvider);
    final muted = AppColors.adaptiveText(
      context,
      darkText: AppColors.textSecondary,
      lightText: AppColors.textSecondaryLight,
    );
    return FutureBuilder<File?>(
      future: _file,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const SizedBox(height: 56);
        }
        final file = snap.data;
        if (file == null) {
          return Row(
            key: const Key('receipt-photo-missing'),
            children: [
              Icon(Icons.image_not_supported_outlined, size: 18, color: muted),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  trans.receiptPhotoMissing,
                  style: TextStyle(color: muted, fontSize: 12),
                ),
              ),
            ],
          );
        }
        return InkWell(
          key: const Key('receipt-photo-thumb'),
          borderRadius: BorderRadius.circular(10),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  _FullScreenPhoto(file: file, title: trans.receiptPhotoTitle),
            ),
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.file(
                  file,
                  width: 56,
                  height: 56,
                  fit: BoxFit.cover,
                  cacheWidth: 168,
                  errorBuilder: (_, _, _) =>
                      Icon(Icons.receipt_long, size: 40, color: muted),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  trans.receiptPhotoTitle,
                  style: TextStyle(color: AppColors.adaptiveText(context)),
                ),
              ),
              Icon(Icons.open_in_full, size: 18, color: muted),
              const SizedBox(width: 8),
            ],
          ),
        );
      },
    );
  }
}

class _FullScreenPhoto extends StatelessWidget {
  final File file;
  final String title;

  const _FullScreenPhoto({required this.file, required this.title});

  @override
  Widget build(BuildContext context) {
    final text = AppColors.adaptiveText(context);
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
                        title,
                        style: TextStyle(
                          color: text,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: InteractiveViewer(
                  minScale: 1,
                  maxScale: 5,
                  child: Center(child: Image.file(file)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
