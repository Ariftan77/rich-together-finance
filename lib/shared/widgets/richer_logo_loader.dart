import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/colors.dart';

/// Branded loading indicator that smoothly fills the Richer logo from bottom
/// to top with a gentle wave edge, subtle gold glow, and shimmer sweep.
class RicherLogoLoader extends StatefulWidget {
  final double size;

  const RicherLogoLoader({super.key, this.size = 84});

  @override
  State<RicherLogoLoader> createState() => _RicherLogoLoaderState();
}

class _RicherLogoLoaderState extends State<RicherLogoLoader>
    with SingleTickerProviderStateMixin {
  static const _logoAsset = 'assets/images/splash_icon.png';

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.themed3(
      context,
      defaultTheme: AppColors.primaryGold,
      dark: AppColors.primaryGold,
      light: AppColors.primaryGoldTextLight,
    );

    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          final t = _controller.value;
          // 0.0–0.72: fill up smoothly; 0.72–0.90: hold full with shimmer;
          // 0.90–1.0: fade down smoothly for a seamless loop.
          final double fill;
          final double fullOpacity;
          final double shimmerT;
          if (t < 0.72) {
            fill = Curves.easeInOutCubic.transform(t / 0.72);
            fullOpacity = 1.0;
            shimmerT = -1.0;
          } else if (t < 0.90) {
            fill = 1.0;
            fullOpacity = 1.0;
            shimmerT = (t - 0.72) / 0.18;
          } else {
            fill = 1.0;
            fullOpacity = 1.0 - Curves.easeOut.transform((t - 0.90) / 0.10);
            shimmerT = -1.0;
          }

          final pulse = 0.97 + 0.03 * math.sin(t * math.pi * 2);

          return Transform.scale(
            scale: pulse,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // Subtle breathing gold halo behind the logo.
                Container(
                  width: widget.size * 0.82,
                  height: widget.size * 0.82,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: accent.withValues(alpha: 0.14 + 0.14 * fill),
                        blurRadius: widget.size * 0.34,
                        spreadRadius: widget.size * 0.02,
                      ),
                    ],
                  ),
                ),

                // Dimmed grayscale base logo.
                Opacity(
                  opacity: 0.22,
                  child: ColorFiltered(
                    colorFilter: const ColorFilter.matrix(<double>[
                      0.2126, 0.7152, 0.0722, 0, 0, //
                      0.2126, 0.7152, 0.0722, 0, 0, //
                      0.2126, 0.7152, 0.0722, 0, 0, //
                      0, 0, 0, 1, 0,
                    ]),
                    child: child,
                  ),
                ),

                // Full-color Richer logo rising from bottom to top with a wave.
                Opacity(
                  opacity: fullOpacity,
                  child: ClipPath(
                    clipper: _WaveFillClipper(
                      fill: fill,
                      phase: t * math.pi * 4,
                    ),
                    child: shimmerT >= 0
                        ? ShaderMask(
                            blendMode: BlendMode.srcATop,
                            shaderCallback: (bounds) {
                              final slide = -0.6 + 2.2 * shimmerT;
                              return LinearGradient(
                                begin: Alignment(slide - 0.35, -0.5),
                                end: Alignment(slide + 0.35, 0.5),
                                colors: [
                                  Colors.transparent,
                                  Colors.white.withValues(alpha: 0.45),
                                  Colors.transparent,
                                ],
                              ).createShader(bounds);
                            },
                            child: child,
                          )
                        : child,
                  ),
                ),
              ],
            ),
          );
        },
        child: Image.asset(
          _logoAsset,
          width: widget.size,
          height: widget.size,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => Icon(
            Icons.account_balance_wallet_rounded,
            size: widget.size * 0.65,
            color: accent,
          ),
        ),
      ),
    );
  }
}

class _WaveFillClipper extends CustomClipper<Path> {
  final double fill;
  final double phase;

  const _WaveFillClipper({required this.fill, required this.phase});

  @override
  Path getClip(Size size) {
    final path = Path();
    if (fill <= 0) return path;
    if (fill >= 0.995) {
      path.addRect(Offset.zero & size);
      return path;
    }

    // Keep logo fully padded inside [0.16, 0.84] vertically where the mark sits.
    final baseY = size.height * (1.0 - fill);
    final amplitude = size.height * 0.032 * math.sin(fill * math.pi);

    path.moveTo(0, size.height);
    path.lineTo(0, baseY);
    const steps = 24;
    for (var i = 0; i <= steps; i++) {
      final x = size.width * (i / steps);
      final wave = math.sin((i / steps) * math.pi * 2 + phase) * amplitude;
      path.lineTo(x, baseY + wave);
    }
    path.lineTo(size.width, size.height);
    path.close();
    return path;
  }

  @override
  bool shouldReclip(_WaveFillClipper oldClipper) =>
      oldClipper.fill != fill || oldClipper.phase != phase;
}
