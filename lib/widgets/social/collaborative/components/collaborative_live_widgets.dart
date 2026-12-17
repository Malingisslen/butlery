// lib/widgets/social/collaborative/components/collaborative_live_widgets.dart

import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/surfaces/butlery_disc.dart';
import 'package:butlery/core/utils/animation_utils.dart';
import 'package:butlery/core/utils/reduced_motion.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_motion.dart';

/// Live editing indicators and animations for collaborative content
class CollaborativeLiveWidgets {
  /// Show real-time "X is editing now" indicator
  static Widget editIndicator({
    required String editorName,
    required String editingWhat,
    Color? color,
    bool isVisible = true,
    Duration animationDuration = AppMotion.standard,
  }) {
    if (!isVisible) return const SizedBox.shrink();

    return Builder(
      builder: (context) {
        return TweenAnimationBuilder<double>(
          duration: animationDuration.respectingMotion(context),
          curve: AppMotion.curve,
          tween: Tween<double>(begin: 0.0, end: isVisible ? 1.0 : 0.0),
          builder: (context, opacity, child) {
            final indicatorColor =
                color ??
                AppModeColors.textWarning(Theme.of(context).brightness);
            return Opacity(
              opacity: opacity,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppDimensions.space4,
                  vertical: AppDimensions.space4,
                ),
                decoration: BoxDecoration(
                  color: context.modeColors.surfaceTintWarning,
                  borderRadius: BorderRadius.circular(AppDimensions.radiusPill),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    pulsingDot(indicatorColor),
                    const SizedBox(width: AppDimensions.space4),
                    Text(
                      '$editorName redigerar $editingWhat',
                      style: AppTextStyles.labelMedium.copyWith(
                        color: indicatorColor,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  /// Build a pulsing dot animation
  static Widget pulsingDot(Color color) {
    return SizedBox(
      width: 8,
      height: 8,
      child: _PulsingDot(color: color),
    );
  }
}

/// Pulsing dot animation widget
class _PulsingDot extends StatefulWidget {
  final Color color;

  const _PulsingDot({required this.color});

  @override
  State<_PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<_PulsingDot>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: AppMotion.pulseHalf,
      vsync: this,
    );
    _animation = Tween<double>(begin: 0.3, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: AppMotion.curve),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = !AnimationUtils.shouldAnimate(context);
    if (_reduceMotion) {
      _controller.stop();
      _controller.value = 1.0;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _animation,
      builder: (context, child) {
        return ButleryDisc(
          size: AppDimensions.statusDotSize,
          color: widget.color.withValues(alpha: _animation.value),
        );
      },
    );
  }
}
