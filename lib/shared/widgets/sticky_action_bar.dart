import 'dart:math' as math;
import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import '../theme/app_theme_mode.dart';
import '../theme/theme_provider_widget.dart';

/// A frosted floating bottom action bar used to pin primary Save buttons at
/// the bottom of entry screens so users never have to scroll to submit.
class StickyActionBar extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const StickyActionBar({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(20, 12, 20, 12),
  });

  @override
  Widget build(BuildContext context) {
    final themeMode = AppThemeProvider.of(context);
    final isLight = AppThemeProvider.isLightMode(context);
    final isDefault = themeMode == AppThemeMode.defaultTheme;

    final Color bgColor = isDefault
        ? const Color(0xFF17253D).withValues(alpha: 0.78)
        : isLight
            ? Colors.white.withValues(alpha: 0.88)
            : const Color(0xFF0A0A0A).withValues(alpha: 0.88);

    final Color borderColor = isLight
        ? Colors.black.withValues(alpha: 0.08)
        : Colors.white.withValues(alpha: 0.12);

    final double bottomInset = MediaQuery.of(context).viewPadding.bottom;
    final double resolvedBottom = math.max(bottomInset, 12.0);

    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          decoration: BoxDecoration(
            color: bgColor,
            border: Border(
              top: BorderSide(color: borderColor, width: 0.8),
            ),
          ),
          padding: EdgeInsets.fromLTRB(
            padding.resolve(TextDirection.ltr).left,
            padding.resolve(TextDirection.ltr).top,
            padding.resolve(TextDirection.ltr).right,
            resolvedBottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [child],
          ),
        ),
      ),
    );
  }
}
