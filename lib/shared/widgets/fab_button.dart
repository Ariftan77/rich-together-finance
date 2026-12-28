import 'package:flutter/material.dart';
import '../theme/app_theme_mode.dart';
import '../theme/colors.dart';
import '../theme/theme_provider_widget.dart';
import 'pressable_scale.dart';

class FabButton extends StatelessWidget {
  final VoidCallback onPressed;
  final IconData icon;

  const FabButton({
    super.key,
    required this.onPressed,
    this.icon = Icons.add,
  });

  @override
  Widget build(BuildContext context) {
    final themeMode = AppThemeProvider.of(context);
    final isLight = themeMode == AppThemeMode.light ||
        (themeMode == AppThemeMode.system &&
            MediaQuery.platformBrightnessOf(context) == Brightness.light);

    final double fabAlpha = isLight ? 0.92 : 0.88;
    final double shadowAlpha = isLight ? 0.28 : 0.42;

    return PressableScale(
      pressedScale: 0.91,
      haptic: PressHaptic.light,
      onTap: onPressed,
      child: Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              AppColors.primaryGold.withValues(alpha: fabAlpha),
              AppColors.primaryGoldAccent.withValues(alpha: fabAlpha),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          shape: BoxShape.circle,
          border: Border.all(
            color: Colors.white.withValues(alpha: isLight ? 0.45 : 0.25),
            width: 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: AppColors.primaryGold.withValues(alpha: shadowAlpha),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Icon(
          icon,
          color: AppColors.deepBlue,
          size: 30,
        ),
      ),
    );
  }
}
