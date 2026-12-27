// BUT-2539: "När byter ni vecka?".
library;

import 'dart:async';
import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/menu/usual_week_pattern.dart';
import 'package:butlery/models/menu/usual_weeks.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/list/butlery_radio_row.dart';
import 'package:butlery/widgets/common/section_heading.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_frame.dart';
import 'package:butlery/widgets/menu/usual_weeks/usual_sheet_confirm.dart';
import 'package:butlery/widgets/menu/usual_weeks/usual_week_text.dart';
import 'package:butlery/widgets/menu/veckomeny_lunchbox_days.dart';

/// What "När byter ni vecka?" holds.
class UsualChangeChoice {
  const UsualChangeChoice({
    required this.everyOther,
    required this.day,
    required this.starter,
    required this.other,
  });

  final bool everyOther;
  final DayOfWeek day;
  final String starter;
  final String other;

  UsualWeeks applyTo(UsualWeeks weeks) => weeks.withPattern(
    everyOther
        ? UsualWeekPattern(
            start: nextUsualChange(day, clock.now()),
            first: starter,
            second: other,
          )
        : null,
    current: weeks.weekAt(clock.now(), MealSlot.middag).id,
  );

  /// Whether both weeks it names are still there.
  bool fits(UsualWeeks weeks) =>
      weeks.byId(starter) != null && weeks.byId(other) != null;

  /// False when [weeks] already change like this, so that nothing is written
  /// and the weeks picked by hand stay.
  bool changes(UsualWeeks weeks) {
    final pattern = weeks.pattern;
    if (pattern == null) return everyOther;
    return !everyOther ||
        day != pattern.changeDay ||
        starter !=
            pattern.weekIdAt(
              nextUsualChange(day, clock.now()),
              MealSlot.middag,
            );
  }
}

class UsualChangeSheet extends StatefulWidget {
  const UsualChangeSheet({
    super.key,
    required this.weeks,
    required this.current,
    required this.onDone,
    this.notice,
  });

  /// The two that take turns.
  final List<NamedUsualWeek> weeks;

  /// The saved weeks; null while a new pair is made.
  final UsualWeeks? current;
  final String? notice;
  final Future<String?> Function(BuildContext, UsualChangeChoice) onDone;

  @override
  State<UsualChangeSheet> createState() => _UsualChangeSheetState();
}

class _UsualChangeSheetState extends State<UsualChangeSheet>
    with UsualSheetSaving {
  bool _picked = false;
  late bool _everyOther =
      widget.current == null || widget.current!.pattern != null;
  late DayOfWeek _day =
      widget.current?.pattern?.changeDay ?? DayOfWeek.values[4] /* Friday */;
  late String _starter =
      widget.current?.pattern?.weekIdAt(
        nextUsualChange(_day, clock.now()),
        MealSlot.middag,
      ) ??
      _newStarter;

  /// A new pair names the week that is running first, so the other one begins
  /// at the change day, unless that is today.
  String get _newStarter {
    final now = clock.now();
    final today = DateTime(now.year, now.month, now.day);
    final starts = nextUsualChange(_day, now) == today
        ? widget.weeks.first
        : widget.weeks.last;
    return starts.id;
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final locale = Localizations.localeOf(context).toString();
    final choice = UsualChangeChoice(
      everyOther: _everyOther,
      day: _day,
      starter: _starter,
      other: widget.weeks.firstWhere((w) => w.id != _starter).id,
    );
    return ButlerySheetFrame(
      title: l.usualWeeksWhenTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppDimensions.space12,
        children: [
          RadioGroup<bool>(
            groupValue: _everyOther,
            onChanged: (v) => setState(() => _everyOther = v ?? _everyOther),
            child: ButlerySheetCard(
              margin: false,
              rows: [
                ButleryRadioRow<bool>(
                  title: l.usualWeeksEveryOther,
                  value: true,
                ),
                ButleryRadioRow<bool>(
                  title: l.usualWeeksISwitch,
                  value: false,
                ),
              ],
            ),
          ),
          if (_everyOther) ...[
            VeckomenyLunchboxDays(
              keyPrefix: 'usual-week-change-day',
              title: l.usualWeeksChangeDay,
              hint: '',
              selected: {_day},
              onToggle: (d) => setState(() {
                _day = d;
                if (widget.current?.pattern == null && !_picked) {
                  _starter = _newStarter;
                }
              }),
            ),
            SectionHeading(
              l.usualWeeksStarts(
                DateFormat.MMMMEEEEd(
                  locale,
                ).format(nextUsualChange(_day, clock.now())),
              ),
            ),
            RadioGroup<String>(
              groupValue: _starter,
              onChanged: (v) => setState(() {
                _picked = true;
                _starter = v ?? _starter;
              }),
              child: ButlerySheetCard(
                margin: false,
                rows: [
                  for (final week in widget.weeks)
                    ButleryRadioRow<String>(title: week.name, value: week.id),
                ],
              ),
            ),
            Text(
              l.usualWeeksFromDinner,
              style: AppTextStyles.captionBase.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          UsualSheetConfirm(
            label: l.usualWeeksDone,
            notice: widget.notice,
            error: error,
            busy: busy,
            onPressed: () => unawaited(
              finish<void>(null, () => widget.onDone(context, choice)),
            ),
          ),
        ],
      ),
    );
  }
}
