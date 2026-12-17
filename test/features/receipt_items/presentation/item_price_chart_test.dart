import 'package:drift/native.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:rich_together/core/database/database.dart';
import 'package:rich_together/core/localization/translations_en.dart';
import 'package:rich_together/core/localization/translations_id.dart';
import 'package:rich_together/core/models/enums.dart';
import 'package:rich_together/features/receipt_items/presentation/providers/item_providers.dart';
import 'package:rich_together/features/receipt_items/presentation/widgets/item_price_chart.dart';
import 'package:rich_together/shared/theme/app_theme_mode.dart';
import 'package:rich_together/shared/theme/colors.dart';

import 'item_test_helpers.dart';

void main() {
  setUpAll(() => initializeDateFormatting());

  late AppDatabase db;
  late FakeItemDao dao;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    dao = FakeItemDao(db, names: const [], history: const {});
  });

  tearDown(() => db.close());

  group('compactAxisLabel', () {
    test('English keeps K / M / B', () {
      final en = AppTranslationsEn();
      expect(compactAxisLabel(950, en, 'en'), '950');
      expect(compactAxisLabel(82000, en, 'en'), '82K');
      expect(compactAxisLabel(1500000, en, 'en'), '1.5M');
      expect(compactAxisLabel(2000000000, en, 'en'), '2B');
    });

    test('Indonesian uses rb / jt / M with a decimal comma', () {
      final id = AppTranslationsId();
      expect(compactAxisLabel(950, id, 'id'), '950');
      expect(compactAxisLabel(82000, id, 'id'), '82rb');
      expect(compactAxisLabel(1500000, id, 'id'), '1,5jt');
      expect(compactAxisLabel(2000000000, id, 'id'), '2M');
    });
  });

  final telur = ItemSeries(
    item: itemName(1, 'Telur Ayam Negeri 10S'),
    points: [
      point(DateTime(2026, 9, 1), 75000, txId: 1),
      point(DateTime(2026, 10, 1), 80000, txId: 2),
      point(DateTime(2026, 11, 1), 82000, txId: 3, store: 'Indomaret'),
    ],
  );
  final susu = ItemSeries(
    item: itemName(2, 'Susu UHT 1L', unit: 'L'),
    points: [
      point(DateTime(2026, 9, 15), 19000, unit: 'L'),
      point(DateTime(2026, 11, 20), 18500, unit: 'L'),
    ],
  );

  LineChartData chartData(WidgetTester tester) =>
      tester.widget<LineChart>(find.byType(LineChart)).data;

  Future<void> pumpChart(
    WidgetTester tester,
    List<ItemSeries> series, {
    AppThemeMode theme = AppThemeMode.defaultTheme,
  }) => pumpItemApp(
    tester,
    dao: dao,
    theme: theme,
    child: Scaffold(
      body: SingleChildScrollView(child: ItemPriceChart(series: series)),
    ),
  );

  test('changePct is computed first-to-last', () {
    expect(telur.changePct, closeTo(9.333, 0.001));
    expect(formatChangePct(telur.changePct), '+9%');
    expect(formatChangePct(-4.6), '-5%');
    expect(formatChangePct(0), '0%');
    expect(formatChangePct(null), isNull);
  });

  test('changePct is null across currencies or from a zero price', () {
    final mixed = ItemSeries(
      item: itemName(3, 'Kopi'),
      points: [
        point(DateTime(2026, 1, 1), 10000),
        point(DateTime(2026, 2, 1), 3, currency: Currency.sgd),
      ],
    );
    final free = ItemSeries(
      item: itemName(4, 'Sample'),
      points: [point(DateTime(2026, 1, 1), 0), point(DateTime(2026, 2, 1), 5)],
    );
    expect(mixed.changePct, isNull);
    expect(free.changePct, isNull);
  });

  testWidgets('summary row shows name, change and first to latest price', (
    tester,
  ) async {
    await pumpItemApp(
      tester,
      dao: dao,
      child: Scaffold(
        body: ItemSeriesSummaryRow(series: telur, color: AppColors.primaryGold),
      ),
    );
    expect(find.text('Telur Ayam Negeri 10S'), findsOneWidget);
    expect(find.text('+9%'), findsOneWidget);
    expect(find.text('Rp 75.000 → Rp 82.000'), findsOneWidget);
  });

  testWidgets('single purchase renders a dot and no % change', (tester) async {
    final single = ItemSeries(
      item: itemName(5, 'Beras 5kg', unit: 'kg'),
      points: [point(DateTime(2026, 12, 1), 68000, unit: 'kg')],
    );
    expect(single.changePct, isNull);

    await pumpChart(tester, [single]);

    final bar = chartData(tester).lineBarsData.single;
    expect(bar.spots, hasLength(1));
    expect(bar.dotData.show, isTrue);
    expect(tester.takeException(), isNull);

    await pumpItemApp(
      tester,
      dao: dao,
      child: Scaffold(
        body: ItemSeriesSummaryRow(
          series: single,
          color: AppColors.primaryGold,
        ),
      ),
    );
    expect(find.textContaining('%'), findsNothing);
    expect(find.text('Rp 68.000'), findsOneWidget);
  });

  testWidgets('X is the date in ms and Y the unit price', (tester) async {
    await pumpChart(tester, [telur]);
    final spots = chartData(tester).lineBarsData.single.spots;
    expect(spots.first.x, DateTime(2026, 9, 1).millisecondsSinceEpoch);
    expect(spots.map((s) => s.y), [75000, 80000, 82000]);
  });

  testWidgets('tooltip shows price, date and store', (tester) async {
    await pumpChart(tester, [telur]);
    final data = chartData(tester);
    final bar = data.lineBarsData.single;
    final items = data.lineTouchData.touchTooltipData.getTooltipItems([
      LineBarSpot(bar, 0, bar.spots[2]),
    ]);
    final text =
        items.single!.text +
        (items.single!.children ?? const [])
            .map((s) => s.text ?? '')
            .join();
    expect(text, contains('Rp 82.000'));
    expect(text, contains('Indomaret'));
    expect(text, contains('2026'));
  });

  testWidgets('legend shows name and unit', (tester) async {
    await pumpChart(tester, [telur, susu]);
    expect(find.text('Telur Ayam Negeri 10S'), findsOneWidget);
    expect(find.text('Susu UHT 1L (L)'), findsOneWidget);
    expect(find.byKey(const Key('chart-mixed-currency')), findsNothing);
  });

  testWidgets('mixed currencies show a notice', (tester) async {
    final sgd = ItemSeries(
      item: itemName(6, 'Milo'),
      points: [point(DateTime(2026, 10, 1), 6.5, currency: Currency.sgd)],
    );
    await pumpChart(tester, [telur, sgd]);
    expect(find.byKey(const Key('chart-mixed-currency')), findsOneWidget);
  });

  for (final theme in AppThemeMode.values) {
    testWidgets('chart renders in ${theme.name}', (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

      await pumpChart(tester, [telur, susu], theme: theme);

      expect(tester.takeException(), isNull);
      final palette = theme == AppThemeMode.light
          ? AppColors.chartSeriesLight
          : AppColors.chartSeries;
      expect(chartData(tester).lineBarsData.map((b) => b.color), [
        palette[0],
        palette[1],
      ]);
    });
  }
}
