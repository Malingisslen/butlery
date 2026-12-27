/// SAFETY (BUT-2546): a week template and "Vad vill du ändra?" hold a party's
/// dishes to what its guests need, courses included. The household tracks
/// nothing and lets unknown dishes through.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/week_edit_request.dart';
import 'package:butlery/models/menu/week_template_entry.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/week_wish.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/week_edit_preview.dart';
import 'package:butlery/viewmodels/menu/week_template_viewmodel.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/own_recipes_only.dart';
import '../../../test_support/party_fixtures.dart';
import '../../../test_support/week_wish_fixtures.dart';

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

class _MockRecipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _MockShopping extends Mock implements MenuShoppingListGenerator {}

class _FakeWeeklyMenuPlan extends Fake implements WeeklyMenuPlan {}

const _lenient = UserAllergenPreferences(
  trackedAllergens: {},
  trackedDietary: {},
  includeUnknownInMenu: true,
);

final _meatDish = wishRecipe('meat', vegetarian: TriState.contains);

const _sat = DayOfWeek.sat;
const _middag = MealSlot.middag;

final _scope = MealAllergenScope(household: _lenient);
final _recipes = <String, Recipe>{
  for (final r in [nutDish, unknownDish, safeDish, wishRecipe('soup')]) r.id: r,
  'cake': wishRecipe('cake'),
  'roast': wishRecipe('roast'),
  'meat': _meatDish,
};

void main() {
  late _MockRepo repo;
  late _MockRecipes recipes;
  late WeeklyMenuPlanService service;
  WeeklyMenuPlan? stored;

  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
    registerFallbackValue(_FakeWeeklyMenuPlan());
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  setUp(() {
    stored = null;
    repo = _MockRepo();
    final userService = _MockUserService();
    when(() => userService.currentUserProfile).thenReturn(
      UserProfile(
        uid: 'u',
        displayName: 'Test',
        email: 't@example.com',
        joinedAt: DateTime(2026),
        lastActiveAt: DateTime(2026),
      ),
    );
    when(() => repo.save(any())).thenAnswer((inv) async {
      stored = inv.positionalArguments.first as WeeklyMenuPlan;
    });
    when(
      () => repo.fetchForWeek(
        userId: any(named: 'userId'),
        weekStart: any(named: 'weekStart'),
      ),
    ).thenAnswer((_) async => stored);
    (TestServiceLocator.get<AuthRepository>() as FakeAuthRepository)
        .setAuthState(userId: 'u');
    service = WeeklyMenuPlanService(repository: repo, userService: userService);
    recipes = _MockRecipes();
    when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
    when(() => recipes.getRecipeById(any())).thenAnswer(
      (inv) => _recipes[inv.positionalArguments.single],
    );
    when(
      () => recipes.fetchFriendRecipe(
        ownerId: any(named: 'ownerId'),
        recipeId: any(named: 'recipeId'),
      ),
    ).thenAnswer((_) async => null);
  });

  tearDown(() => service.onDispose());

  WeeklyMenuPlanViewModel calendar({bool? scopeOn}) {
    final vm = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: _MockShopping(),
      readDislikes: () async => const {},
      allergenScope: scopeOn == null ? null : (_) async => _scope,
      allergenScopeOn: scopeOn == null ? null : () => scopeOn,
    );
    addTearDown(vm.dispose);
    return vm;
  }

  test('a dish\'s own swaps know what the guests avoid, courses too', () async {
    stored = saturdayParty(needs: {'nötter', 'vegansk'});
    final vm = calendar(scopeOn: true);
    await vm.loadWeek(partyMonday);

    for (final entry in vm.plan!.entries) {
      final avoided = await vm.avoidedAt(entry);
      expect(avoided.trackedAllergens, {'nötter'}, reason: entry.id);
      expect(avoided.trackedDietary, {'vegansk'}, reason: entry.id);
    }
  });

  group('a week template', () {
    Future<TemplatePreviewRow> preview(String recipeId) async {
      stored = partyWeek(
        parties: {
          _sat: {'nötter', 'vegetarisk'},
        },
      );
      final vm = WeekTemplateViewModel(
        calendar: calendar(),
        weekService: service,
        recipes: recipes,
        currentUserId: () => 'u',
        allergenScope: (_) async => _scope,
        readDislikes: () async => const {},
      );
      addTearDown(vm.dispose);
      await vm.preview([
        WeekTemplateEntry(
          day: _sat,
          slot: _middag,
          recipeId: recipeId,
          recipeTitle: recipeId,
        ),
      ], partyMonday);
      return vm.rows.single;
    }

    test('warns for a dish a guest cannot eat', () async {
      final row = await preview('nut');

      expect(row.finding!.containsAllergens, ['nötter']);
    });

    test('names the diet a dish breaks for a guest', () async {
      final row = await preview('meat');

      expect(row.finding!.brokenDiets, ['vegetarisk']);
    });

    test('says a dish with an unread allergen is unchecked', () async {
      expect((await preview('unknown')).isUnchecked, isTrue);
    });

    test('says a dish with an unread diet is unchecked', () async {
      _recipes['unread-diet'] = wishRecipe('unread-diet', vegetarian: null);
      addTearDown(() => _recipes.remove('unread-diet'));

      expect((await preview('unread-diet')).isUnchecked, isTrue);
    });

    test('warns for a dinner that becomes the box at a later party', () async {
      stored = partyWeek(parties: {_sat: nutFree}).copyWith(
        lunchboxes: {
          BoxSlots.lunch(_sat): const Lunchbox(
            source: LunchboxSource.leftovers,
            fromDay: DayOfWeek.fri,
          ),
        },
      );
      final vm = WeekTemplateViewModel(
        calendar: calendar(),
        weekService: service,
        recipes: recipes,
        currentUserId: () => 'u',
        allergenScope: (_) async => _scope,
        readDislikes: () async => const {},
      );
      addTearDown(vm.dispose);

      await vm.preview([
        for (final (day, id) in [
          (DayOfWeek.thu, 'nut'),
          (DayOfWeek.fri, 'nut'),
        ])
          WeekTemplateEntry(
            day: day,
            slot: _middag,
            recipeId: id,
            recipeTitle: id,
          ),
      ], partyMonday);

      // Thursday's dinner feeds no box, so the same dish says nothing there.
      expect(
        [for (final row in vm.rows) row.finding?.containsAllergens ?? const []],
        [
          <String>[],
          ['nötter'],
        ],
      );
    });
  });

  group('"Vad vill du ändra?"', () {
    final party = saturdayParty(needs: nutFree);
    final library = [nutDish, unknownDish, safeDish];

    WeekEditPreview build(WeekEditRequest request) => WeekEditPreviewer.build(
      request: request,
      plan: party,
      recipes: library,
      recipeFor: (id) => _recipes[id],
      scope: _scope,
      now: DateTime(2099, 1, 5),
      wish: WeekWish.none,
    );

    SwapRequest swapOf(String? id) => SwapRequest(
      day: _sat,
      slot: id == null ? _middag : MealSlot.ovrigt,
      entryId: id,
    );

    for (final (id, part) in [(null, 'main dish'), ('e-starter', 'starter')]) {
      test('suggests only dishes known to be free for the $part', () {
        final preview = build(swapOf(id)) as SwapPreview;

        expect(preview.candidates.map((c) => c.recipe.id), ['safe']);
      });
    }

    for (final (id, part) in [(null, 'main dish'), ('e-starter', 'starter')]) {
      test('warns for a named nut dish as the $part', () {
        final preview =
            build(
                  SwapRequest(
                    day: _sat,
                    slot: id == null ? _middag : MealSlot.ovrigt,
                    entryId: id,
                    dishText: 'nut',
                    unreadWords: const ['nut'],
                  ),
                )
                as SwapPreview;

        final named = preview.candidates.firstWhere(
          (c) => c.recipe.id == 'nut',
        );
        expect(named.warns, isTrue);
      });
    }

    test('warns for a named dish that breaks a guest\'s diet', () {
      final preview =
          WeekEditPreviewer.build(
                request: const SwapRequest(
                  day: _sat,
                  slot: _middag,
                  dishText: 'meat',
                  unreadWords: ['meat'],
                ),
                plan: saturdayParty(needs: {'vegetarisk'}),
                recipes: [_meatDish, safeDish],
                recipeFor: (id) => _recipes[id],
                scope: _scope,
                now: DateTime(2099, 1, 5),
                wish: WeekWish.none,
              )
              as SwapPreview;

      final named = preview.candidates.firstWhere((c) => c.recipe.id == 'meat');
      expect(named.warns, isTrue);
      expect(named.brokenDiets, ['vegetarisk']);
    });

    test('"middagen utan nötter" lists a party\'s starter too', () {
      final week = saturdayParty(needs: nutFree, starter: 'nut');

      final preview =
          WeekEditPreviewer.avoid(
                week,
                const AvoidRequest(
                  {'nötter'},
                  day: _sat,
                  meal: _middag,
                ),
                (id) => _recipes[id],
              )
              as AvoidPreview;

      expect(preview.containing.map((e) => e.id), ['e-starter']);
    });
  });
}
