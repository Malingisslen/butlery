// Row 3's suggestion ranked by what in the pantry expires soonest
// (Malin 2026-12-20, "Rangordna efter färskvaror").

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/hem/hem_viewmodel.dart';

import '../../../infrastructure/builders/recipe_builder.dart';
import '../../../test_support/pantry_rows.dart';

final _now = DateTime(2026, 7, 9, 18);

PantryItem _item(String name, int? daysLeft, {String? ingredientId}) =>
    pantryRow(
      name,
      ingredientId: ingredientId,
      expiry: daysLeft == null
          ? null
          : DateTime(_now.year, _now.month, _now.day + daysLeft, 12),
    );

List<PantryItem> _items(Map<String, int> days) => [
  for (final MapEntry(:key, :value) in days.entries) _item(key, value),
];

Recipe _recipe(String id, List<String> ingredients) =>
    (RecipeBuilder()
          ..id = id
          ..title = 'Recept $id'
          ..ingredients = ingredients)
        .build();

List<String>? _ids(List<Recipe>? recipes) =>
    recipes == null ? null : [for (final r in recipes) r.id];

/// The ranking, with today being [_now].
Future<List<String>?> _ranked(List<Recipe> pool, Map<String, int> days) =>
    withClock(
      Clock.fixed(_now),
      () async => _ids(await hemRankByExpiry(pool, _items(days))),
    );

void main() {
  test('hemExpiringSoon: only what expires within three days, never what '
      'has passed its date', () {
    final names = withClock(
      Clock.fixed(_now),
      () => [
        for (final item in hemExpiringSoon(
          _items({
            'mjölk': 2,
            'ägg': 0,
            'grädde': 3,
            'smör': 4,
            'yoghurt': -1,
          })..add(_item('salt', null)),
        ))
          item.ingredientName,
      ],
    );
    expect(names, ['mjölk', 'ägg', 'grädde']);
  });

  group('hemRankByExpiry', () {
    final flour = _recipe('flour', ['2 dl vetemjöl']);
    final milk = _recipe('milk', ['2 dl vetemjöl', '5 dl mjölk']);
    final egg = _recipe('egg', ['2 ägg']);
    final eggToo = _recipe('eggToo', ['3 ägg', '1 dl mjölk']);
    final none = _recipe('none', []);
    final pool = [flour, none, milk, egg, eggToo];

    test('soonest expiry first, recipes without a match after', () async {
      expect(await _ranked(pool, {'mjölk': 2, 'ägg': 0}), [
        'egg',
        'eggToo',
        'milk',
        'flour',
        'none',
      ]);
    });

    test('ties keep the pool order', () async {
      expect(await _ranked(pool, {'mjölk': 1, 'ägg': 1}), [
        'milk',
        'egg',
        'eggToo',
        'flour',
        'none',
      ]);
      expect(await _ranked(pool.reversed.toList(), {'ägg': 1}), [
        'eggToo',
        'egg',
        'milk',
        'none',
        'flour',
      ]);
    });

    test('ties keep the pool order in a long pool too', () async {
      final long = [
        for (var i = 0; i < 60; i++)
          _recipe('r$i', i.isEven ? ['1 dl mjölk'] : ['1 dl vetemjöl']),
      ];
      expect(await _ranked(long, {'mjölk': 1}), [
        for (var i = 0; i < 60; i += 2) 'r$i',
        for (var i = 1; i < 60; i += 2) 'r$i',
      ]);
    });

    test('no match or nothing expiring: no ranking', () async {
      expect(await _ranked(pool, {'grädde': 0}), isNull);
      expect(await _ranked(pool, const {}), isNull);
    });

    test('the lactose-free milk does not lift a recipe with milk', () async {
      expect(await _ranked(pool, {'laktosfri mjölk': 0}), isNull);
    });
  });

  group('HemExpiryRanking', () {
    final pool = [
      _recipe('a', ['1 dl vetemjöl']),
      _recipe('b', ['1 dl mjölk']),
    ];

    test('ranks a pool with a match and reads once per pool', () async {
      var reads = 0;
      final ranking = HemExpiryRanking(() async {
        reads++;
        return _items({'mjölk': 1});
      });
      await withClock(Clock.fixed(_now), () async {
        expect(_ids(await ranking.rankedFor(pool)), ['b', 'a']);
        expect(_ids(await ranking.rankedFor(pool)), ['b', 'a']);
        expect(reads, 1);
        await ranking.rankedFor([...pool]);
      });
      expect(reads, 2, reason: 'a new pool is read again');
    });

    test('a failing source: no ranking', () async {
      for (final source in <Future<List<PantryItem>> Function()>[
        () => throw StateError('x'),
        () async => throw StateError('x'),
      ]) {
        expect(await HemExpiryRanking(source).rankedFor(pool), isNull);
      }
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
      final first = pantry.items();
      final second = pantry.items();
      expect(reads, 1);
      gate.complete(_items({'mjölk': 1}));
      expect(await first, hasLength(1));
      expect(await second, hasLength(1));
      await pantry.items();
      expect(reads, 2);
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
        final first = pantry.items();
        final second = pantry.items();
        await expectLater(first, throwsStateError);
        await expectLater(second, throwsStateError);
        expect(await pantry.items(), isEmpty);
        expect(reads, 2);
      },
    );
  });
}
