import 'package:butlery/models/menu/novelty_wish.dart';
import 'package:butlery/models/menu/thrift_wish.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/services/menu/menu_pick_reasons.dart';
import 'package:butlery/services/menu/menu_scoring.dart';
import 'package:butlery/services/menu/wish_tally.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../infrastructure/factories/recipe_factory.dart';

Recipe _r(String id, {bool cooked = false}) => RecipeFactory.build(
  id: id,
  title: id,
  lastCookedAt: cooked ? DateTime(2026, 12, 1) : null,
);

void main() {
  WishTally? tally(
    NoveltyWish wish, {
    int cooked = 0,
    int fresh = 0,
    Set<String> eaten = const {},
  }) => WishTally.safeCards(
    [
      for (var i = 0; i < cooked; i++) _r('c$i', cooked: true),
      for (var i = 0; i < fresh; i++) _r('n$i'),
    ],
    MenuPickSignals(
      recentIds: const {},
      recentKnown: true,
      context: MenuScoringContext(eatenIds: eaten),
      seasonTag: 'x',
      novelty: wish,
    ),
  );
  const safe = NoveltyWish(safeOnly: true);

  test('says how many of the dishes are safe cards when not all are', () {
    expect(tally(safe, cooked: 3, fresh: 2), const WishTally(met: 3, of: 5));
  });

  test('says nothing when the wish was met or never asked', () {
    expect(tally(safe, cooked: 5), isNull);
    expect(tally(NoveltyWish.none, fresh: 5), isNull);
    expect(WishTally.safeCards([_r('a')], null), isNull);
  });

  test('a new dish the wish invited is not a miss', () {
    const both = NoveltyWish(safeOnly: true, minFresh: 2);
    expect(tally(both, cooked: 3, fresh: 2), isNull);
    expect(tally(both, cooked: 2, fresh: 3), const WishTally(met: 2, of: 3));
  });

  test('"varav 3 säkra kort" is measured against three', () {
    const three = NoveltyWish(safeOnly: true, safeCount: 3);
    expect(tally(three, cooked: 3, fresh: 2), isNull);
    expect(tally(three, cooked: 1, fresh: 4), const WishTally(met: 1, of: 3));
  });

  test('a dish on a passed day counts', () {
    expect(tally(safe, cooked: 4, fresh: 1, eaten: {'n0'}), isNull);
  });

  group('cheap dishes', () {
    Recipe dish(String id, {required bool cheap}) => _r(id).copyWith(
      tagResult: TagResult(
        tags: {if (cheap) 'budgetvänlig'},
        allergenStatus: const {},
        dietaryStatus: const {},
        coverage: 1,
        generatedAt: DateTime(2026),
      ),
    );
    WishTally? tally(ThriftWish wish, {int cheap = 0, int dear = 0}) =>
        WishTally.cheap(
          [
            for (var i = 0; i < cheap; i++) dish('b$i', cheap: true),
            for (var i = 0; i < dear; i++) dish('d$i', cheap: false),
          ],
          MenuPickSignals(
            recentIds: const {},
            recentKnown: true,
            context: MenuScoringContext.empty,
            seasonTag: 'x',
            thrift: wish,
          ),
        );
    const week = ThriftWish(wholeWeek: true);

    test('says how many are cheap when fewer than wished', () {
      expect(tally(week, cheap: 3, dear: 2), const WishTally(met: 3, of: 5));
      expect(tally(week, dear: 5), const WishTally(met: 0, of: 5));
    });

    test('is measured against the number asked for', () {
      const two = ThriftWish(dishes: 2);
      expect(tally(two, cheap: 1, dear: 4), const WishTally(met: 1, of: 2));
      expect(tally(two, cheap: 2, dear: 3), isNull);
    });

    test('says nothing when the wish was met or never asked', () {
      expect(tally(week, cheap: 5), isNull);
      expect(tally(ThriftWish.none, dear: 5), isNull);
      expect(WishTally.cheap([_r('a')], null), isNull);
    });
  });
}
