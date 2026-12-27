/// Who-changed-what on a household week (BUT-2561): the stamp a save gives
/// each dish against the revision it was built on, the two-day clean-up, and
/// the invariant that every stamped uid is in `contributorUserIds`.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/household_week_attribution.dart';

const _alice = 'user-alice';
const _bob = 'user-bob';
final _now = DateTime.utc(2026, 2, 4, 12);
final _earlier = _now.subtract(const Duration(hours: 3));

WeeklyMenuPlanEntry _dish(
  String id, {
  String recipeId = 'r1',
  DayOfWeek day = DayOfWeek.mon,
  MealSlot slot = MealSlot.middag,
  PartyCourse? course,
  ChangeStamp? changed,
}) => WeeklyMenuPlanEntry(
  id: id,
  day: day,
  slot: slot,
  recipeId: recipeId,
  recipeTitle: 'Rätt $recipeId',
  course: course,
  changed: changed,
);

WeeklyMenuPlan _week(
  List<WeeklyMenuPlanEntry> entries, {
  List<String> contributors = const [_alice, _bob],
}) => WeeklyMenuPlan.emptyHousehold(
  householdId: 'hh1',
  date: DateTime(2026, 2, 3),
).copyWith(entries: entries, contributorUserIds: contributors);

WeeklyMenuPlan _stamp(
  WeeklyMenuPlan plan,
  List<WeeklyMenuPlanEntry>? base, {
  String actor = _alice,
  DateTime? now,
}) => HouseholdWeekAttribution.stamp(
  plan: plan,
  baseEntries: base,
  actorId: actor,
  now: now ?? _now,
);

ChangeStamp? _stampOf(WeeklyMenuPlan plan, String id) =>
    plan.entries.firstWhere((e) => e.id == id).changed;

void main() {
  final bobEarlier = ChangeStamp(by: _bob, at: _earlier);
  final aliceNow = ChangeStamp(by: _alice, at: _now);

  group('against a known base', () {
    final base = [
      _dish('same', changed: bobEarlier),
      _dish('swap', recipeId: 'r2', changed: bobEarlier),
      _dish('day', day: DayOfWeek.tue, changed: bobEarlier),
      _dish('meal', slot: MealSlot.lunch, changed: bobEarlier),
    ];

    test('a starter made a dessert is stamped by the saver', () {
      WeeklyMenuPlanEntry soup(PartyCourse course) => _dish(
        'soup',
        slot: MealSlot.ovrigt,
        course: course,
        changed: bobEarlier,
      );
      WeeklyMenuPlan save(PartyCourse course) => _stamp(
        _week([
          soup(course),
        ]).copyWith(parties: {DayOfWeek.mon: const {}}),
        [soup(PartyCourse.starter)],
      );

      expect(_stampOf(save(PartyCourse.dessert), 'soup'), aliceNow);
      expect(_stampOf(save(PartyCourse.starter), 'soup'), bobEarlier);
    });

    test('a new dish, another recipe, day or meal is stamped by the saver '
        'now; an unchanged dish keeps the stored stamp', () {
      final saved = _stamp(
        _week([
          _dish('same', changed: bobEarlier),
          _dish('swap', recipeId: 'r9', changed: bobEarlier),
          _dish('day', day: DayOfWeek.wed, changed: bobEarlier),
          _dish('meal', slot: MealSlot.middag, changed: bobEarlier),
          _dish('new'),
        ]),
        base,
      );

      expect(_stampOf(saved, 'same'), bobEarlier);
      for (final id in ['swap', 'day', 'meal', 'new']) {
        expect(_stampOf(saved, id), aliceNow, reason: id);
      }
    });

    test('a dish that differs only in its stamp gets no new stamp: the '
        'stored one stands', () {
      final forged = ChangeStamp(by: _alice, at: _now);
      final saved = _stamp(_week([_dish('same', changed: forged)]), base);
      expect(_stampOf(saved, 'same'), bobEarlier);

      final unstamped = _stamp(_week([_dish('same')]), base);
      expect(_stampOf(unstamped, 'same'), bobEarlier);
    });

    test('an unchanged dish the base holds unstamped stays unstamped, '
        'whatever the save carries', () {
      final saved = _stamp(
        _week([_dish('plain', changed: aliceNow)]),
        [_dish('plain')],
      );
      expect(_stampOf(saved, 'plain'), isNull);
    });

    test('an empty base (a new week) stamps every dish', () {
      final saved = _stamp(_week([_dish('a'), _dish('b')]), const []);
      expect(saved.entries.map((e) => e.changed), [aliceNow, aliceNow]);
    });
  });

  group('without a base', () {
    test('no dish gets a new stamp; what a dish carries stays', () {
      final saved = _stamp(
        _week([_dish('carried', changed: bobEarlier), _dish('new')]),
        null,
      );
      expect(_stampOf(saved, 'carried'), bobEarlier);
      expect(_stampOf(saved, 'new'), isNull);
    });
  });

  test('the week is stamped by the saver on every save, base or not', () {
    for (final base in [null, const <WeeklyMenuPlanEntry>[]]) {
      expect(_stamp(_week(const []), base).lastChanged, aliceNow);
    }
  });

  test('the save keeps the week\'s updatedAt as given', () {
    final plan = _week([_dish('a')]).copyWith(updatedAt: DateTime(2020, 1, 1));
    expect(
      _stamp(plan, const []).updatedAt.isAtSameMomentAs(plan.updatedAt),
      isTrue,
    );
  });

  group('two-day clean-up', () {
    ChangeStamp bobAt(Duration ago) =>
        ChangeStamp(by: _bob, at: _now.subtract(ago));

    test('a stored stamp exactly two days old stays; older goes', () {
      final atLimit = bobAt(HouseholdWeekAttribution.dishStampLifetime);
      final past = bobAt(
        HouseholdWeekAttribution.dishStampLifetime +
            const Duration(milliseconds: 1),
      );
      final base = [
        _dish('limit', changed: atLimit),
        _dish('old', changed: past),
      ];

      final saved = _stamp(
        _week([_dish('limit'), _dish('old')]),
        base,
      );

      expect(_stampOf(saved, 'limit'), atLimit);
      expect(_stampOf(saved, 'old'), isNull);
    });

    test('an old stamp a dish carries without a base goes too', () {
      final saved = _stamp(
        _week([_dish('old', changed: bobAt(const Duration(days: 3)))]),
        null,
      );
      expect(_stampOf(saved, 'old'), isNull);
    });
  });

  group('invariant: every stamped uid is in contributorUserIds', () {
    test('a stamp naming someone outside the list is removed, not added '
        'to the list', () {
      final outsider = ChangeStamp(by: 'user-outsider', at: _earlier);
      final known = _stamp(
        _week([_dish('x', changed: outsider)], contributors: const [_alice]),
        [_dish('x', changed: outsider)],
      );
      final unknown = _stamp(
        _week([_dish('x', changed: outsider)], contributors: const [_alice]),
        null,
      );
      for (final saved in [known, unknown]) {
        expect(_stampOf(saved, 'x'), isNull);
        expect(saved.contributorUserIds, [_alice]);
      }
    });

    test('probe: across bases, stamps, moves and clean-up no stamp names '
        'anyone outside the list', () {
      final people = [_alice, _bob, 'user-gone', 'user-forged'];
      final contributorSets = [
        [_alice],
        [_alice, _bob],
        [_alice, _bob, 'user-gone'],
      ];
      final ages = [
        const Duration(minutes: 1),
        const Duration(days: 1),
        const Duration(days: 5),
      ];
      var checked = 0;
      for (final contributors in contributorSets) {
        for (final by in people) {
          for (final age in ages) {
            final s = ChangeStamp(by: by, at: _now.subtract(age));
            final bases = <List<WeeklyMenuPlanEntry>?>[
              null,
              const [],
              [_dish('a', changed: s), _dish('b', changed: s)],
            ];
            for (final base in bases) {
              final saved = _stamp(
                _week([
                  _dish('a', changed: s),
                  _dish('b', day: DayOfWeek.fri, changed: s),
                  _dish('c', changed: s),
                ], contributors: contributors),
                base,
              );
              final allowed = saved.contributorUserIds.toSet();
              for (final e in saved.entries) {
                final by = e.changed?.by;
                if (by != null) expect(allowed, contains(by));
              }
              expect(allowed, contains(saved.lastChanged!.by));
              checked++;
            }
          }
        }
      }
      expect(checked, 3 * 4 * 3 * 3, reason: 'premise: every case ran');
    });
  });
}
