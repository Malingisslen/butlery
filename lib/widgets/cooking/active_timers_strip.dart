import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/services/cooking/step_timer_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_opacity.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/buttons/animated_pressable.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';

/// BUT-1242: horizontally-scrolling strip of all running/paused step timers,
/// shown above the instruction list in cooking mode so the cook can glance at
/// every active countdown at once. Tapping a chip reopens that step's timer
/// sheet via [onTapTimer]. Renders nothing when no timers are active —
/// idle/expired entries are filtered out so the strip only ever shows live
/// countdowns.
///
/// Extracted from `cooking_mode_view.dart` (BUT-1283) into a public widget so
/// the strip's behaviour can be pinned by a focused widget test driving a real
/// [StepTimerService], rather than reaching into private view state.
class ActiveTimersStrip extends StatelessWidget {
  final StepTimerService service;
  final ValueChanged<int> onTapTimer;

  const ActiveTimersStrip({
    super.key,
    required this.service,
    required this.onTapTimer,
  });

  /// Maps a `step-<n>` timer id back to its step index, or null for ids that
  /// don't follow the convention (e.g. the legacy default timer).
  static int? stepIndexOf(String timerId) {
    const prefix = 'step-';
    if (!timerId.startsWith(prefix)) return null;
    return int.tryParse(timerId.substring(prefix.length));
  }

  static String _format(Duration d) {
    final total = d.inSeconds < 0 ? 0 : d.inSeconds;
    final m = (total ~/ 60).toString().padLeft(2, '0');
    final s = (total % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return StreamBuilder<List<StepTimerEntry>>(
      stream: service.timers,
      initialData: service.currentTimers,
      builder: (context, snapshot) {
        final active = (snapshot.data ?? const <StepTimerEntry>[])
            .where((e) => e.isRunning || e.isPaused)
            .toList();
        if (active.isEmpty) return const SizedBox.shrink();

        return Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppDimensions.space16,
            vertical: AppDimensions.space8,
          ),
          decoration: BoxDecoration(
            // The cooking-mode base with a decorative paper line at the
            // ladder's on-ink step (tokens.json:40-53 opacityLadder.onInk
            // 0.18): ink in light mode, dark-bg in dark mode
            color: cs.brightness == Brightness.dark ? cs.surface : cs.primary,
            border: Border(
              bottom: BorderSide(
                color: cs.onPrimary.withValues(alpha: AppOpacity.onInk18),
              ),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  end: AppDimensions.space8,
                ),
                child: Text(
                  context.l10n.cookingActiveTimersTitle,
                  style: AppTextStyles.bodyBold.copyWith(
                    color: cs.onPrimary,
                  ),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final entry in active)
                        _TimerChip(
                          entry: entry,
                          time: _format(entry.remaining),
                          onPauseToggle: () => entry.isPaused
                              ? service.resumeTimer(entry.id)
                              : service.pauseTimer(entry.id),
                          onCancel: () => service.resetTimer(entry.id),
                          onTap: () {
                            final index = stepIndexOf(entry.id);
                            if (index != null) onTapTimer(index);
                          },
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _TimerChip extends StatelessWidget {
  final StepTimerEntry entry;
  final String time;
  final VoidCallback onTap;
  final VoidCallback onPauseToggle;
  final VoidCallback onCancel;

  const _TimerChip({
    required this.entry,
    required this.time,
    required this.onTap,
    required this.onPauseToggle,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsetsDirectional.only(end: AppDimensions.space8),
      child: Semantics(
        label: entry.label.isEmpty
            ? context.l10n.a11yActiveTimerUnnamed
            : context.l10n.a11yActiveTimer(entry.label),
        button: true,
        child: AnimatedPressable(
          enableHapticFeedback: false,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Container(
              padding: const EdgeInsetsDirectional.only(
                start: AppDimensions.space8,
              ),
              // A paper chip on ink: onPrimary is paper in both schemes.
              decoration: BoxDecoration(
                color: cs.onPrimary,
                borderRadius: BorderRadius.circular(
                  AppDimensions.radiusControl,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ButleryIcon(
                    entry.isPaused ? ButleryIcons.pause : ButleryIcons.clock,
                    size: AppDimensions.iconSizeS,
                    color: cs.primary,
                  ),
                  const SizedBox(width: AppDimensions.space4),
                  Text(
                    time,
                    style: AppTextStyles.bodyBold.copyWith(
                      color: cs.primary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  Semantics(
                    label: entry.isPaused
                        ? context.l10n.resumeTimer
                        : context.l10n.pauseTimer,
                    button: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onPauseToggle,
                      child: SizedBox.square(
                        dimension: AppDimensions.minTouchTarget,
                        child: Center(
                          child: ButleryIcon(
                            entry.isPaused
                                ? ButleryIcons.playOutline
                                : ButleryIcons.pause,
                            size: AppDimensions.iconSizeS,
                            color: cs.primary,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Semantics(
                    label: context.l10n.timerCancel,
                    button: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onCancel,
                      child: SizedBox.square(
                        dimension: AppDimensions.minTouchTarget,
                        child: Center(
                          child: ButleryIcon(
                            ButleryIcons.x,
                            size: AppDimensions.iconSizeS,
                            color: cs.primary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
