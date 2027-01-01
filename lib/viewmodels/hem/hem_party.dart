// lib/viewmodels/hem/hem_party.dart
//
// What Hem says when tonight's dinner is a party (BUT-2546).
library;

import 'package:clock/clock.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/party_needs_verdict.dart';
import 'package:butlery/viewmodels/hem/hem_dish_verdict.dart';
import 'package:butlery/viewmodels/hem/hem_hero.dart';
import 'package:butlery/viewmodels/menu/party_dish_verdict.dart';
import 'package:butlery/viewmodels/menu/party_week_view.dart';
import 'package:butlery/viewmodels/menu/weekly_allergen_marks.dart';

/// [dishes] are the party's own. [guests] is the worst any dish of the day is
/// to what the guests need or someone at home avoids, its lunch, övrigt and
/// boxes too (V-250). The main dish's line on the card speaks for the
/// household, so here it counts for the guests only.
typedef HemParty = ({
  DayOfWeek day,
  int dishes,
  int? eaters,
  PartyDishState guests,
});

/// Whether [hero] shows tonight's planned dinner. The party's row is on its
/// card then, and otherwise on its own.
bool hemShowsTonight(HemHero? hero) =>
    hero != null && hero.isTonight && hero.entry != null;

/// Tonight's party, or null: the one whose main dish [hero] shows, else
/// today's, which may have no main dish.
HemParty? hemPartyTonight(
  WeeklyMenuPlan? plan,
  HemHero? hero, {
  required bool on,
  required Recipe? Function(String recipeId) recipeById,
  HemDishVerdict? household,
}) {
  if (plan == null) return null;
  final day = hemShowsTonight(hero)
      ? hero!.entry!.day
      : hemTodayIn(plan, clock.now());
  if (day == null || !partyShownOn(plan, day, on: on)) return null;
  final today = plan.entries.where((e) => e.day == day);
  final (:unsafe, :unchecked) = PartyNeedsVerdict.marks(plan, recipeById);
  final boxes = PartyNeedsVerdict.boxMarks(plan, recipeById);
  final atHome = {
    for (final e in today)
      if (!hemShowsTonight(hero) || e.id != hero!.entry!.id) household?.of(e),
    for (final at in boxesOn(plan, day)) household?.ofBox(at),
  };
  return (
    day: day,
    dishes: partyDishesOn(plan, day).length,
    eaters: plan.eaterCountFor(day, MealSlot.middag),
    guests:
        today.any((e) => unsafe.contains(e.id)) ||
            boxes.unsafe.any((at) => at.day == day) ||
            atHome.contains(LunchboxVerdict.unsafe)
        ? PartyDishState.unsafe
        : today.any((e) => unchecked.contains(e.id)) ||
              boxes.unchecked.any((at) => at.day == day) ||
              atHome.contains(LunchboxVerdict.unjudged)
        ? PartyDishState.unchecked
        : PartyDishState.fine,
  );
}
