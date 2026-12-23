// "Fasta dagar": the table of seven days and three meals. A tap on a cell
// opens the cell sheet; the table shows the state, the field takes the input.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/menu/calendar/calendar_slot_cells.dart';
import 'package:butlery/widgets/menu/fixed_days/fixed_day_label.dart';

typedef FixedDayCellTap = void Function(DayOfWeek day, MealSlot meal);

class FixedDayGrid extends StatelessWidget {
  const FixedDayGrid({
    required this.rules,
    required this.lexicon,
    required this.onTapCell,
    super.key,
  });

  final List<RecurringDayRule> rules;
  final Lexicon? lexicon;

  /// Null for someone who may not edit: no plus, and no cell answers a tap.
  final FixedDayCellTap? onTapCell;

  static const double _gap = AppDimensions.space4;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final headStyle = AppTextStyles.calendarCell.copyWith(
      color: cs.onSurfaceVariant,
    );
    final dayNames = [
      for (final d in DayOfWeek.values) l.recurringRuleDayShort(d.name),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final dayWidth = widestWord(context, dayNames, headStyle) + _gap;
        final cellWidth =
            (constraints.maxWidth - dayWidth - _gap * MealSlot.values.length) /
            MealSlot.values.length;
        return CalendarCellWidth(
          width: cellWidth,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: _gap,
            children: [
              Row(
                spacing: _gap,
                children: [
                  SizedBox(width: dayWidth),
                  for (final meal in MealSlot.values)
                    SizedBox(
                      width: cellWidth,
                      child: WholeWordText(
                        l.fixedDaysMeal(meal.name),
                        style: headStyle,
                        width: cellWidth,
                      ),
                    ),
                ],
              ),
              for (final day in DayOfWeek.values)
                IntrinsicHeight(
                  child: Row(
                    spacing: _gap,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: dayWidth,
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(
                            l.recurringRuleDayShort(day.name),
                            style: headStyle,
                          ),
                        ),
                      ),
                      for (final meal in MealSlot.values)
                        SizedBox(
                          width: cellWidth,
                          child: _Cell(
                            key: ValueKey(
                              'fixed-day-cell-${RecurringDayRule.idFor(day, meal)}',
                            ),
                            day: day,
                            meal: meal,
                            rule: _ruleAt(day, meal),
                            lexicon: lexicon,
                            onTap: onTapCell,
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  RecurringDayRule? _ruleAt(DayOfWeek day, MealSlot meal) {
    final id = RecurringDayRule.idFor(day, meal);
    for (final r in rules) {
      if (r.id == id) return r;
    }
    return null;
  }
}

class _Cell extends StatelessWidget {
  const _Cell({
    required this.day,
    required this.meal,
    required this.rule,
    required this.lexicon,
    required this.onTap,
    super.key,
  });

  final DayOfWeek day;
  final MealSlot meal;
  final RecurringDayRule? rule;
  final Lexicon? lexicon;
  final FixedDayCellTap? onTap;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final cellWidth = CalendarCellWidth.maybeOf(context);
    final current = rule;
    final Widget content;
    if (current == null) {
      content = onTap == null
          ? const SizedBox.shrink()
          : Center(
              child: ButleryIcon(
                ButleryIcons.plus,
                size: AppDimensions.iconSizeM,
                color: cs.onSurfaceVariant,
              ),
            );
    } else {
      final label = fixedDayLabel(current, lexicon);
      content = Align(
        alignment: AlignmentDirectional.centerStart,
        child: WholeWordText(
          current.paused ? '$label · ${l.recurringRulePausedShort}' : label,
          style: AppTextStyles.calendarCell.copyWith(
            color: current.paused ? cs.onSurfaceVariant : cs.onSurface,
            height: 1.15,
          ),
          width: cellWidth == null ? null : cellWidth - kCalendarCellChrome,
        ),
      );
    }
    final tap = onTap;
    if (tap == null) return CalendarCellFrame(child: content);
    final frame = CalendarCellFrame(platedByPress: true, child: content);
    final dayName = l.recurringRuleDayLong(day.name).toLowerCase();
    final mealName = l.fixedDaysMeal(meal.name).toLowerCase();
    return Semantics(
      button: true,
      label: current == null
          ? l.a11yFixedDayCellAdd(dayName, mealName)
          : l.a11yFixedDayCellEdit(dayName, mealName),
      child: CalendarCellShadow(
        child: Material(
          color: context.modeColors.surfaceCard,
          borderRadius: BorderRadius.circular(AppDimensions.radiusControl),
          child: PressFill(
            surface: PressSurface.base,
            child: InkWell(
              borderRadius: BorderRadius.circular(AppDimensions.radiusControl),
              onTap: () => tap(day, meal),
              child: frame,
            ),
          ),
        ),
      ),
    );
  }
}
