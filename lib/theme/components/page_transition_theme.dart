import 'package:flutter/cupertino.dart';

import 'package:butlery/core/utils/animation_utils.dart';
import 'package:butlery/theme/app_motion.dart';

/// The one page change of the app, over [AppMotion.standard] on
/// [AppMotion.curve], on every platform.
///
/// The edge swipe back comes from Cupertino's own gesture detector, which is
/// private to the SDK. [CupertinoRouteTransitionMixin.buildPageTransitions]
/// is the public way to get it, so the page is wrapped there with animations
/// that stand still (resting page, no parallax on the page below) and the
/// slide is added on the outside from the route's real animation.
class ButleryPageTransitionsBuilder extends PageTransitionsBuilder {
  const ButleryPageTransitionsBuilder();

  /// The route's controller is built once and cannot see a [BuildContext]
  /// here, so reduced motion is read from the platform: the route then does
  /// not stay in its transition for 240 ms with the page already in place.
  @override
  Duration get transitionDuration =>
      WidgetsBinding
          .instance
          .platformDispatcher
          .accessibilityFeatures
          .disableAnimations
      ? Duration.zero
      : AppMotion.standard;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (route.fullscreenDialog) {
      // A window over the page (no edge swipe back) rises from the bottom.
      if (!AnimationUtils.shouldAnimate(context)) return child;
      return AnimatedBuilder(
        animation: animation,
        child: child,
        builder: (context, child) => FractionalTranslation(
          translation: Offset(
            0.0,
            1.0 - AppMotion.curve.transform(animation.value),
          ),
          child: child,
        ),
      );
    }
    final page = CupertinoRouteTransitionMixin.buildPageTransitions<T>(
      route,
      context,
      kAlwaysCompleteAnimation,
      kAlwaysDismissedAnimation,
      child,
    );
    if (!AnimationUtils.shouldAnimate(context)) return page;

    return AnimatedBuilder(
      animation: animation,
      child: page,
      builder: (context, page) {
        // A finger drag is linear so the page follows it.
        final progress = route.popGestureInProgress
            ? animation.value
            : AppMotion.curve.transform(animation.value);
        return FractionalTranslation(
          translation: Offset(1.0 - progress, 0.0),
          child: page,
        );
      },
    );
  }
}
