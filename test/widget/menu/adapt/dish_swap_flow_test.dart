/// The dish sheet with "Anpassa" (BUT-2488): swaps made and taken off with
/// Ångra, nothing new with the flag off or for a teen, and a copy of one's own.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/cooking/dish_adaptations.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/operations/personal_recipe_operations.dart';
import 'package:butlery/services/unified/types/recipe_types.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/meal_actions.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/own_recipes_only.dart';
import 'adapt_harness.dart';

class _MockVm extends Mock implements WeeklyMenuPlanViewModel {}

class _MockHousehold extends Mock implements HouseholdWeekViewModel {}

class _MockFlags extends Mock implements FeatureFlagService {}

class _MockRecipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _MockPersonal extends Mock implements PersonalRecipeOperations {}

class _MockPermission extends Mock implements PermissionService {}

class _FakeEntry extends Fake implements WeeklyMenuPlanEntry {}

class _FakeRecipe extends Fake implements Recipe {}

WeeklyMenuPlanEntry _entry([List<EntryVariant> variants = const []]) =>
    WeeklyMenuPlanEntry(
      id: 'e1',
      day: DayOfWeek.thu,
      slot: MealSlot.middag,
      recipeId: 'r-gryta',
      recipeTitle: 'Lasagne',
      variants: variants,
    );

/// A week that has not passed, whenever the suite runs.
final _ahead = DateTime(2100, 1, 4);

WeeklyMenuPlan _plan(WeeklyMenuPlanEntry entry, DateTime week) =>
    WeeklyMenuPlan(
      id: 'w',
      userId: 'u1',
      weekStartDate: week,
      entries: [entry],
      createdAt: DateTime(2026, 12),
      updatedAt: DateTime(2026, 12),
    );

void main() {
  late _MockVm vm;
  late _MockFlags flags;
  late _MockPersonal personal;
  late FakeAdaptations adaptations;
  late Recipe recipe;
  late WeeklyMenuPlanEntry now;
  late DateTime week;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(_FakeEntry());
    registerFallbackValue(_FakeRecipe());
    registerFallbackValue(DayOfWeek.mon);
    registerFallbackValue(MealSlot.middag);
    registerFallbackValue(<int, String>{});
    registerFallbackValue(<int>{});
    registerFallbackValue(<EntryVariant>[]);
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    prod.ServiceLocator.initialize(DIContainer());
    addTearDown(prod.ServiceLocator.reset);
    flags = _MockFlags();
    when(() => flags.isEnabled(any())).thenReturn(true);
    adaptations = FakeAdaptations(freeOf: {'mjölk'});
    final permission = _MockPermission();
    when(() => permission.currentUserId).thenReturn('u1');
    personal = _MockPersonal();
    when(
      () => personal.addUnifiedRecipe(any()),
    ).thenAnswer((_) async => RecipeOperationResult.success('ok'));
    final recipes = _MockRecipes();
    when(() => recipes.personal).thenReturn(personal);
    TestServiceLocator.registerMock<FeatureFlagService>(flags);
    TestServiceLocator.registerMock<DishAdaptations>(adaptations);
    TestServiceLocator.registerMock<PermissionService>(permission);
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipes);

    recipe = dish(createdBy: 'u1')
      ..core.tagOverrides = TagOverrides(
        allergenOverrides: const {
          'gluten': TriState.free,
          'fisk': TriState.contains,
        },
        dietaryOverrides: const {},
        addedTags: const {},
        removedTags: const {},
      );

    vm = _MockVm();
    when(() => vm.onTrip).thenReturn(false);
    when(() => vm.portionMealAt(any(), any())).thenAnswer((_) async => null);
    when(
      () => vm.variantsToShow(any(), recipe: any(named: 'recipe')),
    ).thenAnswer(
      (i) => (i.positionalArguments.first as WeeklyMenuPlanEntry).variants,
    );
    when(() => vm.isAllergenUnsafe(any())).thenReturn(false);
    when(() => vm.isAllergenUnchecked(any())).thenReturn(false);
    when(() => vm.entryTitle(any())).thenReturn('Lasagne');
    when(() => vm.boxesMadeFrom(any())).thenReturn(const {});
    when(() => vm.eaterCountFor(any(), any())).thenReturn(null);
    when(() => vm.invitedOwnerIdOf(any())).thenReturn(null);
    when(() => vm.resolveForNavigation(any())).thenAnswer((_) => recipe);
    when(
      () => vm.avoidedAt(any()),
    ).thenAnswer((_) async => UserAllergenPreferences.none);
    week = _ahead;
    when(() => vm.plan).thenAnswer((_) => _plan(now, week));
    when(() => vm.error).thenReturn(null);
    when(
      () => vm.swapRows(
        entryId: any(named: 'entryId'),
        recipe: any(named: 'recipe'),
        swaps: any(named: 'swaps'),
        back: any(named: 'back'),
      ),
    ).thenAnswer((_) async {
      now = _entry([swapOn(0, '2 dl havregrädde')]);
      return DishSwapOutcome.saved;
    });
    when(() => vm.removeSwaps(any(), rows: any(named: 'rows'))).thenAnswer((
      _,
    ) async {
      now = _entry();
      return true;
    });
    when(
      () => vm.restoreSwaps(
        any(),
        rows: any(named: 'rows'),
        before: any(named: 'before'),
      ),
    ).thenAnswer((_) async => true);
  });

  Future<void> open(
    WidgetTester tester, {
    List<EntryVariant> variants = const [],
    HouseholdWeekViewModel? household,
  }) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    now = _entry(variants);
    final opened = now;
    await tester.pumpWidget(
      adaptApp(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showEntryActions(
              context,
              vm: vm,
              entry: opened,
              openRecipe: (_) {},
              household: household,
              swapSuggestions: () async => const [],
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('Använd makes the swap, and Ångra puts the rows back', (
    tester,
  ) async {
    await open(tester);

    await tester.tap(find.byKey(const ValueKey('adapt-use-mjölk')));
    await tester.pumpAndSettle();

    verify(
      () => vm.swapRows(
        entryId: 'e1',
        recipe: recipe,
        swaps: {0: '2 dl havregrädde'},
        back: <int>{},
      ),
    ).called(1);
    expect(find.text('Havregrädde i stället för vispgrädde'), findsOneWidget);
    await tester.tap(find.text('Ångra'));
    await tester.pumpAndSettle();
    verify(
      () => vm.restoreSwaps('e1', rows: {0}, before: <EntryVariant>[]),
    ).called(1);
  });

  testWidgets('a sheet that is dragged keeps what was picked in it', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('Mjölkfri'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sojagrädde'));
    await tester.pumpAndSettle();
    final picked = find.text('2 dl sojagrädde i stället för 2 dl vispgrädde');
    expect(picked, findsOneWidget);

    final drag = await tester.startGesture(
      tester.getTopLeft(find.byType(BottomSheet)) + const Offset(200, 12),
    );
    await drag.moveBy(const Offset(0, 30));
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();

    expect(picked, findsOneWidget);
  });

  testWidgets('a week with no room says so', (tester) async {
    when(
      () => vm.swapRows(
        entryId: any(named: 'entryId'),
        recipe: any(named: 'recipe'),
        swaps: any(named: 'swaps'),
        back: any(named: 'back'),
      ),
    ).thenAnswer((_) async => DishSwapOutcome.refused);
    await open(tester);

    await tester.tap(find.byKey(const ValueKey('adapt-use-mjölk')));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Bytet kunde inte göras. En vecka har plats för ett begränsat antal '
        'byten.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a dish with a swap shows it and takes it off with Ångra', (
    tester,
  ) async {
    final swap = swapOn(0, '2 dl havregrädde');
    await open(tester, variants: [swap]);

    expect(find.text('ANPASSA'), findsNothing);
    expect(find.text('Havregrädde i stället för vispgrädde'), findsOneWidget);
    await tester.tap(find.text('Havregrädde i stället för vispgrädde'));
    await tester.pumpAndSettle();
    expect(find.text('i stället för 2 dl vispgrädde'), findsOneWidget);

    await tester.tap(find.text('Ta bort bytet'));
    await tester.pumpAndSettle();
    verify(() => vm.removeSwaps('e1')).called(1);
    expect(find.text('Bytet är borttaget'), findsOneWidget);
    await tester.tap(find.text('Ångra'));
    await tester.pumpAndSettle();
    verify(() => vm.restoreSwaps('e1', rows: {0}, before: [swap])).called(1);
  });

  testWidgets('the flag off offers nothing new but still shows a swap', (
    tester,
  ) async {
    when(() => flags.isEnabled(any())).thenReturn(false);
    await open(tester, variants: [swapOn(0, '2 dl havregrädde')]);

    expect(find.text('Havregrädde i stället för vispgrädde'), findsOneWidget);
    expect(find.text('Ta bort bytet'), findsOneWidget);
    expect(find.text('Spara som eget recept'), findsNothing);
    await tester.tap(find.text('Havregrädde i stället för vispgrädde'));
    await tester.pumpAndSettle();
    expect(find.text('i stället för 2 dl vispgrädde'), findsNothing);
  });

  testWidgets('the flag off leaves a plain dish as it was', (tester) async {
    when(() => flags.isEnabled(any())).thenReturn(false);
    await open(tester);

    expect(find.text('ANPASSA'), findsNothing);
    expect(find.text('Ta bort bytet'), findsNothing);
  });

  testWidgets('a teen on the household week is offered no swap', (
    tester,
  ) async {
    final household = _MockHousehold();
    when(() => household.active).thenReturn(true);
    when(() => household.isTeen).thenReturn(true);
    when(() => household.markEntrySeen(any())).thenReturn(null);
    when(() => household.roster).thenReturn(const []);
    await open(tester, household: household);

    expect(find.text('ANPASSA'), findsNothing);
  });

  testWidgets('a week that has passed shows its swap and changes nothing', (
    tester,
  ) async {
    week = DateTime(2000, 1, 3);
    await open(tester, variants: [swapOn(0, '2 dl havregrädde')]);

    expect(find.text('Havregrädde i stället för vispgrädde'), findsOneWidget);
    expect(find.text('Ta bort bytet'), findsNothing);
    expect(find.text('ANPASSA'), findsNothing);
  });

  testWidgets('a dish whose recipe is not loaded still names its swap', (
    tester,
  ) async {
    when(() => vm.resolveForNavigation(any())).thenReturn(null);
    await open(tester, variants: [swapOn(0, '2 dl havregrädde')]);

    expect(find.text('Bytt till: 2 dl havregrädde'), findsOneWidget);
    await tester.tap(find.text('Ta bort bytet'));
    await tester.pumpAndSettle();
    verify(() => vm.removeSwaps('e1')).called(1);
  });

  Future<Recipe> saveOwn(WidgetTester tester) async {
    await open(tester, variants: [swapOn(0, '2 dl havregrädde')]);
    await tester.tap(find.text('Spara som eget recept'));
    await tester.pumpAndSettle();
    return verify(
          () => personal.addUnifiedRecipe(captureAny()),
        ).captured.single
        as Recipe;
  }

  testWidgets('a copy is named for what it became free of and leaves the '
      'original alone', (tester) async {
    final copy = await saveOwn(tester);

    expect(copy.title, 'Lasagne, mjölkfri');
    expect(copy.id, isNot(recipe.id));
    expect(copy.ingredients.first, '2 dl havregrädde');
    expect(copy.tagResult, isNull);
    // A correction that says free was made of the recipe as written.
    expect(copy.tagOverrides?.allergenOverrides, {'fisk': TriState.contains});
    expect(recipe.title, 'Lasagne');
    expect(recipe.ingredients.first, '2 dl vispgrädde');
    expect(find.text('Sparat som ”Lasagne, mjölkfri”'), findsOneWidget);
  });

  testWidgets('a copy known to be free of nothing is "min version"', (
    tester,
  ) async {
    adaptations.freeOf = {};

    expect((await saveOwn(tester)).title, 'Lasagne, min version');
  });
}
