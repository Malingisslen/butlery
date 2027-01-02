import 'package:butlery/repositories/household_absence_store.dart';

/// Which household's week a person plans in, or null for their own week
/// (BUT-2561). The answer is kept per person for the session, so opening the
/// week menu costs one household query, not one per week read; a failed answer
/// is never kept. [invalidate] drops it when membership may have changed: on
/// joining a household and when a household read or save is refused. Offline,
/// a "none" from an earlier start is used ([HouseholdAbsenceStore]).
class HouseholdWeekScope {
  HouseholdWeekScope({
    required bool Function() enabled,
    required Future<String?> Function(String userId) resolve,
    HouseholdAbsenceStore? absence,
  }) : _enabled = enabled,
       _kept = KeptHouseholdAnswers(
         ask: resolve,
         isUnknown: (e) => e is HouseholdWeekScopeUnknownException,
         absence: absence,
       );

  final bool Function() _enabled;
  final KeptHouseholdAnswers<String> _kept;

  /// The household id whose week [userId] plans in, or null. With the
  /// feature flag off, null without a read.
  Future<String?> householdIdFor(String userId) {
    if (!_enabled()) return Future.value(null);
    return _kept.answerFor(userId);
  }

  /// [membershipMayHaveChanged] is false when only the choice between the
  /// person's households did: someone in none still is.
  void invalidate({bool membershipMayHaveChanged = true}) =>
      _kept.drop(membershipMayHaveChanged: membershipMayHaveChanged);
}

/// The household a week belongs to could not be established: the device is
/// offline and has never fetched the person's households.
class HouseholdWeekScopeUnknownException implements Exception {
  const HouseholdWeekScopeUnknownException();

  @override
  String toString() => 'HouseholdWeekScopeUnknownException';
}
