/// Turns saved weekly rules (BUT-2490) into day pins on a parsed prompt, so
/// generation and placement steer them through the same path as a typed
/// "tacofredag". Pure: no I/O, no clock.
library;

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/fixed_days/fixed_day_reading.dart';
import 'package:butlery/services/menu/meal_slot_mapper.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu_service.dart';

/// A generated menu plus the rules that found no recipe at all.
class MenuGenerationOutcome {
  const MenuGenerationOutcome({
    required this.menu,
    this.unmatchedRuleIds = const [],
  });

  static const MenuGenerationOutcome empty = MenuGenerationOutcome(menu: {});

  final Map<String, List<Recipe>> menu;

  /// Ids of active rule pins whose pool was empty, in pin order.
  final List<String> unmatchedRuleIds;
}

abstract final class RecurringRulePins {
  /// [parsed] with a pin for every active rule the reader understands and
  /// whose day and meal no typed pin already claims: what the user wrote
  /// this week wins over what they saved. Lunch and middag rules need the
  /// prompt to ask for that meal, and a middag rule on a day outside
  /// [ParsedMenuRequest.dinnerDays] gets none either. An övrigt rule needs
  /// no ask, since övrigt is rarely wished for.
  ///
  /// A text that reads as an allergy this version cannot check becomes a pin
  /// that [DayPin.holdsSlot]; any other unreadable text gets no pin.
  static ParsedMenuRequest merge(
    ParsedMenuRequest parsed,
    List<RecurringDayRule> rules,
    Lexicon lexicon,
  ) {
    if (rules.isEmpty || parsed.isEmpty) return parsed;
    final typed = [
      for (final pin in parsed.dayPins)
        if (!pin.fromRule) pin,
    ];
    String key(int weekday, String meal) => '$weekday|${menuMealKey(meal)}';
    final claimed = {
      for (final pin in typed) key(pin.weekdayIndex, pin.mealType),
    };
    final askedMeals = {
      for (final slot in parsed.slotRequests)
        if (slot.totalCount > 0) menuMealKey(slot.mealType),
      for (final pin in typed) menuMealKey(pin.mealType),
    };
    final rulePins = <DayPin>[];
    for (final rule in rules) {
      if (!rule.isActive) continue;
      final reading = _read(rule, lexicon);
      final holds = reading.outcome == FixedDayOutcome.allergenUnclear;
      if (!reading.isOk && !holds) continue;
      final meal = menuMealKey(reading.mealType);
      final isOvrigt = rule.meal == MealSlot.ovrigt;
      if (!isOvrigt && !askedMeals.contains(meal)) continue;
      // A fixed day on a day without middag this week is not cooked.
      if (meal == 'middag' && !parsed.allowsDinnerOn(rule.day.isoWeekday)) {
        continue;
      }
      if (claimed.contains(key(rule.day.isoWeekday, meal))) continue;
      rulePins.add(
        DayPin(
          weekdayIndex: rule.day.isoWeekday,
          mealType: reading.mealType,
          constraint: reading.constraint,
          fromRule: true,
          ruleId: rule.id,
          holdsSlot: holds,
        ),
      );
    }
    if (rulePins.isEmpty) return parsed;
    return parsed.copyWith(dayPins: [...typed, ...rulePins]);
  }

  /// Ids of active rules whose text does not read to a usable requirement
  /// now: an allergy it cannot check, an empty requirement, a day, a count
  /// or another meal in the text. They get no recipe and the week says so.
  static List<String> unreadableIds(
    List<RecurringDayRule> rules,
    Lexicon lexicon,
  ) => [
    for (final rule in rules)
      if (rule.isActive && !_read(rule, lexicon).isOk) rule.id,
  ];

  static FixedDayReading _read(RecurringDayRule rule, Lexicon lexicon) =>
      FixedDayReader.read(
        rule.text,
        rule.meal,
        lexicon,
        need: rule.need.toSet(),
      );

  /// [allowed] with the allergy guard of the rule pins: a dish only goes to
  /// a day and meal a rule governs when it clears that rule's allergen
  /// requirement, and nothing goes to a place a [DayPin.holdsSlot] pin holds.
  /// The chronological fill asks only [allowed], so without this a dish from
  /// the generic pool could take the place a rule left empty.
  static bool Function(Recipe, DayOfWeek, MealSlot) guardAllowed(
    bool Function(Recipe recipe, DayOfWeek day, MealSlot slot) allowed,
    List<DayPin> dayPins,
  ) {
    final guards = [
      for (final pin in dayPins)
        if (pin.fromRule &&
            (pin.holdsSlot || pin.constraint.allergenFree.isNotEmpty))
          pin,
    ];
    if (guards.isEmpty) return allowed;
    return (recipe, day, slot) {
      if (!allowed(recipe, day, slot)) return false;
      for (final pin in guards) {
        if (pin.weekdayIndex != day.isoWeekday ||
            mapMealTypeToSlot(pin.mealType) != slot) {
          continue;
        }
        if (pin.holdsSlot) return false;
        final need = RecipeConstraint(
          count: 1,
          allergenFree: pin.constraint.allergenFree,
        );
        if (!MenuService.matchesConstraint(recipe, need)) return false;
      }
      return true;
    };
  }

  /// The rules named by [ids], in that order.
  static List<RecurringDayRule> rulesFor(
    List<String> ids,
    List<RecurringDayRule> rules,
  ) => [
    for (final id in ids) ...rules.where((r) => r.id == id),
  ];
}
