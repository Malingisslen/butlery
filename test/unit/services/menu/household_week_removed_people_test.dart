/// The app's rule for taking removed people out of a week (BUT-2729), on the
/// example file the server's own rule is tested on, so the two cannot drift.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/household_week_merge.dart';
import 'package:butlery/services/menu/household_week_removed_people.dart';

import 'household_week_merge_fixtures.dart';

const _fields = [
  'presenceBySlot',
  'awayBySlot',
  'usualEaters',
  'eaterCounts',
  'lunchboxes',
];

WeeklyMenuPlan _weekOf(Map<String, dynamic> fields) => WeeklyMenuPlan.fromMap(
  'hh1_2026-W50',
  {...mergeWeek(const []).toFirestore(), ...fields},
);

void main() {
  final file =
      jsonDecode(
            File(
              'functions/src/__tests__/fixtures/week-departed-people.json',
            ).readAsStringSync(),
          )
          as Map<String, dynamic>;
  final cases = (file['cases'] as List).cast<Map<String, dynamic>>();

  test('the shared file still holds its cases', () {
    expect(cases.length, greaterThanOrEqualTo(10));
  });

  for (final c in cases) {
    test('as the server: ${c['name']}', () {
      final fields = c['week'] as Map<String, dynamic>;
      final after = c['after'] as Map<String, dynamic>?;
      // The app does not read every value a hand-rolled client can store, so
      // the two are compared as the app reads them.
      final week = _weekOf(fields);
      final gone = (c['gone'] as List).cast<String>().toSet();

      final result = HouseholdWeekRemovedPeople.without(week, gone);

      final stored = result.toFirestore();
      final expected = _weekOf({...fields, ...?after}).toFirestore();
      for (final field in _fields) {
        expect(stored[field], expected[field], reason: field);
      }
      if (after == null) expect(result, same(week));
    });
  }

  group('who may have been removed', () {
    const mon = DayOfWeek.mon;
    const middag = MealSlot.middag;

    test('is named somewhere in the base and nowhere in theirs', () {
      final base = mergeWeek(
        const [],
        presence: {
          mon: {
            middag: ['anna', 'p'],
          },
        },
        away: {
          mon: {
            middag: ['w'],
          },
        },
        usual: {
          mon: {
            middag: MealEaters.members(const ['anna', 'u']),
          },
        },
        boxes: {
          BoxSlots.lunch(mon): const Lunchbox(
            source: LunchboxSource.prepDay,
            takerIds: ['t', 'moved'],
          ),
        },
      );
      final theirs = mergeWeek(
        const [],
        away: {
          mon: {
            middag: ['anna', 'moved'],
          },
        },
      );
      expect(
        HouseholdWeekRemovedPeople.candidates(base: base, theirs: theirs),
        {'p', 'w', 'u', 't'},
      );
    });

    test('is never a cook or somebody a dish is stamped with', () {
      final base = mergeWeek([
        mergeDish('a', mon, middag, 'r1', changed: stampBy('x')).withCook('c'),
      ]);
      expect(
        HouseholdWeekRemovedPeople.candidates(
          base: base,
          theirs: mergeWeek(const []),
        ),
        isEmpty,
      );
    });
  });

  test('dishes, their cook and their stamps are left alone', () {
    final week = mergeWeek(
      [
        mergeDish(
          'a',
          DayOfWeek.mon,
          MealSlot.middag,
          'r1',
          changed: stampBy('child'),
        ).withCook('child'),
      ],
      presence: {
        DayOfWeek.mon: {
          MealSlot.middag: ['anna', 'child'],
        },
      },
    );
    final result = HouseholdWeekRemovedPeople.without(week, {'child'});
    expect(result.entries, same(week.entries));
    expect(HouseholdWeekMerge.sameContent(result, week), isFalse);
  });
}
