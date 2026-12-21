import 'package:clock/clock.dart';
import 'package:flutter/widgets.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/viewmodels/menu/week_fill_rest.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/viewmodels/menu_wishes_viewmodel.dart';

/// The week line counts the SAVED week, never the generated suggestion: a
/// suggestion is not planned until it is placed, and a week saved on
/// another device or in an earlier session has no suggestion at all.
String weekLineFor(BuildContext context, WeeklyMenuPlanViewModel planVm) {
  final week = IsoWeekUtils.isoWeekNumber(planVm.currentWeekStart);
  final dishes = planVm.plannedDishCount;
  if (dishes == null) return context.l10n.menuWeekBadgeOnly(week);
  if (dishes == 0) return context.l10n.menuWeekBadgeEmpty(week);
  return context.l10n.menuWeekBadgeWithCount(week, dishes);
}

/// The middagar "Snabb vecka" asks for; null falls back to what is left of
/// this week.
int? openDinnersFor(
  WeeklyMenuPlanViewModel planVm,
  MenuWishesViewModel wishes,
) {
  final plan = planVm.plan;
  if (plan == null) return null;
  final open = WeekFillRest.scopeFor(
    WeekAction.fillRest,
    plan,
    now: clock.now(),
    dinnerDays: planVm.fillDaysOf(wishes.dinnerDays),
  ).dinnerDays.length;
  return open == 0 ? null : open;
}
