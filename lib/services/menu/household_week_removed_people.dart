import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/slot_count_map.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';

/// People the server has taken out of a household week since a phone read it
/// (BUT-2729), so a merge does not write them back. Pure.
abstract final class HouseholdWeekRemovedPeople {
  /// Those [base] names as eating, away or taking a box and [theirs] names
  /// nowhere. They are only MAYBE gone: "alla äter" empties a meal's list too,
  /// so the caller asks a roster read now before it calls anyone removed.
  static Set<String> candidates({
    required WeeklyMenuPlan base,
    required WeeklyMenuPlan theirs,
  }) => _namedIn(base).difference(_namedIn(theirs));

  /// [week] without [gone], by the server's rule in
  /// `functions/src/family/week-people-scrub.ts`; both are tested on
  /// `functions/src/__tests__/fixtures/week-departed-people.json`. Dishes,
  /// cooks and stamps are left alone. [week] itself when it names none.
  static WeeklyMenuPlan without(WeeklyMenuPlan week, Set<String> gone) {
    if (gone.isEmpty || !_namedIn(week).any(gone.contains)) return week;
    return week.copyWith(
      presenceBySlot: _withoutMembers(week.presenceBySlot, gone),
      awayBySlot: _withoutMembers(week.awayBySlot, gone),
      usualEaters: _withoutUsual(week.usualEaters, gone),
      eaterCounts: _loweredCounts(week, gone),
      lunchboxes: {
        for (final MapEntry(key: at, value: box) in week.lunchboxes.entries)
          at: ?_withoutTakers(box, gone),
      },
    );
  }

  static Set<String> _namedIn(WeeklyMenuPlan week) => {
    for (final bySlot in [week.presenceBySlot, week.awayBySlot])
      for (final slots in bySlot.values)
        for (final ids in slots.values) ...ids,
    for (final slots in week.usualEaters.values)
      for (final eaters in slots.values) ...?eaters.memberIds,
    for (final box in week.lunchboxes.values) ...box.takerIds,
  };

  static List<String> _kept(List<String> ids, Set<String> gone) => [
    for (final id in ids)
      if (!gone.contains(id)) id,
  ];

  /// An emptied list stays: it says nobody eats there, where a missing one
  /// would mean everyone.
  static Map<DayOfWeek, Map<MealSlot, List<String>>> _withoutMembers(
    Map<DayOfWeek, Map<MealSlot, List<String>>> bySlot,
    Set<String> gone,
  ) => {
    for (final MapEntry(key: day, value: slots) in bySlot.entries)
      day: {
        for (final MapEntry(key: slot, value: ids) in slots.entries)
          slot: _kept(ids, gone),
      },
  };

  static UsualEaters _withoutUsual(UsualEaters usual, Set<String> gone) {
    final out = <DayOfWeek, Map<MealSlot, MealEaters>>{};
    for (final MapEntry(key: day, value: slots) in usual.entries) {
      for (final MapEntry(key: slot, value: eaters) in slots.entries) {
        final ids = eaters.memberIds;
        final kept = ids == null ? null : _kept(ids, gone);
        if (kept != null && kept.isEmpty) continue;
        out.putIfAbsent(day, () => {})[slot] = kept == null
            ? eaters
            : MealEaters.members(kept);
      }
    }
    return out;
  }

  /// A count is lowered only by those ticked at its own meal; a number typed
  /// without names stays.
  static Map<DayOfWeek, Map<MealSlot, int>> _loweredCounts(
    WeeklyMenuPlan week,
    Set<String> gone,
  ) {
    var counts = week.eaterCounts;
    for (final MapEntry(key: day, value: slots) in week.eaterCounts.entries) {
      for (final MapEntry(key: slot, value: count) in slots.entries) {
        final ids = week.presenceBySlot[day]?[slot] ?? const <String>[];
        final removed = ids.length - _kept(ids, gone).length;
        if (removed == 0 || !isValidEaterCount(count)) continue;
        final left = count - removed;
        counts = withSlotCount(counts, day, slot, left > 0 ? left : null);
      }
    }
    return counts;
  }

  /// [box] without [gone], or null when only they would have taken it. Food
  /// already in the fridge or freezer and a leftover evening stay, with their
  /// number.
  static Lunchbox? _withoutTakers(Lunchbox box, Set<String> gone) {
    final takers = _kept(box.takerIds, gone);
    final removed = box.takerIds.length - takers.length;
    if (removed == 0) return box;
    if (box.mealBoxId != null || box.dinner != null) {
      return box.withTakers(takers, portions: box.portions);
    }
    if (takers.isEmpty) return null;
    final left = box.portions - removed;
    return box.withTakers(takers, portions: left < 1 ? 1 : left);
  }
}
