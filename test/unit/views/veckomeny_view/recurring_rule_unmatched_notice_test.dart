import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_notices.dart';

void main() {
  final sv = AppLocalizationsSv();
  RecurringDayRule rule(
    DayOfWeek day,
    String text, {
    MealSlot meal = MealSlot.middag,
  }) => RecurringDayRule(day: day, meal: meal, text: text);

  test('one unmatched rule names its day, its meal and its label', () {
    expect(
      recurringRuleUnmatchedNotice(sv, [
        rule(DayOfWeek.mon, 'Fisk'),
      ], DayOfWeek.mon),
      'Fast måndag middag blev inte av: Fisk',
    );
  });

  test('the meal word follows the rule\'s meal', () {
    expect(
      recurringRuleUnmatchedNotice(sv, [
        rule(DayOfWeek.fri, 'Tacos, snabbt', meal: MealSlot.lunch),
      ], DayOfWeek.mon),
      'Fast fredag lunch blev inte av: Tacos, snabbt',
    );
    expect(
      recurringRuleUnmatchedNotice(sv, [
        rule(DayOfWeek.sun, 'Fika', meal: MealSlot.ovrigt),
      ], DayOfWeek.mon),
      'Fast söndag övrigt blev inte av: Fika',
    );
  });

  test('a rule on a day that has passed says nothing', () {
    expect(
      recurringRuleUnmatchedNotice(sv, [
        rule(DayOfWeek.mon, 'Fisk'),
      ], DayOfWeek.tue),
      isNull,
    );
    expect(recurringRuleUnmatchedNotice(sv, const [], DayOfWeek.mon), isNull);
  });

  test('several unmatched rules get one notice', () {
    expect(
      recurringRuleUnmatchedNotice(sv, [
        rule(DayOfWeek.mon, 'Fisk'),
        rule(DayOfWeek.wed, 'Soppa'),
      ], DayOfWeek.mon),
      'Några fasta dagar fick inget recept den här veckan',
    );
  });
}
