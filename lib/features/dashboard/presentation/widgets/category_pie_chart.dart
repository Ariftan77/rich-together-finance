import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../shared/theme/app_theme_mode.dart';
import '../../../../shared/theme/colors.dart';
import '../../../../shared/theme/theme_provider_widget.dart';
import '../../../../shared/utils/formatters.dart';
import '../../../../shared/widgets/glass_card.dart';
import '../../../../core/providers/locale_provider.dart';
import '../providers/dashboard_providers.dart';

/// Colors for pie chart sections — matches report details screen
const _chartColors = [
  AppColors.primaryGold,
  AppColors.success,
  AppColors.info,
  AppColors.warning,
  AppColors.error,
  Color(0xFFa78bfa), // purple
  Color(0xFF60A5FA), // light blue
  Color(0xFFFBBF24), // amber
  Color(0xFF34D399), // emerald
  Color(0xFFF472B6), // pink
  // — extended palette: hue-jumped so adjacent slices stay contrasty —
  // bold band
  Color(0xFF14B8A6), // teal
  Color(0xFFF97316), // orange
  Color(0xFF6366F1), // indigo
  Color(0xFF84CC16), // lime
  Color(0xFFEC4899), // pink
  Color(0xFF0EA5E9), // sky
  Color(0xFFB91C1C), // deep red
  Color(0xFFA855F7), // purple
  Color(0xFF059669), // deep emerald
  Color(0xFFD946EF), // fuchsia
  // light band
  Color(0xFFFCA5A5), // light red
  Color(0xFF5EEAD4), // light teal
  Color(0xFFFDBA74), // light orange
  Color(0xFF93C5FD), // pale blue
  Color(0xFFBEF264), // light lime
  Color(0xFFD8B4FE), // light purple
  Color(0xFF86EFAC), // light green
  Color(0xFFF9A8D4), // light pink
  Color(0xFF22D3EE), // cyan
  Color(0xFFFDE68A), // light amber
  // deep band
  Color(0xFF4338CA), // deep indigo
  Color(0xFF15803D), // deep green
  Color(0xFFBE185D), // deep pink
  Color(0xFF0D9488), // deep teal
  Color(0xFFC2410C), // deep orange
  Color(0xFF0369A1), // deep sky
  Color(0xFFA16207), // bronze
  Color(0xFF7C3AED), // violet
  Color(0xFF65A30D), // olive
  Color(0xFF9D174D), // wine
  // bright band
  Color(0xFF2DD4BF), // aqua
  Color(0xFFFB7185), // rose
  Color(0xFFA3E635), // chartreuse
  Color(0xFF818CF8), // periwinkle
  Color(0xFFEA580C), // burnt orange
  Color(0xFF06B6D4), // deep cyan
  Color(0xFFE879F9), // orchid
  Color(0xFF16A34A), // forest green
  Color(0xFFF43F5E), // crimson
  Color(0xFF38BDF8), // azure
];

class _PieSlice {
  final String label;
  final double amount;
  final double percentage;
  final Color color;
  final bool isOthers;
  final List<CategoryBreakdown> othersItems;

  _PieSlice({
    required this.label,
    required this.amount,
    required this.percentage,
    required this.color,
    this.isOthers = false,
    this.othersItems = const [],
  });
}

/// Pie chart showing expense breakdown by category
class CategoryPieChart extends ConsumerStatefulWidget {
  final List<CategoryBreakdown> data;
  final String currencySymbol;
  final bool showDecimal;

  const CategoryPieChart({
    super.key,
    required this.data,
    this.currencySymbol = 'Rp',
    this.showDecimal = false,
  });

  @override
  ConsumerState<CategoryPieChart> createState() => _CategoryPieChartState();
}

class _CategoryPieChartState extends ConsumerState<CategoryPieChart> {
  int? _touchedIndex;
  OverlayEntry? _overlayEntry;

  List<_PieSlice> _buildSlices() {
    final mainSlices = <_PieSlice>[];
    final othersItems = <CategoryBreakdown>[];
    double othersAmount = 0;
    double othersPercentage = 0;

    for (final bd in widget.data) {
      if (bd.percentage < 1.0) {
        othersItems.add(bd);
        othersAmount += bd.amount;
        othersPercentage += bd.percentage;
      } else {
        final color = _chartColors[mainSlices.length % _chartColors.length];
        mainSlices.add(_PieSlice(
          label: bd.categoryName,
          amount: bd.amount,
          percentage: bd.percentage,
          color: color,
        ));
      }
    }

    if (othersItems.isNotEmpty) {
      mainSlices.add(_PieSlice(
        label: ref.read(translationsProvider).commonOthers,
        amount: othersAmount,
        percentage: othersPercentage,
        color: Colors.grey,
        isOthers: true,
        othersItems: othersItems,
      ));
    }

    return mainSlices;
  }

  void _removeOverlay() {
    _overlayEntry?.remove();
    _overlayEntry = null;
  }

  void _showTooltipOverlay(BuildContext context, _PieSlice slice) {
    _removeOverlay();

    final themeMode = AppThemeProvider.of(context);
    final isLight = themeMode == AppThemeMode.light ||
        (themeMode == AppThemeMode.system &&
            MediaQuery.platformBrightnessOf(context) == Brightness.light);
    final overlay = Overlay.of(context);
    final renderBox = context.findRenderObject() as RenderBox;
    final chartCenter = renderBox.localToGlobal(
      Offset(renderBox.size.width / 2, renderBox.size.height * 0.3),
    );

    _overlayEntry = OverlayEntry(
      builder: (ctx) => Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: () {
                _removeOverlay();
                setState(() => _touchedIndex = null);
              },
              behavior: HitTestBehavior.opaque,
              child: const SizedBox.expand(),
            ),
          ),
          Positioned(
            left: chartCenter.dx - 130,
            top: chartCenter.dy - 20,
            child: Material(
              color: Colors.transparent,
              child: Container(
                width: 260,
                constraints: const BoxConstraints(maxHeight: 220),
                decoration: BoxDecoration(
                  color: isLight
                      ? const Color(0xF0FFFFFF)
                      : const Color(0xF0222222),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isLight
                        ? Colors.black.withValues(alpha: 0.1)
                        : Colors.white.withValues(alpha: 0.15),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.3),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: slice.isOthers
                    ? _buildOthersTooltip(isLight, slice)
                    : _buildSingleTooltip(isLight, slice),
              ),
            ),
          ),
        ],
      ),
    );

    overlay.insert(_overlayEntry!);
  }

  Widget _buildSingleTooltip(bool isLight, _PieSlice slice) {
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  color: slice.color,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  slice.label,
                  style: TextStyle(
                    color: isLight ? AppColors.textPrimaryLight : Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${widget.currencySymbol} ${Formatters.formatCurrency(slice.amount, showDecimal: widget.showDecimal)}',
            style: TextStyle(
              color: isLight ? AppColors.textPrimaryLight : Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${slice.percentage.toStringAsFixed(1)}%',
            style: TextStyle(
              color: isLight
                  ? const Color(0xFF64748B)
                  : Colors.white.withValues(alpha: 0.6),
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOthersTooltip(bool isLight, _PieSlice slice) {
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${slice.label} (${slice.percentage.toStringAsFixed(1)}%)',
            style: TextStyle(
              color: isLight ? AppColors.textPrimaryLight : Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${widget.currencySymbol} ${Formatters.formatCurrency(slice.amount, showDecimal: widget.showDecimal)}',
            style: TextStyle(
              color: isLight
                  ? const Color(0xFF64748B)
                  : Colors.white.withValues(alpha: 0.7),
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 8),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: slice.othersItems.map((bd) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            bd.categoryName,
                            style: TextStyle(
                              color: isLight
                                  ? AppColors.textPrimaryLight
                                  : Colors.white.withValues(alpha: 0.8),
                              fontSize: 12,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${widget.currencySymbol} ${Formatters.formatCurrency(bd.amount, showDecimal: widget.showDecimal)}',
                          style: TextStyle(
                            color: isLight
                                ? const Color(0xFF64748B)
                                : Colors.white.withValues(alpha: 0.6),
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _removeOverlay();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final trans = ref.watch(translationsProvider);
    final themeMode = AppThemeProvider.of(context);
    final isLight = themeMode == AppThemeMode.light ||
        (themeMode == AppThemeMode.system &&
            MediaQuery.platformBrightnessOf(context) == Brightness.light);

    if (widget.data.isEmpty) {
      return GlassCard(
        child: Container(
          height: 250,
          alignment: Alignment.center,
          child: Text(
            trans.reportNoData,
            style: TextStyle(
              color: isLight
                  ? const Color(0xFF94A3B8)
                  : Colors.white.withValues(alpha: 0.5),
              fontSize: 14,
            ),
          ),
        ),
      );
    }

    final slices = _buildSlices();

    return GlassCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              trans.chartSpending,
              style: TextStyle(
                color: isLight ? AppColors.textPrimaryLight : Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              trans.commonThisMonth,
              style: TextStyle(
                color: isLight
                    ? const Color(0xFF64748B)
                    : Colors.white.withValues(alpha: 0.6),
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 16),
            // Pie chart
            SizedBox(
              height: 220,
              child: Center(
                child: PieChart(
                  PieChartData(
                    sectionsSpace: 2,
                    centerSpaceRadius: 40,
                    pieTouchData: PieTouchData(
                      enabled: true,
                      touchCallback: (FlTouchEvent event, pieTouchResponse) {
                        if (event is FlTapUpEvent || event is FlLongPressStart) {
                          final index = pieTouchResponse
                              ?.touchedSection?.touchedSectionIndex;
                          if (index != null &&
                              index >= 0 &&
                              index < slices.length) {
                            setState(() => _touchedIndex = index);
                            _showTooltipOverlay(context, slices[index]);
                          }
                        }
                      },
                    ),
                    sections: slices.asMap().entries.map((entry) {
                      final index = entry.key;
                      final slice = entry.value;
                      final isTouched = _touchedIndex == index;
                      return PieChartSectionData(
                        value: slice.amount,
                        title: '',
                        showTitle: false,
                        color: slice.color,
                        radius: isTouched ? 70 : 60,
                      );
                    }).toList(),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            // Legend
            ...slices.asMap().entries.map((entry) {
              final index = entry.key;
              final slice = entry.value;
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: GestureDetector(
                  onTap: () {
                    setState(() => _touchedIndex = index);
                    _showTooltipOverlay(context, slice);
                  },
                  onLongPress: () {
                    setState(() => _touchedIndex = index);
                    _showTooltipOverlay(context, slice);
                  },
                  child: Row(
                    children: [
                      Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          color: slice.color,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '${slice.percentage.toStringAsFixed(1)}%',
                        style: TextStyle(
                          color: slice.color,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          slice.label,
                          style: TextStyle(
                            color: isLight
                                ? AppColors.textPrimaryLight
                                : Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${widget.currencySymbol} ${Formatters.formatCurrency(slice.amount, showDecimal: widget.showDecimal)}',
                        style: TextStyle(
                          color: isLight
                              ? const Color(0xFF64748B)
                              : Colors.white.withValues(alpha: 0.7),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}
