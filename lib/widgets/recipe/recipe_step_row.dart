// lib/widgets/recipe/recipe_step_row.dart

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/utils/duration_parser.dart';
import 'package:butlery/widgets/common/input/butlery_checkbox.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/common/surfaces/butlery_card_surface.dart';
import 'package:butlery/widgets/cooking/inline_timer_text.dart';

/// One step of a recipe: a white row with a tick box. The step the
/// cook is on carries a thin ink edge and semibold text, the ones after it
/// softer text, and a ticked one is struck through.
class RecipeStepRow extends StatelessWidget {
  const RecipeStepRow({
    required this.text,
    required this.isDone,
    required this.isActive,
    required this.onToggle,
    required this.onTimerTap,
    this.timerChip,
    this.note,
    super.key,
  });

  final String text;
  final bool isDone;
  final bool isActive;
  final VoidCallback onToggle;
  final void Function(DurationMatch match) onTimerTap;

  /// The chip's look while a timer for this step is on; null shows the phrase.
  final TimerChipView? timerChip;

  /// Drawn under the step's text.
  final Widget? note;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final style =
        (isActive ? AppTextStyles.bodyLargeBold : AppTextStyles.bodyLarge)
            .copyWith(
              color: isActive ? cs.onSurface : cs.onSurfaceVariant,
              decoration: isDone
                  ? TextDecoration.lineThrough
                  : TextDecoration.none,
            );
    return Semantics(
      label: context.l10n.a11yToggleStepDone,
      button: true,
      toggled: isDone,
      child: ButleryCardSurface(
        edgeColor: isActive ? cs.onSurface : Colors.transparent,
        clipBehavior: Clip.antiAlias,
        child: PressFill(
          surface: PressSurface.base,
          child: InkWell(
            onTap: onToggle,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppDimensions.minTouchTarget,
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppDimensions.space12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ButleryCheckboxMark(checked: isDone),
                    const SizedBox(width: AppDimensions.space12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          InlineTimerText(
                            text: text,
                            onTimerTap: onTimerTap,
                            timerChip: timerChip,
                            chipColor: cs.onSurface,
                            style: style,
                          ),
                          if (note case final note?)
                            Padding(
                              padding: const EdgeInsets.only(
                                top: AppDimensions.space8,
                              ),
                              child: note,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
