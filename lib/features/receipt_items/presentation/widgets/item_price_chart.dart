import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/database/daos/item_dao.dart';
import '../../../../core/localization/app_translations.dart';
import '../../../../core/models/enums.dart';
import '../../../../core/providers/locale_provider.dart';
import '../../../../core/providers/profile_provider.dart';
import '../../../../shared/theme/colors.dart';
import '../../../../shared/utils/formatters.dart';
import '../providers/item_providers.dart';

/// `+9%` / `-5%` / `0%`; null when there is no change to show.
String? formatChangePct(double? pct) {
  if (pct == null) return null;
  final rounded = pct.round();
  if (rounded > 0) return '+$rounded%';
  return '$rounded%';
}

/// Money with the currency symbol; cents appear whenever the price has them.
String formatItemPrice(double value, Currency currency, bool showDecimal) =>
    '${currency.symbol} ${Formatters.formatCurrency(value, currency: currency, showDecimal: showDecimal || value != value.roundToDouble())}';

/// Axis labels only need magnitude: 82000 -> 82K (EN) / 82rb (ID).
String compactAxisLabel(double value, AppTranslations trans, String locale) {
  final abs = value.abs();
  final decimalSep = locale == 'id' ? ',' : '.';
  String trim(double v) => (v - v.roundToDouble()).abs() < 0.05
      ? v.round().toString()
      : v.toStringAsFixed(1).replaceFirst('.', decimalSep);
  if (abs >= 1e9) return '${trim(value / 1e9)}${trans.axisBillionSuffix}';
  if (abs >= 1e6) return '${trim(value / 1e6)}${trans.axisMillionSuffix}';
  if (abs >= 1e3) return '${trim(value / 1e3)}${trans.axisThousandSuffix}';
  return trim(value);
}

/// Unit price over time, one line per item (anchor first).
class ItemPriceChart extends ConsumerWidget {
  final List<ItemSeries> series;

  const ItemPriceChart({super.key, required this.series});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trans = ref.watch(translationsProvider);
    final locale = ref.watch(localeProvider).languageCode;
    final showDecimal = ref.watch(showDecimalProvider);
    final palette = AppColors.chartSeriesFor(context);
    final text = AppColors.adaptiveText(context);
    final muted = AppColors.adaptiveText(
      context,
      darkText: AppColors.textSecondary,
      lightText: AppColors.textSecondaryLight,
    );
    final grid = AppColors.adaptiveText(
      context,
      darkText: AppColors.glassBorder,
      lightText: AppColors.glassBorderLight,
    );
    final dotStroke = AppColors.themed3(
      context,
      defaultTheme: AppColors.bgDarkEnd,
      dark: AppColors.cardDark,
      light: AppColors.surfaceLight,
    );

    final plotted = [
      for (var i = 0; i < series.length; i++)
        if (series[i].points.isNotEmpty) (index: i, series: series[i]),
    ];
    final currencies = {
      for (final s in series)
        for (final p in s.points) p.currency,
    };

    final all = [for (final s in plotted) ...s.series.points];
    double xOf(DateTime d) => d.millisecondsSinceEpoch.toDouble();
    var minX = all.isEmpty ? 0.0 : all.map((p) => xOf(p.date)).reduce(math.min);
    var maxX = all.isEmpty ? 1.0 : all.map((p) => xOf(p.date)).reduce(math.max);
    // A single date would give a zero-width axis; pad it by a day each side.
    const day = 86400000.0;
    if (maxX - minX < day) {
      minX -= day;
      maxX += day;
    } else {
      final pad = (maxX - minX) * 0.04;
      minX -= pad;
      maxX += pad;
    }
    final prices = all.map((p) => p.unitPrice);
    final hi = prices.isEmpty ? 1.0 : prices.reduce(math.max);
    final lo = prices.isEmpty ? 0.0 : prices.reduce(math.min);
    final span = hi - lo;
    final padY = span == 0 ? (hi.abs() * 0.1 + 1) : span * 0.15;
    final minY = math.max(0.0, lo - padY);
    final maxY = hi + padY;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 220,
          child: LineChart(
            LineChartData(
              minX: minX,
              maxX: maxX,
              minY: minY,
              maxY: maxY,
              clipData: const FlClipData.all(),
              borderData: FlBorderData(show: false),
              gridData: FlGridData(
                show: true,
                drawVerticalLine: false,
                getDrawingHorizontalLine: (_) =>
                    FlLine(color: grid, strokeWidth: 1),
              ),
              titlesData: FlTitlesData(
                topTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                rightTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 44,
                    getTitlesWidget: (value, meta) {
                      if (value == meta.min || value == meta.max) {
                        return const SizedBox.shrink();
                      }
                      return Text(
                        compactAxisLabel(value, trans, locale),
                        style: TextStyle(color: muted, fontSize: 10),
                      );
                    },
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 26,
                    interval: math.max(day, (maxX - minX) / 3),
                    getTitlesWidget: (value, meta) {
                      if (value == meta.min || value == meta.max) {
                        return const SizedBox.shrink();
                      }
                      return Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          DateFormat.MMMd(locale).format(
                            DateTime.fromMillisecondsSinceEpoch(value.round()),
                          ),
                          style: TextStyle(color: muted, fontSize: 10),
                        ),
                      );
                    },
                  ),
                ),
              ),
              lineTouchData: LineTouchData(
                touchTooltipData: LineTouchTooltipData(
                  tooltipBgColor: AppColors.themed3(
                    context,
                    defaultTheme: AppColors.bgDarkEnd,
                    dark: AppColors.cardDark,
                    light: AppColors.surfaceLight,
                  ),
                  fitInsideHorizontally: true,
                  fitInsideVertically: true,
                  getTooltipItems: (spots) => [
                    for (final spot in spots)
                      _tooltip(
                        plotted[spot.barIndex].series.points[spot.spotIndex],
                        palette[plotted[spot.barIndex].index % palette.length],
                        text,
                        muted,
                        locale,
                        showDecimal,
                      ),
                  ],
                ),
              ),
              lineBarsData: [
                for (final s in plotted)
                  LineChartBarData(
                    spots: [
                      for (final p in s.series.points)
                        FlSpot(xOf(p.date), p.unitPrice),
                    ],
                    color: palette[s.index % palette.length],
                    barWidth: 2.5,
                    isStrokeCapRound: true,
                    dotData: FlDotData(
                      show: true,
                      getDotPainter: (spot, percent, bar, index) =>
                          FlDotCirclePainter(
                            radius: 3.5,
                            color: palette[s.index % palette.length],
                            strokeWidth: 1.5,
                            strokeColor: dotStroke,
                          ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 14,
          runSpacing: 6,
          children: [
            for (var i = 0; i < series.length; i++)
              Row(
                key: Key('chart-legend-$i'),
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: palette[i % palette.length],
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _legendLabel(series[i]),
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                ],
              ),
          ],
        ),
        if (currencies.length > 1) ...[
          const SizedBox(height: 10),
          Row(
            key: const Key('chart-mixed-currency'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.info_outline,
                size: 16,
                color: AppColors.themed3(
                  context,
                  defaultTheme: AppColors.warning,
                  dark: AppColors.warning,
                  light: AppColors.warningLight,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  trans.itemMixedCurrency,
                  style: TextStyle(color: muted, fontSize: 12),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  static String _legendLabel(ItemSeries s) {
    final unit = s.points.isNotEmpty ? s.points.last.unit : null;
    final shown = unit ?? s.item.defaultUnit;
    return shown == null || shown.isEmpty
        ? s.item.name
        : '${s.item.name} ($shown)';
  }

  LineTooltipItem _tooltip(
    PricePoint p,
    Color color,
    Color text,
    Color muted,
    String locale,
    bool showDecimal,
  ) {
    final store = p.storeName;
    return LineTooltipItem(
      '${formatItemPrice(p.unitPrice, p.currency, showDecimal)}\n',
      TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.bold),
      children: [
        TextSpan(
          text: DateFormat.yMMMd(locale).format(p.date),
          style: TextStyle(color: text, fontSize: 11),
        ),
        if (store != null && store.isNotEmpty)
          TextSpan(
            text: '\n$store',
            style: TextStyle(color: muted, fontSize: 11),
          ),
      ],
    );
  }
}

/// Name, % change and first → latest price for one chart line.
class ItemSeriesSummaryRow extends ConsumerWidget {
  final ItemSeries series;
  final Color color;
  final VoidCallback? onRemove;
  final String? removeTooltip;

  const ItemSeriesSummaryRow({
    super.key,
    required this.series,
    required this.color,
    this.onRemove,
    this.removeTooltip,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showDecimal = ref.watch(showDecimalProvider);
    final text = AppColors.adaptiveText(context);
    final muted = AppColors.adaptiveText(
      context,
      darkText: AppColors.textSecondary,
      lightText: AppColors.textSecondaryLight,
    );
    final points = series.points;
    final pct = formatChangePct(series.changePct);
    String? range;
    if (points.length == 1) {
      range = formatItemPrice(
        points.first.unitPrice,
        points.first.currency,
        showDecimal,
      );
    } else if (points.length > 1) {
      range =
          '${formatItemPrice(points.first.unitPrice, points.first.currency, showDecimal)} → '
          '${formatItemPrice(points.last.unitPrice, points.last.currency, showDecimal)}';
    }
    final pctColor = (series.changePct ?? 0) > 0
        ? AppColors.themed3(
            context,
            defaultTheme: AppColors.error,
            dark: AppColors.error,
            light: AppColors.errorLight,
          )
        : AppColors.themed3(
            context,
            defaultTheme: AppColors.success,
            dark: AppColors.success,
            light: AppColors.successLight,
          );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  series.item.name,
                  style: TextStyle(
                    color: text,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (range != null)
                  Text(range, style: TextStyle(color: muted, fontSize: 12)),
              ],
            ),
          ),
          if (pct != null) ...[
            const SizedBox(width: 8),
            Text(
              pct,
              style: TextStyle(
                color: pctColor,
                fontSize: 14,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
          if (onRemove != null)
            IconButton(
              key: Key('compare-chip-remove-${series.item.id}'),
              tooltip: removeTooltip,
              icon: Icon(Icons.close, size: 18, color: muted),
              onPressed: onRemove,
            ),
        ],
      ),
    );
  }
}
