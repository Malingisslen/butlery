import 'dart:async';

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
       _resolve = resolve,
       _absence = absence;

  final bool Function() _enabled;
  final Future<String?> Function(String userId) _resolve;
  final HouseholdAbsenceStore? _absence;
  final Map<String, Future<String?>> _known = {};

  /// The household id whose week [userId] plans in, or null. With the
  /// feature flag off, null without a read.
  Future<String?> householdIdFor(String userId) {
    if (!_enabled()) return Future.value(null);
    final known = _known[userId];
    if (known != null) return known;
    final absence = _absence;
    late final Future<String?> pending;
    pending = absence == null
        ? _resolve(userId)
        : absence.answer(
            userId,
            _resolve(userId),
            isUnknown: (e) => e is HouseholdWeekScopeUnknownException,
            isCurrent: () => identical(_known[userId], pending),
            dropKept: () => _known.remove(userId),
          );
    _known[userId] = pending;
    pending.then<void>(
      (_) {},
      onError: (Object _) {
        if (identical(_known[userId], pending)) _known.remove(userId);
      },
    );
    return pending;
  }

  /// [membershipMayHaveChanged] is false when only the choice between the
  /// person's households did: someone in none still is.
  void invalidate({bool membershipMayHaveChanged = true}) {
    _known.clear();
    if (membershipMayHaveChanged) unawaited(_absence?.forget());
  }
}

/// The household a week belongs to could not be established: the device is
/// offline and has never fetched the person's households.
class HouseholdWeekScopeUnknownException implements Exception {
  const HouseholdWeekScopeUnknownException();

  @override
  String toString() => 'HouseholdWeekScopeUnknownException';
}
