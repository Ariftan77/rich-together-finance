import 'dart:ui' show FontFeature;
import 'package:flutter/material.dart';
import '../../core/models/enums.dart';
import '../theme/theme_provider_widget.dart';
import '../utils/formatters.dart';

/// Displays a currency amount with smooth count-up/interpolation, tabular
/// figures, and optional privacy masking (`••••••`).
class AnimatedMoneyText extends StatelessWidget {
  final double value;
  final Currency currency;
  final String symbolPrefix;
  final String signPrefix;
  final bool showDecimal;
  final bool masked;
  final TextStyle style;
  final TextAlign? textAlign;
  final int maxLines;

  const AnimatedMoneyText({
    super.key,
    required this.value,
    this.currency = Currency.idr,
    this.symbolPrefix = '',
    this.signPrefix = '',
    required this.showDecimal,
    this.masked = false,
    required this.style,
    this.textAlign,
    this.maxLines = 1,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveStyle = style.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    if (masked) {
      final symbolPart = symbolPrefix.isNotEmpty ? '$symbolPrefix ' : '';
      return Text(
        '$symbolPart••••••',
        key: const ValueKey('masked_money'),
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        textAlign: textAlign,
        style: effectiveStyle,
      );
    }

    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return TweenAnimationBuilder<double>(
      key: const ValueKey('visible_money'),
      tween: Tween<double>(begin: 0, end: value),
      duration:
          reduceMotion ? Duration.zero : const Duration(milliseconds: 460),
      curve: Curves.easeOutCubic,
      builder: (context, animatedVal, _) {
        final isNeg = animatedVal < 0;
        final absFormatted = Formatters.formatCurrency(
          animatedVal.abs(),
          currency: currency,
          showDecimal: showDecimal,
        );
        final resolvedSign = signPrefix.isNotEmpty
            ? signPrefix
            : (isNeg ? '-' : '');
        final symbolPart = symbolPrefix.isNotEmpty ? '$symbolPrefix ' : '';

        return Text(
          '$resolvedSign$symbolPart$absFormatted',
          maxLines: maxLines,
          overflow: TextOverflow.ellipsis,
          textAlign: textAlign,
          style: effectiveStyle,
        );
      },
    );
  }
}

/// Smoothly animates progress fills from `0` on initial mount and between
/// subsequent value updates.
class AnimatedProgressBar extends StatelessWidget {
  final double value;
  final Color color;
  final Color? backgroundColor;
  final double minHeight;
  final double borderRadius;
  final Duration duration;

  const AnimatedProgressBar({
    super.key,
    required this.value,
    required this.color,
    this.backgroundColor,
    this.minHeight = 6.0,
    this.borderRadius = 4.0,
    this.duration = const Duration(milliseconds: 520),
  });

  @override
  Widget build(BuildContext context) {
    final isLight = AppThemeProvider.isLightMode(context);
    final trackColor = backgroundColor ??
        (isLight
            ? Colors.black.withValues(alpha: 0.08)
            : Colors.white.withValues(alpha: 0.10));

    final clamped = value.isNaN ? 0.0 : value.clamp(0.0, 1.0);
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0.0, end: clamped),
        duration: reduceMotion ? Duration.zero : duration,
        curve: Curves.easeOutCubic,
        builder: (context, animatedValue, _) {
          return LinearProgressIndicator(
            value: animatedValue,
            minHeight: minHeight,
            backgroundColor: trackColor,
            valueColor: AlwaysStoppedAnimation<Color>(color),
          );
        },
      ),
    );
  }
}
