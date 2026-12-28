import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';
import '../theme/app_theme_mode.dart';
import '../theme/theme_provider_widget.dart';

/// Theme-aware glass shimmer placeholder box.
///
/// Automatically falls back to a static placeholder when device reduced-motion
/// (`MediaQuery.disableAnimations`) is active so no infinite ticker runs.
class GlassShimmerBox extends StatelessWidget {
  final double width;
  final double height;
  final double borderRadius;

  const GlassShimmerBox({
    super.key,
    required this.width,
    required this.height,
    this.borderRadius = 8.0,
  });

  @override
  Widget build(BuildContext context) {
    final themeMode = AppThemeProvider.of(context);
    final isLight = AppThemeProvider.isLightMode(context);
    final isDefault = themeMode == AppThemeMode.defaultTheme;

    final Color baseColor = isLight
        ? const Color(0xFFE2E8F0)
        : isDefault
            ? Colors.white.withValues(alpha: 0.10)
            : const Color(0xFF1F1F1F);

    final Color highlightColor = isLight
        ? const Color(0xFFF8FAFC)
        : isDefault
            ? Colors.white.withValues(alpha: 0.24)
            : const Color(0xFF333333);

    final box = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: baseColor,
        borderRadius: BorderRadius.circular(borderRadius),
      ),
    );

    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) {
      return box;
    }

    return Shimmer.fromColors(
      baseColor: baseColor,
      highlightColor: highlightColor,
      period: const Duration(milliseconds: 1350),
      child: box,
    );
  }
}
