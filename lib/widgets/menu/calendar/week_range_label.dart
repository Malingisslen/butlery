/// "13 apr–19 apr": the date range under a week's number.
library;

import 'package:flutter/widgets.dart';

import 'package:butlery/core/extensions/localization_extension.dart';

const List<String> _months = [
  'jan',
  'feb',
  'mar',
  'apr',
  'maj',
  'jun',
  'jul',
  'aug',
  'sep',
  'okt',
  'nov',
  'dec',
];

/// "28 dec".
String formatDayMonth(DateTime date) =>
    '${date.day} ${_months[date.month - 1]}';

String formatWeekRange(BuildContext context, DateTime weekStart) {
  final weekEnd = weekStart.add(const Duration(days: 6));
  return context.l10n.weeklyMenuWeekRange(
    formatDayMonth(weekStart),
    formatDayMonth(weekEnd),
  );
}

/// "7–13 dec" inside a month, "30 nov–6 dec" across two.
String formatWeekRangeCompact(BuildContext context, DateTime weekStart) {
  final weekEnd = DateTime(
    weekStart.year,
    weekStart.month,
    weekStart.day + 6,
  );
  final start = weekStart.month == weekEnd.month
      ? '${weekStart.day}'
      : formatDayMonth(weekStart);
  return context.l10n.weeklyMenuWeekRange(start, formatDayMonth(weekEnd));
}
