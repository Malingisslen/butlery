/// Adding a dish to a party's page. Starter and side open the recipe search,
/// since nothing marks a recipe as either; the main dish and the dessert get
/// suggestions that are safe for the guests and the household, and the search.
/// Every pick goes through [confirmManualAdd] with the guests' needs.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/common/dialogs/recipe_selection_dialogs.dart';
import 'package:butlery/widgets/menu/calendar/empty_cell_flow.dart';
import 'package:butlery/widgets/menu/manual_add_confirm.dart';
import 'package:butlery/widgets/menu/party/party_day_sheet.dart';
import 'package:butlery/widgets/menu/party/party_entry.dart';
import 'package:butlery/widgets/menu/party/party_labels.dart';

/// The main dish on a party's empty middag.
Future<void> addPartyMain(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  DayOfWeek day,
) => showEmptyCellFlow(
  context,
  vm: vm,
  day: day,
  slot: MealSlot.middag,
  forParty: true,
  place: (picked) => placePicked(context, vm, day, MealSlot.middag, picked),
  openLunchbox: () async {},
);

Future<void> addPartyCourseDish(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  DayOfWeek day,
  PartyCourse course,
) async {
  final label = courseLabel(context.l10n, course);
  Future<void> place(List<Recipe> picked) =>
      _place(context, vm, day, course, picked);
  if (course == PartyCourse.dessert) {
    return showEmptyCellFlow(
      context,
      vm: vm,
      day: day,
      slot: MealSlot.middag,
      forParty: true,
      title: label,
      only: isDessert,
      pickSlot: MealSlot.ovrigt,
      place: place,
      openLunchbox: () async {},
    );
  }
  final picked = await RecipeSelectionDialogs.showMenuRecipeSelector(
    context,
    categoryName: label,
  );
  if (picked == null || picked.isEmpty || !context.mounted) return;
  await place(picked);
}

Future<void> _place(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  DayOfWeek day,
  PartyCourse course,
  List<Recipe> picked,
) async {
  final plan = vm.plan;
  if (plan == null || picked.isEmpty) return;
  final there = {
    for (final e in plan.partyExtrasOn(day)) e.recipeId,
    ?plan.entryAt(day, MealSlot.middag)?.recipeId,
  };
  // There is one starter and one dessert; sides are several.
  final wanted = course == PartyCourse.side ? picked : [picked.first];
  final toAdd = [
    for (final r in wanted)
      if (!there.contains(r.id)) r,
  ];
  if (toAdd.isEmpty) {
    SnackBarUtils.showInfo(
      context,
      context.l10n.partyAlreadyThere(wanted.first.title),
    );
    return;
  }
  if (!await confirmManualAdd(
        context,
        toAdd,
        guestNeeds: guestNeedsAt(vm, day, MealSlot.middag),
      ) ||
      !context.mounted) {
    return;
  }
  final added = <Recipe>[];
  for (final recipe in toAdd) {
    // Stops at the first refusal: a full party, or a save that failed.
    if (!await vm.addPartyDish(day: day, course: course, recipe: recipe)) {
      break;
    }
    added.add(recipe);
  }
  final after = vm.plan;
  if (added.isEmpty || after == null || !context.mounted) return;
  final ids = [
    for (final e in after.partyExtrasOn(day))
      if (added.any((r) => r.id == e.recipeId)) e.id,
  ];
  final dayName = partyDayName(context, after, day);
  SnackBarUtils.showUndo(
    context,
    added.length == 1
        ? context.l10n.partyAdded(added.first.title, dayName)
        : context.l10n.partyAddedMany(added.length, dayName),
    onUndo: () => unawaited(_remove(vm, ids)),
  );
}

Future<void> _remove(WeeklyMenuPlanViewModel vm, List<String> ids) =>
    vm.editParty(
      (now) => now.entries.any((e) => ids.contains(e.id))
          ? now.copyWith(
              entries: [
                for (final e in now.entries)
                  if (!ids.contains(e.id)) e,
              ],
            )
          : now,
    );
