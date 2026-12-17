import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rich_together/core/database/daos/item_dao.dart';
import 'package:rich_together/core/database/database.dart';
import 'package:rich_together/core/localization/app_translations.dart';
import 'package:rich_together/core/localization/translations_en.dart';
import 'package:rich_together/core/models/enums.dart';
import 'package:rich_together/core/providers/database_providers.dart';
import 'package:rich_together/core/providers/locale_provider.dart';
import 'package:rich_together/core/providers/profile_provider.dart';
import 'package:rich_together/shared/theme/app_theme_mode.dart';
import 'package:rich_together/shared/theme/theme_provider_widget.dart';

ItemName itemName(int id, String name, {String? unit}) => ItemName(
  id: id,
  profileId: 1,
  name: name,
  normalizedName: name.toLowerCase(),
  defaultUnit: unit,
  createdAt: DateTime(2026),
  isSynced: false,
);

PricePoint point(
  DateTime date,
  double price, {
  int txId = 1,
  String? store = 'Superindo',
  String? unit,
  double quantity = 1,
  Currency currency = Currency.idr,
}) => PricePoint(
  date: date,
  unitPrice: price,
  unit: unit,
  storeName: store,
  transactionId: txId,
  quantity: quantity,
  currency: currency,
);

/// In-memory stand-in for the item queries (real Drift queries don't
/// complete under the widget tester's fake clock).
class FakeItemDao extends ItemDao {
  FakeItemDao(super.db, {required this.names, required this.history});

  final List<ItemName> names;
  final Map<int, List<PricePoint>> history;
  final Map<int, List<int>> comparisons = {};
  final setCalls = <(int, List<int>)>[];

  @override
  Stream<List<ItemSummary>> watchItemSummaries(int profileId, String query) {
    final needle = query.trim().toLowerCase();
    final out = <ItemSummary>[];
    for (final n in names) {
      final points = history[n.id] ?? const [];
      if (points.isEmpty) continue;
      if (needle.isNotEmpty && !n.normalizedName.contains(needle)) continue;
      out.add(
        ItemSummary(
          item: n,
          lastUnitPrice: points.last.unitPrice,
          lastUnit: points.last.unit,
          lastDate: points.last.date,
          purchaseCount: points.length,
          lastCurrency: points.last.currency,
        ),
      );
    }
    return Stream.value(out);
  }

  @override
  Future<List<PricePoint>> priceHistory(int profileId, int itemNameId) async =>
      history[itemNameId] ?? const [];

  @override
  Future<List<int>> comparedItemIds(int anchorId) async =>
      comparisons[anchorId] ?? const [];

  @override
  Future<List<ItemName>> itemNamesByIds(int profileId, List<int> ids) async => [
    for (final id in ids) ...names.where((n) => n.id == id),
  ];

  @override
  Future<void> setComparisons(
    int profileId,
    int anchorId,
    List<int> comparedIds,
  ) async {
    setCalls.add((anchorId, List.of(comparedIds)));
    comparisons[anchorId] = List.of(comparedIds);
  }
}

Future<void> pumpItemApp(
  WidgetTester tester, {
  required Widget child,
  required ItemDao dao,
  AppTranslations? trans,
  String locale = 'en',
  AppThemeMode theme = AppThemeMode.defaultTheme,
  List<Override> overrides = const [],
  bool settle = true,
  int profileId = 1,
  ThemeData? themeData,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        translationsProvider.overrideWithValue(trans ?? AppTranslationsEn()),
        localeProvider.overrideWithValue(Locale(locale)),
        activeProfileIdProvider.overrideWithValue(profileId),
        cardShadowProvider.overrideWithValue(false),
        showDecimalProvider.overrideWithValue(false),
        defaultCurrencyProvider.overrideWithValue(Currency.idr),
        itemDaoProvider.overrideWithValue(dao),
        ...overrides,
      ],
      child: MaterialApp(
        theme: themeData,
        builder: (context, nav) =>
            AppThemeProvider(themeMode: theme, child: nav!),
        home: child,
      ),
    ),
  );
  if (settle) await tester.pumpAndSettle();
}
