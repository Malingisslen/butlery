// BUT-2539: one usual week: who eats and which days.
library;

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/distinct_initials.dart';
import 'package:butlery/models/menu/usual_weeks.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/menu/usual_weeks_viewmodel.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/section_heading.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_frame.dart';
import 'package:butlery/widgets/menu/calendar/eater_chip_row.dart';
import 'package:butlery/widgets/menu/usual_weeks/usual_sheet_confirm.dart';
import 'package:butlery/widgets/menu/veckomeny_lunchbox_days.dart';
import 'package:butlery/widgets/pantry/meal_boxes/meal_box_stepper.dart';

/// Without a family entered a usual week says how many eat.
const int usualDefaultCount = 2;

/// The ceiling "Vilka äter?" reads back.
const int _max = 20;

class UsualWeekSheet extends StatefulWidget {
  const UsualWeekSheet({
    super.key,
    required this.week,
    required this.vm,
    required this.boxes,
    required this.action,
    this.notice,
    this.onDone,
    this.onRename,
    this.onRemove,
  });

  final NamedUsualWeek week;
  final UsualWeeksViewModel vm;
  final bool boxes;
  final String action;
  final String? notice;
  final Future<String?> Function(BuildContext, NamedUsualWeek)? onDone;
  final ValueChanged<NamedUsualWeek>? onRename;
  final VoidCallback? onRemove;

  @override
  State<UsualWeekSheet> createState() => _UsualWeekSheetState();
}

class _UsualWeekSheetState extends State<UsualWeekSheet> with UsualSheetSaving {
  late NamedUsualWeek _week = widget.week;

  void _set(NamedUsualWeek week) => setState(() => _week = week);

  Set<DayOfWeek> _toggled(Set<DayOfWeek> days, DayOfWeek day) =>
      days.contains(day) ? ({...days}..remove(day)) : {...days, day};

  /// The last one eating cannot be unticked.
  void _toggleEater(String id) {
    final away = {..._week.away};
    if (!away.remove(id)) away.add(id);
    final roster = widget.vm.roster;
    if (roster == null || roster.every((m) => away.contains(m.memberId))) {
      return;
    }
    _set(_week.copyWith(away: away));
  }

  Widget _eaters(BuildContext context) {
    final l = context.l10n;
    final roster = widget.vm.roster;
    if (roster == null) return const SizedBox.shrink();
    if (_week.count != null || roster.length <= 1) {
      return ButlerySheetCard(
        margin: false,
        rows: [
          ButleryItemRow(
            padded: false,
            title: l.usualWeeksCountRow,
            trailing: MealBoxStepper(
              value: _week.count ?? usualDefaultCount,
              min: 1,
              max: _max,
              fewerLabel: l.a11yEatersFewer,
              moreLabel: l.a11yEatersMore,
              onChanged: (n) => _set(_week.copyWith(count: () => n)),
            ),
          ),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: AppDimensions.space8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppDimensions.space8,
        children: [
          SectionHeading(l.usualWeeksWhoEats),
          EaterChipRow(
            roster: roster,
            initials: distinctInitials([for (final m in roster) m.displayName]),
            ticked: {
              for (final m in roster)
                if (!_week.away.contains(m.memberId)) m.memberId,
            },
            conflicting: const {},
            onToggle: _toggleEater,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final done = widget.onDone;
    final rename = widget.onRename;
    final remove = widget.onRemove;
    return ListenableBuilder(
      listenable: widget.vm,
      builder: (context, _) => ButlerySheetFrame(
        title: _week.name,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppDimensions.space12,
          children: [
            _eaters(context),
            VeckomenyLunchboxDays(
              keyPrefix: 'usual-week-sheet-dinner',
              title: l.usualWeekDinnerTitle,
              hint: '',
              selected: _week.dinnerDays,
              onToggle: (d) => _set(
                _week.copyWith(dinnerDays: _toggled(_week.dinnerDays, d)),
              ),
            ),
            if (widget.boxes)
              VeckomenyLunchboxDays(
                keyPrefix: 'usual-week-sheet-lunchbox',
                hint: '',
                selected: _week.lunchboxDays,
                onToggle: (d) => _set(
                  _week.copyWith(
                    lunchboxDays: _toggled(_week.lunchboxDays, d),
                  ),
                ),
              ),
            UsualSheetConfirm(
              label: widget.action,
              notice: widget.notice,
              error: error,
              busy: busy,
              // Without the household read, a save would forget who is away.
              onPressed: widget.vm.roster == null
                  ? null
                  : () => unawaited(
                      finish(
                        _week,
                        done == null ? null : () => done(context, _week),
                      ),
                    ),
            ),
            if (rename != null && remove != null)
              ButlerySheetCard(
                margin: false,
                rows: [
                  ButleryItemRow(
                    padded: false,
                    leadingIcon: ButleryIcons.pencil,
                    title: l.usualWeeksRename,
                    onTap: () {
                      rename(_week);
                      Navigator.of(context).pop();
                    },
                  ),
                  ButleryItemRow(
                    padded: false,
                    leadingIcon: ButleryIcons.trash2,
                    title: l.usualWeeksRemove,
                    danger: true,
                    onTap: () {
                      remove();
                      Navigator.of(context).pop();
                    },
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
