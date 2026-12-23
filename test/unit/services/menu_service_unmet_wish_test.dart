// BUT-2553 and BUT-2560 through the real MenuService: a meal nothing matched
// has no key, a wish is filled up with ordinary dishes, and an allergen is
// kept out of every one of them.
import 'dart:math';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:flutter_test/flutter_test.dart';

import '../../infrastructure/factories/recipe_factory.dart';
import '../../test_support/base_unit_test.dart';

Recipe _dish(
  String id, {
  TriState nuts = TriState.free,
  TriState vegetarian = TriState.contains,
  Set<String> tags = const {},
  String mealType = 'middag',
}) {
  final base = RecipeFactory.build(id: id, title: id, mealType: mealType);
  return Recipe(
    core: base.core.copyWith(
      tagResult: TagResult(
        tags: tags,
        allergenStatus: {'nötter': nuts, 'laktos': nuts},
        dietaryStatus: {'vegetarisk': vegetarian},
        coverage: 1.0,
        generatedAt: DateTime(2026),
        generatorVersion: kTagGeneratorVersion,
      ),
    ),
    type: base.type,
  );
}

void main() {
  setUpAll(BaseUnitTest.setupUnit);

  MenuService service([int seed = 7]) => MenuService(
    lexiconProvider: const CodeLexiconProvider(),
    random: Random(seed),
  );

  Iterable<String> ids(Map<String, List<Recipe>> menu) =>
      menu.values.expand((dishes) => dishes).map((r) => r.id);

  final meat = [for (var i = 0; i < 8; i++) _dish('meat$i')];
  final nutty = [
    for (var i = 0; i < 8; i++)
      _dish(
        'nut$i',
        nuts: TriState.contains,
        vegetarian: TriState.free,
        tags: {'pasta-dish', 'italiensk'},
      ),
  ];

  group('a meal nothing matched has no key', () {
    test('"3 vegetariska middagar" without a vegetarian recipe', () async {
      final menu = await service().generateMenuFromPrompt(
        '3 vegetariska middagar',
        meat,
      );
      expect(menu, isEmpty);
    });

    test('lunches missing beside middagar that were found', () async {
      final menu = await service().generateMenuFromPrompt(
        '3 middagar, 2 vegetariska luncher',
        [...meat, _dish('lunch', mealType: 'lunch')],
      );
      expect(menu.keys, ['middag']);
      expect(menu['middag'], hasLength(3));
    });
  });

  group('a wish is filled up, a demand is not', () {
    final oneVeg = [_dish('veg', vegetarian: TriState.free), ...meat];

    test('no match gives ordinary dishes and is counted as unmet', () async {
      final s = service();
      final menu = await s.generateMenuFromPrompt(
        '3 middagar, gärna vegetariskt',
        meat,
      );
      expect(menu['middag'], hasLength(3));
      expect(s.lastSoftFallbackCount, 1);
    });

    test('one match is taken and the rest filled up', () async {
      final s = service();
      final menu = await s.generateMenuFromPrompt(
        '3 middagar, gärna vegetariskt',
        oneVeg,
      );
      expect(menu['middag'], hasLength(3));
      expect(ids(menu), contains('veg'));
      expect(ids(menu).toSet(), hasLength(3));
      expect(s.lastSoftFallbackCount, 0, reason: 'the wish found a dish');
    });

    test('"minst 2 vegetariska" takes no other dish', () async {
      final menu = await service().generateMenuFromPrompt(
        'minst 2 vegetariska',
        oneVeg,
      );
      expect(ids(menu), ['veg']);
    });

    test('a stand-in keeps what stood before "gärna"', () async {
      final menu = await service().generateMenuFromPrompt(
        '3 vegetariska middagar, gärna mexikanska',
        oneVeg,
      );
      expect(ids(menu), ['veg']);
    });

    test('"gärna pasta på fredag" gets an ordinary dish', () async {
      final s = service();
      final menu = await s.generateMenuFromPrompt(
        'gärna pasta på fredag',
        meat,
      );
      expect(menu['middag'], hasLength(1));
      expect(s.lastSoftFallbackCount, 1);
    });
  });

  // The library holds two safe dishes that are never what is wished for, and
  // eight dishes with nuts that always are. Filling every place would take nuts.
  group('a dish with nuts never comes in through a wish', () {
    final pool = [_dish('safe0'), _dish('safe1'), ...nutty];
    for (final wish in const [
      'gärna nötfritt',
      '3 middagar gärna nötfria',
      '3 middagar, gärna nötfritt',
      '3 middagar varav helst nötfria',
      '3 middagar varav minst 2 nötfria',
      '3 middagar varav gärna 2 nötfria vegetariska',
      '3 middagar varav helst nötfri pasta',
      '3 nötfria middagar, gärna pasta',
      '3 nötfria middagar, gärna vegetariska',
      '3 nötfria middagar varav gärna 2 vegetariska',
      '5 nötfria middagar varav 2 vegetariska',
      '3 middagar, gärna nötfri pasta och soppa',
      '3 middagar, gärna italienska, utan nötter',
      'gärna nötfri pasta på fredag',
      '3 middagar, helst utan laktos',
      '3 middagar gärna soppa eller nötfri pasta',
      '3 middagar varav 2 vegetariska och nötfria',
    ]) {
      test(wish, () async {
        for (var seed = 0; seed < 10; seed++) {
          final menu = await service(seed).generateMenuFromPrompt(wish, pool);
          expect(
            ids(menu),
            everyElement(startsWith('safe')),
            reason: 'seed $seed',
          );
        }
      });
    }

    // Three stand-ins of one cuisine are one too many, so the variety pass
    // looks for a dish of another to swap in.
    group('nor through the swap for variety', () {
      const wish = '3 middagar gärna nötfri pasta';
      final italian = [
        for (var i = 0; i < 3; i++) _dish('safe$i', tags: {'italiensk'}),
      ];

      test('a dish with nuts is the only one that would balance it', () async {
        for (var seed = 0; seed < 10; seed++) {
          final menu = await service(seed).generateMenuFromPrompt(wish, [
            ...italian,
            _dish('nut', nuts: TriState.contains, tags: {'indisk'}),
          ]);
          expect(ids(menu).toSet(), {'safe0', 'safe1', 'safe2'});
        }
      });

      test('a nut-free one is swapped in', () async {
        for (var seed = 0; seed < 10; seed++) {
          final menu = await service(seed).generateMenuFromPrompt(wish, [
            ...italian,
            _dish('safe-indian', tags: {'indisk'}),
          ]);
          expect(ids(menu), contains('safe-indian'), reason: 'seed $seed');
        }
      });
    });

    test(
      'premise: without the allergy word the nut dishes are taken',
      () async {
        final menu = await service().generateMenuFromPrompt(
          '3 middagar, gärna pasta',
          pool,
        );
        expect(ids(menu), everyElement(startsWith('nut')));
      },
    );
  });
}
