/// The trips laid over the household week on screen (hushållet del 5b), for
/// the readers that decide who eats: the suggestion's dislikes and allergen
/// guard, the calendar's allergen marks and "Vilka äter?". The week the view
/// model keeps and saves stays raw; only [WeekTripOverlayManager.overlaid]
/// carries the trips.
library;

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/family/household_trip.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/family/household_trip_service.dart';
import 'package:butlery/viewmodels/menu/trip_overlay.dart';

/// Holds the trips last read for the week's household, the person's own trip
/// from the device copy and the household's roster ids.
///
/// The trips are read only when asked ([refresh]: the trip sheet, Få förslag
/// and "Vilka äter?"), never when the week opens (Malin, kort A1). Without a
/// roster, or after a failed read, nobody else counts as away: everyone home
/// is the safe direction for the allergen marks.
///
/// `eaterCounts` are left as stored: a guest count above the people home
/// widens the allergen check to the whole household, the safe direction,
/// even on a traveller's day.
class WeekTripOverlayManager {
  WeekTripOverlayManager({
    required HouseholdTripService? trips,
    required Future<List<String>?> Function() loadRoster,
    required void Function() onChanged,
  }) : _service = trips,
       _loadRoster = loadRoster,
       _onChanged = onChanged {
    _service?.addListener(_onChanged);
  }

  final HouseholdTripService? _service;
  final Future<List<String>?> Function() _loadRoster;
  final void Function() _onChanged;

  List<String>? _rosterIds;
  String? _tripsHousehold;
  List<HouseholdTrip> _read = const [];

  /// The roster the calendar already read when the week opened, so the own
  /// trip counts without a read of its own.
  void setRoster(List<String>? ids) {
    final next = ids == null || ids.isEmpty ? null : List<String>.of(ids);
    if (_sameIds(next, _rosterIds)) return;
    _rosterIds = next;
    _onChanged();
  }

  /// The household's roster ids read now, for a merge that must know who is
  /// gone (BUT-2729); null when they cannot be read. The roster in use here
  /// is left alone: it changes together with the calendar's.
  Future<List<String>?> readRosterIds() => _loadRoster();

  /// Reads the trips of [plan]'s household afresh, and the roster when the
  /// calendar has not handed one over. A personal week reads nothing.
  Future<void> refresh(WeeklyMenuPlan? plan) async {
    final householdId = plan?.householdId;
    final service = _service;
    if (householdId == null || service == null) return;
    if (_rosterIds == null) {
      try {
        setRoster(await _loadRoster());
      } catch (e) {
        AppLogger.warning('Trip roster unreadable (${e.runtimeType})');
      }
    }
    List<HouseholdTrip> read;
    try {
      read = await service.readTrips(householdId);
    } catch (e) {
      AppLogger.warning('Trips unreadable (${e.runtimeType})');
      read = const [];
    }
    _tripsHousehold = householdId;
    _read = read;
    _onChanged();
  }

  /// The signed-in person's own trip in [plan]'s household, from the device
  /// copy; null on a personal week.
  HouseholdTrip? ownTrip(WeeklyMenuPlan? plan) {
    final householdId = plan?.householdId;
    if (householdId == null) return null;
    try {
      return _service?.ownTrip(householdId: householdId);
    } catch (e) {
      AppLogger.warning('Own trip unreadable (${e.runtimeType})');
      return null;
    }
  }

  /// Every trip known for [plan]'s household: the last read, with the own
  /// trip taken from the device copy, which a save or delete here updates
  /// before any read does.
  List<HouseholdTrip> tripsFor(WeeklyMenuPlan? plan) {
    final householdId = plan?.householdId;
    if (householdId == null) return const [];
    final own = ownTrip(plan);
    final read = householdId == _tripsHousehold
        ? _read
        : const <HouseholdTrip>[];
    return [
      for (final trip in read)
        if (own == null || trip.uid != own.uid) trip,
      ?own,
    ];
  }

  /// [raw] with the trips laid over it, or [raw] itself when there is
  /// nothing to lay over. Read it; never save it.
  WeeklyMenuPlan? overlaid(WeeklyMenuPlan? raw) {
    final roster = _rosterIds;
    if (raw == null || roster == null || raw.householdId == null) return raw;
    return applyTrips(raw, trips: tripsFor(raw), rosterIds: roster);
  }

  /// The members on the roster whose trip covers [day] of [plan]'s week, at
  /// a meal "who's home" applies to; övrigt follows everyone.
  Set<String> travellersOn(WeeklyMenuPlan? plan, DayOfWeek day, MealSlot slot) {
    final roster = _rosterIds;
    if (plan == null || roster == null || !kPresenceSlots.contains(slot)) {
      return const {};
    }
    return {
      for (final trip in tripsFor(plan))
        if (roster.contains(trip.uid) &&
            trip.daysInWeek(plan.weekStartDate).contains(day))
          trip.uid,
    };
  }

  /// [eaters] at [slot] on [day] without the other members whose trip covers
  /// that meal, among the trips last read; none are read for this. A member
  /// comes off only when the count held them: on [rosterIds] and ticked as
  /// home. A count set in "Vilka äter?" stands, as the recipe's portions and
  /// the shopping list take it. The signed-in person's own trip is
  /// [eatersWithoutOwnTrip]'s.
  int eatersWithoutOtherTravellers(
    WeeklyMenuPlan plan,
    DayOfWeek day,
    MealSlot slot,
    int eaters,
    List<String> rosterIds,
  ) {
    if (plan.eaterCountFor(day, slot) != null) return eaters;
    final mine = ownTrip(plan)?.uid;
    final ticked = plan.presentMemberIdsFor(day, slot);
    final away = travellersOn(plan, day, slot)
        .where(
          (id) =>
              id != mine &&
              rosterIds.contains(id) &&
              (ticked == null || ticked.contains(id)),
        )
        .length;
    return eaters > away ? eaters - away : 0;
  }

  /// [eaters] at [slot] on [day] without the signed-in person, when their
  /// own trip (the device copy) covers that meal of [plan]'s household week;
  /// null when it does not. They come off only when the count held them: on
  /// [rosterIds] and ticked as home; a count set in "Vilka äter?" stands.
  /// Nobody else's trip is read for this.
  int? eatersWithoutOwnTrip(
    WeeklyMenuPlan plan,
    DayOfWeek day,
    MealSlot slot,
    int eaters,
    List<String> rosterIds,
  ) {
    if (!kPresenceSlots.contains(slot)) return null;
    final mine = ownTrip(plan);
    if (mine == null || !mine.daysInWeek(plan.weekStartDate).contains(day)) {
      return null;
    }
    if (plan.eaterCountFor(day, slot) != null) return eaters;
    final ticked = plan.presentMemberIdsFor(day, slot);
    final held =
        rosterIds.contains(mine.uid) &&
        (ticked == null || ticked.contains(mine.uid));
    return held && eaters > 0 ? eaters - 1 : eaters;
  }

  /// [tripKey] for [plan]'s week, for the allergen marks' cache; empty
  /// while no roster is known, since nothing is laid over then.
  String tripKeyFor(WeeklyMenuPlan plan) =>
      _rosterIds == null ? '' : tripKey(tripsFor(plan), plan.weekStartDate);

  void dispose() => _service?.removeListener(_onChanged);

  static bool _sameIds(List<String>? a, List<String>? b) {
    if (a == null || b == null) return a == b;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
