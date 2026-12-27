/// Who eats by the usual week, on the week document (BUT-2539).
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/household_week_merge.dart';

import '../../services/menu/household_week_merge_fixtures.dart';

const _mon = DayOfWeek.mon;
const _tue = DayOfWeek.tue;
const _lunch = MealSlot.lunch;
const _middag = MealSlot.middag;

MealEaters _ids(List<String> ids) => MealEaters.members(ids);

final UsualEaters _usual = {
  _mon: {
    _lunch: _ids(['a']),
    _middag: _ids(['a', 'b']),
  },
  _tue: {_middag: const MealEaters.count(3)},
};

void main() {
  group('stored', () {
    test('ids and counts come back, and an empty map writes no field', () {
      final data = mergeWeek(const [], usual: _usual).toFirestore();
      expect(data['usualEaters'], {
        'mon': {
          'lunch': ['a'],
          'middag': ['a', 'b'],
        },
        'tue': {'middag': 3},
      });
      expect(WeeklyMenuPlan.fromMap('x', data).usualEaters, _usual);
      expect(
        mergeWeek(const []).toFirestore().containsKey('usualEaters'),
        isFalse,
      );
    });

    test('a part that cannot be read, övrigt and an emptied list are left '
        'out', () {
      final week = WeeklyMenuPlan.fromMap('x', {
        'userId': 'u1',
        'usualEaters': {
          'mon': {'lunch': <String>[], 'middag': 0, 'ovrigt': 2},
          'tue': {
            'middag': [7],
            'lunch': ['a', 7],
          },
          'someday': {'middag': 2},
          'wed': 'x',
        },
      });
      expect(week.usualEaters, {
        _tue: {
          _lunch: _ids(['a']),
        },
      });
      expect(
        WeeklyMenuPlan.fromMap('x', {
          'userId': 'u1',
          'usualEaters': 5,
        }).usualEaters,
        isEmpty,
      );
    });
  });

  test('a new revision and an edit keep it; Ångra brings its own', () {
    final week = mergeWeek(const [], usual: _usual);
    expect(week.nextRevision().usualEaters, _usual);
    expect(week.copyWith(entries: const []).usualEaters, _usual);
    expect(mergeWeek(const []).withContentOf(week).usualEaters, _usual);
    expect(week.withContentOf(mergeWeek(const [])).usualEaters, isEmpty);
  });

  group('two phones', () {
    final base = mergeWeek(const [], usual: _usual);
    WeeklyMenuPlan edit(UsualEaters usual, {String rev = 'rev-mine'}) =>
        mergeWeek(const [], rev: rev, baseRev: base.revId, usual: usual);

    test('each one\'s change is kept', () {
      final r = HouseholdWeekMerge.merge(
        base: base,
        mine: edit({
          ..._usual,
          _tue: {_middag: const MealEaters.count(4)},
        }),
        theirs: edit({_tue: _usual[_tue]!}, rev: 'rev-theirs'),
      );
      expect(r.plan.usualEaters, {
        _tue: {_middag: const MealEaters.count(4)},
      });
      expect(r.outcome, HouseholdMergeOutcome.merged);
    });

    test(
      'different answers for one meal: theirs stands and nobody is told',
      () {
        final r = HouseholdWeekMerge.merge(
          base: base,
          mine: edit({
            _mon: {
              _middag: _ids(['a']),
            },
          }),
          theirs: edit({
            _mon: {
              _middag: _ids(['b']),
            },
          }, rev: 'rev-theirs'),
        );
        expect(r.plan.usualEaters, {
          _mon: {
            _middag: _ids(['b']),
          },
        });
        expect(r.outcome, HouseholdMergeOutcome.merged);
      },
    );

    test('a week that differs in it alone is not the same week', () {
      expect(HouseholdWeekMerge.sameContent(base, edit(_usual)), isTrue);
      expect(HouseholdWeekMerge.sameContent(base, edit(const {})), isFalse);
      WeeklyMenuPlan eats(String who) => edit({
        _mon: {
          _middag: _ids([who]),
        },
      });
      expect(HouseholdWeekMerge.sameContent(eats('a'), eats('b')), isFalse);
      expect(
        HouseholdWeekMerge.sameContent(
          base,
          edit({
            ..._usual,
            _tue: {_middag: const MealEaters.count(2)},
          }),
        ),
        isFalse,
      );
    });
  });
}
