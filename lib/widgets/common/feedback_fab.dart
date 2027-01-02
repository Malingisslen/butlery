/// Floating "!" button for beta feedback, shown on every authenticated screen.
/// Captures a screenshot of the underlying page via RepaintBoundary and
/// opens the feedback form dialog.

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/observers/feedback_route_observer.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/reduced_motion.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_motion.dart';
import 'package:butlery/theme/app_shadows.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/butlery_control_focus.dart';
import 'package:butlery/widgets/common/feedback_fab_hint.dart';
import 'package:butlery/widgets/common/feedback_form_dialog.dart';
import 'package:butlery/widgets/common/press_fill.dart';

/// Global key used by the MaterialApp builder to wrap content in a
/// RepaintBoundary so the FAB can capture screenshots.
final GlobalKey feedbackRepaintBoundaryKey = GlobalKey();

/// Global key for the app's root Navigator, used by FeedbackFAB to show
/// dialogs from outside the Navigator subtree.
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

/// The app's snackbar messenger. It counts the snackbars it holds, shown or
/// queued, so the "!" can glide up above it.
class FeedbackAwareScaffoldMessenger extends ScaffoldMessenger {
  const FeedbackAwareScaffoldMessenger({super.key, required super.child});

  /// How many snackbars the nearest such messenger holds, or null without one.
  static ValueListenable<int>? openSnackBarsOf(BuildContext context) => context
      .findAncestorStateOfType<_FeedbackAwareScaffoldMessengerState>()
      ?._openSnackBars;

  @override
  ScaffoldMessengerState createState() =>
      _FeedbackAwareScaffoldMessengerState();
}

class _FeedbackAwareScaffoldMessengerState extends ScaffoldMessengerState {
  final ValueNotifier<int> _openSnackBars = ValueNotifier<int>(0);

  @override
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showSnackBar(
    SnackBar snackBar, {
    AnimationStyle? snackBarAnimationStyle,
  }) {
    final controller = super.showSnackBar(
      snackBar,
      snackBarAnimationStyle: snackBarAnimationStyle,
    );
    _openSnackBars.value++;
    // `closed` completes however a shown snackbar leaves: timeout, action,
    // swipe, or a hide/remove call.
    controller.closed.whenComplete(() {
      if (mounted) _openSnackBars.value--;
    });
    return controller;
  }

  // The framework drops queued snackbars here without completing their
  // `closed`, so only the current one is left to count down.
  @override
  void clearSnackBars() {
    super.clearSnackBars();
    if (_openSnackBars.value > 1) _openSnackBars.value = 1;
  }

  @override
  void dispose() {
    _openSnackBars.dispose();
    super.dispose();
  }
}

/// Rounded "!" button, bottom-right by default and draggable to either side
/// edge, that opens a feedback form.
/// Only visible when the user is authenticated, and hidden while a dialog or
/// sheet is up and in cooking mode; it lifts above a snackbar.
class FeedbackFAB extends StatefulWidget {
  const FeedbackFAB({super.key, this.routeObserver});

  /// Defaults to the observer registered on the app's navigator.
  final FeedbackRouteObserver? routeObserver;

  @override
  State<FeedbackFAB> createState() => _FeedbackFABState();
}

class _FeedbackFABState extends State<FeedbackFAB>
    with SingleTickerProviderStateMixin {
  AuthService? _authService;

  // The button floats over every screen, so it cannot know what it covers:
  // the user moves it off the content instead. Only the side and the height
  // are kept, so a narrower window or a rotation cannot strand it off screen.
  static const double _edgeGap = 16;
  static const double _snackBarGap = 8;
  bool _onRight = true;
  double _bottom = AppDimensions.feedbackFabBottomOffset;
  // Where the button is drawn, so a drag that starts while a snackbar holds it
  // lifted continues from there instead of dropping to the resting height.
  double _shownBottom = AppDimensions.feedbackFabBottomOffset;
  double? _dragLeft;

  // How far up the button must sit to clear the snackbar on screen, measured
  // from the snackbar's own box: its height and the footer under it differ
  // per page, so a constant cannot say. Null until measured.
  double? _snackBarLift;
  int _stableFrames = 0;
  bool _measuring = false;

  // One-off wiggle that tells the person the button can be moved, played the
  // first time it lies over text. Polling stops for good once it has played
  // or the person has moved the button themselves.
  late final AnimationController _wiggle;
  final GlobalKey _fabKey = GlobalKey();
  Timer? _hintTimer;
  bool _moveAttempted = false;

  @override
  void initState() {
    super.initState();
    _authService = ServiceLocator.tryGet<AuthService>();
    _wiggle = AnimationController(
      vsync: this,
      duration: AppMotion.pulse,
    );
  }

  @override
  void dispose() {
    _hintTimer?.cancel();
    _wiggle.dispose();
    super.dispose();
  }

  bool _hintWatchStarted = false;

  // Started on the first signed-in build, not in initState: a signed-out
  // button has nothing to hint at and must not leave a timer running.
  Future<void> _startHintWatch(BuildContext context) async {
    if (isReducedMotion(context)) {
      _hintTimer?.cancel();
      return;
    }
    if (_hintWatchStarted) return;
    _hintWatchStarted = true;
    if (await feedbackFabHintShown() || !mounted) return;
    if (isReducedMotion(this.context)) return;
    _hintTimer?.cancel();
    _hintTimer = Timer.periodic(AppMotion.pulse, (_) => _checkHint());
  }

  Future<void> _checkHint() async {
    if (_moveAttempted) {
      _hintTimer?.cancel();
      return;
    }
    final fab = _fabKey.currentContext?.findRenderObject() as RenderBox?;
    final page =
        feedbackRepaintBoundaryKey.currentContext?.findRenderObject()
            as RenderBox?;
    if (fab == null || page == null || !fab.attached || !page.attached) return;
    if (!fab.hasSize || isReducedMotion(context)) return;
    final rect = fab.localToGlobal(Offset.zero) & fab.size;
    if (!feedbackFabCoversContent(page, rect)) return;
    _hintTimer?.cancel();
    await markFeedbackFabHintShown();
    if (mounted) _wiggle.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final authService = _authService;
    if (authService == null) return const SizedBox.shrink();

    final openSnackBars = FeedbackAwareScaffoldMessenger.openSnackBarsOf(
      context,
    );
    return ListenableBuilder(
      listenable: Listenable.merge([
        authService,
        ?openSnackBars,
        (widget.routeObserver ?? appFeedbackRouteObserver).suppressed,
      ]),
      builder: (context, _) {
        if (!authService.isAuthenticated) {
          _hintTimer?.cancel();
          _hintWatchStarted = false;
          return const SizedBox.shrink();
        }
        if (isReducedMotion(context)) {
          _hintTimer?.cancel();
          _hintWatchStarted = false;
        } else {
          _startHintWatch(context);
        }
        if ((widget.routeObserver ?? appFeedbackRouteObserver)
            .suppressed
            .value) {
          return const SizedBox.shrink();
        }

        final cs = Theme.of(context).colorScheme;
        final corners = BorderRadius.circular(AppDimensions.radiusButton);
        // Positioned high enough to clear both standard Scaffold FABs
        // (bottom: 16, 56px tall) and extended FABs at the same slot (e.g.
        // the shopping "Lägg till vara" button).
        final dragLeft = _dragLeft;
        final maxBottom =
            MediaQuery.sizeOf(context).height - AppDimensions.minTouchTarget;
        final snackBarUp = (openSnackBars?.value ?? 0) > 0;
        final restingBottom = _bottom.clamp(
          0.0,
          maxBottom < 0 ? 0.0 : maxBottom,
        );
        if (snackBarUp) {
          _watchSnackBar();
        } else {
          _snackBarLift = null;
        }
        _shownBottom = snackBarUp && dragLeft == null
            ? math.min(
                math.max(
                  restingBottom,
                  _snackBarLift ?? AppDimensions.feedbackFabSnackBarClearance,
                ),
                math.max(maxBottom, 0.0),
              )
            : restingBottom;
        return AnimatedPositioned(
          // No glide while the finger moves it, or the button lags the drag.
          duration: isReducedMotion(context) || dragLeft != null
              ? Duration.zero
              : AppMotion.pulse,
          curve: AppMotion.curve,
          bottom: _shownBottom,
          left: dragLeft ?? (_onRight ? null : _edgeGap),
          right: dragLeft == null && _onRight ? _edgeGap : null,
          child: GestureDetector(
            onPanUpdate: _onDrag,
            onPanEnd: (_) => _snapToEdge(),
            onPanCancel: _snapToEdge,
            child: AnimatedBuilder(
              animation: _wiggle,
              builder: (context, child) => Transform.translate(
                offset: Offset(
                  math.sin(_wiggle.value * 4 * math.pi) *
                      8 *
                      (1 - _wiggle.value),
                  0,
                ),
                child: child,
              ),
              child: Semantics(
                // BUT-1837: `container: true` is load-bearing, not decoration.
                // Left at its default these annotations get no node of their own —
                // they travel up the ancestor chain until some node accepts them,
                // and the one that accepted them was the screen-sized root. That
                // node then owned every other control on screen as a descendant
                // and, since it is also what receives input once semantics are
                // built (main.dart enables them by default on web), a tap aimed at
                // any control opened the feedback form instead.
                container: true,
                label: context.l10n.feedbackSendLabel,
                button: true,
                // The button sits beside the Navigator, above every page's
                // Material, so it brings its own: without one the "!" inherits
                // the framework's fallback text style and its yellow double
                // underline.
                child: DecoratedBox(
                  key: _fabKey,
                  decoration: BoxDecoration(
                    borderRadius: corners,
                    boxShadow: AppShadows.card(context),
                  ),
                  child: Material(
                    color: cs.surface,
                    shape: RoundedRectangleBorder(
                      borderRadius: corners,
                      side: BorderSide(color: cs.outlineVariant),
                    ),
                    child: ButleryControlFocus(
                      borderRadius: corners,
                      child: PressFill(
                        surface: PressSurface.base,
                        child: InkWell(
                          onTap: _onTap,
                          borderRadius: corners,
                          child: SizedBox(
                            width: AppDimensions.minTouchTarget,
                            height: AppDimensions.minTouchTarget,
                            child: Center(
                              child: Text(
                                '!',
                                style: AppTextStyles.headlineSmall.copyWith(
                                  color: cs.onSurface,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  // The snackbar slides in over several frames, so it is measured each frame
  // until its box has stopped moving.
  void _watchSnackBar() {
    if (_measuring) return;
    _measuring = true;
    _stableFrames = 0;
    _measureNextFrame();
  }

  void _measureNextFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        _measuring = false;
        return;
      }
      final lift = _liftAboveSnackBar();
      if (lift == null || lift == _snackBarLift) {
        _stableFrames++;
      } else {
        _stableFrames = 0;
        setState(() => _snackBarLift = lift);
      }
      final stillUp =
          (FeedbackAwareScaffoldMessenger.openSnackBarsOf(context)?.value ??
              0) >
          0;
      if (stillUp && _stableFrames < 3) {
        _measureNextFrame();
        WidgetsBinding.instance.ensureVisualUpdate();
      } else {
        _measuring = false;
      }
    });
  }

  double? _liftAboveSnackBar() {
    final stack = context.findAncestorRenderObjectOfType<RenderStack>();
    if (stack == null || !stack.hasSize) return null;
    RenderBox? bar;
    void visit(Element element) {
      if (bar != null) return;
      if (element.widget is SnackBar) {
        final box = element.renderObject;
        if (box is RenderBox && box.hasSize) bar = box;
        return;
      }
      element.visitChildren(visit);
    }

    WidgetsBinding.instance.rootElement?.visitChildren(visit);
    final found = bar;
    if (found == null) return null;
    final barTop = found.localToGlobal(Offset.zero).dy;
    final stackBottom = stack.localToGlobal(Offset.zero).dy + stack.size.height;
    return stackBottom - barTop + _snackBarGap;
  }

  Size _stackSize() {
    final stack = context.findAncestorRenderObjectOfType<RenderStack>();
    return stack?.size ?? MediaQuery.sizeOf(context);
  }

  void _onDrag(DragUpdateDetails details) {
    _moveAttempted = true;
    final size = _stackSize();
    const box = AppDimensions.minTouchTarget;
    final left =
        _dragLeft ?? (_onRight ? size.width - _edgeGap - box : _edgeGap);
    final top = MediaQuery.paddingOf(context).top;
    setState(() {
      if (_dragLeft == null) _bottom = _shownBottom;
      _dragLeft = (left + details.delta.dx).clamp(0.0, size.width - box);
      _bottom = (_bottom - details.delta.dy).clamp(
        0.0,
        size.height - box - top,
      );
    });
  }

  void _snapToEdge() {
    final left = _dragLeft;
    if (left == null) return;
    final size = _stackSize();
    setState(() {
      _onRight = left + AppDimensions.minTouchTarget / 2 > size.width / 2;
      _dragLeft = null;
    });
  }

  Future<void> _onTap() async {
    final navigator = appNavigatorKey.currentState;
    if (navigator == null) return;

    Uint8List? screenshotBytes;

    // Attempt to capture screenshot via the RepaintBoundary
    try {
      final boundary =
          feedbackRepaintBoundaryKey.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary != null) {
        final image = await boundary.toImage(pixelRatio: 1.5);
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        screenshotBytes = byteData?.buffer.asUint8List();
      }
    } catch (_) {
      // Screenshot capture is best-effort; proceed without it
    }

    if (!navigator.mounted) return;

    showButleryDialog<void>(
      context: navigator.context,
      builder: (_) => FeedbackFormDialog(screenshot: screenshotBytes),
    );
  }
}
