import 'package:clock/clock.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/guest_needs.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/guest_dish_verdict.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';

/// How long the server is waited for, and then this phone's own copy: three
/// seconds together, which is as long as "Börja laga" is held.
const _serverPatience = Duration(milliseconds: 2500);
const _copyPatience = Duration(milliseconds: 500);

/// What the guests need of the recipe the week may name by any of [recipeIds],
/// at a party this week or tomorrow; null when it stands on none.
///
/// Only a week the server answered for can say that there is no party. When it
/// did not, a party in this phone's copy ([readCopy]) still warns, and the
/// needs are marked as not read in full.
Future<GuestNeeds?> guestNeedsOfRecipe(
  Set<String> recipeIds, {
  required Future<WeeklyMenuPlanRead> Function(DateTime date) readServer,
  required Future<WeeklyMenuPlanRead> Function(DateTime date) readCopy,
}) async {
  Future<WeeklyMenuPlanRead?> answerOf(
    Future<WeeklyMenuPlanRead> Function(DateTime date) read,
    DateTime week,
    Duration patience,
  ) async {
    try {
      return await read(week).timeout(patience);
    } catch (e) {
      AppLogger.warning('Party needs of a recipe unread (${e.runtimeType})');
      return null;
    }
  }

  Future<({WeeklyMenuPlan? plan, bool isRead})> weekOf(DateTime week) async {
    final server = await answerOf(readServer, week, _serverPatience);
    if (server != null && !server.readFailed) {
      return (plan: server.plan, isRead: true);
    }
    if (server != null && server.plan.entries.isNotEmpty) {
      return (plan: server.plan, isRead: false);
    }
    final copy = await answerOf(readCopy, week, _copyPatience);
    return (plan: copy?.plan, isRead: false);
  }

  final now = clock.now();
  final weeks = await Future.wait([
    // A dish for Monday's party can be cooked on Sunday.
    for (final week in {
      IsoWeekUtils.weekStartOf(now),
      IsoWeekUtils.weekStartOf(DateTime(now.year, now.month, now.day + 1)),
    })
      weekOf(week),
  ]);
  final found = [
    for (final (:plan, isRead: _) in weeks)
      if (plan != null) ?GuestDishVerdict.needsOfRecipe(plan, recipeIds),
  ];
  final allRead = weeks.every((w) => w.isRead);
  if (found.isEmpty) return allRead ? null : const GuestNeeds.unread();
  final keys = {for (final needs in found) ...needs.keys};
  final variants = found.first.variants;
  return allRead
      ? GuestNeeds(keys, variants: variants)
      : GuestNeeds.partlyRead(keys, variants: variants);
}
