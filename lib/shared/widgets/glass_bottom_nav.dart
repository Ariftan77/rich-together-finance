import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import '../theme/app_theme_mode.dart';
import '../theme/colors.dart';
import '../theme/theme_provider_widget.dart';
import 'pressable_scale.dart';

class GlassBottomNav extends StatelessWidget {
  final int currentIndex;
  final Function(int) onTap;
  final List<BottomNavItem> items;

  const GlassBottomNav({
    super.key,
    required this.currentIndex,
    required this.onTap,
    required this.items,
  });

  static const Cubic _glideCurve = Cubic(0.22, 1.0, 0.36, 1.0);

  @override
  Widget build(BuildContext context) {
    final themeMode = AppThemeProvider.of(context);
    final isLight = themeMode == AppThemeMode.light ||
        (themeMode == AppThemeMode.system &&
            MediaQuery.platformBrightnessOf(context) == Brightness.light);
    final isDefault = themeMode == AppThemeMode.defaultTheme;

    // Frosted glass surface per theme — rich enough to keep labels crisp over
    // scrolled list items while letting background color bleed softly through.
    final Color navBgColor = isDefault
        ? const Color(0xFF17253D).withValues(alpha: 0.74)
        : isLight
            ? Colors.white.withValues(alpha: 0.84)
            : const Color(0xFF0A0A0A).withValues(alpha: 0.84);

    // Specular border color
    final Color navBorderColor = isDefault
        ? Colors.white.withValues(alpha: 0.16)
        : isLight
            ? Colors.black.withValues(alpha: 0.08)
            : const Color(0xFF2A2A2A);

    // Active & inactive foreground colors (AA-safe gold in light mode)
    final Color activeColor =
        isLight ? AppColors.primaryGoldTextLight : AppColors.primaryGold;
    final Color inactiveColor =
        isLight ? const Color(0xFF64748B) : AppColors.textSecondary;

    // Active gliding pill fill & border
    final Color pillFill =
        AppColors.primaryGold.withValues(alpha: isLight ? 0.16 : 0.18);
    final Color pillBorder =
        AppColors.primaryGold.withValues(alpha: isLight ? 0.30 : 0.32);

    // On edge-to-edge devices the system nav bar extends behind our UI.
    // Use viewPadding.bottom so the pill sits above the gesture area on all
    // devices (typically 24–48 dp depending on nav mode and display cutout).
    final double bottomInset = MediaQuery.of(context).viewPadding.bottom;
    final double bottomMargin = bottomInset > 0 ? bottomInset : 16;

    final int safeIndex =
        items.isEmpty ? 0 : currentIndex.clamp(0, items.length - 1);

    return Container(
      margin: EdgeInsets.only(left: 16, right: 16, bottom: bottomMargin),
      height: 80,
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(32),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isLight ? 0.08 : 0.28),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(32),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            decoration: BoxDecoration(
              color: navBgColor,
              borderRadius: BorderRadius.circular(32),
              border: Border.all(
                color: navBorderColor,
                width: 1.0,
              ),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final count = items.isEmpty ? 1 : items.length;
                final slotWidth = constraints.maxWidth / count;

                return Stack(
                  children: [
                    // Gliding active indicator pill
                    if (items.isNotEmpty)
                      AnimatedPositioned(
                        duration: const Duration(milliseconds: 280),
                        curve: _glideCurve,
                        left: safeIndex * slotWidth + 6,
                        width: (slotWidth - 12).clamp(0.0, constraints.maxWidth),
                        top: 7,
                        bottom: 7,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: pillFill,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: pillBorder,
                                width: 1.0,
                              ),
                            ),
                          ),
                        ),
                      ),

                    // Tab items row
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: List.generate(items.length, (index) {
                        final item = items[index];
                        final isSelected = safeIndex == index;

                        return Expanded(
                          child: PressableScale(
                            pressedScale: 0.91,
                            haptic: isSelected
                                ? PressHaptic.none
                                : PressHaptic.selection,
                            onTap: () => onTap(index),
                            child: Container(
                              color: Colors.transparent,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  AnimatedScale(
                                    scale: isSelected ? 1.1 : 1.0,
                                    duration: const Duration(milliseconds: 220),
                                    curve: Curves.easeOutBack,
                                    child: Padding(
                                      padding: const EdgeInsets.all(4),
                                      child: Icon(
                                        isSelected ? item.activeIcon : item.icon,
                                        color: isSelected
                                            ? activeColor
                                            : inactiveColor,
                                        size: 23,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  // Shrink-to-fit rather than ellipsis/clip: five
                                  // slots leave no room for long labels
                                  // ("Transactions", "Pengaturan") at larger text sizes.
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10),
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: AnimatedDefaultTextStyle(
                                        duration:
                                            const Duration(milliseconds: 200),
                                        style: TextStyle(
                                          color: isSelected
                                              ? activeColor
                                              : inactiveColor,
                                          fontSize: 10,
                                          fontWeight: isSelected
                                              ? FontWeight.w600
                                              : FontWeight.w400,
                                        ),
                                        child: Text(
                                          item.label,
                                          maxLines: 1,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class BottomNavItem {
  final IconData icon;
  final IconData activeIcon;
  final String label;

  const BottomNavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
  });
}
