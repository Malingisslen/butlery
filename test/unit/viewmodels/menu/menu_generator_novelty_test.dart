// BUT-2537: the wish and the week's limit on brand new dishes reach the real
// suggestion, the section's new suggestion and the swap of one dish.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/menu/menu_week_scope.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/menu_scoring.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/viewmodels/menu/menu_generator.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/own_preferences_stub.dart';
import '../../../infrastructure/mocks/production_mocks.dart';

Recipe _dish(String id, {bool cooked = false}) => RecipeFactory.build(
  id: id,
  title: 'Rätt $id',
  mealType: 'Middag',
).copyWith(lastCookedAt: cooked ? DateTime(2025, 1, 10) : null);

List<Recipe> _new(String prefix, int n) => [
  for (var i = 0; i < n; i++) _dish('$prefix$i'),
];

List<Recipe> _cooked(int n) => [
  for (var i = 0; i < n; i++) _dish('lagad$i', cooked: true),
];

Set<String> _ids(Iterable<Recipe> dishes) => {for (final r in dishes) r.id};

const _seeds = 20;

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

  group('the suggestion', () {
    test('"säkra kort" takes every cooked dish there is, and fills up with '
        'new ones', () async {
      for (var seed = 0; seed < _seeds; seed++) {
        final menus = service(seed);
        final menu = await menus.generateMenuFromPrompt(
          '5 middagar säkra kort',
          [..._new('ny', 12), ..._cooked(3)],
        );

        final dishes = menu.values.expand((d) => d);
        expect(dishes, hasLength(5));
        expect(_ids(dishes), containsAll(_ids(_cooked(3))));
        expect(menus.lastNovelty?.safeOnly, isTrue);
      }
    });

    test('"säkra kort" takes no new dish while cooked ones suffice', () async {
      for (var seed = 0; seed < _seeds; seed++) {
        final menu = await service(seed).generateMenuFromPrompt(
          '5 middagar säkra kort',
          [..._new('ny', 12), ..._cooked(8)],
        );
        final dishes = _ids(menu.values.expand((d) => d));
        expect(dishes, hasLength(5));
        expect(dishes, everyElement(startsWith('lagad')));
      }
    });

    test('without a wish at most two are new, and none when the week already '
        'holds two', () async {
      Future<int> newIn(int seed, int freshInWeek) async {
        final menu = await service(seed).generateMenuFromPrompt(
          '5 middagar',
          [..._new('ny', 12), ..._cooked(8)],
          scoringContext: MenuScoringContext(freshInWeek: freshInWeek),
        );
        final dishes = _ids(menu.values.expand((d) => d));
        expect(dishes, hasLength(5));
        return dishes.where((id) => id.startsWith('ny')).length;
      }

      for (var seed = 0; seed < _seeds; seed++) {
        expect(await newIn(seed, 0), lessThanOrEqualTo(2));
        expect(await newIn(seed, 2), 0);
      }
    });
  });

  group('one dish or one section at a time', () {
    final planned = _new('vecka', 2);
    final kept = _new('kvar', 2);
    final pool = [..._new('ny', 12), ..._cooked(4)];

    MenuGenerator generator(int seed, {List<Recipe> extra = const []}) {
      final users = MockUserService();
      stubOwnPreferences(
        users,
        const UserAllergenPreferences(
          trackedAllergens: {},
          trackedDietary: {},
        ),
      );
      final recipes = MockUnifiedRecipeService()
        ..setRecipeState(
          recipes: [...planned, ...kept, ...pool, ...extra],
          isInitialized: true,
        );
      return MenuGenerator(
        menuService: service(seed),
        recipeService: recipes,
        userService: users,
      )..useSmartSwap = false;
    }

    // What counts toward the two: the menu's other dishes, or the week's own.
    final cases = <String, ({List<Recipe> others, MenuWeekScope? scope})>{
      'two new on the menu': (others: kept, scope: null),
      'two new in the week': (
        others: const [],
        scope: MenuWeekScope(
          dinnerDays: const {1, 2, 3, 4, 5, 6, 7},
          fromWeekday: 1,
          excludeRecipeIds: _ids(planned),
        ),
      ),
    };

    for (final MapEntry(key: name, value: given) in cases.entries) {
      test('$name: a swap takes a cooked dish', () async {
        final current = _dish('byts', cooked: true);
        for (var seed = 0; seed < _seeds; seed++) {
          final swap = await generator(seed).swapSingleRecipe(
            current,
            'middag',
            {
              'middag': [current, ...given.others],
            },
            scope: given.scope,
          );
          expect(swap.recipe?.id, startsWith('lagad'));
        }
      });

      test(
        '$name: a new suggestion for a section takes cooked dishes',
        () async {
          for (var seed = 0; seed < _seeds; seed++) {
            final section = await generator(seed).regenerateMenuSection(
              'middag',
              {
                'middag': [_dish('byts', cooked: true)],
                'lunch': given.others,
              },
              scope: given.scope,
            );
            expect(section, isNotEmpty);
            expect(
              section!.map((r) => r.id),
              everyElement(startsWith('lagad')),
            );
          }
        },
      );
    }

    // Every lunch in the pool is new, so drawing the wish's lunches as well
    // would use up both places before the middagar.
    for (final live in [false, true]) {
      test('a new suggestion for middag${live ? ' in a live menu' : ''} is '
          "not held back by the wish's lunches", () async {
        final lunches = [
          for (var i = 0; i < 4; i++)
            RecipeFactory.build(
              id: 'lunch$i',
              title: 'Lunch $i',
              mealType: 'Lunch',
            ),
        ];
        var most = 0;
        for (var seed = 0; seed < _seeds; seed++) {
          final section = await generator(seed, extra: lunches)
              .regenerateMenuSection(
                'middag',
                {
                  'lunch': [_dish('kvar', cooked: true)],
                  'middag': [_dish('byts', cooked: true)],
                },
                originalPrompt: '2 luncher, 3 middagar',
                applyRecurringRules: !live,
              );
          expect(section, hasLength(3));
          final fresh = section!.where((r) => r.id.startsWith('ny')).length;
          expect(fresh, lessThanOrEqualTo(2));
          most = max(most, fresh);
        }
        expect(most, 2);
      });
    }

    test(
      'control: with nothing new planned a swap can take a new dish',
      () async {
        final current = _dish('byts', cooked: true);
        final taken = <String?>{
          for (var seed = 0; seed < 60; seed++)
            (await generator(seed).swapSingleRecipe(
              current,
              'middag',
              {
                'middag': [current],
              },
            )).recipe?.id,
        };
        expect(taken.any((id) => id!.startsWith('ny')), isTrue);
      },
    );
  });
}
