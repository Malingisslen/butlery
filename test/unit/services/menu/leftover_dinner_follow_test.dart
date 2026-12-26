/// BUT-2540: the app's leftover evenings are judged again after an edit.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/leftover_dinner_follow.dart';

import 'leftover_dinner_fixtures.dart';

const _mon = DayOfWeek.mon;
const _tue = DayOfWeek.tue;
const _wed = DayOfWeek.wed;
const _thu = DayOfWeek.thu;
const _fri = DayOfWeek.fri;

final _recipes = {
  'stew': leftoverRecipe('stew', 'Linsgryta'),
  'soup': leftoverRecipe('soup', 'Linssoppa'),
  'big': leftoverRecipe('big', 'Köttgryta', portions: 8),
  'fish': leftoverRecipe('fish', 'Stekt fisk'),
  'pizza': leftoverRecipe('pizza', 'Pizza'),
};

/// A middag on [from], Friday's pizza and an evening on [evening].
WeeklyMenuPlan _week({
  String dish = 'stew',
  DayOfWeek from = _mon,
  DayOfWeek evening = _wed,
  int portions = 2,
  LeftoverDinner dinner = LeftoverDinner.suggested,
  String friday = 'pizza',
  Map<BoxSlot, Lunchbox> more = const {},
  Map<DayOfWeek, int> counts = const {},
  Map<DayOfWeek, List<String>> presence = const {},
  Map<DayOfWeek, List<String>> away = const {},
}) => leftoverWeek(
  middagar: {from: dish, _fri: friday},
  boxes: {
    middagAt(evening): eveningFrom(from, portions: portions, dinner: dinner),
    ...more,
  },
  counts: counts,
  presence: presence,
  away: away,
);

({WeeklyMenuPlan plan, Map<DayOfWeek, Lunchbox> opened}) _apply(
  WeeklyMenuPlan before,
  WeeklyMenuPlan after, {
  bool safe = true,
  bool passed = false,
}) => LeftoverDinnerFollow.apply(
  before: before,
  after: after,
  rules: leftoverRules(_recipes, safe: (_, _) => safe),
  hasPassed: (_) => passed,
);

void main() {
  group('apply', () {
    test('an edit elsewhere leaves the evening alone, even one that would '
        'not be placed today', () {
      final after = _week(friday: 'fish');

      final result = _apply(_week(), after, safe: false);

      expect(result.plan, same(after));
      expect(result.opened, isEmpty);
    });

    test('a source swapped for a dish that reheats keeps the evening', () {
      final result = _apply(_week(), _week(dish: 'soup'));

      expect(result.opened, isEmpty);
      expect(result.plan.leftoverEvenings.keys, [_wed]);
    });

    test('a source swapped for a dish that does not reheat opens the '
        'evening', () {
      final before = _week();

      final result = _apply(before, _week(dish: 'fish'));

      expect(result.plan.lunchboxes, isEmpty);
      expect(result.opened.keys, [_wed]);
      expect(
        result.opened[_wed]!.toMap(),
        before.leftoverEvenings[_wed]!.toMap(),
      );
    });

    test('more eaters than the recipe is enough for opens a suggested '
        'evening', () {
      final result = _apply(_week(), _week(counts: {_wed: 3}));

      expect(result.plan.lunchboxes, isEmpty);
      expect(result.opened.keys, [_wed]);
    });

    test('an asked evening takes the new number of eaters instead', () {
      final before = _week(dinner: LeftoverDinner.asked);

      final result = _apply(
        before,
        _week(dinner: LeftoverDinner.asked, counts: {_wed: 3}),
      );

      expect(result.opened, isEmpty);
      expect(result.plan.leftoverEvenings[_wed]!.portions, 3);
      expect(result.plan.leftoverEvenings[_wed]!.dinner, LeftoverDinner.asked);
    });

    test('a source moved three days before the evening keeps it', () {
      final result = _apply(
        _week(from: _tue, evening: _thu),
        _week(from: _mon, evening: _thu),
      );

      expect(result.opened, isEmpty);
      expect(result.plan.leftoverEvenings[_thu]!.fromDay, _mon);
    });

    test('a source moved four days before the evening opens it', () {
      final result = _apply(
        _week(from: _wed, evening: DayOfWeek.fri),
        leftoverWeek(
          middagar: {_mon: 'stew'},
          boxes: {middagAt(_fri): eveningFrom(_mon)},
        ),
      );

      expect(result.plan.lunchboxes, isEmpty);
      expect(result.opened.keys, [_fri]);
    });

    test('other people eating the evening, though as many, open it when '
        'one of them cannot eat it', () {
      final before = _week(
        presence: {
          _wed: ['bo', 'cilla'],
        },
      );
      final after = _week(
        presence: {
          _wed: ['anna', 'bo'],
        },
      );

      expect(_apply(before, after, safe: false).opened.keys, [_wed]);
      expect(_apply(before, after, safe: true).opened, isEmpty);
    });

    test('an evening that has passed is left alone', () {
      final after = _week(dish: 'fish');

      final result = _apply(_week(), after, passed: true);

      expect(result.plan, same(after));
      expect(result.opened, isEmpty);
    });

    test('a new lunchbox eating from the source opens the evening', () {
      final lunch = {
        BoxSlots.lunch(_tue): eveningFrom(_mon, portions: 1, dinner: null),
      };

      final opened = _apply(_week(), _week(more: lunch));

      expect(opened.opened.keys, [_wed]);
      expect(opened.plan.lunchboxes.keys, [BoxSlots.lunch(_tue)]);
      expect(
        _apply(_week(dish: 'big'), _week(dish: 'big', more: lunch)).opened,
        isEmpty,
        reason: 'eight portions are enough for the box too',
      );
    });
  });

  group('afterMerge', () {
    final mine = _week();
    final theirs = _week(friday: 'fish');

    Iterable<DayOfWeek> kept(
      WeeklyMenuPlan merged, {
      WeeklyMenuPlan? other,
    }) => LeftoverDinnerFollow.afterMerge(
      merged,
      mine: mine,
      theirs: other ?? theirs,
    ).leftoverEvenings.keys;

    test('an evening as one side saved it is kept', () {
      expect(kept(mine), [_wed]);
      expect(
        kept(
          _week(dish: 'soup'),
          other: _week(dish: 'soup'),
        ),
        [_wed],
      );
    });

    test('another dish than either side saved removes it', () {
      expect(kept(_week(dish: 'soup')), isEmpty);
    });

    test('other eaters than either side saved remove it', () {
      expect(kept(_week(counts: {_wed: 3})), isEmpty);
    });

    test('presence that neither side saved removes it', () {
      expect(
        kept(
          _week(
            presence: {
              _mon: ['anna', 'bo'],
            },
          ),
        ),
        isEmpty,
      );
    });
  });
}
