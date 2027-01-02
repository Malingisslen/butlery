/// BUT-2660: a recipe the person is only invited to may be suggested for a week
/// of their own and nowhere else: not for a household, a group's vote or a live
/// menu, and never in a menu they save or send. On those the other people
/// cannot open it.
///
/// BUT-2607 (R-46, R-67): its owner's "free from" lets it into no week until
/// the person has said yes.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/realtime/realtime_menu_data.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/shared_menu.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/viewmodels/menu/menu_generator.dart';
import 'package:butlery/viewmodels/menu/menu_generator/own_week_library.dart';
import 'package:butlery/viewmodels/menu/menu_generator/strict_safe_pool.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/correction_reader.dart';
import '../../../infrastructure/helpers/own_preferences_stub.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../infrastructure/mocks/service_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/invited_recipes.dart';

class _NoHousehold extends Mock implements HouseholdService {
  @override
  Future<bool?> checkHousehold() async => hasHousehold;
}

const _me = 'u1';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockUnifiedRecipeService recipes;
  late MockUserService users;

  setUpAll(BaseUnitTest.setupUnitWithProductionLocator);

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  final own = RecipeFactory.build(id: 'own', title: 'own');

  Recipe nutFreeByOwner({
    TriState app = TriState.unknown,
    DateTime? correctedAt,
    List<String> ingredients = const ['1 påse granola'],
  }) => invitedRecipe(
    'r1',
    ingredients: ingredients,
    allergens: {'nötter': app},
    corrections: const {'nötter': TriState.free},
    correctedAt: correctedAt,
  );

  void library({required List<Recipe> mine, required List<Recipe> all}) =>
      recipes
        ..setRecipeState(
          isInitialized: true,
          recipes: mine,
          currentUserId: _me,
        )
        ..setLibraryRecipes(all);

  /// Whose week the person plans in: a household's id, null, or a failure.
  var scopeReads = 0;
  void plansIn(Future<String?> Function() answer) =>
      TestServiceLocator.registerSingleton<HouseholdWeekScope>(
        HouseholdWeekScope(
          enabled: () => true,
          resolve: (_) {
            scopeReads++;
            return answer();
          },
        ),
      );

  setUp(() {
    scopeReads = 0;
    recipes = MockUnifiedRecipeService();
    users = MockUserService();
    stubOwnPreferences(
      users,
      const UserAllergenPreferences(
        trackedAllergens: {'nötter'},
        trackedDietary: {},
      ),
    );
    final household = _NoHousehold();
    when(() => household.hasHousehold).thenReturn(false);
    TestServiceLocator.registerSingleton<HouseholdService>(household);
    library(mine: [own], all: [own, invitedRecipe('r1')]);
    plansIn(() async => null);
  });

  Future<List<String>> read({bool forOwnWeek = true}) async => [
    for (final r in await OwnWeekLibrary.read(recipes, forOwnWeek: forOwnWeek))
      r.id,
  ];

  group('what a suggestion may draw from', () {
    test('on the person\'s own week, the invited recipe too', () async {
      expect(await read(), ['own', 'r1']);
    });

    test('for someone else\'s eyes, only the person\'s own', () async {
      expect(await read(forOwnWeek: false), ['own']);
    });

    test('on a household\'s week, only the person\'s own', () async {
      plansIn(() async => 'hh1');
      expect(await read(), ['own']);
    });

    test('when it cannot be told whose week it is, only the person\'s '
        'own', () async {
      plansIn(() async => throw StateError('offline'));
      expect(await read(), ['own']);

      recipes.setRecipeState(isInitialized: true);
      plansIn(() async => null);
      expect(await read(), ['own'], reason: 'nobody signed in');
    });

    test('with no invited recipe it asks for no week', () async {
      library(mine: [own], all: [own]);
      expect(await read(), ['own']);
      expect(scopeReads, 0);
    });
  });

  group('the generator', () {
    MenuGenerator generator({bool Function()? forOwnWeek}) => MenuGenerator(
      menuService: MockMenuService(),
      recipeService: recipes,
      userService: users,
      filterByAllergens: true,
      filterByDietary: true,
    )..forOwnWeek = forOwnWeek;

    Future<List<String>> pool(MenuGenerator generator) async => [
      for (final r in await generator.getAvailableRecipesAsync()) r.id,
    ];

    setUp(() {
      final safe = invitedRecipe(
        'r1',
        allergens: const {'nötter': TriState.free},
      );
      library(mine: const [], all: [safe]);
    });

    test('a group\'s vote, which names no week, gets none', () async {
      expect(await pool(generator()), isEmpty);
    });

    test('a live menu gets none, an own week does', () async {
      var live = true;
      final g = generator(forOwnWeek: () => !live);
      expect(await pool(g), isEmpty);
      live = false;
      expect(await pool(g), ['r1']);
    });
  });

  group('the owner\'s nut-free lets the recipe into the week', () {
    Future<List<String>> pool() async => [
      for (final r in await StrictSafePool.read(
        menuService: MockMenuService(),
        recipeService: recipes,
        userService: users,
      ))
        r.id,
    ];

    test('only after the person has said yes', () async {
      final reader = readRecipesAs(_me);
      final recipe = nutFreeByOwner(app: TriState.contains);
      library(mine: const [], all: [recipe]);

      expect(await pool(), isEmpty);
      reader.confirm(recipe, 'nötter');
      expect(await pool(), ['r1']);
    });

    test('and no longer once the owner has changed it', () async {
      final reader = readRecipesAs(_me);
      final before = nutFreeByOwner();
      reader.confirm(before, 'nötter');
      final after = {
        'the ingredients': nutFreeByOwner(
          ingredients: const ['1 påse nötgranola'],
        ),
        'the correction': nutFreeByOwner(
          correctedAt: DateTime.utc(2026, 12, 20),
        ),
      };
      library(mine: const [], all: [before]);
      expect(await pool(), ['r1']);
      for (final MapEntry(key: what, value: recipe) in after.entries) {
        library(mine: const [], all: [recipe]);
        expect(await pool(), isEmpty, reason: what);
      }
    });
  });

  group('a menu that leaves the person', () {
    test('has no invited dish, and is itself when there is none', () {
      final invited = invitedRecipe('r1');
      expect(
        OwnWeekLibrary.withoutInvited({
          'Middag': [own, invited],
          'Lunch': [invited],
        }),
        {
          'Middag': [own],
          'Lunch': <Recipe>[],
        },
      );
      final menu = {
        'Middag': [own],
      };
      expect(OwnWeekLibrary.withoutInvited(menu), same(menu));
    });

    test('is stored without one, whoever built it', () {
      final dishes = {
        'Middag': [own, invitedRecipe('annas-lasagne')],
      };
      final shared = SharedMenu.create(
        sharedByUserId: _me,
        sharedByDisplayName: 'T',
        sharedToUserIds: const ['friend'],
        menuTitle: 'Vecka',
        menuSnapshot: dishes,
        shareMessage: '',
      ).toFirestore();
      final live = RealtimeMenuData(
        menuTitle: 'Vecka',
        createdForDate: DateTime(2026, 12, 21),
        menuSnapshot: dishes,
      ).serializeContent();
      for (final stored in [shared, live]) {
        expect('$stored', contains('own'));
        expect('$stored', isNot(contains('annas-lasagne')));
      }
    });
  });
}
