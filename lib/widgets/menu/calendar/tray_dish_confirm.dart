/// The one question before a dish from the overflow tray is placed by hand,
/// whichever way: a tap on a place, a drag, or "Ersätt" (BUT-2857).
library;

import 'package:collection/collection.dart' show IterableExtension;
import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/utils/allergen_label.dart';
import 'package:butlery/viewmodels/menu/manual_add_check.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/common/dialogs/confirmation_dialogs.dart';
import 'package:butlery/widgets/menu/calendar/move_picker.dart';
import 'package:butlery/widgets/menu/manual_add_confirm.dart';
import 'package:butlery/widgets/menu/party/party_entry.dart';
import 'package:butlery/widgets/menu/party/party_labels.dart';
import 'package:butlery/widgets/menu/party/party_week_actions.dart';
import 'package:butlery/widgets/menu/usual_weeks/usual_week_text.dart';
import 'package:butlery/widgets/tagging/choice_text.dart';

/// True to put [recipe] at [day]'s [slot], in [replacing]'s place when given.
/// With the per-meal allergy choice on the calendar's own verdict decides;
/// with it off each way asks as it did before.
Future<bool> confirmTrayDish(
  BuildContext context,
  WeeklyMenuPlanViewModel vm, {
  required Recipe recipe,
  required DayOfWeek day,
  required MealSlot slot,
  WeeklyMenuPlanEntry? replacing,
  Future<List<ManualAddFinding>> Function(List<Recipe>)? findingsFor,
}) async {
  if (!vm.judgesTrayPlacement) {
    if (replacing == null) {
      return confirmForGuests(
        context,
        vm,
        day: day,
        slot: slot,
        recipe: recipe,
      );
    }
    final ok = await confirmManualAdd(
      context,
      [recipe],
      guestNeeds: guestNeedsAt(vm, day, slot),
      findingsFor: findingsFor,
    );
    return ok && context.mounted;
  }

  // One question at a time: a second drop while the first waits is dropped.
  if (_asking[vm] ?? false) return false;
  _asking[vm] = true;
  try {
    return await _ask(
      context,
      vm,
      recipe: recipe,
      day: day,
      slot: slot,
      replacing: replacing,
    );
  } finally {
    _asking[vm] = false;
  }
}

final _asking = Expando<bool>();

Future<bool> _ask(
  BuildContext context,
  WeeklyMenuPlanViewModel vm, {
  required Recipe recipe,
  required DayOfWeek day,
  required MealSlot slot,
  required WeeklyMenuPlanEntry? replacing,
}) async {
  final weekId = vm.plan?.id;
  final place = _placeNow(vm, day, slot, replacing);
  // Another week, or another dish in the place, was never what was asked.
  bool asAsked() =>
      vm.plan?.id == weekId &&
      _placeNow(vm, day, slot, replacing) == place &&
      vm.overflow.any((r) => r.id == recipe.id);
  final needs = guestNeedsAt(vm, day, slot);
  final warnings = await vm.trayWarnings(
    recipe: recipe,
    day: day,
    slot: slot,
    replacing: replacing,
  );
  // Dislikes were asked about here before, and still are.
  final disliked =
      (replacing != null || needs.isNotEmpty) && await _isDisliked(recipe);
  if (!context.mounted || !asAsked()) return false;
  if (warnings.isNotEmpty || disliked) {
    final l10n = context.l10n;
    final ok = await ConfirmationDialogs.showConfirmationDialog(
      context,
      title: l10n.trayPlaceAnywayTitle,
      message: {
        for (final w in warnings) _line(context, l10n, w),
        if (disliked) l10n.menuManualAddDislikes(recipe.title),
      }.join('\n'),
      confirmText: l10n.trayPlaceAnywayConfirm,
    );
    if (!ok) return false;
  }
  return context.mounted && asAsked();
}

/// What the placement would put aside: the dish [replacing] holds, or the dish
/// or box at [day]'s [slot]. Övrigt takes a dish beside the others.
Object? _placeNow(
  WeeklyMenuPlanViewModel vm,
  DayOfWeek day,
  MealSlot slot,
  WeeklyMenuPlanEntry? replacing,
) {
  final plan = vm.plan;
  if (plan == null) return null;
  if (replacing == null && slot.isMulti) return null;
  final entry = replacing == null
      ? plan.entryAt(day, slot)
      : plan.entries.firstWhereOrNull((e) => e.id == replacing.id);
  return (
    entry?.id,
    entry?.recipeId,
    entry?.day,
    entry?.slot,
    replacing == null && plan.hasBoxAt(day, slot),
  );
}

Future<bool> _isDisliked(Recipe recipe) async {
  final findings = await ManualAddCheck(
    householdPrefs: () async => UserAllergenPreferences.none,
  ).check([recipe]);
  return findings.any((f) => f.disliked);
}

String _line(BuildContext context, AppLocalizations l10n, TrayMealWarning w) {
  // Övrigt is judged for the whole household, not for those eating a meal.
  final meal = w.slot.isMulti
      ? null
      : '${usualWeekdayName(w.day, l10n.localeName)} '
            '${mealName(context, w.slot).toLowerCase()}';
  if (!w.unsafe) {
    return meal == null
        ? '${l10n.lunchboxUnjudgedMark}.'
        : l10n.trayPlaceUnchecked(meal);
  }
  final foods = choiceList(l10n, [
    for (final a in w.allergens) allergenLabel(l10n, a).toLowerCase(),
    for (final d in w.diets) brokenDietPhrase(l10n, d),
  ]);
  if (foods.isEmpty) return '${l10n.menuAllergenUnsafeAtMeal}.';
  return meal == null
      ? l10n.trayPlaceContainsHome(foods)
      : l10n.trayPlaceContains(foods, meal);
}
