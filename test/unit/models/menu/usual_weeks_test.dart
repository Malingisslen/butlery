import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/usual_week_pattern.dart';
import 'package:butlery/models/menu/usual_weeks.dart';
import 'package:butlery/models/menu/usual_weeks_serialization.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';

const _children = NamedUsualWeek(
  id: 'barn',
  name: 'Barnvecka',
  dinnerDays: {...DayOfWeek.values},
  lunchboxDays: {DayOfWeek.tue},
);
const _own = NamedUsualWeek(
  id: 'egen',
  name: 'Egen vecka',
  dinnerDays: {DayOfWeek.mon, DayOfWeek.wed},
  away: {'child-2', 'child-1'},
);
const _guests = NamedUsualWeek(
  id: 'gaster',
  name: 'Gäster',
  dinnerDays: {DayOfWeek.sat},
  count: 6,
);

/// Friday 18 September 2026 begins a children's week.
final _pattern = UsualWeekPattern(
  start: DateTime(2026, 9, 18),
  first: 'barn',
  second: 'egen',
);

final _byPattern = UsualWeeks(
  weeks: const [_children, _own, _guests],
  pattern: _pattern,
);

String _at(UsualWeeks usual, int month, int day, [MealSlot? slot]) =>
    usual.weekAt(DateTime(2026, month, day), slot ?? MealSlot.middag).id;

void main() {
  group('who eats', () {
    const roster = ['anna', 'child-1', 'child-2'];

    test('everyone but those away', () {
      expect(_own.eatersOf(roster), ['anna']);
    });

    test('nobody away reads as everyone, not as a list', () {
      expect(_children.eatersOf(roster), isNull);
    });

    test('someone who joins later eats until somebody says otherwise', () {
      expect(_own.eatersOf([...roster, 'new']), ['anna', 'new']);
    });

    test('a week whose only eater has moved out is for everyone', () {
      expect(_own.eatersOf(['child-1', 'child-2']), isNull);
    });
  });

  group('with a pattern', () {
    test('a week with a change has both', () {
      expect(_at(_byPattern, 9, 17), 'egen');
      expect(_at(_byPattern, 9, 18, MealSlot.lunch), 'egen');
      expect(_at(_byPattern, 9, 18), 'barn');
      expect(_at(_byPattern, 9, 24), 'barn');
      expect(_at(_byPattern, 9, 25), 'egen');
    });

    test('Byt turns that calendar week around and no other', () {
      final turned = _byPattern.withPick(
        '2026-W38',
        UsualWeeks.flip,
        now: DateTime(2026, 9, 14),
      );
      expect(_at(turned, 9, 13), _at(_byPattern, 9, 13));
      expect(_at(turned, 9, 14), 'barn');
      expect(_at(turned, 9, 18), 'egen');
      expect(_at(turned, 9, 20), 'egen');
      expect(_at(turned, 9, 21), _at(_byPattern, 9, 21));
      expect(
        turned.withPick('2026-W38', null, now: DateTime(2026, 9, 14)),
        _byPattern,
      );
    });

    test('a later choice leaves the one for this week', () {
      final wednesday = DateTime(2026, 9, 16);
      final turned = _byPattern
          .withPick('2026-W38', UsualWeeks.flip, now: wednesday)
          .withPick('2026-W40', UsualWeeks.flip, now: wednesday);
      expect(turned.picks.keys, ['2026-W38', '2026-W40']);
    });

    test('a third week picked by hand is for the whole calendar week', () {
      final picked = _byPattern.withPick(
        '2026-W38',
        'gaster',
        now: DateTime(2026, 9, 14),
      );
      expect(_at(picked, 9, 14), 'gaster');
      expect(_at(picked, 9, 20), 'gaster');
      expect(_at(picked, 9, 21), 'barn');
    });

    test('changing the pattern drops the picks made against the old one', () {
      final picked = _byPattern.withPick(
        '2026-W38',
        UsualWeeks.flip,
        now: DateTime(2026, 9, 14),
      );
      expect(picked.withPattern(_pattern).picks, isEmpty);
    });
  });

  group('changing by hand', () {
    final byHand = UsualWeeks(
      weeks: const [_children, _own, _guests],
      current: 'barn',
    );

    test('a choice stands until the next one and leaves earlier weeks', () {
      final now = DateTime(2026, 9, 14);
      final picked = byHand
          .withPick('2026-W40', 'egen', now: now)
          .withPick('2026-W42', 'gaster', now: now);
      expect(_at(picked, 9, 27), 'barn');
      expect(_at(picked, 9, 28), 'egen');
      expect(_at(picked, 10, 11), 'egen');
      expect(_at(picked, 10, 12), 'gaster');
      expect(_at(picked, 12, 24), 'gaster');
    });

    test('a choice stands after its week has passed and been cleared', () {
      final later = byHand
          .withPick('2026-W40', 'egen', now: DateTime(2026, 9, 14))
          .withPick('2026-W46', 'gaster', now: DateTime(2026, 11, 2));
      expect(later.picks.keys, ['2026-W46']);
      expect(later.current, 'egen');
      expect(_at(later, 11, 3), 'egen');
      expect(_at(later, 11, 9), 'gaster');
    });
  });

  test('taking back a choice by hand goes back to the week before it', () {
    final now = DateTime(2026, 9, 16);
    final usual = UsualWeeks(
      weeks: const [_guests, _children, _own],
      current: 'barn',
    );
    final picked = usual.withPick('2026-W38', 'egen', now: now);
    expect(_at(picked, 9, 16), 'egen');
    expect(picked.withPick('2026-W38', null, now: now), usual);
  });

  group('a change leaves the rest as it was', () {
    final now = DateTime(2026, 9, 14);
    final turned = _byPattern.withPick('2026-W38', UsualWeeks.flip, now: now);
    final byHand = UsualWeeks(
      weeks: const [_guests, _children, _own],
      current: 'egen',
      picks: const {'2026-W40': 'barn'},
    );

    test('a new name, a new week and leftovers', () {
      for (final usual in [turned, byHand]) {
        final renamed = usual.withWeek(_own.copyWith(name: 'Min vecka'));
        expect(renamed.byId('egen')!.name, 'Min vecka');
        expect(renamed.withWeek(_own), usual);

        const fourth = NamedUsualWeek(id: 'x', name: 'Lov', dinnerDays: {});
        final added = usual.withWeek(fourth);
        expect(added.weeks.last, fourth);
        expect(added.without('x'), usual);

        final without = usual.withLeftoverDinners(false);
        expect(without.leftoverDinners, isFalse);
        expect(without.withLeftoverDinners(true), usual);
      }
    });

    test('taking away the week last chosen by hand falls to the first', () {
      final left = byHand.without('egen');
      expect(left.picks, byHand.picks);
      expect(_at(left, 9, 14), 'gaster');
    });

    test('ending the pattern starts from the week named', () {
      final ended = turned.withPattern(null, current: 'egen');
      expect(ended.pattern, isNull);
      expect(_at(ended, 9, 18), 'egen');
      expect(turned.withPattern(null).current, 'barn');
    });
  });

  test('one choice more than fits drops the one furthest ahead', () {
    final now = DateTime(2026, 9, 14);
    var usual = _byPattern;
    for (var week = 39; week < 39 + UsualWeeks.maxPicks; week++) {
      usual = usual.withPick('2026-W$week', UsualWeeks.flip, now: now);
    }
    usual = usual.withPick('2026-W38', UsualWeeks.flip, now: now);
    expect(usual.picks, hasLength(UsualWeeks.maxPicks));
    expect(usual.picks.keys, contains('2026-W38'));
    expect(usual.picks.keys, isNot(contains('2026-W50')));
    usual = usual.withPick('2026-W52', UsualWeeks.flip, now: now);
    expect(usual.picks.keys, contains('2026-W52'));
    expect(usual.picks.keys, isNot(contains('2026-W49')));
  });

  group('taking a week away', () {
    test('one outside the pattern leaves the pattern', () {
      final left = _byPattern
          .withPick('2026-W38', 'gaster', now: DateTime(2026, 9, 14))
          .without('gaster');
      expect(left.pattern, _pattern);
      expect(left.picks, isEmpty);
    });

    test('one of the pattern ends it; the third does not step in', () {
      final usual = UsualWeeks(
        weeks: const [_guests, _children, _own],
        pattern: _pattern,
      );
      for (final (gone, other) in [('barn', 'egen'), ('egen', 'barn')]) {
        final left = usual.without(gone);
        expect(left.pattern, isNull);
        expect([_at(left, 9, 18), _at(left, 9, 25)], [other, other]);
      }
    });
  });

  group('stored', () {
    test('everything comes back as it was', () {
      final full = UsualWeeks(
        weeks: const [_children, _own, _guests],
        pattern: _pattern,
        picks: const {'2026-W38': UsualWeeks.flip, '2026-W53': 'gaster'},
        leftoverDinners: false,
      );
      expect(
        usualWeeksFromFirestore(usualWeeksToFirestore(full, epoch: 0)),
        full,
      );
      final byHand = UsualWeeks(
        weeks: const [_children, _own],
        current: 'egen',
      );
      expect(
        usualWeeksFromFirestore(usualWeeksToFirestore(byHand, epoch: 0)),
        byHand,
      );
    });

    test('days are stored as their numbers in order', () {
      final weeks = usualWeeksToFirestore(
        _byPattern,
        epoch: 0,
      )[UsualWeeksFields.weeks];
      expect(
        [
          for (final w in weeks as List<Map<String, dynamic>>)
            [w[UsualWeeksFields.dinners], w[UsualWeeksFields.lunchboxes]],
        ],
        [
          ['1234567', '2'],
          ['13', ''],
          ['6', ''],
        ],
      );
    });

    test('a save names the epoch its copy was read with', () {
      final stored = usualWeeksToFirestore(_byPattern, epoch: 3);
      expect(stored[UsualWeeksFields.epoch], 3);
      expect(usualWeeksEpochOf({UsualWeeksFields.serverEpoch: 3}), 3);
      expect(usualWeeksEpochOf({'usualWeeks': stored}), 0);
      expect(usualWeeksEpochOf({UsualWeeksFields.serverEpoch: '3'}), 0);
    });

    test('the people list names everyone away in some week', () {
      expect(
        usualWeeksToFirestore(_byPattern, epoch: 0)[UsualWeeksFields.people],
        [
          'child-1',
          'child-2',
        ],
      );
    });

    test('a field that cannot be read is no usual weeks', () {
      for (final raw in <Object?>[
        null,
        'x',
        <String, dynamic>{},
        {'weeks': 'x'},
        {'weeks': <Object>[]},
        {
          'weeks': [
            {'id': 'a', 'name': '  ', 'dinners': ''},
            {'id': 'a', 'name': 'A'},
            {
              'id': 'a',
              'name': 'A',
              'dinners': ['mon'],
            },
            {'id': 'flip', 'name': 'A', 'dinners': ''},
            7,
          ],
        },
      ]) {
        expect(usualWeeksFromFirestore(raw), isNull, reason: '$raw');
      }
    });

    test('a damaged part is left out and the rest kept', () {
      final stored = usualWeeksToFirestore(_byPattern, epoch: 0);
      UsualWeeks read(Map<String, Object?> change) =>
          usualWeeksFromFirestore({...stored, ...change})!;
      for (final pattern in <Object?>[
        'x',
        {'start': '2026-09-18', 'first': 'barn', 'second': 'barn'},
        {'start': '2026-09-18', 'first': 'barn', 'second': 'gone'},
        {'start': '18/9', 'first': 'barn', 'second': 'egen'},
        {'start': 5, 'first': 'barn', 'second': 'egen'},
        {'start': '2026-02-30', 'first': 'barn', 'second': 'egen'},
        {'start': '2026-09-18T10:00', 'first': 'barn', 'second': 'egen'},
      ]) {
        final got = read({'pattern': pattern});
        expect(got.pattern, isNull, reason: '$pattern');
        expect(got.weeks, _byPattern.weeks);
      }
      expect(
        read({
          'picks': {
            '2026-W38': 'gone',
            '2026-W54': 'barn',
            'x': 'barn',
            '2026-W39': 3,
          },
        }).picks,
        isEmpty,
      );
      expect(
        read({
          'pattern': null,
          'picks': {'2026-W38': 'flip', '2026-W39': 'barn'},
        }).picks,
        {'2026-W39': 'barn'},
      );
      final rows = stored['weeks'] as List;
      final many = [
        ...rows,
        {...rows[0] as Map, 'name': 'Samma id'},
        for (final id in ['a', 'b']) {...rows[0] as Map, 'id': id},
      ];
      expect(
        [
          for (final w in read({'weeks': many}).weeks) w.id,
        ],
        ['barn', 'egen', 'gaster', 'a'],
      );
      expect(read({'leftovers': 'x'}).leftoverDinners, isTrue);
      expect(read({'pattern': null, 'current': 'gone'}).current, isNull);
      final odd = read({
        'weeks': [
          {
            ...rows[1] as Map,
            'away': ['child-1', 3],
            'count': 0,
          },
        ],
      }).weeks.single;
      expect(odd.away, {'child-1'});
      expect(odd.count, isNull);
    });
  });
}
