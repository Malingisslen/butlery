/// What the week does when a party (BUT-2546) is tapped or a dish is put on
/// one by hand.
library;

import 'package:collection/collection.dart' show groupBy;
import 'package:flutter/material.dart';

import 'package:butlery/core/di/leftover_dinners_from_locator.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/viewmodels/menu/party_dish_verdict.dart';
import 'package:butlery/viewmodels/menu/party_week_view.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/views/party/party_dinner_view.dart';
import 'package:butlery/widgets/menu/calendar/calendar_slot_cells.dart';
import 'package:butlery/widgets/menu/calendar/meal_actions.dart';
import 'package:butlery/widgets/menu/manual_add_confirm.dart';
import 'package:butlery/widgets/menu/party/party_entry.dart';

/// A tap on a dish in the week: a party's middag opens the party's page for
/// those who may change it, everything else the dish's rows.
Future<void> showMealOrParty(
  BuildContext context, {
  required WeeklyMenuPlanViewModel vm,
  required DayOfWeek day,
  required MealSlot slot,
  required HouseholdWeekViewModel? household,
  required ValueChanged<WeeklyMenuPlanEntry> openRecipe,
  PresenceTapCallback? openPresence,
  bool Function() partyEnabled = partyDinnerEnabled,
}) async {
  final plan = vm.plan;
  if (slot == MealSlot.middag &&
      plan != null &&
      partyShownOn(plan, day, on: partyEnabled()) &&
      // A teen reads the page and changes nothing on it.
      (partyAllowed(vm, household) || (household?.isTeen ?? false))) {
    for (final e in partyDishesOn(plan, day)) {
      household?.markEntrySeen(e);
    }
    await openPartyPage(context, vm: vm, day: day, household: household);
    return;
  }
  await showMealActions(
    context,
    vm: vm,
    day: day,
    slot: slot,
    openPresence: openPresence,
    household: household,
    openRecipe: openRecipe,
  );
}

/// Asks before a dish the guests may not eat is put on [day]'s [slot] by hand.
/// True to go ahead: no guest needs there, nothing conflicts, or the person
/// chose to add it anyway. A recipe not read here cannot be asked about; the
/// week marks it as not checked.
Future<bool> confirmForGuests(
  BuildContext context,
  WeeklyMenuPlanViewModel vm, {
  required DayOfWeek day,
  required MealSlot slot,
  required Recipe? recipe,
}) async {
  final needs = guestNeedsAt(vm, day, slot);
  if (needs.isEmpty || recipe == null) return true;
  final ok = await confirmManualAdd(context, [recipe], guestNeeds: needs);
  return ok && context.mounted;
}

/// [confirmForGuests] for several [dishes] at once, each with what the food
/// where it lands must be: one question per set of needs.
Future<bool> confirmDishesForGuests(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  Map<WeeklyMenuPlanEntry, Set<String>> dishes,
) async {
  final groups = groupBy(dishes.keys, (e) => ([...dishes[e]!]..sort()).join());
  for (final entries in groups.values) {
    final recipes = [
      for (final e in entries) ?vm.resolveForNavigation(e.recipeId),
    ];
    if (recipes.isEmpty) continue;
    final ok = await confirmManualAdd(
      context,
      recipes,
      guestNeeds: dishes[entries.first]!,
    );
    if (!ok || !context.mounted) return false;
  }
  return true;
}
