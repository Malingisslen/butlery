// BUT-2539: how a usual week is said in a row, and which day comes next.
library;

import 'package:intl/intl.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/usual_weeks.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/widgets/common/feedback/partial_outcome.dart'
    show PartialOutcome;

/// "fredag", for a sentence.
String usualWeekdayName(DayOfWeek day, String locale) =>
    // 1 January 2024 was a Monday.
    DateFormat.EEEE(locale).format(DateTime(2024, 1, 1 + day.index));

/// The next date that is a [day], today included.
DateTime nextUsualChange(DayOfWeek day, DateTime now) => DateTime(
  now.year,
  now.month,
  now.day + (day.isoWeekday - now.weekday) % DateTime.daysPerWeek,
);

/// "Alla äter", "Anna och Erik äter" or "2 äter". Nothing is claimed about names
/// while the [roster] is unread.
String usualWeekEaters(
  AppLocalizations l,
  NamedUsualWeek week,
  List<HouseholdRosterMember>? roster,
) {
  if (week.count case final count?) return l.usualWeeksCountEats(count);
  if (week.away.isEmpty) return l.usualWeeksEveryoneEats;
  if (roster == null) return '';
  final ids = week.eatersOf([for (final m in roster) m.memberId]);
  if (ids == null) return l.usualWeeksEveryoneEats;
  return l.usualWeeksNamesEat(
    PartialOutcome.joinNames([
      for (final m in roster)
        if (ids.contains(m.memberId)) m.displayName,
    ], l.partialOutcomeListAnd),
  );
}

/// The line under a usual week in "Fasta dagar": who eats, and its middag days
/// where they are not all of them.
String usualWeekLine(
  AppLocalizations l,
  NamedUsualWeek week,
  List<HouseholdRosterMember>? roster,
) {
  final days = week.dinnerDays;
  final said = days.length == DayOfWeek.values.length
      ? null
      : l.usualWeeksDinnerOn(
          days.isEmpty
              ? l.usualWeekSummaryNoDay
              : [
                  for (final d in DayOfWeek.values)
                    if (days.contains(d)) d.displayLabel,
                ].join(', '),
        );
  return [
    usualWeekEaters(l, week, roster),
    ?said,
  ].where((part) => part.isNotEmpty).join(' · ');
}
