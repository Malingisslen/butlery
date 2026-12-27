/// BUT-2488: the suggested week may take a dish that only fits after swaps.
/// Runs the real MenuService, registry, tagger and substitution table, so
/// what is drawn and what is refused is decided as in the app.
library;

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/menu_week_scope.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/week_admission.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/cooking/dish_adaptations.dart';
import 'package:butlery/services/menu/dish_portions.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/viewmodels/menu/menu_generator.dart';
import 'package:clock/clock.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/helpers/own_preferences_stub.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import 'dish_swap_fixtures.dart';

// A Monday, so the whole week is open.
final _monday = DateTime(2026, 11, 30, 12);
const _week = MenuWeekScope(dinnerDays: {1, 2, 3, 4, 5, 6, 7}, fromWeekday: 1);

const _milk = UserAllergenPreferences(
  trackedAllergens: {'mjölk'},
  trackedDietary: {},
);

WeekAdmission _household(Set<String> shared, {int room = 8}) => WeekAdmission(
  householdId: 'hh1',
  shared: UserAllergenPreferences(
    trackedAllergens: shared,
    trackedDietary: const {},
  ),
  swapRoom: room,
);

const _own = WeekAdmission(swapRoom: 12);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    await TestServiceLocator.initialize();
    prod.ServiceLocator.initialize(DIContainer());
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  late SwapRig rig;
  late Recipe cream;
  late Recipe rice;
  late Recipe soup;

  setUp(() async {
    rig = await SwapRig.create();
    TestServiceLocator.registerSingleton<DishAdaptations>(rig.adaptations);
    cream = await rig.dish('cream', ['2 dl grädde', '400 g ris']);
    rice = await rig.dish('rice', ['2 dl ris', '1 gul lök']);
    soup = await rig.dish('soup', ['400 g potatis', '1 gul lök']);
  });

  tearDown(() => rig.dispose());

  MenuGenerator generator(
    List<Recipe> recipes, {
    UserAllergenPreferences prefs = _milk,
    List<Recipe>? library,
    List<RecurringDayRule> rules = const [],
  }) {
    final users = MockUserService();
    stubOwnPreferences(users, prefs, useHouseholdAllergens: false);
    final service = MockUnifiedRecipeService()
      ..setRecipeState(isInitialized: true, recipes: recipes);
    if (library != null) service.setLibraryRecipes(library);
    return MenuGenerator(
      menuService: MenuService(
        lexiconProvider: const CodeLexiconProvider(),
        random: Random(7),
        recurringRules: () => rules,
      ),
      recipeService: service,
      userService: users,
      filterByAllergens: true,
      filterByDietary: true,
    );
  }

  Future<List<Recipe>> generate(
    MenuGenerator g, {
    String prompt = '3 middagar',
    WeekAdmission? admission = _own,
  }) async {
    final menu = await withClock(
      Clock.fixed(_monday),
      () => g.generateMenuFromPrompt(
        prompt,
        scope: _week,
        admission: admission,
      ),
    );
    return [for (final dishes in menu.values) ...dishes];
  }

  Set<String> ids(Iterable<Recipe> dishes) => {for (final r in dishes) r.id};

  test('a dish the household filter removed is drawn with its swap, and the '
      'menu and pool hold the recipe as written', () async {
    final g = generator([cream, rice]);

    final dishes = await generate(g);

    expect(ids(dishes), {'cream', 'rice'});
    final drawn = dishes.firstWhere((r) => r.id == 'cream');
    expect(drawn.core.ingredients, ['2 dl grädde', '400 g ris']);
    expect(drawn.tagResult, same(cream.tagResult));
    expect(ids(g.lastPool), {'rice'});
    expect(g.lastDishSwaps.keys, ['cream']);
    expect(g.lastDishSwaps['cream']!.variants.single.chosen, contains('havre'));
    expect(g.lastDishSwaps['cream']!.householdId, isNull);
  });

  test('with no row room or no admission nothing is swapped and the pool is '
      'the strict one', () async {
    for (final admission in [const WeekAdmission(), null]) {
      final g = generator([cream, rice]);

      expect(ids(await generate(g, admission: admission)), {'rice'});
      expect(ids(g.lastPool), {'rice'});
      expect(g.lastDishSwaps, isEmpty);
    }
  });

  group('on a household week', () {
    test(
      'a shared allergy may cause a swap, saved for that household',
      () async {
        final g = generator([cream, rice]);

        final dishes = await generate(g, admission: _household({'mjölk'}));

        expect(ids(dishes), {'cream', 'rice'});
        expect(g.lastDishSwaps['cream']!.householdId, 'hh1');
      },
    );

    test('an allergy that is not shared never does (H-82)', () async {
      for (final shared in [
        <String>{},
        {'gluten'},
      ]) {
        final g = generator([cream, rice]);

        expect(ids(await generate(g, admission: _household(shared))), {'rice'});
        expect(g.lastDishSwaps, isEmpty);
      }
    });

    test(
      'a dish holding one shared and one unshared allergy gets none',
      () async {
        final both = await rig.dish('both', ['2 dl grädde', '400 g pasta']);
        const prefs = UserAllergenPreferences(
          trackedAllergens: {'mjölk', 'gluten'},
          trackedDietary: {},
        );
        final g = generator([both, rice], prefs: prefs);

        expect(
          ids(await generate(g, admission: _household({'mjölk'}))),
          {'rice'},
        );

        final control = generator([both, rice], prefs: prefs);
        expect(
          ids(
            await generate(control, admission: _household({'mjölk', 'gluten'})),
          ),
          {'both', 'rice'},
          reason: 'control: with both shared the dish is swapped',
        );
      },
    );

    test(
      'nor does an unshared allergy a choice in the recipe answers',
      () async {
        const prefs = UserAllergenPreferences(
          trackedAllergens: {'mjölk', 'ägg'},
          trackedDietary: {},
        );
        final both = await rig.dish('both', [
          '2 dl grädde',
          '2 ägg eller 1 banan',
        ]);
        final g = generator([both, rice], prefs: prefs);
        expect(ids(await generate(g, admission: _household({'mjölk'}))), {
          'rice',
        });
        expect(g.lastDishSwaps, isEmpty);

        final plain = await rig.dish('plain', [
          '2 dl grädde',
          '400 g risnudlar',
        ]);
        final control = generator([plain, rice], prefs: prefs);
        expect(ids(await generate(control, admission: _household({'mjölk'}))), {
          'plain',
          'rice',
        });
      },
    );

    test('an unshared allergy never steers which food it is', () async {
      const prefs = UserAllergenPreferences(
        trackedAllergens: {'mjölk', 'gluten'},
        trackedDietary: {},
      );
      final g = generator([cream, rice], prefs: prefs);
      expect(
        ids(await generate(g, admission: _household({'mjölk'}))),
        {'rice'},
        reason: 'oat cream comes first for milk, and it holds gluten',
      );
      expect(g.lastDishSwaps, isEmpty);

      final control = generator([cream, rice], prefs: prefs);
      await generate(control, admission: _household({'mjölk', 'gluten'}));
      expect(
        control.lastDishSwaps['cream']!.variants.single.chosen,
        isNot(contains('havre')),
      );
    });

    test('the week\'s wish never causes a swap there, as it does on a '
        'person\'s own week', () async {
      final noodles = await rig.dish('noodles', ['200 g äggnudlar', '1 lök']);
      const prompt = '3 middagar, utan ägg';

      final own = generator([noodles, rice]);
      expect(ids(await generate(own, prompt: prompt)), {'noodles', 'rice'});
      expect(own.lastDishSwaps.keys, ['noodles'], reason: 'control');

      final shared = generator([noodles, rice]);
      final dishes = await generate(
        shared,
        prompt: prompt,
        admission: _household({'mjölk'}),
      );
      expect(ids(dishes), {'rice'});
      expect(shared.lastDishSwaps, isEmpty);
    });
  });

  group('with a swap for one person', () {
    PortionHousehold home({
      Set<String> elsa = const {'mjölk'},
      Set<String> erik = const {},
      bool on = true,
    }) => PortionHousehold(
      on: on,
      eaters: [
        PortionEater(memberId: 'elsa', allergens: elsa, diets: const {}),
      ],
      people: {
        for (final (id, keys) in [
          ('malin', const <String>{}),
          ('erik', erik),
          ('elsa', elsa),
        ])
          id: UserAllergenPreferences(
            trackedAllergens: keys,
            trackedDietary: const {},
          ),
      },
    );
    WeekAdmission admits(
      PortionHousehold? portions, {
      Set<String> shared = const {'mjölk'},
      int room = 8,
    }) => WeekAdmission(
      householdId: 'hh1',
      shared: UserAllergenPreferences(
        trackedAllergens: shared,
        trackedDietary: const {},
      ),
      swapRoom: room,
      portions: portions,
    );

    late Recipe topped;

    setUp(() async {
      topped = (await rig.dish('topped', ['4 dl ris', '1 dl gräddfil']))
          .copyWith(
            title: 'Ris med gräddfil',
            portions: 4,
            instructions: ['Koka riset.', 'Servera med gräddfil.'],
          );
    });

    Future<SuggestedSwap?> swapOf(Recipe dish, WeekAdmission admission) async {
      final g = generator([dish, rice]);
      final dishes = await generate(g, admission: admission);
      final swap = g.lastDishSwaps[dish.id];
      expect(ids(dishes).contains(dish.id), swap != null);
      return swap;
    }

    test('a dish served apart is swapped on that portion alone', () async {
      final swap = await swapOf(topped, admits(home()));
      expect(swap!.onPortion, isTrue);
      expect(swap.householdId, 'hh1');
      expect(swap.variants.single.isPortionSwap, isTrue);
      expect(swap.variants.single.reasonKey, 'mjölk');
      expect(swap.variants.single.personId, isNull);
    });

    test(
      'nobody is swapped for alone without the household\'s choice',
      () async {
        for (final portions in [null, home(on: false)]) {
          final swap = await swapOf(topped, admits(portions));
          expect(swap!.onPortion, isFalse);
          expect(
            swap.variants.map((v) => v.kind),
            everyElement(EntryVariantKind.swap),
          );
        }
      },
    );

    test('a dish that cannot be served apart is swapped whole', () async {
      final swap = await swapOf(cream.copyWith(portions: 4), admits(home()));
      expect(swap!.onPortion, isFalse);
    });

    test('a need another person has makes it the whole dish', () async {
      final swap = await swapOf(topped, admits(home(erik: {'mjölk'})));
      expect(swap!.onPortion, isFalse);
    });

    test('a need that is not shared causes none (H-82)', () async {
      expect(await swapOf(topped, admits(home(), shared: const {})), isNull);
    });

    test('nor does a week without room', () async {
      expect(await swapOf(topped, admits(home(), room: 0)), isNull);
    });
  });

  test(
    'a week wish for vegetarian may take a swapped dish on the own week',
    () async {
      final chicken = await rig.dish('chicken', [
        '500 g kycklingfilé',
        '1 lök',
      ]);
      const none = UserAllergenPreferences(
        trackedAllergens: {},
        trackedDietary: {},
      );

      final plain = generator([chicken, rice], prefs: none);
      await generate(plain);
      expect(plain.lastDishSwaps, isEmpty, reason: 'control: no wish, no swap');

      final g = generator([chicken, rice], prefs: none);
      final dishes = await generate(g, prompt: '3 middagar, vegetariskt');

      expect(ids(dishes), {'chicken', 'rice'});
      expect(g.lastDishSwaps['chicken']!.freeOf, contains('vegetarisk'));
    },
  );

  // BUT-2768: the fixed day now asks for the week's diet, which its swapped
  // dish keeps only as cooked.
  test('dishes asked for next week never take a fixed day\'s swapped '
      'dish', () async {
    final chicken = await rig.dish('chicken', ['500 g kycklingfilé', '1 lök']);
    chicken.core.timeMinutes = 15;
    for (final slow in [rice, soup]) {
      slow.core.timeMinutes = 90;
    }
    // Only the person's own recipes take a mark.
    Recipe marked(Recipe r) => r.copyWith(createdBy: 'u1', nextWeekAt: _monday);
    final g = generator(
      [chicken, marked(rice), marked(soup)],
      prefs: const UserAllergenPreferences(
        trackedAllergens: {},
        trackedDietary: {},
      ),
      rules: const [
        RecurringDayRule(
          day: DayOfWeek.fri,
          meal: MealSlot.middag,
          text: 'Under 30 min',
        ),
      ],
    )..includeHouseholdShared = true;

    final dishes = await generate(g, prompt: '1 middag, vegetariskt');

    expect(g.lastDishWishes.placedMarks, isNotEmpty, reason: 'premise');
    expect(ids(dishes), contains('chicken'));
    expect(g.lastDishSwaps.keys, ['chicken']);
    expect(
      dishes.firstWhere((r) => r.id == 'chicken').core.ingredients,
      chicken.core.ingredients,
      reason: 'the menu holds the recipe as written',
    );
  });

  test('dishes needing more rows than the week has room for are drawn again '
      'within the room', () async {
    final a = await rig.dish('a', ['2 dl grädde', '25 g smör']);
    final b = await rig.dish('b', ['2 dl mjölk', '2 dl grädde']);
    int rows(MenuGenerator g) =>
        g.lastDishSwaps.values.fold(0, (s, w) => s + w.variants.length);

    final roomy = generator([a, b, rice]);
    await generate(roomy, admission: const WeekAdmission(swapRoom: 4));
    expect(roomy.lastDishSwaps.keys.toSet(), {'a', 'b'}, reason: 'control');

    final tight = generator([a, b, rice]);
    final dishes = await generate(
      tight,
      admission: const WeekAdmission(swapRoom: 3),
    );
    expect(tight.lastDishSwaps, hasLength(1));
    expect(rows(tight), lessThanOrEqualTo(3));
    expect(ids(dishes), {'rice', ...tight.lastDishSwaps.keys});
  });

  test('another household member\'s recipe is never swapped', () async {
    final control = generator([cream, rice, soup]);
    expect(ids(await generate(control)), contains('cream'), reason: 'control');

    final g = generator([cream, rice, soup], library: [rice, soup]);

    expect(ids(await generate(g)), {'rice', 'soup'});
    expect(g.lastDishSwaps, isEmpty);
  });
}
