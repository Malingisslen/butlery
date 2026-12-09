/// BUT-2483: the shopping list writes one alternative for a recipe line that
/// offers a choice ("smör eller margarin"): the one the dish chose on the
/// week, else the first. Amount and unit follow the line, and dishes that
/// land on the same alternative merge as any other rows do.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/shopping/lunchbox_shopping_portions.dart';
import 'package:butlery/services/shopping/menu_shopping_aggregator.dart';
import 'package:butlery/services/shopping/menu_shopping_links.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/shopping/menu_week_placements.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import '../menu/entry_choice_fixtures.dart';

class _MockMenuPlans extends Mock implements WeeklyMenuPlanService {}

class _MockPantry extends Mock implements PantryService {}

EntryVariant _chose(String chosen, {String line = smorEllerMargarin}) =>
    EntryVariant(
      ingredientIndex: 0,
      lineHash: LineChoices.hashOf(line),
      chosen: chosen,
      reasonKey: 'mjölk',
      auto: true,
    );

ScaledRecipe _p(Recipe recipe) => (recipe: recipe, factor: 1.0);

List<AggregatedShoppingItem> _aggregate(
  List<ScaledRecipe> placements, {
  List<List<EntryVariant>>? choices,
}) => MenuShoppingAggregator.aggregateForMerge(
  placements,
  choices: choices,
).items;

AggregatedShoppingItem _row(List<AggregatedShoppingItem> items, String name) =>
    items.singleWhere((i) => i.name == name);

void main() {
  final kaka = butterOrMargarine();

  group('aggregateForMerge', () {
    test('the chosen alternative at the line\'s amount and unit', () {
      final items = _aggregate(
        [_p(kaka)],
        choices: [
          [_chose('margarin')],
        ],
      );
      final row = _row(items, 'margarin');
      expect((row.amount, row.unit), (50.0, 'g'));
      expect(items.map((i) => i.name), isNot(contains('smör eller margarin')));
      expect(items.map((i) => i.name), isNot(contains('smör')));
    });

    test('the line\'s registry id does not follow it onto the alternative', () {
      // The id names the line as the parser read it, here butter.
      final structured = kaka.copyWith(
        structuredIngredients: const [
          RecipeIngredient(
            amount: 50,
            unit: 'g',
            name: 'smör eller margarin',
            raw: smorEllerMargarin,
            ingredientId: 'smor-id',
          ),
          RecipeIngredient(
            amount: 2,
            unit: 'dl',
            name: 'vetemjöl',
            raw: '2 dl vetemjöl',
          ),
        ],
      );
      final items = _aggregate(
        [_p(structured)],
        choices: [
          [_chose('margarin')],
        ],
      );
      final row = _row(items, 'margarin');
      expect((row.amount, row.unit), (50.0, 'g'));
      expect(row.ingredientId, isNull);
    });

    test('without a choice the first alternative is written', () {
      final items = _aggregate([_p(kaka)]);
      expect(_row(items, 'smör').amount, 50.0);
      expect(items.map((i) => i.name), isNot(contains('margarin')));
    });

    test('a choice that no longer holds falls back to the first', () {
      final items = _aggregate(
        [_p(kaka)],
        choices: [
          [_chose('olivolja')],
        ],
      );
      expect(_row(items, 'smör').amount, 50.0);
    });

    test('choices of another length than the placements are ignored', () {
      final items = _aggregate(
        [_p(kaka)],
        choices: [
          [_chose('margarin')],
          const [],
        ],
      );
      expect(_row(items, 'smör').amount, 50.0);
    });

    test('a line the recipe does not offer as a choice is written as it '
        'stands', () {
      final untagged = RecipeFactory.build(
        id: 'otaggad',
        ingredients: const [smorEllerMargarin],
      );
      final items = _aggregate([_p(untagged)]);
      expect(items.map((i) => i.name), contains('smör eller margarin'));
    });

    test('two dishes choosing the same alternative merge into one row', () {
      final soppa = butterOrMargarine(id: 'soppa');
      final items = _aggregate(
        [_p(kaka), _p(soppa)],
        choices: [
          [_chose('margarin')],
          [_chose('margarin')],
        ],
      );
      final row = _row(items, 'margarin');
      expect((row.amount, row.unit, row.recipeCount), (100.0, 'g', 2));
    });

    test('a chosen alternative joins a plain row of it across units', () {
      final paj = butterOrMargarine(
        id: 'paj',
        ingredients: const ['1 dl smör eller margarin', '2 dl vetemjöl'],
      );
      final plain = Recipe(
        core: RecipeCore(
          id: 'gratang',
          title: 'gratang',
          description: '',
          ingredients: const ['100 ml margarin'],
          structuredIngredients: const [
            RecipeIngredient(
              amount: 100,
              unit: 'ml',
              name: 'margarin',
              raw: '100 ml margarin',
              ingredientId: 'margarin-id',
            ),
          ],
          instructions: const ['x'],
          mealType: 'middag',
        ),
        type: RecipeType.personal,
      );
      final items = MenuShoppingAggregator.aggregateForMerge(
        [_p(paj), _p(plain)],
        choices: [
          [_chose('margarin', line: '1 dl smör eller margarin')],
          const [],
        ],
      );
      final row = _row(items.items, 'margarin');
      expect(row.recipeCount, 2);
      expect(row.extraAmounts, isEmpty);
      expect(items.convertedCount, greaterThan(0));
      // 1 dl + 100 ml, whichever unit the row is shown in.
      final ml = row.unit == 'dl' ? row.amount! * 100 : row.amount!;
      expect(ml, closeTo(200, 0.001));
    });
  });

  group('MenuWeekPlacements', () {
    test('each dish carries its variants at its own index', () {
      final plan = WeeklyMenuPlan(
        id: 'u_w',
        userId: 'u',
        weekStartDate: DateTime(2026, 12, 7),
        entries: [
          WeeklyMenuPlanEntry(
            id: 'a',
            day: DayOfWeek.mon,
            slot: MealSlot.middag,
            recipeId: 'kaka',
            recipeTitle: 'kaka',
          ),
          WeeklyMenuPlanEntry(
            id: 'b',
            day: DayOfWeek.tue,
            slot: MealSlot.middag,
            recipeId: 'kaka',
            recipeTitle: 'kaka',
            variants: [_chose('margarin')],
          ),
        ],
        createdAt: DateTime(2026, 12, 1),
        updatedAt: DateTime(2026, 12, 1),
      );
      final week = MenuWeekPlacements.of(plan, {
        'kaka': kaka,
      }, LunchboxShoppingPortions.empty);
      expect(week.choices, [
        const <EntryVariant>[],
        [_chose('margarin')],
      ]);
      expect(week.choices, hasLength(week.placements.length));
    });

    test('a box cooked as its own dish keeps the dish\'s choice on the '
        'dish', () {
      final kaka2 = butterOrMargarine(id: 'kaka2');
      final recipes = {'kaka': kaka, 'kaka2': kaka2};
      final plan =
          WeeklyMenuPlan(
            id: 'u_w',
            userId: 'u',
            weekStartDate: DateTime(2026, 12, 7),
            entries: [
              WeeklyMenuPlanEntry(
                id: 'a',
                day: DayOfWeek.mon,
                slot: MealSlot.middag,
                recipeId: 'kaka',
                recipeTitle: 'kaka',
                variants: [_chose('margarin')],
              ),
            ],
            createdAt: DateTime(2026, 12, 1),
            updatedAt: DateTime(2026, 12, 1),
          ).withLunchbox(
            DayOfWeek.tue,
            const Lunchbox(
              source: LunchboxSource.suggestion,
              recipeId: 'kaka2',
              recipeTitle: 'kaka2',
              portions: 2,
            ),
          );
      final week = MenuWeekPlacements.of(
        plan,
        recipes,
        LunchboxShoppingPortions.of(plan, (id) => recipes[id]),
      );
      expect(week.placements.map((p) => p.recipe.id), ['kaka', 'kaka2']);
      expect(week.choices, hasLength(week.placements.length));
      expect(week.choices.last, isEmpty);

      final items = MenuShoppingAggregator.aggregateForMerge(
        week.placements,
        slots: week.slots,
        choices: week.choices,
      ).items;
      expect(
        (_row(items, 'margarin').amount, _row(items, 'margarin').unit),
        (
          50.0,
          'g',
        ),
      );
      expect(
        (_row(items, 'smör').amount, _row(items, 'smör').unit),
        (
          25.0,
          'g',
        ),
      );
    });
  });

  group('sourceForWeek', () {
    late _MockMenuPlans menuPlans;
    late MockUnifiedRecipeService recipes;
    late MenuShoppingListGenerator generator;
    final date = DateTime(2026, 12, 9);

    setUpAll(() {
      production.ServiceLocator.initialize(DIContainer());
      registerFallbackValue(DateTime(2026));
    });

    setUp(() async {
      await BaseUnitTest.setupUnit();
      await TestServiceLocator.initialize();
      final auth = MockFactory.createAuthRepository(
        isAuthenticated: true,
        userId: 'u',
      );
      TestServiceLocator.registerMock<AuthRepository>(auth);
      menuPlans = _MockMenuPlans();
      recipes = MockUnifiedRecipeService();
      generator = MenuShoppingListGenerator(
        links: MenuShoppingLinks(
          menuPlans: () => menuPlans,
          recipes: () => recipes,
          auth: () => auth,
          pantry: _MockPantry.new,
          shopping: MockUnifiedShoppingService.new,
          analytics: () => null,
        ),
      );
    });

    tearDown(() async {
      BaseUnitTest.resetMocks();
      await TestServiceLocator.reset();
    });

    test('the week\'s choice reaches the list', () async {
      final plan = WeeklyMenuPlan.empty(userId: 'u', date: date).copyWith(
        entries: [
          WeeklyMenuPlanEntry(
            id: 'a',
            day: DayOfWeek.wed,
            slot: MealSlot.middag,
            recipeId: 'kaka',
            recipeTitle: 'kaka',
            variants: [_chose('margarin')],
          ),
        ],
      );
      when(() => menuPlans.readWeek(any())).thenAnswer(
        (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
      );
      recipes.setRecipeState(recipes: [kaka], isInitialized: true);

      final source = await generator.sourceForWeek(date);
      expect(source, isNotNull, reason: 'unauthenticated or read failed');
      final merge = MenuShoppingListGenerator.preview(
        source!,
        const MenuShoppingPantry.read([]),
        const MenuShoppingMergeOptions(subtractPantry: false),
      );
      expect(merge.lines.map((l) => l.name), contains('margarin'));
      expect(merge.lines.map((l) => l.name), isNot(contains('smör')));
    });
  });
}
