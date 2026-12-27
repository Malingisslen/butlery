/// The line under a party dish: what a guest or someone at home cannot eat,
/// that it is not checked, or how long it takes.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/menu/party_dish_verdict.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/adapt/entry_swaps.dart';
import 'package:butlery/widgets/menu/party/party_labels.dart';
import 'package:butlery/widgets/menu/week_list/week_meal_row_meta.dart';

/// Null when there is nothing to say about [entry].
Widget? partyDishStatus(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  WeeklyMenuPlanEntry entry,
) {
  final l10n = context.l10n;
  final warning = partyVerdictLine(context, partyDishVerdict(vm, entry));
  if (warning != null) return warning;
  final swaps = [
    for (final v in entry.variants.where(isDishSwap)) v.chosen,
  ];
  final minutes = vm.resolveForNavigation(entry.recipeId)?.timeMinutes;
  final text = swaps.isNotEmpty
      ? l10n.partyWithFood(swaps.join(', '))
      : minutes == null
      ? null
      : l10n.weeklyMealSheetMinutes(minutes);
  return text == null
      ? null
      : Text(
          text,
          style: AppTextStyles.captionBase.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        );
}

/// Why a dish or box is not known to be fine; null when it is.
Widget? partyVerdictLine(BuildContext context, PartyDishVerdict verdict) {
  final l10n = context.l10n;
  final cs = Theme.of(context).colorScheme;
  Widget line(String text, Color color) => Text(
    text,
    style: AppTextStyles.labelSmallBold.copyWith(color: color),
  );
  return switch (verdict.state) {
    PartyDishState.unsafe when verdict.broken.isEmpty => const MealAllergenLine(
      unsafe: true,
    ),
    PartyDishState.unsafe => line(
      containsLine(l10n, verdict.broken),
      cs.error,
    ),
    PartyDishState.unchecked => line(l10n.partyUnchecked, cs.onSurfaceVariant),
    PartyDishState.fine => null,
  };
}

/// [partyDishLine] for the box at [at].
Widget? partyBoxLine(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  BoxSlot at,
) => vm.plan?.needsOn(at.day).isEmpty ?? true
    ? null
    : partyVerdictLine(context, partyBoxVerdict(vm, at));

/// The dish sheet's and the list's line on a party's day whose guests need
/// something; null for any other dish, which keeps the week's own line.
Widget? partyDishLine(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  WeeklyMenuPlanEntry entry,
) {
  final plan = vm.plan;
  if (plan == null || plan.needsOn(entry.day).isEmpty) return null;
  return partyDishVerdict(vm, entry).state == PartyDishState.fine
      ? null
      : partyDishStatus(context, vm, entry);
}
