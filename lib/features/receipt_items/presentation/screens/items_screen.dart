import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/database/daos/item_dao.dart';
import '../../../../core/providers/database_providers.dart';
import '../../../../core/providers/locale_provider.dart';
import '../../../../core/providers/profile_provider.dart';
import '../../../../core/providers/service_providers.dart';
import '../../../../shared/theme/colors.dart';
import '../../../../shared/widgets/glass_card.dart';
import '../../../../shared/widgets/glass_input.dart';
import '../providers/item_providers.dart';
import '../widgets/item_price_chart.dart';
import 'item_detail_screen.dart';

/// Compact "Items" link that opens [ItemsScreen]. Premium users and anyone who already has items get
/// straight in (expired premium keeps viewing); others see the premium gate.
class ItemsEntryButton extends ConsumerWidget {
  const ItemsEntryButton({super.key});

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    final navigator = Navigator.of(context);
    var allowed = ref.read(premiumStatusProvider);
    if (!allowed) {
      // Expired premium keeps viewing items saved while premium.
      final profileId = ref.read(activeProfileIdProvider);
      if (profileId != null) {
        final items = await ref
            .read(itemDaoProvider)
            .watchItemSummaries(profileId, '')
            .first;
        allowed = items.isNotEmpty;
      }
    }
    if (!allowed) {
      if (!context.mounted) return;
      allowed = await ref.read(itemsPremiumGateProvider)(context, ref);
    }
    if (!allowed || !context.mounted) return;
    navigator.push(
      MaterialPageRoute<void>(builder: (_) => const ItemsScreen()),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(itemsFeatureVisibleProvider)) return const SizedBox.shrink();
    final trans = ref.watch(translationsProvider);
    final color = AppColors.themed3(
      context,
      defaultTheme: AppColors.primaryGold,
      dark: AppColors.primaryGold,
      light: AppColors.primaryGoldTextLight,
    );
    return TextButton.icon(
      key: const Key('items-entry'),
      style: TextButton.styleFrom(
        foregroundColor: color,
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
      icon: const Icon(Icons.shopping_basket_outlined, size: 18),
      label: Text(
        trans.itemsTitle,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
      onPressed: () => _open(context, ref),
    );
  }
}

/// Searchable list of every item bought, newest purchase first.
class ItemsScreen extends ConsumerStatefulWidget {
  const ItemsScreen({super.key});

  @override
  ConsumerState<ItemsScreen> createState() => _ItemsScreenState();
}

class _ItemsScreenState extends ConsumerState<ItemsScreen> {
  final _search = TextEditingController();
  String _query = '';
  // Shown while the next query loads, so typing doesn't flash a spinner.
  List<ItemSummary>? _last;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final trans = ref.watch(translationsProvider);
    final text = AppColors.adaptiveText(context);
    final muted = AppColors.adaptiveText(
      context,
      darkText: AppColors.textSecondary,
      lightText: AppColors.textSecondaryLight,
    );
    final async = ref.watch(itemSummariesProvider(_query));
    final items = async.valueOrNull ?? _last;
    if (async.hasValue) _last = async.value;

    Widget body;
    if (async.hasError && items == null) {
      body = _Message(text: trans.itemsLoadFailed, color: muted);
    } else if (items == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (items.isEmpty) {
      body = _Message(
        text: _query.trim().isEmpty ? trans.itemsEmpty : trans.itemsNoMatch,
        color: muted,
      );
    } else {
      body = ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (_, i) => _ItemRow(summary: items[i]),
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
                        trans.itemsTitle,
                        style: TextStyle(
                          color: text,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: GlassInput(
                  key: const Key('items-search'),
                  controller: _search,
                  hintText: trans.itemsSearchHint,
                  prefixIcon: Icons.search,
                  textInputAction: TextInputAction.search,
                  onChanged: (v) => setState(() => _query = v),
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

class _ItemRow extends ConsumerWidget {
  final ItemSummary summary;

  const _ItemRow({required this.summary});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trans = ref.watch(translationsProvider);
    final locale = ref.watch(localeProvider).languageCode;
    final showDecimal = ref.watch(showDecimalProvider);
    final text = AppColors.adaptiveText(context);
    final muted = AppColors.adaptiveText(
      context,
      darkText: AppColors.textSecondary,
      lightText: AppColors.textSecondaryLight,
    );
    final unit = summary.lastUnit;
    final price = formatItemPrice(
      summary.lastUnitPrice,
      summary.lastCurrency,
      showDecimal,
    );

    return GlassCard(
      key: Key('item-row-${summary.item.id}'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      borderRadius: 16,
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ItemDetailScreen(itemId: summary.item.id),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  summary.item.name,
                  style: TextStyle(
                    color: text,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  '${trans.itemsLastBought(DateFormat.yMMMd(locale).format(summary.lastDate))}'
                  ' · ${trans.itemsPurchaseCount(summary.purchaseCount)}',
                  style: TextStyle(color: muted, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            unit == null || unit.isEmpty ? price : '$price / $unit',
            style: TextStyle(
              color: text,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  final String text;
  final Color color;

  const _Message({required this.text, required this.color});

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(color: color, fontSize: 14),
      ),
    ),
  );
}
