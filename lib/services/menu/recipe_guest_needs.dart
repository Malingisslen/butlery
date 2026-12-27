import 'package:clock/clock.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/guest_needs.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/guest_dish_verdict.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';

/// What the guests need of the recipe [recipeId] at a party this week or
/// tomorrow; null when it stands on none. A week that does not answer in time
/// is unread, never "no guests", and takes nothing from what the other says.
Future<GuestNeeds?> guestNeedsOfRecipe(
  String recipeId, {
  required Future<WeeklyMenuPlanRead> Function(DateTime date) readWeek,
}) async {
  Future<WeeklyMenuPlan?> planOf(DateTime week) async {
    try {
      final read = await readWeek(week).timeout(const Duration(seconds: 3));
      return read.readFailed ? null : read.plan;
    } catch (e) {
      AppLogger.warning('Party needs of a recipe unread (${e.runtimeType})');
      return null;
    }
  }

  final now = clock.now();
  final plans = await Future.wait([
    // A dish for Monday's party can be cooked on Sunday.
    for (final week in {
      IsoWeekUtils.weekStartOf(now),
      IsoWeekUtils.weekStartOf(DateTime(now.year, now.month, now.day + 1)),
    })
      planOf(week),
  ]);
  final found = [
    for (final plan in plans)
      if (plan != null) ?GuestDishVerdict.needsOfRecipe(plan, recipeId),
  ];
  final allRead = !plans.contains(null);
  if (found.isEmpty) return allRead ? null : const GuestNeeds.unread();
  final keys = {for (final needs in found) ...needs.keys};
  final variants = found.first.variants;
  return allRead
      ? GuestNeeds(keys, variants: variants)
      : GuestNeeds.partlyRead(keys, variants: variants);
}
