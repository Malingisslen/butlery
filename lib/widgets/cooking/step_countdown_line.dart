import 'package:flutter/material.dart';

import 'package:butlery/services/cooking/step_timer_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';

/// Countdown under a step's text while that step's timer runs or is paused, so
/// the cook sees the time left where they are reading (Malin 2026-12-07, del 20 B).
/// Renders nothing when the step has no live timer.
class StepCountdownLine extends StatelessWidget {
  const StepCountdownLine({
    super.key,
    required this.service,
    required this.timerId,
  });

  final StepTimerService service;
  final String timerId;

  static String format(Duration d) {
    final total = d.inSeconds < 0 ? 0 : d.inSeconds;
    final m = (total ~/ 60).toString().padLeft(2, '0');
    final s = (total % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final color = AppModeColors.actionPrimary(brightness);
    return StreamBuilder<List<StepTimerEntry>>(
      stream: service.timers,
      initialData: service.currentTimers,
      builder: (context, snapshot) {
        final entry = (snapshot.data ?? const <StepTimerEntry>[])
            .where((e) => e.id == timerId && (e.isRunning || e.isPaused))
            .firstOrNull;
        if (entry == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: AppDimensions.space12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ButleryIcon(
                entry.isPaused ? ButleryIcons.pause : ButleryIcons.clock,
                size: AppDimensions.iconSizeM,
                color: color,
              ),
              const SizedBox(width: AppDimensions.space8),
              Text(
                format(entry.remaining),
                style: AppTextStyles.statNumber.copyWith(
                  color: color,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
