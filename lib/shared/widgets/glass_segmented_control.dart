import 'package:flutter/material.dart';
import '../theme/app_theme_mode.dart';
import '../theme/colors.dart';
import '../theme/theme_provider_widget.dart';
import 'pressable_scale.dart';

/// A glass-styled segmented control with a smoothly gliding thumb indicator.
class GlassSegmentedControl<T> extends StatelessWidget {
  final T value;
  final List<T> options;
  final List<String> labels;
  final ValueChanged<T> onChanged;
  final T? highlightValue; // Retained for backward compatibility
  final Color Function(T option)? accentColorBuilder;

  const GlassSegmentedControl({
    super.key,
    required this.value,
    required this.options,
    required this.labels,
    required this.onChanged,
    this.highlightValue,
    this.accentColorBuilder,
  }) : assert(options.length == labels.length,
            'Options and labels must have the same length');

  static const Cubic _glideCurve = Cubic(0.22, 1.0, 0.36, 1.0);

  @override
  Widget build(BuildContext context) {
    final themeMode = AppThemeProvider.of(context);
    final isLight = themeMode == AppThemeMode.light ||
        (themeMode == AppThemeMode.system &&
            MediaQuery.platformBrightnessOf(context) == Brightness.light);

    final Color containerBg = isLight
        ? Colors.black.withValues(alpha: 0.04)
        : AppColors.glassBackground;

    final Color containerBorder = isLight
        ? Colors.black.withValues(alpha: 0.1)
        : Colors.white.withValues(alpha: 0.1);

    final Color unselectedColor = isLight
        ? const Color(0xFF64748B)
        : Colors.white.withValues(alpha: 0.5);

    final int selectedIndex = options.indexOf(value).clamp(0, options.length - 1);
    final Color activeAccent = accentColorBuilder?.call(value) ??
        (isLight ? AppColors.primaryGoldTextLight : AppColors.primaryGold);
    final Color activeFillBase =
        accentColorBuilder?.call(value) ?? AppColors.primaryGold;

    final double alignX = options.length <= 1
        ? 0.0
        : -1.0 + (2.0 * selectedIndex / (options.length - 1));

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: containerBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: containerBorder),
      ),
      child: Stack(
        children: [
          // Gliding pill thumb
          if (options.isNotEmpty)
            Positioned.fill(
              child: AnimatedAlign(
                alignment: Alignment(alignX, 0.0),
                duration: const Duration(milliseconds: 250),
                curve: _glideCurve,
                child: FractionallySizedBox(
                  widthFactor: 1.0 / options.length,
                  heightFactor: 1.0,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    decoration: BoxDecoration(
                      color: activeFillBase.withValues(
                          alpha: isLight ? 0.16 : 0.22),
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: activeFillBase.withValues(
                            alpha: isLight ? 0.30 : 0.35),
                        width: 1.0,
                      ),
                    ),
                  ),
                ),
              ),
            ),

          // Segment labels
          Row(
            children: List.generate(options.length, (index) {
              final option = options[index];
              final label = labels[index];
              final isSelected = value == option;

              return Expanded(
                child: PressableScale(
                  pressedScale: 0.95,
                  haptic:
                      isSelected ? PressHaptic.none : PressHaptic.selection,
                  onTap: () => onChanged(option),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    child: AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 200),
                      style: TextStyle(
                        color: isSelected ? activeAccent : unselectedColor,
                        fontSize: 13,
                        fontWeight:
                            isSelected ? FontWeight.w700 : FontWeight.w500,
                      ),
                      child: Text(
                        label,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}
