import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

import 'package:butlery/core/extensions/localization_extension.dart';

/// 2024-01-01 was a Monday; adding `weekday - 1` days names any weekday.
final DateTime _aMonday = DateTime(2024, 1, 1);

class ReminderLabels {
  const ReminderLabels._();

  static String weekday(BuildContext context, int weekday) => DateFormat.EEEE(
    Localizations.localeOf(context).toString(),
  ).format(_aMonday.add(Duration(days: weekday - DateTime.monday)));

  /// "söndagar" / "Sundays": the weekday a reminder comes every week.
  static String weekdayPlural(BuildContext context, int weekday) =>
      context.l10n.reminderWeekdayPlural(
        ReminderLabels.weekday(context, weekday),
      );

  static String clock(BuildContext context, int hour, int minute) =>
      context.l10n.reminderClockTime(
        hour.toString().padLeft(2, '0'),
        minute.toString().padLeft(2, '0'),
      );
}
