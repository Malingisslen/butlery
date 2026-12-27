import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_notices.dart';

void main() {
  setUpAll(() => initializeDateFormatting('sv'));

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

  group('the week\'s diet is why', () {
    final taco = rule(DayOfWeek.tue, 'Tacos');
    final soup = rule(DayOfWeek.thu, 'Soppa');
    final fish = rule(DayOfWeek.mon, 'Fisk');
    String? notice(List<RecurringDayRule> unmatched, Set<String> ruleIds) =>
        recurringRuleUnmatchedNotice(
          sv,
          unmatched,
          DayOfWeek.mon,
          lostToDiet: (ruleIds: ruleIds, diets: const {'vegansk'}),
        );

    test('one day', () {
      expect(
        notice([taco], {taco.id}),
        'Fast tisdag middag blev inte av: Tacos. '
        'Vi hittade inget veganskt recept som passar.',
      );
    });

    test('several days, only those it is about, in week order', () {
      expect(
        notice([soup, fish, taco], {taco.id, soup.id}),
        'Några fasta dagar fick inget recept den här veckan. '
        'Vi hittade inget veganskt recept till tisdag och torsdag.',
      );
    });

    test('nothing is added for a day it is not about', () {
      expect(
        notice([fish], {taco.id}),
        'Fast måndag middag blev inte av: Fisk',
      );
    });

    test('nothing is said of a day that has passed', () {
      expect(
        recurringRuleUnmatchedNotice(
          sv,
          [taco, soup],
          DayOfWeek.wed,
          lostToDiet: (ruleIds: {taco.id}, diets: const {'vegansk'}),
        ),
        'Fast torsdag middag blev inte av: Soppa',
      );
    });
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
