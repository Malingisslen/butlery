/// The ways in to a party (BUT-2546) from the week, and who may use them.
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';

import 'package:butlery/core/di/leftover_dinners_from_locator.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/slot_count_map.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe/meal_types.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/meal_slot_mapper.dart';
import 'package:butlery/services/menu/party_edits.dart';
import 'package:butlery/services/menu/party_needs_verdict.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/views/party/party_dinner_view.dart';
import 'package:butlery/widgets/menu/calendar/week_dish_link.dart';
import 'package:butlery/widgets/menu/party/party_day_sheet.dart';

/// Whether [recipe] may be suggested as a party's dessert.
bool isDessert(Recipe recipe) =>
    menuMealKey(recipe.mealType) == menuMealKey(MealTypes.dessert);

/// What a dish put at [meal] on [day] of the week on screen must be, the boxes
/// made from it included.
Set<String> guestNeedsAt(
  WeeklyMenuPlanViewModel vm,
  DayOfWeek day,
  MealSlot meal,
) {
  final plan = vm.plan;
  return plan == null
      ? const {}
      : PartyNeedsVerdict.needsToPlace(plan, day, meal);
}

bool dayHasPassed(WeeklyMenuPlan plan, DayOfWeek day) {
  final now = clock.now();
  return partyDate(plan, day).isBefore(DateTime(now.year, now.month, now.day));
}

/// Whether a party may be made or changed on the week on screen: the own week
/// or the household's, not passed, and never by a teen on the household's.
bool partyAllowed(
  WeeklyMenuPlanViewModel vm,
  HouseholdWeekViewModel? household,
) {
  final plan = vm.plan;
  return plan != null && !vm.onTrip && mayChangeDishes(plan, household);
}

/// The days a party can be made on: today and later, without a box at the
/// middag.
List<DayOfWeek> partyDays(WeeklyMenuPlanViewModel vm) {
  final plan = vm.plan;
  if (plan == null) return const [];
  return [
    for (final day in DayOfWeek.values)
      if (!dayHasPassed(plan, day) && !plan.hasBoxAt(day, MealSlot.middag)) day,
  ];
}

/// How many a new party is for: how many the week already says eat that
/// middag, else the household's size.
int partyCountFor(
  WeeklyMenuPlanViewModel vm,
  DayOfWeek day, {
  int? Function(WeeklyMenuPlan week) householdSize = leftoverHouseholdSize,
}) {
  final plan = vm.plan!;
  final count =
      plan.eaterCountFor(day, MealSlot.middag) ??
      plan.presentMemberIdsFor(day, MealSlot.middag)?.length ??
      householdSize(plan) ??
      kMinEaterCount;
  return count.clamp(kMinEaterCount, kMaxEaterCount);
}

/// The party's page, after making the party when [day] is none yet.
Future<void> makeAndOpenParty(
  BuildContext context, {
  required WeeklyMenuPlanViewModel vm,
  required DayOfWeek day,
  required HouseholdWeekViewModel? household,
}) async {
  final plan = vm.plan;
  if (plan == null) return;
  if (!plan.isPartyOn(day)) {
    if (!partyAllowed(vm, household)) return;
    final count = partyCountFor(vm, day);
    final made = await vm.editParty(
      (now) => now.id == plan.id
          ? PartyEdits.make(now, day: day, count: count)
          : now,
    );
    if (!made || !context.mounted) return;
  }
  await openPartyPage(context, vm: vm, day: day, household: household);
}

/// "Planera en bjudning": ask for the day, then the party's page.
Future<void> planParty(
  BuildContext context, {
  required WeeklyMenuPlanViewModel vm,
  required HouseholdWeekViewModel? household,
}) async {
  final day = await showPartyDaySheet(
    context,
    vm: vm,
    title: context.l10n.partyDayQuestion,
    days: partyDays(vm),
  );
  if (day == null || !context.mounted) return;
  await makeAndOpenParty(context, vm: vm, day: day, household: household);
}

/// What a dish put at each of [targets] in [weekStart]'s week must be, for
/// a recipe added from outside the week. Read only while parties are on.
Future<Set<String>?> guestNeedsInWeek(
  DateTime weekStart,
  Iterable<({DayOfWeek day, MealSlot slot})> targets,
) async {
  if (!partyDinnerEnabled()) return const {};
  try {
    final read = await ServiceLocator.get<WeeklyMenuPlanService>().readWeek(
      weekStart,
    );
    // Unknown needs are not "no needs": the caller must not add.
    if (read.readFailed) return null;
    final plan = read.plan;
    return {
      for (final (:day, :slot) in targets)
        ...PartyNeedsVerdict.needsToPlace(plan, day, slot),
    };
  } catch (e) {
    AppLogger.warning('Party needs unreadable (${e.runtimeType})');
    return null;
  }
}
