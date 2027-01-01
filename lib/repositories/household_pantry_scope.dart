import 'dart:async';

import 'package:butlery/repositories/household_absence_store.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';

/// Which pantry a person reads and writes: their own, or their household's
/// (BUT-2561 del 4, BUT-2491). The household's when the household week is on
/// and either the list flag is on in a shared household, or the person's own
/// pantry has already been merged into it, so nothing disappears when the
/// list flag is switched off or the household shrinks to one member after a
/// merge.
///
/// The standing is read once per person per session (one household query)
/// and kept; a failed answer is never kept. [invalidate] drops it after a
/// merge or a join and tells the pantry's listeners to start again.
class HouseholdPantryScope {
  HouseholdPantryScope({
    required bool Function() weekEnabled,
    required bool Function() listEnabled,
    required Future<HouseholdShareStanding?> Function(String userId) standing,
    HouseholdAbsenceStore? absence,
  }) : _weekEnabled = weekEnabled,
       _listEnabled = listEnabled,
       _standing = standing,
       _absence = absence;

  final HouseholdAbsenceStore? _absence;
  final bool Function() _weekEnabled;
  final bool Function() _listEnabled;
  final Future<HouseholdShareStanding?> Function(String userId) _standing;
  final Map<String, Future<HouseholdShareStanding?>> _known = {};
  final StreamController<void> _changes = StreamController<void>.broadcast();

  /// Fires when a kept standing was dropped, so a listener reads again.
  Stream<void> get changes => _changes.stream;

  bool get listEnabled => _weekEnabled() && _listEnabled();

  /// [userId]'s household standing, or null without a read when the
  /// household week is off. Throws [HouseholdShareStandingUnknownException]
  /// when the device cannot tell and remembers no earlier "none"
  /// ([HouseholdAbsenceStore]).
  Future<HouseholdShareStanding?> standingFor(String userId) {
    if (!_weekEnabled()) return Future.value(null);
    final known = _known[userId];
    if (known != null) return known;
    final absence = _absence;
    late final Future<HouseholdShareStanding?> pending;
    pending = absence == null
        ? _standing(userId)
        : absence.answer(
            userId,
            _standing(userId),
            isUnknown: (e) => e is HouseholdShareStandingUnknownException,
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

  /// The household whose pantry [userId] uses, or null for their own.
  ///
  /// When the standing read fails: with the list flag on this throws rather
  /// than show the wrong pantry, as the household week does; with it off the
  /// own pantry is used, so a person outside any household is never
  /// stopped offline. What a merged person writes there is merged at the
  /// next start ([HouseholdPantryMergeService]).
  Future<String?> householdIdFor(String userId) async {
    final HouseholdShareStanding? standing;
    try {
      standing = await standingFor(userId);
    } catch (_) {
      if (listEnabled) rethrow;
      return null;
    }
    if (standing == null) return null;
    if (standing.pantryMerged) return standing.householdId;
    if (listEnabled && standing.shared) return standing.householdId;
    return null;
  }

  /// The household whose fridge and freezer boxes [userId] uses, or null for
  /// their own: as [householdIdFor], but a person's own boxes move by their own
  /// call, so a merged pantry alone does not show the household's boxes (an
  /// unmoved own box would look gone). With the flags off after a merge the
  /// household's boxes still show.
  Future<String?> mealBoxHouseholdIdFor(String userId) async {
    final HouseholdShareStanding? standing;
    try {
      standing = await standingFor(userId);
    } catch (_) {
      if (listEnabled) rethrow;
      return null;
    }
    if (standing == null) return null;
    if (standing.mealBoxesMerged) return standing.householdId;
    if (listEnabled && standing.shared) return standing.householdId;
    return null;
  }

  /// Counts how often the kept standing was dropped, so a listener refused
  /// after someone else already dropped it does not cause another read.
  int get drops => _drops;
  int _drops = 0;

  /// [membershipMayHaveChanged] is false when only the choice between the
  /// person's households did: someone in none still is.
  void invalidate({bool membershipMayHaveChanged = true}) {
    _drop(membershipMayHaveChanged: membershipMayHaveChanged);
    _changes.add(null);
  }

  /// Drops the kept standing without telling [changes]: for a reader refused
  /// again after a new standing, since telling would start the readers that
  /// were just refused once more (BUT-2615).
  void forget() => _drop(membershipMayHaveChanged: true);

  void _drop({required bool membershipMayHaveChanged}) {
    _known.clear();
    _drops++;
    if (membershipMayHaveChanged) unawaited(_absence?.forget());
  }
}
