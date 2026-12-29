import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/daos/item_dao.dart';
import '../../../../core/providers/database_providers.dart';
import '../../../../core/providers/locale_provider.dart';
import '../../../../core/providers/profile_provider.dart';
import '../../../../core/services/analytics_service.dart';
import '../../../../shared/theme/colors.dart';
import '../../../../shared/widgets/glass_button.dart';
import '../../../../shared/widgets/glass_input.dart';
import '../providers/item_providers.dart';

/// Multi-select of up to [ItemDao.maxCompared] items to chart next to
/// [anchorId]. Saves the set itself; resolves true when it was saved.
Future<bool> showComparePickerSheet(
  BuildContext context, {
  required int anchorId,
  required List<int> selected,
}) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _ComparePickerSheet(anchorId: anchorId, initial: selected),
  );
  return saved ?? false;
}

class _ComparePickerSheet extends ConsumerStatefulWidget {
  final int anchorId;
  final List<int> initial;

  const _ComparePickerSheet({required this.anchorId, required this.initial});

  @override
  ConsumerState<_ComparePickerSheet> createState() =>
      _ComparePickerSheetState();
}

class _ComparePickerSheetState extends ConsumerState<_ComparePickerSheet> {
  late final List<int> _selected = widget.initial
      .where((id) => id != widget.anchorId)
      .take(ItemDao.maxCompared)
      .toList();
  String _query = '';
  bool _saving = false;
  List<ItemSummary>? _last;

  Future<void> _save() async {
    final profileId = ref.read(activeProfileIdProvider);
    if (profileId == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final trans = ref.read(translationsProvider);
    setState(() => _saving = true);
    try {
      await ref
          .read(itemDaoProvider)
          .setComparisons(profileId, widget.anchorId, _selected);
      AnalyticsService.trackItemCompareAdded(count: _selected.length);
      navigator.pop(true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(SnackBar(content: Text(trans.compareSaveFailed)));
    }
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
    final gold = AppColors.themed3(
      context,
      defaultTheme: AppColors.primaryGold,
      dark: AppColors.primaryGold,
      light: AppColors.primaryGoldTextLight,
    );
    final async = ref.watch(itemSummariesProvider(_query));
    if (async.hasValue) _last = async.value;
    final options = (_last ?? const <ItemSummary>[])
        .where((s) => s.item.id != widget.anchorId)
        .toList();
    final full = _selected.length >= ItemDao.maxCompared;

    return Container(
      height: MediaQuery.of(context).size.height * 0.85,
      decoration: BoxDecoration(
        color: AppColors.themed3(
          context,
          defaultTheme: AppColors.bgDarkEnd,
          dark: AppColors.surfaceDark,
          light: AppColors.surfaceLight,
        ),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          trans.comparePickerTitle,
                          style: TextStyle(
                            color: text,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          trans.comparePickerLimit(
                            _selected.length,
                            ItemDao.maxCompared,
                          ),
                          key: const Key('compare-count'),
                          style: TextStyle(color: muted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  GlassButton(
                    key: const Key('compare-save'),
                    text: trans.save,
                    size: GlassButtonSize.small,
                    isLoading: _saving,
                    onPressed: () {
                      if (!_saving) _save();
                    },
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: GlassInput(
                key: const Key('compare-search'),
                hintText: trans.itemsSearchHint,
                prefixIcon: Icons.search,
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            Expanded(
              child: Material(
                type: MaterialType.transparency,
                child: ListView.builder(
                  itemCount: options.length,
                  itemBuilder: (_, i) {
                    final item = options[i].item;
                    final checked = _selected.contains(item.id);
                    final enabled = checked || !full;
                    return CheckboxListTile(
                      key: Key('compare-option-${item.id}'),
                      value: checked,
                      activeColor: gold,
                      checkColor: AppColors.themed3(
                        context,
                        defaultTheme: AppColors.bgDarkEnd,
                        dark: AppColors.surfaceDark,
                        light: AppColors.surfaceLight,
                      ),
                      side: BorderSide(color: muted),
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(
                        item.name,
                        style: TextStyle(color: enabled ? text : muted),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onChanged: enabled
                          ? (v) => setState(() {
                              if (v == true) {
                                _selected.add(item.id);
                              } else {
                                _selected.remove(item.id);
                              }
                            })
                          : null,
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
