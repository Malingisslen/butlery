import 'package:butlery/models/menu/weekly_menu_plan.dart';

/// Reads a person's own weeks while a household week is shown instead
/// (hushållet del 5a-ii): they stay stored when the person joins, and the
/// "Mallar och sparade menyer" sheet lists them. Kept off
/// `WeeklyMenuPlanRepository` so the router and its mocks stay unchanged.
abstract class OwnUpcomingWeeksReader {
  /// The person's own weeks among the [limit] weeks from [fromWeekStart],
  /// oldest first; weeks with no dish are left out.
  Future<List<WeeklyMenuPlan>> fetchOwnUpcomingWeeks({
    required String userId,
    required DateTime fromWeekStart,
    int limit = 12,
  });
}
