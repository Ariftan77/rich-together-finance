import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Haptic intensity triggered when a [PressableScale] widget is activated.
enum PressHaptic {
  none,
  selection,
  light,
  medium,
}

/// Wraps [child] with a responsive spring-like scale animation and optional
/// haptic feedback on press.
///
/// Designed to avoid any `dart:async` timers so widget tests never encounter
/// pending timer assertions, and invokes [onTap] synchronously on tap completion.
class PressableScale extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double pressedScale;
  final Duration downDuration;
  final Duration upDuration;
  final PressHaptic haptic;
  final HitTestBehavior behavior;
  final bool enabled;

  const PressableScale({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.pressedScale = 0.965,
    this.downDuration = const Duration(milliseconds: 90),
    this.upDuration = const Duration(milliseconds: 180),
    this.haptic = PressHaptic.light,
    this.behavior = HitTestBehavior.opaque,
    this.enabled = true,
  });

  @override
  State<PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<PressableScale>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late Animation<double> _scaleAnimation;

  bool get _isInteractive =>
      widget.enabled && (widget.onTap != null || widget.onLongPress != null);

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.downDuration,
      reverseDuration: widget.upDuration,
    );
    _rebuildAnimation();
  }

  @override
  void didUpdateWidget(covariant PressableScale oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.downDuration != widget.downDuration ||
        oldWidget.upDuration != widget.upDuration) {
      _controller.duration = widget.downDuration;
      _controller.reverseDuration = widget.upDuration;
    }
    if (oldWidget.pressedScale != widget.pressedScale) {
      _rebuildAnimation();
    }
    if (!_isInteractive && _controller.value > 0) {
      _controller.value = 0;
    }
  }

  void _rebuildAnimation() {
    _scaleAnimation = Tween<double>(
      begin: 1.0,
      end: widget.pressedScale,
    ).animate(
      CurvedAnimation(
        parent: _controller,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeOutBack,
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _triggerHaptic() {
    switch (widget.haptic) {
      case PressHaptic.none:
        break;
      case PressHaptic.selection:
        HapticFeedback.selectionClick();
        break;
      case PressHaptic.light:
        HapticFeedback.lightImpact();
        break;
      case PressHaptic.medium:
        HapticFeedback.mediumImpact();
        break;
    }
  }

  void _handleTapDown(TapDownDetails _) {
    if (!_isInteractive) return;
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!disableAnimations) {
      _controller.forward();
    }
  }

  void _handleTapUp(TapUpDetails _) {
    if (!_isInteractive) return;
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disableAnimations) {
      _controller.value = 0;
      return;
    }
    // If the tap was instantaneous, briefly reach a noticeable press depth
    // via the ticker before springing back so quick taps still feel tactile.
    if (_controller.value < 0.4) {
      _controller.animateTo(0.65, duration: const Duration(milliseconds: 55)).then((_) {
        if (mounted) _controller.reverse();
      });
    } else {
      _controller.reverse();
    }
  }

  void _handleTapCancel() {
    if (_controller.value > 0 || _controller.isAnimating) {
      _controller.reverse();
    }
  }

  void _handleTap() {
    if (!_isInteractive || widget.onTap == null) return;
    _triggerHaptic();
    widget.onTap!();
  }

  void _handleLongPress() {
    if (!_isInteractive || widget.onLongPress == null) return;
    HapticFeedback.mediumImpact();
    _controller.reverse();
    widget.onLongPress!();
  }

  @override
  Widget build(BuildContext context) {
    if (!_isInteractive) {
      return widget.child;
    }

    return GestureDetector(
      behavior: widget.behavior,
      onTapDown: _handleTapDown,
      onTapUp: _handleTapUp,
      onTapCancel: _handleTapCancel,
      onTap: widget.onTap != null ? _handleTap : null,
      onLongPress: widget.onLongPress != null ? _handleLongPress : null,
      child: ScaleTransition(
        scale: _scaleAnimation,
        child: widget.child,
      ),
    );
  }
}
