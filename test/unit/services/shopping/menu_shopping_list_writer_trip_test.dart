/// Hushållet del 5b, "Min resa": the cart on the person's own week reads
/// that own week and writes its rows to the person's own week list, also in
/// a household whose shared list would otherwise take the week.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_links.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import 'personal_merge_stub.dart';
import '../../../test_support/own_recipes_only.dart';

class _MockPlans extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();
}

class _MockRecipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

const _userId = 'erik';
const _weekKey = '2026-W24';
const _householdId = UnifiedShoppingList.householdListId;
final _date = DateTime(2026, 6, 10);
final _monday = DateTime(2026, 6, 8);

final _pasta = Recipe(
  core: RecipeCore(
    id: 'pasta',
    title: 'Pasta',
    description: '',
    ingredients: const ['500 g pasta'],
    structuredIngredients: const [
      RecipeIngredient(
        amount: 500,
        unit: 'g',
        name: 'pasta',
        raw: '500 g pasta',
      ),
    ],
    instructions: const ['x'],
    mealType: 'Middag',
  ),
  type: RecipeType.personal,
);

WeeklyMenuPlan _ownWeek() =>
    WeeklyMenuPlan.empty(userId: _userId, date: _monday).copyWith(
      entries: const [
        WeeklyMenuPlanEntry(
          id: 'e-tue',
          day: DayOfWeek.tue,
          slot: MealSlot.middag,
          recipeId: 'pasta',
          recipeTitle: 'Pasta',
        ),
      ],
    );

UnifiedShoppingList _household() => UnifiedShoppingList(
  id: _householdId,
  name: 'Hushållet',
  ownerId: 'hh1',
  ownerDisplayName: '',
  type: ListType.household,
  items: [
    UnifiedShoppingItem(
      id: 'shared-row',
      name: 'mjölk',
      amount: 1,
      origins: ShoppingItemOrigins.of(const []).withWeek(_weekKey),
    ),
  ],
);

void main() {
  late MockUnifiedShoppingService shopping;
  late _MockPlans plans;
  late MenuShoppingListGenerator generator;
  late List<UnifiedShoppingList> writes;

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
    registerFallbackValue(
      UnifiedShoppingList(name: 'x', ownerId: 'x', ownerDisplayName: 'x'),
    );
    registerPersonalMergeFallbacks();
  });

  setUp(() async {
    await BaseUnitTest.setupUnit();
    await TestServiceLocator.initialize();
    final authRepo = MockFactory.createAuthRepository(
      isAuthenticated: true,
      userId: _userId,
    );
    TestServiceLocator.registerMock<AuthRepository>(authRepo);
    shopping = MockUnifiedShoppingService();
    TestServiceLocator.registerMock<UnifiedShoppingService>(shopping);
    writes = [];
    stubPersonalMerge(shopping, writes);
    when(() => shopping.setActiveList(any())).thenAnswer((_) async => true);
    when(
      () => shopping.createPersonalList(any(), items: any(named: 'items')),
    ).thenAnswer((_) async => 'created');
    plans = _MockPlans();
    when(() => plans.readOwnWeek(any())).thenAnswer(
      (_) async => WeeklyMenuPlanRead(plan: _ownWeek(), readFailed: false),
    );
    when(() => plans.readWeek(any())).thenThrow(
      StateError('the household week must not be read on Min resa'),
    );
    final recipes = _MockRecipes();
    when(() => recipes.getRecipeById('pasta')).thenReturn(_pasta);
    generator = MenuShoppingListGenerator(
      links: MenuShoppingLinks(
        menuPlans: () => plans,
        recipes: () => recipes,
        auth: () => authRepo,
        pantry: () => throw StateError('not used'),
        shopping: () => shopping,
        analytics: () => null,
      ),
    );
    // The household list holds this week's rows already, and the own week
    // list exists only once the merge creates it.
    shopping.setShoppingState(
      lists: [
        _household(),
        UnifiedShoppingList(
          id: 'created',
          name: 'Vecka 24',
          ownerId: _userId,
          ownerDisplayName: 'E',
        ),
      ],
      personalLists: [
        UnifiedShoppingList(
          id: 'created',
          name: 'Vecka 24',
          ownerId: _userId,
          ownerDisplayName: 'E',
        ),
      ],
    );
  });

  tearDown(() async {
    BaseUnitTest.resetMocks();
    await TestServiceLocator.reset();
  });

  test('the source is read from the own week and says so', () async {
    final source = await generator.sourceForWeek(_date, ownWeek: true);

    verify(() => plans.readOwnWeek(_date)).called(1);
    verifyNever(() => plans.readWeek(any()));
    expect(source!.ownWeek, isTrue);
    expect(source.placements.single.recipe.id, 'pasta');
  });

  test('the sheet offers the own week list, not the household list', () {
    // Premise: for the household week the household list is the week's.
    expect(generator.weekHasList(_date), isTrue);
    expect(generator.listTargets(_date).weekList!.id, _householdId);

    expect(generator.weekHasList(_date, ownWeek: true), isFalse);
    final targets = generator.listTargets(_date, ownWeek: true);
    expect(targets.weekList, isNull);
    expect(targets.newWeekListName, isNot('Hushållet'));
  });

  test('apply writes the own week into the own week list and leaves the '
      'household list alone', () async {
    final source = await generator.sourceForWeek(_date, ownWeek: true);
    final merge = MenuShoppingListGenerator.preview(
      source!,
      const MenuShoppingPantry.read([]),
      const MenuShoppingMergeOptions(),
    );

    final receipt = await generator.apply(merge);

    verifyNever(() => shopping.applyPersonalMerge(_householdId, any()));
    verify(
      () => shopping.createPersonalList(any(), items: any(named: 'items')),
    ).called(1);
    verify(() => shopping.applyPersonalMerge('created', any())).called(1);
    expect(receipt!.listId, 'created');
    expect(writes.single.id, 'created');
    expect(writes.single.generatedForWeek, _weekKey);
    expect(receipt.addedItemIds, isNotEmpty);
  });
}
