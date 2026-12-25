/// BUT-2491: which food at home can still be counted on, and for how long.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/services/pantry/food_keeping.dart';

import '../../../test_support/pantry_age_rows.dart';

T _now<T>(T Function() run) => withClock(Clock.fixed(kPantryNow), run);

void main() {
  group('age in calendar days', () {
    test('fresh food counts up to and including day 5, not on day 6', () {
      _now(() {
        final day5 = agedRow('mjölk', daysAgo: 5);
        final day6 = agedRow('mjölk', daysAgo: 6);
        expect(FoodKeeping.isRecent(day5), isTrue);
        expect(FoodKeeping.isPastFresh(day5), isFalse);
        expect(FoodKeeping.isRecent(day6), isFalse);
        expect(FoodKeeping.isPastFresh(day6), isTrue);
      });
    });

    test('past its days it may still be home on day 14, not on day 15', () {
      _now(() {
        expect(
          FoodKeeping.mayStillBeHome(agedRow('mjölk', daysAgo: 14)),
          isTrue,
        );
        expect(
          FoodKeeping.mayStillBeHome(agedRow('mjölk', daysAgo: 15)),
          isFalse,
        );
      });
    });

    test('a row without a stored date has an unknown age, never zero', () {
      _now(() {
        final row = agedRow('mjölk', daysAgo: null);
        expect(FoodKeeping.ageInDays(row), isNull);
        expect(FoodKeeping.isRecent(row), isFalse);
        expect(FoodKeeping.isPastFresh(row), isTrue);
        expect(FoodKeeping.mayStillBeHome(row), isFalse);
      });
    });

    test('a date one day ahead is a clock running fast, further ahead says '
        'nothing', () {
      _now(() {
        expect(
          FoodKeeping.ageInDays(agedRow('mjölk', daysAgo: -1)),
          0,
        );
        expect(
          FoodKeeping.ageInDays(agedRow('mjölk', daysAgo: -2)),
          isNull,
        );
      });
    });

    test('a minute across midnight is one day', () {
      withClock(Clock.fixed(DateTime(2026, 12, 20, 0, 1)), () {
        final row = agedRow(
          'mjölk',
          addedAt: DateTime(2026, 12, 19, 23, 59),
        );
        expect(FoodKeeping.ageInDays(row), 1);
      });
    });

    // Discriminates only in a zone with daylight saving (TZ=Europe/Stockholm);
    // in UTC it is an ordinary five-day case.
    test('five calendar days across the spring clock change are five', () {
      withClock(Clock.fixed(DateTime(2026, 4, 1)), () {
        final row = agedRow('mjölk', addedAt: DateTime(2026, 3, 27));
        expect(FoodKeeping.ageInDays(row), 5);
      });
    });

    test('a date on the row that has not passed goes before its age', () {
      _now(() {
        final dated = agedRow(
          'mjölk',
          daysAgo: 30,
          expiry: DateTime(2027, 1, 1),
        );
        expect(FoodKeeping.isPastFresh(dated), isFalse);
        expect(FoodKeeping.isGone(dated), isFalse);
        final expired = agedRow(
          'mjöl',
          daysAgo: 0,
          expiry: DateTime(2020),
        );
        expect(FoodKeeping.isGone(expired), isTrue);
      });
    });

    test('lasting food never passes its days', () {
      _now(() {
        final flour = agedRow('mjöl', daysAgo: 400);
        expect(FoodKeeping.isPastFresh(flour), isFalse);
        expect(FoodKeeping.isGone(flour), isFalse);
      });
    });
  });

  group('fresh or lasting', () {
    test('dairy, egg, meat, fish, fruit, vegetables and fresh herbs are '
        'fresh', () {
      for (final name in [
        'mjölk',
        'grädde',
        'ägg',
        'kycklingfilé',
        'lax',
        'äpple',
        'tomat',
        'persilja',
      ]) {
        expect(FoodKeeping.isFresh(name), isTrue, reason: name);
      }
    });

    test('the exceptions of rule 2 keep', () {
      for (final name in [
        'potatis',
        'lök',
        'gul lök',
        'vitlök',
        'vitlöksklyftor',
        'parmesan',
        'lagrad ost',
        'smör',
        'senap',
        'majonnäs',
        'miso',
        'pesto',
        'krossade tomater',
        'torkad basilika',
        'majs på burk',
        'tonfisk på burk',
        'mjöl',
        'salt',
      ]) {
        expect(FoodKeeping.isFresh(name), isFalse, reason: name);
      }
    });

    // Rule 2: "samt allt på burk, torkat eller fryst".
    test('food the name says is frozen keeps, wherever it is stored', () {
      for (final name in ['fryst spenat', 'frysta räkor', 'fryst lax']) {
        expect(
          FoodKeeping.isFresh(name, location: PantryLocation.pantry),
          isFalse,
          reason: name,
        );
      }
    });

    test('beans, tuna and pineapple counted in tins keep, but not once in the '
        'fridge, and yoghurt in a tub is still fresh', () {
      for (final name in ['bönor', 'kikärter', 'tonfisk', 'ananas']) {
        expect(
          FoodKeeping.isFresh(
            name,
            unit: 'burk',
            location: PantryLocation.pantry,
          ),
          isFalse,
          reason: name,
        );
      }
      expect(
        _now(
          () => FoodKeeping.isPastFresh(
            agedRow('bönor', quantity: 2, unit: 'burk', daysAgo: 30),
          ),
        ),
        isFalse,
        reason: 'the unit of the pantry row is read',
      );
      expect(FoodKeeping.isFresh('ananas', unit: 'st'), isTrue);
      expect(
        FoodKeeping.isFresh(
          'ananas',
          unit: 'burk',
          location: PantryLocation.fridge,
        ),
        isTrue,
      );
      expect(FoodKeeping.isFresh('yoghurt', unit: 'burk'), isTrue);
      expect(FoodKeeping.isFresh('crème fraiche', unit: 'burk'), isTrue);
      expect(FoodKeeping.isFresh('hummus', unit: 'burk'), isTrue);
    });

    test('what lies in the freezer is never fresh', () {
      expect(
        FoodKeeping.isFresh('mjölk', location: PantryLocation.freezer),
        isFalse,
      );
    });

    test('an unknown item is fresh in the fridge and lasting elsewhere', () {
      expect(
        FoodKeeping.isFresh('xyzzy', location: PantryLocation.fridge),
        isTrue,
      );
      expect(
        FoodKeeping.isFresh('xyzzy', location: PantryLocation.pantry),
        isFalse,
      );
    });

    test('a spoon unit is krm, tsk or msk and nothing else', () {
      expect(['krm', 'tsk', 'MSK '].every(FoodKeeping.isSpoonUnit), isTrue);
      expect(['dl', 'st', 'g', ''].any(FoodKeeping.isSpoonUnit), isFalse);
    });
  });

  group('ageBucket', () {
    String bucket(List<int?> ages) => _now(
      () => FoodKeeping.ageBucket([
        for (final a in ages) agedRow('mjölk', daysAgo: a),
      ]),
    );

    test('has the edges of the rules: 5/6 and 14/15', () {
      expect(bucket([0]), '0-5');
      expect(bucket([5]), '0-5');
      expect(bucket([6]), '6-14');
      expect(bucket([14]), '6-14');
      expect(bucket([15]), '15+');
      expect(bucket([null]), 'unknown');
    });

    test('reads the newest row, unknown ones aside', () {
      expect(bucket([30, null, 3]), '0-5');
    });
  });
}
