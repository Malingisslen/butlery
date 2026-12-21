import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_motion.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';
import 'package:butlery/widgets/menu/calendar/calendar_cell_frame.dart';

/// The week while it is being planned (V-134, Malin 2026-12-06, A): the week's
/// places pulse one day after another, and a dark row above them says what is
/// happening and carries "Avbryt planeringen". The dishes arrive when the
/// planning is done, so the places stand for them rather than show them.
///
/// There is no "Fortsätt i bakgrunden": the planning stays here until it is
/// done. The status line is a live region, so it is read without moving focus;
/// after [slowAfter] it says the planning takes longer than usual.
class VeckomenyGeneratingWeek extends StatefulWidget {
  const VeckomenyGeneratingWeek({
    super.key,
    required this.onCancel,
    this.slowAfter = const Duration(seconds: 6),
  });

  final VoidCallback onCancel;

  /// When the status line says the planning takes longer than usual.
  final Duration slowAfter;

  static const Key statusKey = ValueKey<String>('veckomeny-generating-status');
  static const Key cancelKey = ValueKey<String>('veckomeny-planning-cancel');
  static const Key placesKey = ValueKey<String>('veckomeny-generating-places');

  @override
  State<VeckomenyGeneratingWeek> createState() =>
      _VeckomenyGeneratingWeekState();
}

class _VeckomenyGeneratingWeekState extends State<VeckomenyGeneratingWeek>
    with SingleTickerProviderStateMixin {
  static const _days = 7;

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: AppMotion.pulse,
  );
  Timer? _slowTimer;
  bool _slow = false;
  bool _animating = false;

  @override
  void initState() {
    super.initState();
    _slowTimer = Timer(widget.slowAfter, () {
      if (mounted) setState(() => _slow = true);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Reduced motion keeps the places still.
    final still = MediaQuery.disableAnimationsOf(context);
    if (still && _animating) {
      _controller.stop();
      _animating = false;
    } else if (!still && !_animating) {
      unawaited(_controller.repeat());
      _animating = true;
    }
  }

  @override
  void dispose() {
    _slowTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l = context.l10n;
    final title = l.weekMenuPlanningTitle;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppDimensions.space16,
            vertical: AppDimensions.space8,
          ),
          color: cs.primary,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: AppDimensions.space4,
            children: [
              Semantics(
                liveRegion: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ExcludeSemantics(
                      child: Text(
                        title,
                        style: AppTextStyles.bodySmallBold.copyWith(
                          color: cs.onPrimary,
                        ),
                      ),
                    ),
                    Text(
                      _slow ? l.weekMenuPlanningSlow : l.menuGeneratingSubtitle,
                      key: VeckomenyGeneratingWeek.statusKey,
                      style: AppTextStyles.captionBase.copyWith(
                        color: cs.onPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              ButleryTextButton(
                key: VeckomenyGeneratingWeek.cancelKey,
                label: l.weekMenuPlanningCancel,
                tone: ButleryTextButtonTone.onInk,
                onPressed: widget.onCancel,
              ),
            ],
          ),
        ),
        PlateLine(semanticLabel: title),
        const SizedBox(height: AppDimensions.space8),
        Text(
          l.weekMenuPlanningCancelNote,
          textAlign: TextAlign.center,
          style: AppTextStyles.captionBase.copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: AppDimensions.space16),
        ExcludeSemantics(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) => Column(
              key: VeckomenyGeneratingWeek.placesKey,
              children: [
                for (var day = 0; day < _days; day++)
                  FadeTransition(
                    opacity: _animating
                        ? _controller.drive(_Swell(day / _days))
                        : const AlwaysStoppedAnimation(0.7),
                    child: const Padding(
                      padding: EdgeInsets.only(bottom: AppDimensions.space8),
                      child: Row(
                        children: [
                          Expanded(child: _Place()),
                          SizedBox(width: AppDimensions.space8),
                          Expanded(child: _Place()),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppDimensions.space8),
      ],
    );
  }
}

class _Place extends StatelessWidget {
  const _Place();

  @override
  Widget build(BuildContext context) {
    return const CalendarCellFrame(
      empty: true,
      child: SizedBox(height: AppDimensions.minTouchTarget + 8),
    );
  }
}

/// A swell that peaks once per turn of the controller, later for each later
/// day, so the places seem filled in one after another.
class _Swell extends Animatable<double> {
  const _Swell(this.offset);

  final double offset;

  @override
  double transform(double t) {
    final phase = (t - offset) % 1.0;
    return 0.45 + 0.55 * (phase < 0.5 ? phase * 2 : (1 - phase) * 2);
  }
}
