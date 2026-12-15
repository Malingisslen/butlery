/// What a fixed day demands of a dish, allergen-wise, and whether a dish
/// clears it (BUT-2490). Pure: no I/O, no clock.
///
/// Only the allergen half of a rule is judged, with the bar automatic
/// placement uses ([MenuService.matchesConstraint]: every key trusted FREE).
/// Taste and tags are not allergen demands and are never judged here.
library;

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/fixed_days/fixed_day_reading.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu_service.dart';

abstract final class FixedDayAllergenCheck {
  /// The allergen keys [rule] demands for its place, empty when it demands
  /// none or is paused.
  static Set<String> demandOf(RecurringDayRule rule, Lexicon lexicon) {
    if (!rule.isActive) return const {};
    return FixedDayReader.read(
      rule.text,
      rule.meal,
      lexicon,
      need: rule.need.toSet(),
    ).constraint.allergenFree;
  }

  /// Whether [recipe] clears [demand]. A recipe nobody has tagged, or one
  /// with a part that cannot be read, reads as not free.
  static bool satisfies(Recipe recipe, Set<String> demand) =>
      demand.isEmpty ||
      MenuService.matchesConstraint(
        recipe,
        RecipeConstraint(count: 1, allergenFree: demand),
      );
}
