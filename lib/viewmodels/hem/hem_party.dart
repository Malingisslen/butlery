// lib/viewmodels/hem/hem_party.dart
//
// What Hem's card says when tonight's dinner is a party (BUT-2546).
library;

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/viewmodels/hem/hem_hero.dart';
import 'package:butlery/viewmodels/menu/party_dish_verdict.dart';
import 'package:butlery/viewmodels/menu/party_week_view.dart';

typedef HemParty = ({DayOfWeek day, int dishes, int? eaters});

/// The party whose main dish [hero] shows tonight, or null.
HemParty? hemPartyTonight(
  WeeklyMenuPlan? plan,
  HemHero? hero, {
  required bool on,
}) {
  final entry = hero?.entry;
  if (plan == null || entry == null || !hero!.isTonight) return null;
  if (entry.meal != MealSlot.middag || !partyShownOn(plan, entry.day, on: on)) {
    return null;
  }
  return (
    day: entry.day,
    dishes: partyDishesOn(plan, entry.day).length,
    eaters: plan.eaterCountFor(entry.day, MealSlot.middag),
  );
}
