// Row 3's suggestion ranked by what in the pantry expires soonest
// (Malin 2026-12-20, "Rangordna efter färskvaror").

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/hem/hem_viewmodel.dart';

import '../../../infrastructure/builders/recipe_builder.dart';

final _now = DateTime(2026, 7, 9, 18);

PantryItem _item(String id, String? ingredientId, int? daysLeft) => PantryItem(
  id: id,
  ingredientId: ingredientId,
  ingredientName: id,
  quantity: 1,
  unit: 'st',
  location: PantryLocation.fridge,
  addedAt: DateTime(2026, 7, 1),
  expiryDate: daysLeft == null
      ? null
      : DateTime(_now.year, _now.month, _now.day + daysLeft, 12),
);

Recipe _recipe(String id, List<String>? normalized) {
  final recipe =
      (RecipeBuilder()
            ..id = id
            ..title = 'Recept $id')
          .build();
  recipe.core.ingredientsNormalized = normalized;
  return recipe;
}

List<String> _ids(List<Recipe> recipes) => [for (final r in recipes) r.id];

void main() {
  group('hemExpiringSoon', () {
    test('only items expiring within three days that name an ingredient, '
        'the soonest per ingredient', () {
      final days = withClock(
        Clock.fixed(_now),
        () => hemExpiringSoon([
          _item('milk-a', 'milk', 2),
          _item('milk-b', 'milk', 1),
          _item('egg', 'egg', 0),
          _item('cream', 'cream', 3),
          _item('butter', 'butter', 4),
          _item('old', 'old', -1),
          _item('undated', 'undated', null),
          _item('brand', null, 1),
        ]),
      );
      expect(days, {'milk': 1, 'egg': 0, 'cream': 3});
    });

    test('an expired item never counts, even beside a fresh one', () {
      final days = withClock(
        Clock.fixed(_now),
        () => hemExpiringSoon([
          _item('old', 'milk', -1),
          _item('fresh', 'milk', 9),
        ]),
      );
      expect(days, isEmpty);
    });
  });

  group('hemRankByExpiry', () {
    final flour = _recipe('flour', ['flour']);
    final milk = _recipe('milk', ['flour', 'milk']);
    final egg = _recipe('egg', ['egg']);
    final eggToo = _recipe('eggToo', ['egg', 'milk']);
    final none = _recipe('none', null);
    final pool = [flour, none, milk, egg, eggToo];

    test('soonest expiry first, recipes without a match after', () {
      expect(_ids(hemRankByExpiry(pool, {'milk': 2, 'egg': 0})), [
        'egg',
        'eggToo',
        'milk',
        'flour',
        'none',
      ]);
    });

    test('ties keep the pool order', () {
      expect(_ids(hemRankByExpiry(pool, {'milk': 1, 'egg': 1})), [
        'milk',
        'egg',
        'eggToo',
        'flour',
        'none',
      ]);
      expect(_ids(hemRankByExpiry(pool.reversed.toList(), {'egg': 1})), [
        'eggToo',
        'egg',
        'milk',
        'none',
        'flour',
      ]);
    });

    test('ties keep the pool order in a long pool too', () {
      final long = [
        for (var i = 0; i < 60; i++)
          _recipe('r$i', i.isEven ? ['milk'] : ['flour']),
      ];
      final ranked = _ids(hemRankByExpiry(long, {'milk': 1}));
      expect(ranked, [
        for (var i = 0; i < 60; i += 2) 'r$i',
        for (var i = 1; i < 60; i += 2) 'r$i',
      ]);
    });

    test('no match leaves the order as it was', () {
      expect(_ids(hemRankByExpiry(pool, {'cream': 0})), _ids(pool));
      expect(_ids(hemRankByExpiry(pool, const {})), _ids(pool));
    });

    test('a ranking holds exactly the pool, nothing added or lost', () {
      final ranked = hemRankByExpiry(pool, {'milk': 0, 'egg': 3});
      expect(ranked, hasLength(pool.length));
      expect(ranked.toSet(), pool.toSet());
    });
  });

  group('HemExpiryRanking', () {
    final pool = [
      _recipe('a', ['flour']),
      _recipe('b', ['milk']),
    ];

    test('ranks a pool with a match and reads once per pool', () async {
      var reads = 0;
      final ranking = HemExpiryRanking(() async {
        reads++;
        return {'milk': 1};
      });
      expect(_ids((await ranking.rankedFor(pool))!), ['b', 'a']);
      expect(_ids((await ranking.rankedFor(pool))!), ['b', 'a']);
      expect(reads, 1);
      await ranking.rankedFor([...pool]);
      expect(reads, 2, reason: 'a new pool is read again');
    });

    test('no match, no source or a failing source: no ranking', () async {
      expect(
        await HemExpiryRanking(() async => {'cream': 0}).rankedFor(pool),
        isNull,
      );
      expect(await HemExpiryRanking(null).rankedFor(pool), isNull);
      expect(
        await HemExpiryRanking(() => throw StateError('x')).rankedFor(pool),
        isNull,
      );
      expect(
        await HemExpiryRanking(
          () async => throw StateError('x'),
        ).rankedFor(pool),
        isNull,
      );
    });
  });

  group('HemPantryRead', () {
    test('callers asking at the same time share one read; a later call '
        'reads again', () async {
      var reads = 0;
      final gate = Completer<List<PantryItem>>();
      final pantry = HemPantryRead(() {
        reads++;
        return reads == 1 ? gate.future : Future.value(const []);
      });
      final ids = pantry.ingredientIds();
      // The expiry is judged when the read answers, in the zone that asked.
      final expiring = withClock(Clock.fixed(_now), pantry.expiringSoon);
      expect(reads, 1);
      gate.complete([_item('milk', 'milk', 1)]);
      expect(await ids, {'milk'});
      expect(await expiring, {'milk': 1});
      await pantry.items();
      expect(reads, 2);
    });

    test('a row named as gluten-free does not count as the ordinary '
        'product it was stored as', () async {
      final pantry = HemPantryRead(
        () async => [
          _item('pasta (glutenfri)', 'pasta', 9),
          _item('veganmajonnäs', 'mayonnaise', 9),
          _item('ris', 'rice', 9),
        ],
      );

      expect(await pantry.ingredientIds(), {'rice'});
    });

    test(
      'a failed read reaches every caller and the next call retries',
      () async {
        var reads = 0;
        final pantry = HemPantryRead(() async {
          reads++;
          if (reads == 1) throw StateError('offline');
          return const [];
        });
        final first = pantry.ingredientIds();
        final second = pantry.expiringSoon();
        await expectLater(first, throwsStateError);
        await expectLater(second, throwsStateError);
        expect(await pantry.ingredientIds(), isEmpty);
        expect(reads, 2);
      },
    );
  });
}
