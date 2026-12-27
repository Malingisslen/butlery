/// The draw keeps brand new dishes to the week's limit without ever leaving
/// a day empty, and follows what the wish says about them (BUT-2537).
library;

import 'dart:math';

import 'package:butlery/models/menu/novelty_wish.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/services/menu/dish_familiarity.dart';
import 'package:butlery/services/menu/menu_draw.dart';
import 'package:butlery/services/menu/menu_scoring.dart';
import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../infrastructure/factories/recipe_factory.dart';

final _now = DateTime(2026, 12, 21, 12);

Recipe _r(
  String id, {
  int? cookedDaysAgo,
  int? lowest,
  bool favourite = false,
  Set<String> tags = const {},
}) {
  final base = RecipeFactory.build(
    id: id,
    title: id,
    mealType: 'Middag',
    lastCookedAt: cookedDaysAgo == null
        ? null
        : _now.subtract(Duration(days: cookedDaysAgo)),
  );
  return Recipe(
    core: base.core.copyWith(
      isFavorite: favourite,
      familyLowest: lowest,
      tagResult: TagResult(
        tags: tags,
        allergenStatus: const {},
        dietaryStatus: const {},
        coverage: 1.0,
        generatedAt: _now,
      ),
    ),
    type: base.type,
  );
}

List<Recipe> _cooked(int n) => [
  for (var i = 0; i < n; i++) _r('cooked$i', cookedDaysAgo: 40 + i),
];
List<Recipe> _new(int n) => [for (var i = 0; i < n; i++) _r('new$i')];

int _fresh(List<Recipe> dishes) => DishFamiliarities.countFresh(dishes);

void main() {
  T at<T>(T Function() body) => withClock(Clock.fixed(_now), body);

  MenuDraw draw(
    int seed, {
    NoveltyWish wish = NoveltyWish.none,
    Set<String> recent = const {},
    MenuScoringContext context = MenuScoringContext.empty,
  }) => MenuDraw(
    random: Random(seed),
    wish: wish,
    recentlyUsedIds: recent,
    context: context,
  );

  test('500 weeks from 20 cooked and 30 new never hold over two new, also '
      'after the variety pass', () {
    // Few cuisines, so nearly every week has something to swap out.
    const cuisines = ['italiensk', 'asiatisk', 'mexikansk', 'indisk'];
    final pool = [
      for (var i = 0; i < 20; i++)
        _r('cooked$i', cookedDaysAgo: 5 + i * 4, tags: {cuisines[i % 2]}),
      for (var i = 0; i < 30; i++) _r('new$i', tags: {cuisines[i % 4]}),
    ];
    var weeksWithNew = 0;
    var swapped = 0;
    at(() {
      for (var seed = 0; seed < 500; seed++) {
        final d = draw(seed);
        final drawn = d.select(pool, 7);
        final week = d.diversify(drawn, pool, usedIds: const {});
        expect(week, hasLength(7));
        expect(_fresh(week), lessThanOrEqualTo(2), reason: 'seed $seed');
        if (_fresh(week) > 0) weeksWithNew++;
        if (week.map((r) => r.id).join() != drawn.map((r) => r.id).join()) {
          swapped++;
        }
      }
    });
    expect(weeksWithNew, greaterThan(300), reason: 'new dishes still appear');
    expect(swapped, greaterThan(100), reason: 'the variety pass did run');
  });

  test('the limit covers all meals of one suggestion', () {
    at(() {
      for (var seed = 0; seed < 50; seed++) {
        final d = draw(seed);
        final dinners = d.select([..._cooked(5), ..._new(10)], 5);
        final lunches = d.select([
          for (var i = 0; i < 5; i++) _r('lunch$i', cookedDaysAgo: 40),
          for (var i = 0; i < 10; i++) _r('newLunch$i'),
        ], 5);
        expect(_fresh([...dinners, ...lunches]), lessThanOrEqualTo(2));
      }
    });
  });

  test('too few cooked dishes gives more new ones, never an empty day', () {
    at(() {
      final week = draw(1).select([..._cooked(2), ..._new(10)], 7);
      expect(week, hasLength(7));
      expect(_fresh(week), 5);
    });
  });

  test('new dishes already in the week or the menu use up the limit', () {
    at(() {
      for (final context in const [
        MenuScoringContext(freshInWeek: 2),
        MenuScoringContext(freshInMenu: 2),
        MenuScoringContext(freshInWeek: 1, freshInMenu: 1),
      ]) {
        for (var seed = 0; seed < 30; seed++) {
          final week = draw(
            seed,
            context: context,
          ).select([..._cooked(5), ..._new(10)], 5);
          expect(_fresh(week), 0);
        }
      }
    });
  });

  test('a dish someone gave under three stars comes last', () {
    at(() {
      final pool = [_r('bad', cookedDaysAgo: 90, lowest: 1), ..._cooked(3)];
      for (var seed = 0; seed < 30; seed++) {
        final ids = draw(seed).select(pool, 4).map((r) => r.id).toList();
        expect(ids.last, 'bad');
      }
    });
  });

  group('a dish that needs a swap (BUT-2488)', () {
    const swapped = MenuScoringContext(swappedIds: {'swapped'});
    final pool = [
      _r('swapped', cookedDaysAgo: 90),
      _r('written', cookedDaysAgo: 90),
    ];

    Set<String> picked(MenuScoringContext context) => at(
      () => {
        for (var seed = 0; seed < 200; seed++)
          draw(seed, context: context).select(pool, 1).single.id,
      },
    );

    test('gives way to one that fits as written at the same weight', () {
      expect(
        picked(MenuScoringContext.empty),
        {
          'swapped',
          'written',
        },
        reason: 'control: without the mark both are drawn',
      );
      expect(picked(swapped), {'written'});
    });

    test('is not what the variety pass takes when another weighs as much', () {
      // Three of one cuisine, so one of them is swapped out. The dish that
      // needs a swap comes first in the pool, so only the tie-break passes it.
      final three = [
        for (var i = 0; i < 3; i++)
          _r('it$i', cookedDaysAgo: 90, tags: {'italiensk'}),
      ];
      final spare = [
        _r('swapped', cookedDaysAgo: 90, tags: {'asiatisk'}),
        _r('written', cookedDaysAgo: 90, tags: {'asiatisk'}),
      ];

      final week = at(
        () => draw(
          1,
          context: swapped,
        ).diversify(three, [...three, ...spare], usedIds: const {}),
      );

      expect(week.map((r) => r.id), contains('written'));
      expect(week.map((r) => r.id), isNot(contains('swapped')));
    });

    test('is still drawn when it weighs more, and when it is needed', () {
      expect(
        picked(
          const MenuScoringContext(
            swappedIds: {'swapped'},
            pantryMatchByRecipeId: {'swapped': 1},
          ),
        ),
        contains('swapped'),
      );
      expect(
        at(() => draw(1, context: swapped).select(pool, 2)),
        hasLength(2),
      );
    });
  });

  group('the wish', () {
    final mixed = [..._cooked(6), ..._new(10)];
    List<Recipe> week(NoveltyWish wish, int seed, {int count = 5}) =>
        at(() => draw(seed, wish: wish).select(mixed, count));

    test('safe cards: only cooked dishes while they last, then the rest', () {
      for (var seed = 0; seed < 30; seed++) {
        expect(_fresh(week(const NoveltyWish(safeOnly: true), seed)), 0);
        expect(
          _fresh(week(const NoveltyWish(safeOnly: true), seed, count: 8)),
          2,
        );
      }
    });

    test('safe cards: a dish from last week comes before a new one', () {
      at(() {
        for (var seed = 0; seed < 30; seed++) {
          final got = draw(
            seed,
            wish: const NoveltyWish(safeOnly: true),
            recent: {'cooked0'},
          ).select([..._cooked(2), ..._new(5)], 2);
          expect(got.map((r) => r.id).toSet(), {'cooked0', 'cooked1'});
        }
      });
    });

    test('something new: at least one', () {
      for (var seed = 0; seed < 30; seed++) {
        expect(
          _fresh(week(const NoveltyWish(minFresh: 1), seed)),
          inInclusiveRange(1, 2),
        );
      }
    });

    test('at most one new, and none when none is asked for', () {
      for (var seed = 0; seed < 30; seed++) {
        expect(
          _fresh(week(const NoveltyWish(maxFresh: 1), seed)),
          lessThanOrEqualTo(1),
        );
        expect(_fresh(week(const NoveltyWish(maxFresh: 0), seed)), 0);
      }
    });

    test('only new: every dish while they last', () {
      expect(_fresh(week(const NoveltyWish(preferFresh: true), 1)), 5);
    });

    test('favourites come first, and too few are filled up', () {
      final pool = [
        ..._cooked(6),
        _r('f1', cookedDaysAgo: 2, favourite: true),
        _r('f2', cookedDaysAgo: 2, favourite: true),
      ];
      at(() {
        for (var seed = 0; seed < 30; seed++) {
          final ids = draw(
            seed,
            wish: const NoveltyWish(favourites: true),
          ).select(pool, 4).map((r) => r.id).toList();
          expect(ids.take(2).toSet(), {'f1', 'f2'});
          expect(ids, hasLength(4));
        }
      });
    });

    test('recently cooked: the last 30 days first', () {
      final pool = [
        _r('old', cookedDaysAgo: 80),
        _r('lately', cookedDaysAgo: 5),
        _r('never'),
      ];
      at(() {
        for (var seed = 0; seed < 30; seed++) {
          final first = draw(
            seed,
            wish: const NoveltyWish(recentCooked: true),
          ).select(pool, 1).single;
          expect(first.id, 'lately');
        }
      });
    });
  });

  group('beside another week of the same wish (BUT-2548)', () {
    test('a dish of the other week comes only when the rest are used up', () {
      at(() {
        final pool = _cooked(9);
        for (var seed = 0; seed < 100; seed++) {
          const beside = MenuScoringContext(
            repeatRecipeIds: {'cooked0', 'cooked1', 'cooked2', 'cooked3'},
          );
          expect(
            draw(seed, context: beside).select(pool, 5).map((r) => r.id),
            unorderedEquals([for (var i = 4; i < 9; i++) 'cooked$i']),
            reason: 'seed $seed',
          );
          final seven = draw(seed, context: beside).select(pool, 7);
          expect(seven, hasLength(7), reason: 'a small library still fills');
          expect(
            seven.map((r) => r.id),
            containsAll([for (var i = 4; i < 9; i++) 'cooked$i']),
          );
        }
      });
    });

    test('a new dish past the limit goes before one of the other week', () {
      at(() {
        final week = draw(
          1,
          context: const MenuScoringContext(
            repeatRecipeIds: {'cooked0', 'cooked1'},
          ),
        ).select([..._cooked(2), ..._new(5)], 5);
        expect(_fresh(week), 5);
      });
    });

    test('a dish someone dislikes still goes last', () {
      at(() {
        for (var seed = 0; seed < 50; seed++) {
          final week = draw(
            seed,
            context: const MenuScoringContext(
              repeatRecipeIds: {'cooked0'},
              dislikedRecipeIds: {'cooked1'},
            ),
          ).select(_cooked(3), 2);
          expect(week.map((r) => r.id), isNot(contains('cooked1')));
        }
      });
    });

    test('the variety pass swaps none in', () {
      final pool = [
        for (var i = 0; i < 14; i++)
          _r(
            'cooked$i',
            cookedDaysAgo: 40 + i,
            tags: {if (i < 7) 'italiensk' else 'asiatisk'},
          ),
      ];
      at(() {
        for (var seed = 0; seed < 100; seed++) {
          final repeats = {for (var i = 7; i < 14; i++) 'cooked$i'};
          final d = draw(
            seed,
            context: MenuScoringContext(repeatRecipeIds: repeats),
          );
          final week = d.diversify(d.select(pool, 7), pool, usedIds: const {});
          expect(
            week.map((r) => r.id).toSet().intersection(repeats),
            isEmpty,
            reason: 'seed $seed',
          );
        }
      });
    });
  });
}
