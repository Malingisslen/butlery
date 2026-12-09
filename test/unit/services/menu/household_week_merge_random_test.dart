/// The household week merge over random edits of random weeks whose stored
/// entries include garbage (BUT-2561 del 2b): properties that hold for every
/// input, beside the table in `household_week_merge_test.dart`.
library;

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/household_week_merge.dart';

import 'household_week_merge_fixtures.dart';

WeekMergeResult _merge(
  WeeklyMenuPlan base,
  WeeklyMenuPlan mine,
  WeeklyMenuPlan theirs,
) => HouseholdWeekMerge.merge(base: base, mine: mine, theirs: theirs);

void main() {
  group('sameContent', () {
    final week = mergeWeek([
      mergeDish('a', DayOfWeek.mon, MealSlot.middag, 'r1'),
      mergeDish('b', DayOfWeek.tue, MealSlot.lunch, 'r2'),
    ]);
    const meal = (day: DayOfWeek.mon, slot: MealSlot.lunch);
    WeeklyMenuPlan withOnly({
      List<WeeklyMenuPlanEntry>? entries,
      Map<DayOfWeek, Map<MealSlot, List<String>>> presence = const {},
      Map<DayOfWeek, Map<MealSlot, int>> counts = const {},
      Map<BoxSlot, Lunchbox> boxes = const {},
    }) => mergeWeek(
      entries ?? week.entries,
      presence: presence,
      counts: counts,
      boxes: boxes,
    );

    test('ignores revision, stamps, contributors and dish order', () {
      final other = mergeWeek(
        [
          for (final e in week.entries.reversed)
            e.withChanged(stampBy(mergeMe, 9)),
        ],
        rev: 'rev-other',
        contributors: const [mergeMe],
      );
      expect(HouseholdWeekMerge.sameContent(week, other), isTrue);
    });

    test('sees a changed dish, presence, count or box', () {
      for (final other in [
        withOnly(entries: [week.entries.first]),
        withOnly(
          presence: {
            meal.day: {
              meal.slot: ['a'],
            },
          },
        ),
        withOnly(
          counts: {
            meal.day: {meal.slot: 2},
          },
        ),
        withOnly(boxes: {meal: mergeBoxOf('x')}),
      ]) {
        expect(HouseholdWeekMerge.sameContent(week, other), isFalse);
      }
    });
  });

  for (var seed = 1; seed <= 300; seed++) {
    test('seed $seed', () {
      final rnd = Random(seed);
      final base = _randomWeek(rnd);
      final mine = _mutate(rnd, base, 'm');
      final theirs = _mutate(rnd, base, 't');
      final r = _merge(base, mine, theirs);

      // Every dish comes from one of the two versions, unchanged.
      final candidates = [...mine.entries, ...theirs.entries];
      for (final e in r.plan.entries) {
        expect(
          candidates.any((c) => HouseholdWeekMerge.sameEntry(c, e)),
          isTrue,
          reason: 'seed $seed: ${showDish(e)} is in neither version',
        );
      }
      // No lunch or middag holds more than either version held there. A
      // garbage entry can parse into a dish at a taken meal, so the bound is
      // the versions', not one.
      int at(WeeklyMenuPlan p, DayOfWeek d, MealSlot s) =>
          p.entriesAt(d, s).length + (p.hasBoxAt(d, s) ? 1 : 0);
      for (final d in _days) {
        for (final s in [MealSlot.lunch, MealSlot.middag]) {
          expect(
            at(r.plan, d, s),
            lessThanOrEqualTo(max(1, max(at(mine, d, s), at(theirs, d, s)))),
            reason: 'seed $seed: ${d.name} ${s.name}',
          );
        }
      }
      // An untouched side contributes nothing of its own.
      expect(
        HouseholdWeekMerge.sameContent(_merge(base, base, theirs).plan, theirs),
        isTrue,
        reason: 'seed $seed: mine untouched gives theirs',
      );
      expect(
        HouseholdWeekMerge.sameContent(_merge(base, mine, base).plan, mine),
        isTrue,
        reason: 'seed $seed: theirs untouched gives mine',
      );
      expect(
        HouseholdWeekMerge.sameContent(_merge(base, mine, mine).plan, mine),
        isTrue,
        reason: 'seed $seed: the same edit twice is that edit',
      );
      expect(r.plan.revId, theirs.revId);
    });
  }
}

const _days = DayOfWeek.values;
const _slots = MealSlot.values;

/// A stored week, parsed from a map that also holds entries that are not
/// dishes, the way a hand-rolled client could write them.
WeeklyMenuPlan _randomWeek(Random rnd) {
  final entries = <WeeklyMenuPlanEntry>[];
  final taken = <(DayOfWeek, MealSlot)>{};
  for (var i = 0; i < rnd.nextInt(10); i++) {
    final day = _days[rnd.nextInt(_days.length)];
    final slot = _slots[rnd.nextInt(_slots.length)];
    if (!slot.isMulti && !taken.add((day, slot))) continue;
    entries.add(
      mergeDish(
        'b$i',
        day,
        slot,
        'r${rnd.nextInt(6)}',
        changed: rnd.nextBool()
            ? stampBy(rnd.nextBool() ? mergeMe : mergeThem, i)
            : null,
      ),
    );
  }
  final raw = mergeWeek(entries).toFirestore();
  return WeeklyMenuPlan.fromMap('hh1_2026-W50', {
    ...raw,
    'entries': [
      ...(raw['entries'] as List),
      if (rnd.nextBool()) 'garbage',
      if (rnd.nextBool()) {'day': 17, 'slot': <String>[]},
      if (rnd.nextBool()) 3.5,
    ],
  });
}

/// [base] after a handful of edits a person could make, each keeping one
/// dish or box per lunch and middag.
WeeklyMenuPlan _mutate(Random rnd, WeeklyMenuPlan base, String who) {
  var entries = [...base.entries];
  var boxes = Map<BoxSlot, Lunchbox>.of(base.lunchboxes);
  final presence = {
    for (final MapEntry(:key, :value) in base.presenceBySlot.entries)
      key: Map<MealSlot, List<String>>.of(value),
  };
  bool free(DayOfWeek d, MealSlot s, String exceptId) =>
      s.isMulti ||
      (!boxes.containsKey((day: d, slot: s)) &&
          !entries.any((e) => e.id != exceptId && e.day == d && e.slot == s));
  for (var i = 0; i < rnd.nextInt(5); i++) {
    final day = _days[rnd.nextInt(_days.length)];
    final slot = _slots[rnd.nextInt(_slots.length)];
    switch (rnd.nextInt(6)) {
      case 0:
        if (free(day, slot, '')) {
          entries.add(mergeDish('$who$i', day, slot, 'r${rnd.nextInt(6)}'));
        }
      case 1:
        if (entries.isNotEmpty) entries.removeAt(rnd.nextInt(entries.length));
      case 2:
        if (entries.isNotEmpty) {
          final at = rnd.nextInt(entries.length);
          final e = entries[at];
          if (free(day, slot, e.id)) {
            entries[at] = e.copyWith(day: day, slot: slot);
          }
        }
      case 3:
        if (entries.isNotEmpty) {
          final at = rnd.nextInt(entries.length);
          final e = entries[at];
          entries[at] = mergeDish(e.id, e.day, e.slot, 'r${rnd.nextInt(6)}');
        }
      case 4:
        entries = [
          for (final e in entries) e.withChanged(stampBy(who, rnd.nextInt(99))),
        ];
      case 5:
        final at = (day: day, slot: slot);
        if (slot.isMulti || free(day, slot, '')) {
          boxes[at] = mergeBoxOf('r${rnd.nextInt(6)}');
        } else if (boxes.containsKey(at)) {
          boxes.remove(at);
        }
        (presence[day] ??= {})[slot] = [if (rnd.nextBool()) mergeMe, mergeThem];
    }
  }
  boxes = {
    for (final MapEntry(:key, :value) in boxes.entries)
      if (key.slot.isMulti ||
          !entries.any((e) => e.day == key.day && e.slot == key.slot))
        key: value,
  };
  return mergeWeek(
    entries,
    rev: 'rev-$who',
    baseRev: base.revId,
    presence: presence,
    boxes: boxes,
  );
}
