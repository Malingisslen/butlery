import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/week_plan_store.dart';

/// A week and whether the server answered for it. [week] is null when none is
/// stored; with [fromServer] false it is this device's copy, which may be old
/// and whose absence says nothing.
typedef FreshWeek = ({WeeklyMenuPlan? week, bool fromServer});

/// Reads a week from the server first and says when it could not, for a caller
/// that must not take an old copy for the week as it is (BUT-2761).
abstract interface class FreshWeekReader {
  /// As [WeekPlanStore.fetchForWeek], without its cache-first answer. Throws
  /// when neither the server nor the device has an answer.
  ///
  /// With [copyOnly] the server is not asked and this device's copy answers at
  /// once, for a caller that has waited for the server in vain.
  Future<FreshWeek> fetchFreshWeek({
    required String userId,
    required DateTime weekStart,
    bool copyOnly = false,
  });
}
