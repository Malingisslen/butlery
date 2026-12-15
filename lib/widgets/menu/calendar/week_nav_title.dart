import 'package:flutter/widgets.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';

/// Relative name for the weeks around today, the plain week number beyond
/// them, so the row answers "which week am I looking at" without arithmetic.
String weekNavTitle(BuildContext context, DateTime weekStart, DateTime now) {
  final offsetWeeks =
      (weekStart.difference(IsoWeekUtils.weekStartOf(now)).inHours / 168)
          .round();
  final l10n = context.l10n;
  return switch (offsetWeeks) {
    0 => l10n.weeklyMenuThisWeekLabel,
    1 => l10n.weeklyMenuNextWeekLabel,
    -1 => l10n.weeklyMenuLastWeekLabel,
    _ => l10n.weeklyMenuWeekTitle(IsoWeekUtils.isoWeekNumber(weekStart)),
  };
}

bool isCurrentWeek(DateTime weekStart, DateTime now) =>
    weekStart == IsoWeekUtils.weekStartOf(now);
