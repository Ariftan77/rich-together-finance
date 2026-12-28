import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Route helpers and custom page transitions for Richer.
///
/// - Standard drill-down pushes use a refined shared-axis parallax slide + fade
///   on Android (and native interactive Cupertino slide on iOS/macOS).
/// - Modal creation / edit screens (`fullscreenDialog: true` or [AppRoutes.modal])
///   use a smooth spring-curved vertical sheet rise with subtle backdrop depth
///   on all platforms.
class AppRoutes {
  AppRoutes._();

  /// Creates a smooth vertical modal route for creation and edit screens
  /// (e.g. Transaction, Account, Budget, Goal, Debt, Investment entry).
  ///
  /// Extends [MaterialPageRoute] with `fullscreenDialog: true` so existing
  /// `ModalRoute.of(context)?.animation` listeners work identically.
  static MaterialPageRoute<T> modal<T>({
    required WidgetBuilder builder,
    RouteSettings? settings,
  }) {
    return _ModalEntryPageRoute<T>(
      builder: builder,
      settings: settings,
    );
  }
}

class _ModalEntryPageRoute<T> extends MaterialPageRoute<T> {
  _ModalEntryPageRoute({
    required super.builder,
    super.settings,
  }) : super(fullscreenDialog: true);

  @override
  Duration get transitionDuration => const Duration(milliseconds: 320);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 250);
}

/// Custom [PageTransitionsBuilder] supporting both:
/// 1. `fullscreenDialog == true`: vertical spring-like rise + fade while the
///    underlying screen subtly scales back (`1.0 -> 0.97`).
/// 2. Standard push routes: shared-axis horizontal slide + fade with gentle
///    parallax on the outgoing route (or native Cupertino interactive transition
///    when [useCupertinoForPush] is true).
class AppPageTransitionsBuilder extends PageTransitionsBuilder {
  final bool useCupertinoForPush;

  const AppPageTransitionsBuilder({this.useCupertinoForPush = false});

  static const _cupertinoBuilder = CupertinoPageTransitionsBuilder();

  // Smooth spring-like deceleration curve (fast launch, gentle settle, no bounce)
  static const Cubic _modalInCurve = Cubic(0.22, 1.0, 0.36, 1.0);
  static const Cubic _modalOutCurve = Cubic(0.4, 0.0, 1.0, 1.0);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disableAnimations) {
      return child;
    }

    if (route.fullscreenDialog) {
      return _buildModalTransition(
        animation: animation,
        secondaryAnimation: secondaryAnimation,
        child: child,
      );
    }

    if (useCupertinoForPush) {
      return _cupertinoBuilder.buildTransitions(
        route,
        context,
        animation,
        secondaryAnimation,
        child,
      );
    }

    return _buildParallaxSlideTransition(
      animation: animation,
      secondaryAnimation: secondaryAnimation,
      child: child,
    );
  }

  Widget _buildModalTransition({
    required Animation<double> animation,
    required Animation<double> secondaryAnimation,
    required Widget child,
  }) {
    final curvedIn = CurvedAnimation(
      parent: animation,
      curve: _modalInCurve,
      reverseCurve: _modalOutCurve,
    );

    final fadeIn = CurvedAnimation(
      parent: animation,
      curve: const Interval(0.0, 0.72, curve: Curves.easeOut),
      reverseCurve: const Interval(0.15, 1.0, curve: Curves.easeIn),
    );

    final secondaryCurved = CurvedAnimation(
      parent: secondaryAnimation,
      curve: _modalInCurve,
      reverseCurve: _modalOutCurve,
    );

    // Subtle scale-back when ANOTHER modal/page is pushed on top of this one
    final outgoingWrapped = ScaleTransition(
      scale: Tween<double>(begin: 1.0, end: 0.97).animate(secondaryCurved),
      child: child,
    );

    return FadeTransition(
      opacity: fadeIn,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0.0, 0.14),
          end: Offset.zero,
        ).animate(curvedIn),
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.98, end: 1.0).animate(curvedIn),
          child: outgoingWrapped,
        ),
      ),
    );
  }

  Widget _buildParallaxSlideTransition({
    required Animation<double> animation,
    required Animation<double> secondaryAnimation,
    required Widget child,
  }) {
    final primaryCurved = CurvedAnimation(
      parent: animation,
      curve: _modalInCurve,
      reverseCurve: Curves.easeInCubic,
    );

    final primaryFade = CurvedAnimation(
      parent: animation,
      curve: const Interval(0.0, 0.65, curve: Curves.easeOut),
      reverseCurve: const Interval(0.2, 1.0, curve: Curves.easeIn),
    );

    final secondaryCurved = CurvedAnimation(
      parent: secondaryAnimation,
      curve: _modalInCurve,
      reverseCurve: Curves.easeInCubic,
    );

    // Outgoing page shifts slightly left and scales back for spatial depth
    final outgoingWrapped = SlideTransition(
      position: Tween<Offset>(
        begin: Offset.zero,
        end: const Offset(-0.08, 0.0),
      ).animate(secondaryCurved),
      child: ScaleTransition(
        scale: Tween<double>(begin: 1.0, end: 0.985).animate(secondaryCurved),
        child: child,
      ),
    );

    return FadeTransition(
      opacity: primaryFade,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0.24, 0.0),
          end: Offset.zero,
        ).animate(primaryCurved),
        child: outgoingWrapped,
      ),
    );
  }
}
