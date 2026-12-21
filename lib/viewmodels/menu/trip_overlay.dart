/// Lays the household members' trips over a household week in memory
/// (hushållet del 5b): the traveller counts as away for lunch and middag on
/// the trip's days, for the dislikes, the per-meal allergen scope, "Vilka
/// äter?" and their own cell. Pure: no reads, no writes.
library;

import 'package:butlery/models/family/household_trip.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';

/// [plan] with every trip in [trips] whose traveller is in [rosterIds] laid
/// over the days of the plan's week it covers, in [kPresenceSlots] only
/// (övrigt follows everyone). On those slots the traveller leaves the
/// present list (the stored one, or [rosterIds] when none is stored) and
/// joins the away list. Returns a copy and leaves [plan] untouched; with
/// nothing to lay over (a personal week, an empty [rosterIds], no trip in
/// the week) it returns [plan] itself.
///
/// Never save the result: stored in the week, a trip would outlive its delete.
WeeklyMenuPlan applyTrips(
  WeeklyMenuPlan plan, {
  required List<HouseholdTrip> trips,
  required List<String> rosterIds,
}) {
  if (plan.householdId == null || rosterIds.isEmpty || trips.isEmpty) {
    return plan;
  }
  final roster = rosterIds.toSet();
  final presence = _deepCopy(plan.presenceBySlot);
  final away = _deepCopy(plan.awayBySlot);
  var changed = false;
  for (final trip in trips) {
    if (!roster.contains(trip.uid)) continue;
    for (final day in trip.daysInWeek(plan.weekStartDate)) {
      for (final slot in kPresenceSlots) {
        final present = presence[day]?[slot] ?? rosterIds;
        (presence[day] ??= {})[slot] = [
          for (final id in present)
            if (id != trip.uid) id,
        ];
        final gone = away[day]?[slot] ?? const <String>[];
        (away[day] ??= {})[slot] = [
          ...gone,
          if (!gone.contains(trip.uid)) trip.uid,
        ];
        changed = true;
      }
    }
  }
  if (!changed) return plan;
  return plan.copyWith(
    presenceBySlot: presence,
    awayBySlot: away,
    updatedAt: plan.updatedAt,
  );
}

/// A key that changes exactly when the trips touching the week of
/// [weekStart] change: each traveller with the weekdays away, sorted, so the
/// allergen marks' cache does not serve marks computed without a trip.
String tripKey(List<HouseholdTrip> trips, DateTime weekStart) {
  final parts = <String>[
    for (final trip in trips)
      if (trip.daysInWeek(weekStart) case final days when days.isNotEmpty)
        '${trip.uid}:${(days.map((d) => d.index).toList()..sort()).join(',')}',
  ]..sort();
  return parts.join('|');
}

Map<DayOfWeek, Map<MealSlot, List<String>>> _deepCopy(
  Map<DayOfWeek, Map<MealSlot, List<String>>> source,
) => {
  for (final day in source.entries)
    day.key: {
      for (final slot in day.value.entries) slot.key: [...slot.value],
    },
};
