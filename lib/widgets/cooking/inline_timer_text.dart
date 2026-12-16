/// BUT-604: instruction text with the parsed duration phrase rendered as an
/// inline tappable timer chip.
///
/// BUT-406 shipped the Swedish duration parsing but the only way to reach the
/// timer was long-pressing a step — invisible affordance. This widget makes
/// the duration phrase itself the affordance: "grädda i `25 min ⏲` mitt i
/// ugnen". Lines without a parsable duration render as plain [Text] with the
/// same style, so callers can use it unconditionally.
library;

import 'package:butlery/theme/span_styles.dart';
import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/utils/duration_parser.dart';
import 'package:butlery/utils/step_quantity_matcher.dart';
import 'package:butlery/widgets/common/buttons/animated_pressable.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/surfaces/butlery_outlined_box.dart';
import 'package:butlery/widgets/common/layout/inline_widget_span.dart';

/// How a started timer shows in its chip instead of the phrase.
enum TimerChipMode { running, paused, finished }

class TimerChipView {
  const TimerChipView({
    required this.label,
    required this.mode,
    this.progress = 0,
  });

  final String label;
  final TimerChipMode mode;

  /// Share of the time already used, 0 to 1; fills the chip from the left.
  final double progress;
}

class InlineTimerText extends StatelessWidget {
  /// The full instruction line.
  final String text;

  /// Base style for the surrounding (non-chip) text.
  final TextStyle? style;

  /// Called with the parsed duration when the chip is tapped.
  final ValueChanged<DurationMatch> onTimerTap;

  /// Chip foreground/border color; defaults to the surrounding text color.
  final Color? chipColor;

  /// BUT-1601: ingredient amounts to show after the words they belong to.
  /// [text] itself is never changed; a mark overlapping the timer phrase is
  /// dropped.
  final List<StepQuantityMark> quantityMarks;

  /// Chip fill; defaults to the theme's raised surface. Pass the on-ink raised
  /// surface when the line sits on the ink base.
  final Color? chipFill;

  /// Text and icon colour inside the chip; defaults to [chipColor].
  final Color? chipForeground;

  /// A filled pill with no outline, as drawn in the cooking-mode step
  /// False keeps the square outlined chip.
  final bool pillChip;

  /// A started timer: the chip then shows this instead of the phrase.
  final TimerChipView? timerChip;

  const InlineTimerText({
    super.key,
    required this.text,
    required this.onTimerTap,
    this.style,
    this.chipColor,
    this.chipFill,
    this.chipForeground,
    this.pillChip = false,
    this.timerChip,
    this.quantityMarks = const [],
  });

  @override
  Widget build(BuildContext context) {
    final match = parseSwedishDurationMatch(text);
    final marks = [
      for (final m in quantityMarks)
        if (m.start >= 0 &&
            m.end <= text.length &&
            (match == null || m.end <= match.start || m.start >= match.end))
          m,
    ]..sort((a, b) => a.start.compareTo(b.start));
    if (match == null && marks.isEmpty) return Text(text, style: style);

    final children = <InlineSpan>[];
    var cursor = 0;
    void addPlain(int end) {
      for (final m in marks) {
        if (m.end <= cursor || m.end > end) continue;
        children
          ..add(TextSpan(text: text.substring(cursor, m.end)))
          ..add(_quantitySpan(m.label));
        cursor = m.end;
      }
      if (end > cursor) {
        children.add(TextSpan(text: text.substring(cursor, end)));
      }
      cursor = end;
    }

    if (match == null) {
      addPlain(text.length);
    } else {
      addPlain(match.start);
      children.add(_timerChip(context, match));
      cursor = match.end;
      addPlain(text.length);
    }
    return Text.rich(TextSpan(style: style, children: children));
  }

  // Semi-bold in parentheses, so the cook can tell what Butlery added.
  TextSpan _quantitySpan(String label) => TextSpan(
    text: ' ($label)',
    style: SpanStyles.semibold,
  );

  WidgetSpan _timerChip(BuildContext context, DurationMatch match) {
    final cs = Theme.of(context).colorScheme;
    final accent = chipColor ?? style?.color ?? cs.onSurface;
    final view = timerChip;
    final saffron = AppModeColors.actionPrimary(cs.brightness);
    final finished = view?.mode == TimerChipMode.finished;
    final onChip = finished
        ? AppModeColors.onActionPrimary(cs.brightness)
        : (chipForeground ?? accent);
    final phrase = view?.label ?? text.substring(match.start, match.end);
    final fill = finished ? saffron : (chipFill ?? cs.surfaceContainerHighest);
    final progressColor = view?.mode == TimerChipMode.paused
        ? cs.surfaceContainerHigh
        : context.modeColors.surfaceTintWarning;
    final content = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space4,
        vertical: AppDimensions.space4,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ButleryIcon(
            ButleryIcons.clock,
            size: AppDimensions.iconSizeS,
            color: onChip,
          ),
          const SizedBox(width: AppDimensions.space4),
          Text(
            phrase,
            style: (style ?? DefaultTextStyle.of(context).style)
                .merge(SpanStyles.semibold)
                .copyWith(
                  color: onChip,
                  height: 1.0,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
          ),
        ],
      ),
    );
    return inlineWidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: Semantics(
        label: context.l10n.a11yStartTimerForPhrase,
        button: true,
        // GestureDetector, not InkWell: ink splashes inside a
        // WidgetSpan clip to the paragraph's paint layer, and opaque
        // hit-testing keeps the tap from also reaching the row-level
        // tap/long-press handlers in the calling views.
        child: AnimatedPressable(
          enableHapticFeedback: false,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onTimerTap(match),
            child: ButleryOutlinedBox(
              color: fill,
              border: pillChip ? null : Border.all(color: accent),
              borderRadius: pillChip
                  ? BorderRadius.circular(AppDimensions.radiusPill)
                  : BorderRadius.zero,
              clipBehavior: Clip.antiAlias,
              child: view == null || finished
                  ? content
                  : Stack(
                      children: [
                        Positioned.fill(
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: FractionallySizedBox(
                              widthFactor: view.progress.clamp(0.0, 1.0),
                              heightFactor: 1,
                              child: ColoredBox(color: progressColor),
                            ),
                          ),
                        ),
                        content,
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
