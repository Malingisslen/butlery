// BUT-2542: "Storsparvecka" through the real suggestion, the section's new
// suggestion and the swap of one dish, with diets, allergies and fixed days.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/menu/menu_week_scope.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/menu_draw.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/viewmodels/menu/menu_generator.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/own_preferences_stub.dart';
import '../../../infrastructure/mocks/production_mocks.dart';

Recipe _dish(
  String id, {
  bool cheap = false,
  bool cooked = true,
  Set<String> tags = const {},
  TriState vegetarian = TriState.contains,
  TriState nuts = TriState.free,
}) =>
    RecipeFactory.build(id: id, title: 'Rätt $id', mealType: 'Middag').copyWith(
      lastCookedAt: cooked ? DateTime(2025, 1, 10) : null,
      tagResult: TagResult(
        tags: {...tags, if (cheap) 'budgetvänlig'},
        allergenStatus: {'nötter': nuts},
        dietaryStatus: {'vegetarisk': vegetarian},
        coverage: 1,
        generatedAt: DateTime(2026),
        generatorVersion: kTagGeneratorVersion,
      ),
    );

List<Recipe> _many(
  String prefix,
  int n, {
  bool cheap = false,
  bool cooked = true,
  Set<String> tags = const {},
  TriState vegetarian = TriState.contains,
  TriState nuts = TriState.free,
}) => [
  for (var i = 0; i < n; i++)
    _dish(
      '$prefix$i',
      cheap: cheap,
      cooked: cooked,
      tags: tags,
      vegetarian: vegetarian,
      nuts: nuts,
    ),
];

int _cheap(Iterable<Recipe> dishes) => dishes.where(MenuDraw.isCheap).length;

const _seeds = 100;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await TestServiceLocator.initialize();
    production.ServiceLocator.initialize(DIContainer());
  });

  tearDownAll(() async {
    production.ServiceLocator.reset();
    await TestServiceLocator.reset();
  });

  MenuService service(int seed) => MenuService(
    lexiconProvider: const CodeLexiconProvider(),
    random: Random(seed),
    recurringRules: () => const [],
  );

  Future<List<Recipe>> week(int seed, String wish, List<Recipe> pool) async {
    final menu = await service(seed).generateMenuFromPrompt(wish, pool);
    return [for (final dishes in menu.values) ...dishes];
  }

  final cheapAndDear = [
    ..._many('billig', 8, cheap: true),
    ..._many('dyr', 25),
  ];

  for (final wish in ['5 middagar, storsparvecka', '5 billiga middagar']) {
    test('"$wish" gives five cheap dishes', () async {
      for (var seed = 0; seed < _seeds; seed++) {
        final dishes = await week(seed, wish, cheapAndDear);
        expect(dishes, hasLength(5));
        expect(_cheap(dishes), 5);
      }
    });
  }

  test('too few cheap dishes still gives a full week', () async {
    final pool = [..._many('billig', 3, cheap: true), ..._many('dyr', 25)];
    for (var seed = 0; seed < _seeds; seed++) {
      final dishes = await week(seed, '5 billiga middagar', pool);
      expect(dishes, hasLength(5));
      expect(_cheap(dishes), 3);
    }
  });

  test('"2 billiga och 3 snabba" binds two dishes only', () async {
    final pool = [
      for (final r in _many('billig', 4, cheap: true))
        r.copyWith(timeMinutes: 90),
      for (final r in _many('snabb', 20)) r.copyWith(timeMinutes: 20),
    ];
    var more = 0;
    for (var seed = 0; seed < _seeds; seed++) {
      final dishes = await week(seed, '2 billiga och 3 snabba middagar', pool);
      expect(dishes, hasLength(5));
      expect(_cheap(dishes), greaterThanOrEqualTo(2));
      more = max(more, _cheap(dishes));
    }
    expect(more, 2, reason: 'the slow cheap dishes are not among the quick');
  });

  test('dishes that must be quick are drawn before the cheap ones', () async {
    final pool = [
      for (final r in _many('billig snabb', 3, cheap: true))
        r.copyWith(timeMinutes: 20),
      for (final r in _many('billig', 10, cheap: true))
        r.copyWith(timeMinutes: 90),
    ];
    for (var seed = 0; seed < _seeds; seed++) {
      final dishes = await week(seed, '2 billiga och 3 snabba middagar', pool);
      expect(dishes, hasLength(5), reason: 'only three dishes are quick');
      expect(
        dishes.where((r) => r.id.startsWith('billig snabb')),
        hasLength(3),
      );
    }
  });

  test('a cheap week takes the cheap dish for a fixed day too', () async {
    final pool = [
      ...cheapAndDear,
      ..._many('dyr fisk', 5, tags: {'fisk'}),
      _dish('billig fisk', cheap: true, tags: {'fisk'}),
    ];
    for (var seed = 0; seed < _seeds; seed++) {
      final dishes = await week(
        seed,
        '5 middagar, fisk på fredag, billigt',
        pool,
      );
      expect(dishes.map((r) => r.id), contains('billig fisk'));
    }
  });

  test('a diet and an allergy go before the price', () async {
    final pool = [
      ..._many('billig kött', 10, cheap: true),
      ..._many(
        'billig nöt',
        10,
        cheap: true,
        vegetarian: TriState.free,
        nuts: TriState.contains,
      ),
      ..._many('billig grön', 2, cheap: true, vegetarian: TriState.free),
      ..._many('dyr grön', 10, vegetarian: TriState.free),
    ];
    for (var seed = 0; seed < _seeds; seed++) {
      final dishes = await week(
        seed,
        '5 vegetariska middagar utan nötter, billigt',
        pool,
      );
      expect(dishes, hasLength(5));
      expect(dishes.map((r) => r.id), everyElement(contains('grön')));
      expect(_cheap(dishes), 2);
    }
  });

  test('a fixed dish stays what it is, cheap or not', () async {
    final pool = [
      ...cheapAndDear,
      ..._many('dyr fisk', 3, tags: {'fisk'}),
    ];
    for (var seed = 0; seed < _seeds; seed++) {
      final dishes = await week(
        seed,
        '5 middagar, fisk på fredag, billigt',
        pool,
      );
      // The fixed dish comes on top of the five here; the week's own scope
      // is what makes room for it.
      expect(dishes, hasLength(6));
      expect(dishes.where((r) => r.id.startsWith('dyr fisk')), hasLength(1));
      expect(_cheap(dishes), 5);
    }
  });

  group('afterwards', () {
    MenuGenerator generator(int seed, List<Recipe> pool) {
      final users = MockUserService();
      stubOwnPreferences(
        users,
        const UserAllergenPreferences(trackedAllergens: {}, trackedDietary: {}),
      );
      final recipes = MockUnifiedRecipeService()
        ..setRecipeState(recipes: pool, isInitialized: true);
      return MenuGenerator(
        menuService: service(seed),
        recipeService: recipes,
        userService: users,
      )..useSmartSwap = seed.isEven;
    }

    test('a swap in a cheap week takes a cheap dish', () async {
      final menu = {'middag': cheapAndDear.take(5).toList()};
      for (var seed = 0; seed < 40; seed++) {
        final swap = await generator(seed, cheapAndDear).swapSingleRecipe(
          menu['middag']!.first,
          'middag',
          menu,
          prompt: '5 middagar, storsparvecka',
        );
        expect(swap.recipe?.id, startsWith('billig'));
      }
    });

    test('a swap in "varav 2 billiga" is free once two others are cheap, and '
        'takes the second when one is missing', () async {
      final dear = cheapAndDear.where((r) => !MenuDraw.isCheap(r)).toList();
      Future<Set<bool>> taken(List<Recipe> others) async => {
        for (var seed = 0; seed < 100; seed++)
          MenuDraw.isCheap(
            (await generator(seed, cheapAndDear).swapSingleRecipe(
              dear.first,
              'middag',
              {
                'middag': [dear.first, ...others],
              },
              prompt: '5 middagar varav 2 billiga',
            )).recipe!,
          ),
      };
      expect(await taken(cheapAndDear.take(2).toList()), {true, false});
      expect(await taken([cheapAndDear.first, dear[1]]), {true});
    });

    test('a new suggestion for the section is cheap', () async {
      for (var seed = 0; seed < 40; seed++) {
        final section = await generator(seed, cheapAndDear)
            .regenerateMenuSection(
              'middag',
              {'middag': cheapAndDear.reversed.take(5).toList()},
              originalPrompt: '5 billiga middagar',
            );
        expect(section, hasLength(5));
        expect(_cheap(section!), 5);
      }
    });

    test('the rest of a week is filled with cheap dishes when asked', () async {
      final planned = cheapAndDear.take(2).toList();
      final scope = MenuWeekScope(
        dinnerDays: const {3, 4, 5},
        fromWeekday: 3,
        excludeRecipeIds: {for (final r in planned) r.id},
      );
      for (var seed = 0; seed < 40; seed++) {
        final g = generator(seed, cheapAndDear);
        final menu = await g.generateMenuFromPrompt(
          '3 billiga middagar',
          scope: scope,
        );
        final dishes = menu.values.expand((d) => d);
        expect(dishes, hasLength(3));
        expect(_cheap(dishes), 3);
        expect(g.lastPickSignals?.thrift.dishes, 3);
      }
    });
  });
}
