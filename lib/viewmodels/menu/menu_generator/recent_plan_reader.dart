import 'package:clock/clock.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/viewmodels/menu/menu_run_reads.dart';

/// What the last 1-2 weekly plans say about which dishes are worn: every
/// dish in them ([ids], BUT-1318), and those on a day that has passed
/// ([eatenIds], BUT-2537), which count as probably eaten.
class RecentPlans {
  const RecentPlans({
    this.ids = const {},
    this.eatenIds = const {},
    this.readFailed = false,
  });

  final Set<String> ids;
  final Set<String> eatenIds;
  final bool readFailed;
}

/// Collects [RecentPlans] so generation can down-weight those dishes. Empty
/// with no history (first menu ever) or when no plan service is wired;
/// generation then uses the full pool unchanged. Errors are swallowed: a
/// recent-plan read failure must never block menu generation, but it is
/// reported in `readFailed` so the screen can say that dishes may repeat.
///
/// With [reads] a week the run already holds is not read again.
Future<RecentPlans> readRecentPlans(
  WeeklyMenuPlanService? service, {
  MenuRunReads? reads,
}) async {
  if (service == null) return const RecentPlans();
  try {
    final now = clock.now();
    final thisWeek = IsoWeekUtils.weekStartOf(now);
    final lastWeek = thisWeek.subtract(const Duration(days: 7));
    // Read this week + last week only (1-2 plans) — bounded, cheap, and the
    // weeks the user is most likely repeating from.
    final read = reads?.week ?? service.readWeek;
    final (current, previous) = await (read(thisWeek), read(lastWeek)).wait;
    return RecentPlans(
      ids: {
        for (final e in [...current.plan.entries, ...previous.plan.entries])
          e.recipeId,
      },
      eatenIds: {
        for (final e in previous.plan.entries) e.recipeId,
        for (final e in current.plan.entries)
          if (e.day.isoWeekday < now.weekday) e.recipeId,
      },
      readFailed: current.readFailed || previous.readFailed,
    );
  } catch (e) {
    AppLogger.warning('Recent-plan dedup skipped: $e');
    return const RecentPlans(readFailed: true);
  }
}
