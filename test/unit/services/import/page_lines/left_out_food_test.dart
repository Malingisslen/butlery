/// No food left out of a page's rows lets the recipe read as free from what
/// the food contains (BUT-2609). Held against the whole ingredient registry in
/// both languages, through the search of the page to the allergen verdict.
library;

import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/import/page_lines/left_out_food.dart';
import 'package:butlery/services/import/page_lines/pointed_recipe.dart';
import 'package:butlery/services/import/page_lines/skipped_food_lines.dart';
import 'package:butlery/services/llm/page_lines_models.dart';
import 'package:butlery/services/tagging/config/allergen_config.dart';

import 'registry_allergens.dart';

/// Rows that contain nothing, so that every allergen of the food left out is
/// new to the recipe.
const _sugar = ['Kaka', '1 dl socker', '1 krm salt'];
const _between = ['a', 'b', 'c', 'd', 'e', 'f'];

/// "12 month" is a cheese only beside the word, and a phrase of a step ends at
/// "in".
const _noNames = {
  '12 månader', '12 month', '36 month', 'cherries in liqueur', //
};

void main() {
  late AllergenReader allergensOf;

  setUpAll(() async {
    final read = (await registryAllergens()).allergensOf;
    final known = <String, Future<Map<String, TriState>?>>{};
    allergensOf = (rows) => known[rows.join('\n')] ??= read(rows);
  });

  /// What the finished recipe wrongly reads as free, with [left] measured on
  /// the page and in no row.
  Future<Set<String>> falselyFree(
    String left,
    List<String> page, {
    List<int> steps = const [],
    SkippedKind? verdict,
  }) async {
    final reading = PointedReading.of(
      PointedRecipe(
        groups: const [
          PointedGroup(null, [
            PointedRow([1]),
            PointedRow([2]),
          ]),
        ],
        steps: [
          for (final i in steps) PointedRow([i]),
        ],
      ),
      page,
    );
    final skipped = await SkippedFoodLines.find(
      page,
      reading,
      food: LeftOutFood(allergensOf, title: reading.title),
    );
    final whole = await skipped.withAnswer(
      verdict == null ? null : {for (final i in skipped.lines) i: verdict},
    );
    if (whole.mayLackFood) return const {};
    final read = await allergensOf([for (final row in whole.rows) row.text]);
    final has = await allergensOf([left]);
    return {
      for (final AllergenEntry(:key) in AllergenConfig.all)
        if (read?[key] == TriState.free && has?[key] == TriState.contains) key,
    };
  }

  test(
    'every food of the registry, in Swedish and English',
    () async {
      final registry =
          (jsonDecode(
                    File(
                      'scripts/crf/data/firebase_ingredients.json',
                    ).readAsStringSync(),
                  )
                  as List)
              .cast<Map<String, dynamic>>();
      final triggers = {
        for (final allergen in AllergenConfig.all)
          ...allergen.triggerProperty.split(' OR '),
      };
      final names = {
        for (final food in registry)
          if ((food['properties'] as List).any(triggers.contains)) ...{
            food['swedish'] as String,
            food['english'] as String,
            ...(food['aliasesSv'] as List? ?? const []).cast<String>(),
            ...(food['aliasesEn'] as List? ?? const []).cast<String>(),
          },
      }.difference(_noNames);
      expect(names.length, greaterThan(3000));

      final wrong = <String>[];
      for (final name in names) {
        final left = '2 dl $name';
        final inStep = await falselyFree(
          left,
          [
            ..._sugar,
            'Gör så här',
            ..._between,
            'Rör ner $left och grädda.',
          ],
          steps: [10],
        );
        final refused = await falselyFree(left, [
          ..._sugar,
          'Topping',
          left,
          'x',
        ], verdict: SkippedKind.other);
        if (inStep.isNotEmpty) wrong.add('i steget: $name $inStep');
        if (refused.isNotEmpty) wrong.add('avvisad: $name $refused');
      }
      expect(wrong, isEmpty);
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  group('a food no list knows is in doubt', () {
    Future<bool> inDoubt(
      List<String> page, {
      List<int> rows = const [1, 2],
      List<int> steps = const [],
      SkippedKind? verdict,
    }) async {
      final reading = PointedReading.of(
        PointedRecipe(
          title: const [0],
          groups: [
            PointedGroup(null, [
              for (final i in rows) PointedRow([i]),
            ]),
          ],
          steps: [
            for (final i in steps) PointedRow([i]),
          ],
        ),
        page,
      );
      final skipped = await SkippedFoodLines.find(
        page,
        reading,
        food: LeftOutFood(allergensOf, title: reading.title),
      );
      final whole = await skipped.withAnswer(
        verdict == null ? null : {for (final i in skipped.lines) i: verdict},
      );
      return whole.mayLackFood;
    }

    for (final kind in [SkippedKind.other, SkippedKind.duplicate]) {
      test('called $kind', () async {
        for (final left in ['2 dl zhoug', '2 dl mjölk och zhoug']) {
          expect(
            await inDoubt([..._sugar, 'Topping', left], verdict: kind),
            isTrue,
            reason: left,
          );
        }
        // Bare, in the middle of the list.
        expect(
          await inDoubt(
            ['Kaka', '1 dl socker', 'zhoug', '1 krm salt'],
            rows: const [1, 3],
            verdict: kind,
          ),
          isTrue,
        );
      });
    }

    test('a sauce by its name only, in the list and right after it', () async {
      for (final (page, rows) in [
        (['Gryta', '1 dl socker', 'currysås', '1 krm salt'], [1, 3]),
        (['Gryta', '1 dl socker', '1 krm salt', 'currysås'], [1, 2]),
      ]) {
        expect(
          await inDoubt(page, rows: rows, verdict: SkippedKind.other),
          isTrue,
          reason: '$page',
        );
      }
    });

    test('measured in the method', () async {
      expect(
        await inDoubt(
          [..._sugar, 'Gör så här', ..._between, 'Rör ner 2 dl zhoug.'],
          steps: [10],
        ),
        isTrue,
      );
    });

    test('but not what is free from everything, or in a row', () async {
      for (final left in ['2 dl vatten', '2 dl socker', '1 krm salt, fint']) {
        expect(
          await inDoubt([
            ..._sugar,
            'Topping',
            left,
          ], verdict: SkippedKind.other),
          isFalse,
          reason: left,
        );
      }
    });

    test('and nor is the dish itself', () async {
      expect(
        await inDoubt(
          [
            'Lussekatter',
            '1 dl socker',
            '1 krm salt',
            'Forma till 24 lussekatter och jäs dem.',
          ],
          steps: [3],
        ),
        isFalse,
      );
    });
  });

  group('without an answer from the tagger every food is in doubt', () {
    const rows = ['1 krm salt'];

    Future<void> expectDoubt(LeftOutFood food) async {
      for (final left in [
        '2 dl socker',
        'currysås',
        'Servera med currysås och ris',
        '2 dl socker, fint',
      ]) {
        expect(await food.leavesDoubt([left], rows), isTrue, reason: left);
      }
      for (final isKnown in [true, false]) {
        expect(
          await food.phrasesLeaveDoubt([
            (text: '1 dl socker lite', isKnown: isKnown),
          ], rows),
          isTrue,
        );
      }
      expect(await food.isFreeFromAll('2 dl socker'), isFalse);
      expect(await food.addsKnownAllergen('2 dl socker', rows), isTrue);
    }

    test('null or an error', () async {
      await expectDoubt(LeftOutFood((_) async => null, title: 'Kaka'));
      await expectDoubt(
        LeftOutFood((_) async => throw StateError('nere'), title: 'Kaka'),
      );
    });

    test('a tagger that ran out of time or failed', () async {
      for (final result in [
        TagResult.failed(reason: 'nere'),
        TagResult.empty().copyWith(isPartial: true),
      ]) {
        await expectDoubt(
          LeftOutFood(allergensThrough((_) async => result), title: 'Kaka'),
        );
      }
    });

    test('no answer for the rows covers nothing', () async {
      final food = LeftOutFood(
        (asked) async => asked.contains('2 dl mjölk')
            ? null
            : asked.contains('2 dl mjölk eller fil')
            ? {'mjölk': TriState.contains}
            : asked.single.trim() == 'fil'
            ? null
            : allergensOf(asked),
        title: 'Kaka',
      );
      expect(await food.leavesDoubt(['1 dl kesella'], ['2 dl mjölk']), isTrue);
      expect(
        await food.leavesDoubt(['1 dl kesella'], ['2 dl mjölk eller fil']),
        isTrue,
      );
    });

    test('only the time it is asked in counts', () async {
      var now = DateTime(2026, 12, 27);
      var takes = Duration.zero;
      await withClock(Clock(() => now), () async {
        final food = LeftOutFood((asked) {
          now = now.add(takes);
          return allergensOf(asked);
        }, title: 'Kaka');

        // The AI's second answer comes in between.
        now = now.add(const Duration(seconds: 30));
        expect(await food.leavesDoubt(['2 dl vatten'], rows), isFalse);

        takes = const Duration(seconds: 6);
        await food.isFreeFromAll('1 dl mjöl');
        await expectDoubt(food);
      });
    });
  });

  test('a sauce the AI refuses is in doubt, whatever it is made of', () async {
    final food = LeftOutFood(allergensOf, title: 'Kycklinggryta');
    for (final sauce in ['currysås', 'Currysås', 'bechamelsås']) {
      expect(
        await food.leavesDoubt([sauce], ['1 dl socker']),
        isTrue,
        reason: sauce,
      );
    }
    // Known, and what it holds is in the rows.
    expect(await food.leavesDoubt(['vatten'], ['1 dl socker']), isFalse);
  });

  test('a row that offers a choice covers only what every pick has', () async {
    final food = LeftOutFood(allergensOf, title: 'Kaka');
    const left = ['1 dl grädde'];

    expect(await food.leavesDoubt(left, ['50 g smör eller olja']), isTrue);
    expect(await food.leavesDoubt(left, ['2 dl mjölk']), isFalse);
    expect(
      await food.leavesDoubt(left, ['2 dl mjölk eller filmjölk']),
      isFalse,
    );
  });

  group('mentionsLeaveDoubt without an amount (BUT-2609)', () {
    test('flags allergen-bearing foods in Swedish and English', () async {
      final food = LeftOutFood(allergensOf, title: 'Kycklinggryta');
      const svRows = ['500 g kyckling', '1 gul lök', '1 krm salt'];
      const enRows = ['500 g chicken', '1 onion', '1 tsp salt'];

      expect(
        await food.mentionsLeaveDoubt([
          'Ris med mandelflarn är gott till.',
        ], svRows),
        isTrue,
      );
      expect(
        await food.mentionsLeaveDoubt(['Lax med mandelflarn'], svRows),
        isTrue,
      );
      expect(
        await food.mentionsLeaveDoubt([
          'Serveras gärna med rostade mandelflarn.',
        ], svRows),
        isTrue,
      );
      expect(
        await food.mentionsLeaveDoubt([
          'Rice with almond flakes goes well with it.',
        ], enRows),
        isTrue,
      );
      expect(
        await food.mentionsLeaveDoubt(['Top with walnut crumbs.'], enRows),
        isTrue,
      );
      expect(
        await food.mentionsLeaveDoubt(['Serve with peanut sauce.'], enRows),
        isTrue,
      );
      expect(
        await food.mentionsLeaveDoubt(['Butter chicken'], enRows),
        isTrue,
      );
      expect(
        await food.mentionsLeaveDoubt(
          ['Serve with shrimp pasta.'],
          ['200 g shrimp'],
        ),
        isTrue,
      );
      expect(
        await food.mentionsLeaveDoubt(
          ['Lussekatter'],
          ['1 dl socker', '1 krm salt'],
        ),
        isTrue,
      );
    });

    test('does not falsely flag accounted, non-allergen, or plant-milk '
        'mentions', () async {
      final food = LeftOutFood(allergensOf, title: 'Kycklinggryta');
      const svRows = ['500 g kyckling', '1 gul lök', '1 krm salt'];
      const enRows = ['500 g chicken', '1 onion', '1 tsp salt'];

      expect(
        await food.mentionsLeaveDoubt([
          'Servera med kokt ris och färsk persilja.',
        ], svRows),
        isFalse,
      );
      expect(
        await food.mentionsLeaveDoubt([
          'Serve with steamed rice and fresh parsley.',
        ], enRows),
        isFalse,
      );
      expect(
        await food.mentionsLeaveDoubt(
          ['Ris med mandelflarn är gott till.'],
          [...svRows, '50 g mandel'],
        ),
        isFalse,
      );
      expect(
        await food.mentionsLeaveDoubt(
          ['Rice with almond flakes goes well with it.'],
          [...enRows, '50 g almonds'],
        ),
        isFalse,
      );
      expect(
        await food.mentionsLeaveDoubt(
          ['Stek i smör.'],
          [...svRows, '6 dl mjölk'],
        ),
        isFalse,
      );
      expect(
        await food.mentionsLeaveDoubt(['Rör ner kokosmjölk.'], svRows),
        isFalse,
      );
      expect(
        await food.mentionsLeaveDoubt(['Stir in coconut milk.'], enRows),
        isFalse,
      );
      expect(
        await food.mentionsLeaveDoubt(
          ['Serve with almond milk.'],
          [...enRows, '50 g almonds'],
        ),
        isFalse,
      );
      expect(
        await food.mentionsLeaveDoubt(
          ['Serve with peanut butter.'],
          [...enRows, '2 tbsp peanuts'],
        ),
        isFalse,
      );
      expect(
        await food.mentionsLeaveDoubt(
          ['Servera med nötfärs.'],
          ['500 g köttfärs', '1 gul lök'],
        ),
        isFalse,
      );
    });

    test('fails safe when the tagger gives no answer', () async {
      final food = LeftOutFood((_) async => null, title: 'Kaka');
      expect(
        await food.mentionsLeaveDoubt(
          ['Servera med kokt ris.'],
          ['1 dl socker'],
        ),
        isTrue,
      );
    });

    test('own composite dish name in title keeps free-from when ingredients '
        'cover its dish allergens, and flags when missing', () async {
      final meatballs = LeftOutFood(
        allergensOf,
        title: 'Klassiska svenska köttbullar',
      );
      expect(
        await meatballs.mentionsLeaveDoubt(
          ['Klassiska svenska köttbullar'],
          const ['500 g nötfärs', '1 ägg', '2 dl ströbröd', '1 dl mjölk'],
        ),
        isFalse,
      );

      final missingDairyCake = LeftOutFood(allergensOf, title: 'Kladdkaka');
      expect(
        await missingDairyCake.mentionsLeaveDoubt(
          ['Kladdkaka'],
          const ['1 dl socker', '1 krm salt'],
        ),
        isTrue,
      );

      // Accompaniments after med/och/till in a title never bypass the tagger.
      for (final (dishTitle, rows) in const [
        ('Lax med bearnaisesås', ['400 g lax', '1 kg potatis', '1 tsk salt']),
        (
          'Stekt fisk med remouladsås',
          ['400 g torsk', '1 kg potatis', '1 tsk salt'],
        ),
        (
          'Kyckling med skagenröra',
          ['400 g kyckling', '1 kg potatis', '1 tsk salt'],
        ),
      ]) {
        final dishFood = LeftOutFood(allergensOf, title: dishTitle);
        expect(
          await dishFood.mentionsLeaveDoubt([dishTitle], rows),
          isTrue,
          reason: dishTitle,
        );
      }
    });

    test(
      'covered category head in step matches real compound rows only, '
      'never peanuts, plant substitutes, aged cheese, *most, or choice rows',
      () async {
        final food = LeftOutFood(allergensOf, title: 'Gryta');
        expect(
          await food.mentionsLeaveDoubt(
            ['Häll på buljong.'],
            const ['5 dl fiskbuljong'],
          ),
          isFalse,
        );
        expect(
          await food.mentionsLeaveDoubt(
            ['Skär korven i strimlor.'],
            const ['400 g falukorv'],
          ),
          isFalse,
        );
        expect(
          await food.mentionsLeaveDoubt(
            ['Hacka nötterna.'],
            const ['50 g pinjenötter'],
          ),
          isFalse,
        );
        expect(
          await food.mentionsLeaveDoubt(
            ['Rör ner osten.'],
            const ['100 g färskost'],
          ),
          isFalse,
        );
        // Fail-closed: peanuts, coconut, vegan cheese, soy sausage, aged cheese
        // (lactose-free), *most ("äppelmost"), and choice rows do not cover.
        expect(
          await food.mentionsLeaveDoubt(
            ['Hacka nötterna.'],
            const ['50 g jordnötter'],
          ),
          isTrue,
        );
        expect(
          await food.mentionsLeaveDoubt(
            ['Toppa med ost.'],
            const ['100 g veganost'],
          ),
          isTrue,
        );
        expect(
          await food.mentionsLeaveDoubt(
            ['Skär korven i strimlor.'],
            const ['400 g sojakorv'],
          ),
          isTrue,
        );
        expect(
          await food.mentionsLeaveDoubt(
            ['Toppa med riven ost.'],
            const ['400 g pasta', '50 g parmesanost'],
          ),
          isTrue,
        );
        expect(
          await food.mentionsLeaveDoubt(
            ['Toppa med riven ost.'],
            const ['400 g pasta', '50 g prästost'],
          ),
          isTrue,
        );
        // Stub reader where "äppelmost" is free of everything (isolates the
        // *most suffix guard in _isCoveredCategoryHead from repository fuzzy
        // matching).
        final nonCheeseFood = LeftOutFood((rows) async {
          final hasOst = rows.any((r) => r.trim().toLowerCase() == 'ost');
          return {
            for (final a in AllergenConfig.all)
              a.key: hasOst && (a.key == 'mjölk' || a.key == 'laktos')
                  ? TriState.contains
                  : TriState.free,
          };
        }, title: 'Gryta');
        expect(
          await nonCheeseFood.mentionsLeaveDoubt(
            ['Servera med ost.'],
            const ['2 dl äppelmost', '500 g kyckling'],
          ),
          isTrue,
        );
        expect(
          await food.mentionsLeaveDoubt(
            ['Toppa med ost.'],
            const ['50 g fetaost eller oliver'],
          ),
          isTrue,
        );
      },
    );

    test(
      'namesSwappedOut skips only the matched mention and keeps doubt on '
      'unmatched mentions',
      () async {
        final food = LeftOutFood(allergensOf, title: 'Sås');
        const rows = ['2 dl havregrädde', '1 msk maizena'];

        // Without namesSwappedOut, "grädden" leaves doubt.
        expect(
          await food.mentionsLeaveDoubt(['Vispa grädden.'], rows),
          isTrue,
        );

        // When namesSwappedOut returns true for "grädden", it does not leave doubt.
        expect(
          await food.mentionsLeaveDoubt(
            ['Vispa grädden.'],
            rows,
            namesSwappedOut: (word) async => word == 'grädden',
          ),
          isFalse,
        );

        // When namesSwappedOut returns false, doubt stays.
        expect(
          await food.mentionsLeaveDoubt(
            ['Vispa grädden.'],
            rows,
            namesSwappedOut: (_) async => false,
          ),
          isTrue,
        );

        // A swapped-out mention never covers another unlisted food ("ost").
        expect(
          await food.mentionsLeaveDoubt(
            ['Vispa grädden.', 'Toppa med riven ost.'],
            rows,
            namesSwappedOut: (word) async => word == 'grädden',
          ),
          isTrue,
        );
      },
    );
  });
}
