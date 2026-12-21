import 'package:butlery/models/menu/weekly_menu_plan.dart';

/// Reads a person's own week (`weekly_menu_plans`) whatever week the person
/// plans in otherwise (hushållet del 5b, Vägval B: "Min resa").
abstract interface class OwnWeekReader {
  /// The stored own week of [userId] for the ISO week of [weekStart], or
  /// null when none is stored.
  Future<WeeklyMenuPlan?> fetchOwnWeek({
    required String userId,
    required DateTime weekStart,
  });
}
