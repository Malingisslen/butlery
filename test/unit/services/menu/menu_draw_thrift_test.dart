/// A week asked to be cheap takes the cheap dishes first, and falls back on
/// the others without leaving a day empty (BUT-2542).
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
  bool cheap = false,
  bool cooked = true,
  int? lowest,
  Set<String> tags = const {},
}) {
  final base = RecipeFactory.build(
    id: id,
    title: id,
    mealType: 'Middag',
    lastCookedAt: cooked ? _now.subtract(const Duration(days: 40)) : null,
  );
  return Recipe(
    core: base.core.copyWith(
      familyLowest: lowest,
      tagResult: TagResult(
        tags: {...tags, if (cheap) 'budgetvänlig'},
        allergenStatus: const {},
        dietaryStatus: const {},
        coverage: 1.0,
        generatedAt: _now,
      ),
    ),
    type: base.type,
  );
}

int _cheap(List<Recipe> dishes) => dishes.where(MenuDraw.isCheap).length;

void main() {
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

  T at<T>(T Function() body) => withClock(Clock.fixed(_now), body);

  test('500 weeks with cheap dishes enough are all cheap, also after the '
      'variety pass, with at most two new', () {
    // Two cuisines, so nearly every week has something to swap out.
    const cuisines = ['italiensk', 'asiatisk', 'mexikansk', 'indisk'];
    final pool = [
      for (var i = 0; i < 8; i++)
        _r('billig$i', cheap: true, tags: {cuisines[i % 2]}),
      for (var i = 0; i < 6; i++)
        _r('nybillig$i', cheap: true, cooked: false, tags: {cuisines[i % 4]}),
      for (var i = 0; i < 30; i++) _r('dyr$i', tags: {cuisines[i % 4]}),
    ];
    var swapped = 0;
    at(() {
      for (var seed = 0; seed < 500; seed++) {
        final d = draw(seed);
        final drawn = d.select(pool, 5, cheap: true);
        final week = d.diversify(drawn, pool, usedIds: const {});
        expect(_cheap(week), 5, reason: 'seed $seed');
        expect(DishFamiliarities.countFresh(week), lessThanOrEqualTo(2));
        if (!identical(week, drawn) &&
            week.map((r) => r.id).join() != drawn.map((r) => r.id).join()) {
          swapped++;
        }
      }
    });
    expect(swapped, greaterThan(50), reason: 'the variety pass did run');
  });

  test('three cheap dishes and a wish for five gives a full week with all '
      'three', () {
    final pool = [
      for (var i = 0; i < 3; i++) _r('billig$i', cheap: true),
      for (var i = 0; i < 20; i++) _r('dyr$i'),
    ];
    at(() {
      for (var seed = 0; seed < 100; seed++) {
        final week = draw(seed).select(pool, 5, cheap: true);
        expect(week, hasLength(5));
        expect(_cheap(week), 3);
      }
    });
  });

  test('the order: cheap, cheap from last week, ordinary, a third new cheap '
      'one, and a disliked one last', () {
    final pool = [
      _r('ogillad', cheap: true, lowest: 1),
      _r('ny', cheap: true, cooked: false),
      _r('vanlig'),
      _r('nyss', cheap: true),
      _r('billig', cheap: true),
    ];
    at(() {
      for (var seed = 0; seed < 50; seed++) {
        final week = draw(
          seed,
          recent: {'nyss'},
          context: const MenuScoringContext(freshInWeek: 2),
        ).select(pool, 5, cheap: true);
        expect(
          [for (final r in week) r.id],
          ['billig', 'nyss', 'vanlig', 'ny', 'ogillad'],
          reason: 'seed $seed',
        );
      }
    });
  });

  test('with safe cards too: both first, then safe, then cheap', () {
    final pool = [
      _r('ny', cooked: false),
      _r('ny billig', cheap: true, cooked: false),
      _r('säker'),
      _r('säker billig', cheap: true),
    ];
    at(() {
      for (var seed = 0; seed < 50; seed++) {
        final week = draw(
          seed,
          wish: const NoveltyWish(safeOnly: true),
        ).select(pool, 4, cheap: true);
        expect(
          [for (final r in week) r.id],
          ['säker billig', 'säker', 'ny billig', 'ny'],
        );
      }
    });
  });

  test('an ordinary week is not pulled toward cheap dishes', () {
    final pool = [
      for (var i = 0; i < 10; i++) _r('billig$i', cheap: true),
      for (var i = 0; i < 10; i++) _r('dyr$i'),
    ];
    at(() {
      var cheap = 0;
      for (var seed = 0; seed < 400; seed++) {
        cheap += _cheap(draw(seed).select(pool, 5));
      }
      expect(cheap / 2000, closeTo(0.5, 0.05));
    });
  });

  group('fresh food shared between dishes', () {
    final pool = [
      for (var i = 0; i < 3; i++) _r('spenat$i', cheap: true),
      for (var i = 0; i < 12; i++) _r('annan$i', cheap: true),
    ];
    final foods = {
      for (var i = 0; i < 3; i++) 'spenat$i': {'spenat': 'spenat'},
    };
    int spinach(List<Recipe> week) =>
        week.where((r) => r.id.startsWith('spenat')).length;

    // What the wish for a cheap week does to how often a second and a third
    // spinach dish joins one already in the week.
    double shareOf({required int inWeek, required bool cheap}) => at(() {
      var n = 0;
      for (var seed = 0; seed < 2000; seed++) {
        n += spinach(
          draw(
            seed,
            context: MenuScoringContext(
              freshFoodsById: foods,
              foodsInWeek: {if (inWeek > 0) 'spenat': inWeek},
            ),
          ).select(pool, 1, cheap: cheap),
        );
      }
      return n / 2000;
    });

    test('a second dish is preferred, more so in a cheap week', () {
      final plain = shareOf(inWeek: 0, cheap: false);
      final ordinary = shareOf(inWeek: 1, cheap: false);
      final thrifty = shareOf(inWeek: 1, cheap: true);
      expect(plain, closeTo(3 / 15, 0.03));
      expect(ordinary, closeTo(3.9 / 15.9, 0.03));
      expect(thrifty, closeTo(27 / 39, 0.03));
    });

    test('a third gets no push', () {
      expect(shareOf(inWeek: 2, cheap: true), closeTo(3 / 15, 0.03));
    });

    test('a dish swapped out for variety no longer counts', () {
      at(() {
        final d = draw(
          1,
          context: MenuScoringContext(freshFoodsById: foods),
        );
        final drawn = [
          _r('spenat0', tags: {'italiensk'}),
          _r('a', tags: {'italiensk'}),
          _r('b', tags: {'italiensk'}),
        ];
        // Drawn through the draw itself, so it has counted them.
        d.select(drawn, 3);
        expect(d.shareFactor(_r('spenat1'), cheap: true), 9);
        // The first dish of the crowded cuisine is the one that gives way.
        final after = d.diversify(
          drawn,
          [
            _r('thai', tags: {'asiatisk'}),
          ],
          usedIds: const {},
        );
        expect(after.map((r) => r.id), isNot(contains('spenat0')));
        expect(d.shareFactor(_r('spenat1'), cheap: true), 1);
      });
    });
  });
}
