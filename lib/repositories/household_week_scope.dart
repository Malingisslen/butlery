/// Which household's week a person plans in, or null for their own week
/// (BUT-2561). The answer is kept per person for the session, so opening the
/// week menu costs one household query, not one per week read; a failed answer
/// is never kept. [invalidate] drops it when membership may have changed: on
/// joining a household and when a household read or save is refused.
class HouseholdWeekScope {
  HouseholdWeekScope({
    required bool Function() enabled,
    required Future<String?> Function(String userId) resolve,
  }) : _enabled = enabled,
       _resolve = resolve;

  final bool Function() _enabled;
  final Future<String?> Function(String userId) _resolve;
  final Map<String, Future<String?>> _known = {};

  /// The household id whose week [userId] plans in, or null. With the
  /// feature flag off, null without a read.
  Future<String?> householdIdFor(String userId) {
    if (!_enabled()) return Future.value(null);
    final known = _known[userId];
    if (known != null) return known;
    final pending = _resolve(userId);
    _known[userId] = pending;
    pending.then<void>(
      (_) {},
      onError: (Object _) {
        if (identical(_known[userId], pending)) _known.remove(userId);
      },
    );
    return pending;
  }

  void invalidate() => _known.clear();
}

/// The household a week belongs to could not be established: the device is
/// offline and has never fetched the person's households.
class HouseholdWeekScopeUnknownException implements Exception {
  const HouseholdWeekScopeUnknownException();

  @override
  String toString() => 'HouseholdWeekScopeUnknownException';
}
