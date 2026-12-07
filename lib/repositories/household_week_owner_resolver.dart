import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/repositories/firebase/firebase_household_week_plan_repository.dart'
    show HouseholdWeekOwner;

/// Answers [HouseholdWeekScope]'s question, and the first time an adult's
/// session finds a household whose week has not started, asks the server to
/// move the group's coming weeks in before the week is read (BUT-2561). The
/// scope keeps the answer for the session, so this runs at most once per
/// person per session; the week view shows its loading state meanwhile.
///
/// A failed start is logged and the household week is still used: the move
/// fills free slots only and is stamped on the household, so the next
/// session tries again and nothing is lost. A teen's app does not ask,
/// because the server refuses everyone under 18.
class HouseholdWeekOwnerResolver {
  HouseholdWeekOwnerResolver({
    required Future<HouseholdWeekOwner?> Function(String userId) lookup,
    required Future<void> Function(String householdId) start,
    required bool Function() isAdult,
  }) : _lookup = lookup,
       _start = start,
       _isAdult = isAdult;

  final Future<HouseholdWeekOwner?> Function(String userId) _lookup;
  final Future<void> Function(String householdId) _start;
  final bool Function() _isAdult;

  Future<String?> call(String userId) async {
    final owner = await _lookup(userId);
    if (owner == null) return null;
    if (!owner.started && _isAdult()) {
      try {
        await _start(owner.householdId);
      } catch (e) {
        AppLogger.warning(
          'startHouseholdWeek failed for ${owner.householdId}; '
          'using the household week as it is ($e)',
        );
      }
    }
    return owner.householdId;
  }
}
