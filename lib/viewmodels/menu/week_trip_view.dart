/// "Hushållets vecka" / "Min resa" (hushållet del 5b, Vägval B): which week
/// the week menu shows while the signed-in person's own trip touches the
/// shown week of their household.
library;

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/family/household_trip.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/family/household_trip_service.dart';

/// The two tabs over the calendar.
enum WeekPlanView { household, trip }

/// Holds the view and the household "Min resa" was opened from.
///
/// "Min resa" is the person's own week (`weekly_menu_plans`), of which only
/// the trip's days in the shown week are drawn and filled. The trip is the
/// device copy, read synchronously, so the tabs cost no read. Once the trip
/// no longer touches the shown week, or is gone, the view goes back to the
/// household's week and [onTripGone] runs; the own week is left as it is.
class WeekTripView {
  WeekTripView({
    required HouseholdTripService? trips,
    required DateTime Function() shownWeek,
    required void Function() onTripGone,
  }) : _service = trips,
       _shownWeek = shownWeek,
       _onTripGone = onTripGone {
    _service?.addListener(_onTrips);
  }

  final HouseholdTripService? _service;
  final DateTime Function() _shownWeek;
  final void Function() _onTripGone;

  WeekPlanView _view = WeekPlanView.household;
  String? _householdId;

  WeekPlanView get view => _view;
  bool get onTrip => _view == WeekPlanView.trip;

  /// The trip's days in the week of [weekStart]: the trip [plan]'s household
  /// holds for the signed-in person, or on "Min resa" the trip it was opened
  /// for. Empty on a personal week, or when the trip does not touch it.
  Set<DayOfWeek> tripDaysIn(WeeklyMenuPlan? plan, DateTime weekStart) =>
      _ownTrip(onTrip ? _householdId : plan?.householdId)?.daysInWeek(
        weekStart,
      ) ??
      const {};

  /// The household whose trip sheet opens: on "Min resa" [plan] is the own
  /// week, which names no household.
  String? householdIdFor(WeeklyMenuPlan? plan) =>
      onTrip ? _householdId : plan?.householdId;

  /// The days of [weekStart] the calendar draws and a suggestion fills;
  /// null means every day.
  Set<DayOfWeek>? shownDays(DateTime weekStart) =>
      onTrip ? tripDaysIn(null, weekStart) : null;

  /// Shows "Min resa" for [plan]'s household. False, and nothing changes,
  /// when [plan] is not a household's week or the trip does not touch it.
  bool enter(WeeklyMenuPlan? plan, DateTime weekStart) {
    final householdId = plan?.householdId;
    if (onTrip || householdId == null) return false;
    if (_ownTrip(householdId)?.daysInWeek(weekStart).isEmpty ?? true) {
      return false;
    }
    _householdId = householdId;
    _view = WeekPlanView.trip;
    return true;
  }

  void leave() {
    _view = WeekPlanView.household;
    _householdId = null;
  }

  /// Whether "Min resa" still holds for the week of [weekStart]; it is left
  /// when it does not.
  bool holdsFor(DateTime weekStart) {
    if (!onTrip) return false;
    if (tripDaysIn(null, weekStart).isNotEmpty) return true;
    leave();
    return false;
  }

  /// Whether [plan] is the kind of week the view shows: on "Min resa" only a
  /// personal week.
  bool shows(WeeklyMenuPlan plan) => !onTrip || plan.householdId == null;

  /// [after] with [before]'s dishes and parties on the days "Min resa" does not draw, so
  /// a clear or a new suggestion never removes what the person cannot see.
  WeeklyMenuPlan keepHiddenDays(WeeklyMenuPlan before, WeeklyMenuPlan after) {
    final shown = shownDays(after.weekStartDate);
    if (shown == null) return after;
    return after.copyWith(
      entries: [
        for (final e in after.entries)
          if (shown.contains(e.day)) e,
        for (final e in before.entries)
          if (!shown.contains(e.day)) e,
      ],
      parties: before.parties == null && after.parties == null
          ? null
          : {
              ...?after.partiesWhere(shown.contains),
              ...?before.partiesWhere((day) => !shown.contains(day)),
            },
    );
  }

  HouseholdTrip? _ownTrip(String? householdId) {
    if (householdId == null) return null;
    try {
      return _service?.ownTrip(householdId: householdId);
    } catch (e) {
      AppLogger.warning('Own trip unreadable (${e.runtimeType})');
      return null;
    }
  }

  void _onTrips() {
    if (onTrip && !holdsFor(_shownWeek())) _onTripGone();
  }

  void dispose() => _service?.removeListener(_onTrips);
}
