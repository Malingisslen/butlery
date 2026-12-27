// lib/services/menu/last_party.dart

import 'package:clock/clock.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';

/// The dishes of a party that is over, for "Senast ni bjöd" (BUT-2546).
///
/// It holds what was on the table and for how many. What the food had to be is
/// left behind, and so are a dish's swaps, whose reason can be a guest's need.
class LastParty {
  const LastParty._(this.dishes, this.count);

  /// The party [week] had on [day]; null without one, or without a dish.
  static LastParty? of(WeeklyMenuPlan week, DayOfWeek day) {
    if (!week.isPartyOn(day)) return null;
    final dishes = [
      ?week.entryAt(day, MealSlot.middag),
      ...week.partyExtrasOn(day),
    ];
    return dishes.isEmpty
        ? null
        : LastParty._(
            List.unmodifiable(dishes.map(_bare)),
            week.eaterCountFor(day, MealSlot.middag),
          );
  }

  /// The main dish first when there was one, then the others as served.
  final List<WeeklyMenuPlanEntry> dishes;

  /// How many the party was planned for.
  final int? count;

  static WeeklyMenuPlanEntry _bare(WeeklyMenuPlanEntry dish) =>
      WeeklyMenuPlanEntry(
        id: dish.id,
        day: dish.day,
        slot: dish.slot,
        recipeId: dish.recipeId,
        recipeTitle: dish.recipeTitle,
        recipeImageUrl: dish.recipeImageUrl,
        recipeOwnerId: dish.recipeOwnerId,
        course: dish.course,
      );
}

/// Finds the latest party that is over, by reading this week and the weeks
/// before it until one has a party.
///
/// Memory only, over a read `WeeklyMenuPlanService` already guards, so it is no
/// `BaseService`. A week the server did not answer for ends the search: an older party is
/// never given as the latest one.
class LastPartyReader {
  LastPartyReader(this._readWeek);

  /// The most weeks one search reads.
  static const int weeksRead = 8;

  final Future<WeeklyMenuPlanRead> Function(DateTime weekStart) _readWeek;

  Object? _key;
  Future<LastParty?>? _found;

  /// The latest party in the weeks [shown] belongs to, a person's own or a
  /// household's. An answer is kept until the day is over.
  Future<LastParty?> seenFrom(WeeklyMenuPlan shown) {
    final now = clock.now();
    final key = (shown.userId, shown.householdId, now.year, now.month, now.day);
    if (_found case final found? when _key == key) return found;
    _key = key;
    late final Future<LastParty?> search;
    search = _search(shown, now).then((answer) {
      if (!answer.known && identical(_found, search)) _found = null;
      return answer.party;
    });
    return _found = search;
  }

  Future<({LastParty? party, bool known})> _search(
    WeeklyMenuPlan shown,
    DateTime now,
  ) async {
    final monday = IsoWeekUtils.weekStartOf(now);
    for (var back = 0; back < weeksRead; back++) {
      final read = await _readWeek(
        DateTime(monday.year, monday.month, monday.day - 7 * back),
      );
      final week = read.plan;
      // Which weeks are read can change under way, as when someone leaves
      // their household.
      if (read.readFailed ||
          week.userId != shown.userId ||
          week.householdId != shown.householdId) {
        return (party: null, known: false);
      }
      for (final day in DayOfWeek.values.reversed) {
        if (!week.isOver(day)) continue;
        if (LastParty.of(week, day) case final party?) {
          return (party: party, known: true);
        }
      }
    }
    return (party: null, known: true);
  }
}
