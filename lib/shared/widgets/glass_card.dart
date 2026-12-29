import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers/profile_provider.dart';
import '../theme/app_theme_mode.dart';
import '../theme/colors.dart';
import '../theme/theme_provider_widget.dart';
import 'pressable_scale.dart';

class GlassCard extends ConsumerWidget {
  final Widget child;
  final double? width;
  final double? height;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double borderRadius;
  final Color? backgroundColor;
  final Color? borderColor;
  final Gradient? borderGradient;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final PressHaptic pressHaptic;

  const GlassCard({
    super.key,
    required this.child,
    this.width,
    this.height,
    this.padding,
    this.margin,
    this.borderRadius = 24.0,
    this.backgroundColor,
    this.borderColor,
    this.borderGradient,
    this.onTap,
    this.onLongPress,
    this.pressHaptic = PressHaptic.light,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = AppThemeProvider.of(context);
    final isLight = themeMode == AppThemeMode.light ||
        (themeMode == AppThemeMode.system &&
            MediaQuery.platformBrightnessOf(context) == Brightness.light);
    final isDefault = themeMode == AppThemeMode.defaultTheme;

    // Card background: default=warm glass, dark=solid dark gray, light=white
    final Color defaultBg = isDefault
        ? AppColors.glassBackground
        : isLight
            ? Colors.white
            : AppColors.cardDark; // Color(0xFF1A1A1A)

    // Card border: default=warm glass border, dark=AMOLED border, light=subtle black
    final Color defaultBorder = isDefault
        ? AppColors.glassBorder
        : isLight
            ? Colors.black.withValues(alpha: 0.08)
            : AppColors.cardBorderDark; // Color(0xFF2A2A2A)

    final showShadow = ref.watch(cardShadowProvider);

    final container = Container(
      width: width,
      height: height,
      margin: margin,
      padding: padding ?? const EdgeInsets.all(16.0),
      decoration: BoxDecoration(
        // Simulated glass: semi-transparent background replaces expensive blur
        color: backgroundColor ?? defaultBg,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: borderColor ?? defaultBorder,
          width: 1.0,
        ),
        boxShadow: showShadow
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.1),
                  blurRadius: 16,
                  offset: const Offset(0, 8),
                ),
              ]
            : [],
      ),
      // Paint tile backgrounds and ink above the card's decoration.
      child: Material(
        type: MaterialType.transparency,
        textStyle: DefaultTextStyle.of(context).style,
        child: child,
      ),
    );

    // Only pay the press-animation overhead when interactive callbacks exist.
    if (onTap != null || onLongPress != null) {
      return PressableScale(
        onTap: onTap,
        onLongPress: onLongPress,
        pressedScale: 0.98,
        haptic: pressHaptic,
        child: container,
      );
    }
    return container;
  }
}
