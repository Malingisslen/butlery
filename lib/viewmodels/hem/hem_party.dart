// lib/viewmodels/hem/hem_party.dart
//
// What Hem's card says when tonight's dinner is a party (BUT-2546).
library;

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/party_needs_verdict.dart';
import 'package:butlery/viewmodels/hem/hem_hero.dart';
import 'package:butlery/viewmodels/menu/party_dish_verdict.dart';
import 'package:butlery/viewmodels/menu/party_week_view.dart';

/// [guests] is the worst any dish is to what the guests need. It says nothing
/// of the household's own allergies, which Hem does not read for a planned
/// dish.
typedef HemParty = ({
  DayOfWeek day,
  int dishes,
  int? eaters,
  PartyDishState guests,
});

/// The party whose main dish [hero] shows tonight, or null.
HemParty? hemPartyTonight(
  WeeklyMenuPlan? plan,
  HemHero? hero, {
  required bool on,
  required Recipe? Function(String recipeId) recipeById,
}) {
  final entry = hero?.entry;
  if (plan == null || entry == null || !hero!.isTonight) return null;
  if (entry.meal != MealSlot.middag || !partyShownOn(plan, entry.day, on: on)) {
    return null;
  }
  final dishes = partyDishesOn(plan, entry.day);
  final (:unsafe, :unchecked) = PartyNeedsVerdict.marks(plan, recipeById);
  return (
    day: entry.day,
    dishes: dishes.length,
    eaters: plan.eaterCountFor(entry.day, MealSlot.middag),
    guests: dishes.any((e) => unsafe.contains(e.id))
        ? PartyDishState.unsafe
        : dishes.any((e) => unchecked.contains(e.id))
        ? PartyDishState.unchecked
        : PartyDishState.fine,
  );
}
