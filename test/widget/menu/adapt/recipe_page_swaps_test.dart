/// A week dish's swaps on the recipe page (BUT-2488): the rows and steps say
/// what was swapped, "Anpassa receptet" and "Justera stegen" change the week
/// only when they may, and outside a week nothing is stored.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/guest_needs.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/cooking/dish_adaptations.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/nutrition/nutrient_values.dart';
import 'package:butlery/services/nutrition/nutrition_calculator.dart';
import 'package:butlery/services/nutrition/nutrition_service.dart';
import 'package:butlery/services/nutrition/nutrition_table.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/recipe/recipe_cooking_service.dart';
import 'package:butlery/services/unified/operations/personal_recipe_operations.dart';
import 'package:butlery/services/unified/types/recipe_types.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/views/recipe_detail/handlers/recipe_adapt_handler.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_actions.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_content.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_shared_widgets.dart';
import 'package:butlery/widgets/menu/calendar/week_dish_link.dart';
import 'package:butlery/widgets/common/input/butlery_checkbox.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import 'adapt_harness.dart';

class _MockVm extends Mock implements WeeklyMenuPlanViewModel {}

class _MockUser extends Mock implements UserService {}

class _MockFlags extends Mock implements FeatureFlagService {}

class _MockRecipes extends MockUnifiedRecipeService {
  _MockRecipes(this.own);

  final PersonalRecipeOperations own;

  @override
  PersonalRecipeOperations get personal => own;
}

class _MockPersonal extends Mock implements PersonalRecipeOperations {}

class _MockPermission extends Mock implements PermissionService {}

class _MockNutrition extends Mock implements NutritionService {}

NutritionSummary _calories(double kcal) => NutritionSummary(
  total: NutrientValues(kcal: kcal),
  basePortions: 1,
  lines: const [
    NutritionLine(
      name: 'Grädde',
      storageKey: 'gradde',
      food: NutritionFood(
        id: 1,
        name: 'Grädde',
        per100g: NutrientValues(kcal: 100),
      ),
      grams: 200,
      status: NutritionLineStatus.counted,
    ),
  ],
);

class _FakeEntry extends Fake implements WeeklyMenuPlanEntry {}

class _FakeRecipe extends Fake implements Recipe {}

final _swap = swapOn(0, '2 dl havregrädde');

void main() {
  late _MockVm vm;
  late _MockFlags flags;
  late _MockPersonal personal;
  late _MockRecipes recipes;
  late Recipe recipe;
  late RecipeDetailViewModel page;
  late WeeklyMenuPlanEntry now;
  late DateTime week;
  VoidCallback? weekChanged;
  List<EntryVariant>? cooked;
  Map<String, dynamic>? formArgs;
  Recipe? formSaves;
  Map<String, dynamic>? shown;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(_FakeEntry());
    registerFallbackValue(_FakeRecipe());
    registerFallbackValue(<int, String>{});
    registerFallbackValue(<int>{});
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    prod.ServiceLocator.initialize(DIContainer());
    addTearDown(prod.ServiceLocator.reset);
    flags = _MockFlags();
    when(() => flags.isEnabled(any())).thenReturn(true);
    final permission = _MockPermission();
    when(() => permission.currentUserId).thenReturn('u1');
    final user = _MockUser();
    when(
      () => user.allergenPreferences,
    ).thenReturn(UserAllergenPreferences.none);
    personal = _MockPersonal();
    when(
      () => personal.addUnifiedRecipe(any()),
    ).thenAnswer((_) async => RecipeOperationResult.success('ok'));
    recipe = dish(createdBy: 'u1')
      ..core.tagOverrides = TagOverrides(
        allergenOverrides: const {'gluten': TriState.free},
        dietaryOverrides: const {},
        addedTags: const {},
        removedTags: const {},
      );
    recipes = _MockRecipes(personal);
    recipes.setRecipeState(recipes: [recipe], isInitialized: true);
    TestServiceLocator.registerMock<FeatureFlagService>(flags);
    TestServiceLocator.registerMock<DishAdaptations>(
      FakeAdaptations(freeOf: {'mjölk'}),
    );
    TestServiceLocator.registerMock<PermissionService>(permission);
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipes);
    TestServiceLocator.registerMock<UserService>(user);
    TestServiceLocator.registerMock<OwnProfileReader>(user);
    final cooking = MockFactory.createRecipeCookingService();
    TestServiceLocator.registerMock<RecipeCookingService>(cooking);

    week = DateTime(2100, 1, 4);
    now = _entry([]);
    weekChanged = null;
    cooked = null;
    formArgs = null;
    formSaves = null;
    shown = null;
    vm = _MockVm();
    when(() => vm.portionMealAt(any(), any())).thenAnswer((_) async => null);
    when(
      () => vm.variantsToShow(any(), recipe: any(named: 'recipe')),
    ).thenAnswer(
      (i) => (i.positionalArguments.first as WeeklyMenuPlanEntry).variants,
    );
    when(() => vm.isDisposed).thenReturn(false);
    when(() => vm.plan).thenAnswer(
      (_) => WeeklyMenuPlan(
        id: 'w',
        userId: 'u1',
        weekStartDate: week,
        entries: [now],
        createdAt: DateTime(2026, 12),
        updatedAt: DateTime(2026, 12),
      ),
    );
    when(() => vm.addListener(any())).thenAnswer(
      (i) => weekChanged = i.positionalArguments.single as VoidCallback,
    );
    when(
      () => vm.avoidedAt(any()),
    ).thenAnswer((_) async => UserAllergenPreferences.none);
    when(
      () => vm.swapRows(
        entryId: any(named: 'entryId'),
        recipe: any(named: 'recipe'),
        swaps: any(named: 'swaps'),
        back: any(named: 'back'),
      ),
    ).thenAnswer((_) async {
      now = _entry([_swap]);
      weekChanged?.call();
      return DishSwapOutcome.saved;
    });
    when(
      () => vm.replaceEntryRecipe(
        entryId: any(named: 'entryId'),
        recipeId: any(named: 'recipeId'),
        recipeTitle: any(named: 'recipeTitle'),
        recipeImageUrl: any(named: 'recipeImageUrl'),
      ),
    ).thenAnswer((_) async => true);
  });

  WeekDishLink link() => WeekDishLink(week: vm, entryId: 'e1');

  RecipeDetailViewModel viewModel([List<EntryVariant>? variants]) {
    final made = RecipeDetailViewModel(
      recipe: recipe,
      recipeService: recipes,
      weekVariants: variants,
      logView: false,
    );
    addTearDown(made.dispose);
    return made;
  }

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(400, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.lightTheme,
        onGenerateRoute: (settings) {
          if (settings.name == Routes.recipeDetail) {
            shown = settings.arguments! as Map<String, dynamic>;
            return MaterialPageRoute<Object?>(
              builder: (_) => const SizedBox.shrink(),
            );
          }
          if (settings.name != Routes.manualEntry) return null;
          formArgs = settings.arguments! as Map<String, dynamic>;
          return MaterialPageRoute<Object?>(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).pop(formSaves),
              child: const Text('close form'),
            ),
          );
        },
        home: Scaffold(body: SingleChildScrollView(child: home)),
      ),
    );
  }

  Future<void> openMenuSheet(
    WidgetTester tester,
    RecipeAdapt adapt,
  ) async {
    page = viewModel(adapt.fromWeek ? now.variants : null);
    await pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => adapt.open(
            context,
            page,
            cookOnce: (variants) async => cooked = variants,
          ),
          child: const Text('open'),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('outside a week Använd cooks with the swap and stores nothing', (
    tester,
  ) async {
    await openMenuSheet(tester, RecipeAdapt(fromWeek: false));

    await tester.tap(find.byKey(const ValueKey('adapt-use-mjölk')));
    await tester.pumpAndSettle();

    expect(cooked?.single.chosen, '2 dl havregrädde');
    expect(find.text('Gäller bara den här gången'), findsOneWidget);
    verifyNever(() => personal.addUnifiedRecipe(any()));
  });

  testWidgets('outside a week the pick can be saved as a recipe of its own, '
      'without the correction that said free', (tester) async {
    await openMenuSheet(tester, RecipeAdapt(fromWeek: false));

    await tester.tap(find.text('Spara som eget recept'));
    await tester.pumpAndSettle();

    final copy =
        verify(
              () => personal.addUnifiedRecipe(captureAny()),
            ).captured.single
            as Recipe;
    expect(copy.title, 'Lasagne, mjölkfri');
    expect(copy.ingredients.first, '2 dl havregrädde');
    expect(copy.tagResult, isNull);
    expect(copy.tagOverrides?.allergenOverrides, isEmpty);
    expect(recipe.ingredients.first, '2 dl vispgrädde');
    expect(cooked, isNull);
  });

  for (final (from, publicCopy, fromProfile) in [
    ('their profile', true, true),
    ('the household', true, false),
    ('a share', false, false),
  ]) {
    testWidgets('a version of someone else’s recipe, from $from', (
      tester,
    ) async {
      recipe = dish(
        createdBy: 'u2',
      ).copyWith(imageUrls: const ['https://x/u2/p.jpg']);
      recipe.core.thumbnailUrl = 'https://x/u2/t.jpg';
      await openMenuSheet(
        tester,
        RecipeAdapt(
          fromWeek: false,
          publicCopy: publicCopy,
          fromProfile: fromProfile,
        ),
      );

      await tester.tap(find.text('Spara som eget recept'));
      await tester.pumpAndSettle();

      final copy =
          verify(
                () => personal.addUnifiedRecipe(captureAny()),
              ).captured.single
              as Recipe;
      expect(copy.ingredients.first, '2 dl havregrädde');
      expect(copy.core.createdBy, 'u1');
      expect(copy.core.origin?.copiedFromUserId, 'u2');
      // A public photo stops working when its owner takes the recipe down; a
      // shared one is copied when the recipe is saved.
      expect(copy.imageUrls, publicCopy ? isEmpty : recipe.imageUrls);
      expect(copy.core.thumbnailUrl, publicCopy ? isNull : isNotNull);
      expect(
        copy.core.origin?.copiedFromRecipeId,
        fromProfile ? recipe.id : isNull,
      );
      expect(find.text('Sparat som ”Lasagne, mjölkfri”'), findsOneWidget);
    });
  }

  testWidgets('from a week Använd swaps the dish and the page follows', (
    tester,
  ) async {
    final adapt = RecipeAdapt(fromWeek: true, link: link());
    await openMenuSheet(tester, adapt);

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
    expect(page.weekVariants, [_swap]);
    expect(cooked, isNull);
  });

  test('a week that may not be changed offers nothing', () {
    expect(RecipeAdapt(fromWeek: true).canAdapt, isFalse);
    expect(RecipeAdapt(fromWeek: false).canAdapt, isTrue);
    expect(RecipeAdapt(fromWeek: true, link: link()).canAdapt, isTrue);
    week = DateTime(2000, 1, 3);
    expect(RecipeAdapt(fromWeek: true, link: link()).canAdapt, isFalse);
  });

  Future<void> pumpContent(
    WidgetTester tester, {
    RecipeAdapt? adapt,
  }) async {
    now = _entry([_swap]);
    page = viewModel([_swap]);
    await pump(
      tester,
      Provider<RecipeAdapt?>.value(
        value: adapt,
        child: RecipeDetailContent(
          viewModel: page,
          scaledIngredients: recipe.ingredients,
          currentPortions: recipe.portions ?? 4,
          onPortionChanged: (_, _) {},
          tabbed: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a swap on one portion is two rows with their own amounts, '
      'the step says whose, and the reminder stands above the steps', (
    tester,
  ) async {
    final variants = [
      EntryVariant(
        ingredientIndex: 0,
        lineHash: _swap.lineHash,
        chosen: '2 dl havregrädde',
        kind: EntryVariantKind.portionSwap,
        reasonKey: 'mjölk',
      ).sharedBy((
        group: 0,
        self: false,
        names: const ['Elsa'],
        unnamed: 0,
        nth: 1,
        portions: 1,
        total: 4,
      )),
    ];
    recipe.core.instructions = ['Häll i vispgrädden.'];
    page = viewModel(variants);
    await pump(
      tester,
      Provider<RecipeAdapt?>.value(
        value: null,
        child: RecipeDetailContent(
          viewModel: page,
          scaledIngredients: recipe.ingredients,
          currentPortions: 4,
          onPortionChanged: (_, _) {},
          tabbed: false,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('1 ½ dl vispgrädde'), findsOneWidget);
    expect(find.textContaining('½ dl havregrädde'), findsOneWidget);
    expect(find.text('till tre'), findsOneWidget);
    expect(find.text('till Elsa'), findsOneWidget);
    expect(
      find.text('Havregrädde i stället för vispgrädde åt Elsa'),
      findsOneWidget,
    );
    expect(
      find.text('Laga Elsas portion separat. Använd rena redskap.'),
      findsOneWidget,
    );

    // Each line is ticked by itself.
    await tester.tap(find.text('till Elsa'));
    await tester.pumpAndSettle();
    final ticks = [
      for (final mark in tester.widgetList<ButleryCheckboxMark>(
        find.byType(ButleryCheckboxMark),
      ))
        mark.checked,
    ];
    expect(ticks.where((t) => t), hasLength(1));
    expect(ticks[0], isFalse);
    expect(ticks[1], isTrue);
  });

  testWidgets('the swapped row and the step naming its food say so', (
    tester,
  ) async {
    await pumpContent(tester);

    expect(find.text('2 dl havregrädde'), findsOneWidget);
    expect(find.text('i stället för 2 dl vispgrädde'), findsOneWidget);
    // No step names the cream, so it is said above the steps.
    expect(find.text('Havregrädde i stället för vispgrädde'), findsOneWidget);
    expect(find.text('Justera stegen'), findsNothing);
  });

  testWidgets('with the flag off nothing new is offered, and a swap made '
      'before still shows', (tester) async {
    when(() => flags.isEnabled(any())).thenReturn(false);
    final fromWeek = RecipeAdapt(fromWeek: true, link: link());
    expect(RecipeAdapt(fromWeek: false).canAdapt, isFalse);
    expect(fromWeek.canAdapt, isFalse);

    await pumpContent(tester, adapt: fromWeek);

    expect(find.text('i stället för 2 dl vispgrädde'), findsOneWidget);
    expect(find.text('Justera stegen'), findsNothing);
  });

  testWidgets('a swap that cannot be stored is said, never cooked or saved '
      'as written', (tester) async {
    final tooLong = SwapOption(name: 'x', row: 'x' * 61);
    final row = SwappableRow(
      index: 0,
      food: 'vispgrädde',
      row: '2 dl vispgrädde',
      options: [tooLong],
    );
    TestServiceLocator.registerMock<DishAdaptations>(
      FakeAdaptations(
        first: [
          DishAdaptation(
            keys: const {'mjölk'},
            rows: [row],
            verdict: AdaptedVerdict.free,
          ),
        ],
      ),
    );
    await openMenuSheet(tester, RecipeAdapt(fromWeek: false));
    await tester.tap(find.byKey(const ValueKey('adapt-use-mjölk')));
    await tester.pumpAndSettle();
    expect(cooked, isNull);
    expect(find.text('Bytet kunde inte göras.'), findsOneWidget);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Spara som eget recept'));
    await tester.pumpAndSettle();
    verifyNever(() => personal.addUnifiedRecipe(any()));
  });

  testWidgets('the calories are counted on the swapped rows', (tester) async {
    final user = MockFactory.createUserService();
    when(
      () => user.allergenPreferences,
    ).thenReturn(UserAllergenPreferences.none);
    page = viewModel([_swap]);
    final nutrition = _MockNutrition();
    when(() => nutrition.table()).thenAnswer(
      (_) async => NutritionTable.fromJsonStrings(
        foodsJson: '{"version":"2026-01-01","foods":[]}',
        matchingJson: '{"ingredients":{}}',
      ),
    );
    when(() => nutrition.summarize(any())).thenAnswer(
      (call) async => _calories(
        (call.positionalArguments.single as Recipe).ingredients.first ==
                '2 dl havregrädde'
            ? 210
            : 390,
      ),
    );
    TestServiceLocator.registerMock<NutritionService>(nutrition);
    final actions = RecipeDetailActions()..initializeScaling(recipe);
    await pump(
      tester,
      ChangeNotifierProvider<UserService>.value(
        value: user,
        child: Builder(
          builder: (context) => RecipeDetailSharedWidgets.buildTitleSection(
            context: context,
            recipe: recipe,
            viewModel: page,
            actions: actions,
            onCompare: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('210 kcal'), findsOneWidget);
  });

  testWidgets('Justera stegen saved puts the own recipe on the week', (
    tester,
  ) async {
    formSaves = dish().copyWith(title: 'Lasagne, mjölkfri');
    // The dish is cooked once for two evenings (BUT-2540).
    when(() => vm.cookedPortionsOf(any(), formSaves!)).thenReturn(8);
    await pumpContent(
      tester,
      adapt: RecipeAdapt(fromWeek: true, link: link()),
    );

    await tester.ensureVisible(find.text('Justera stegen'));
    await tester.tap(find.text('Justera stegen'));
    await tester.pumpAndSettle();

    final opened = formArgs!['initialRecipe'] as Recipe;
    expect(opened.ingredients.first, '2 dl havregrädde');
    expect(opened.tagResult, isNull);
    expect(opened.tagOverrides?.allergenOverrides, isEmpty);
    expect(formArgs!['adjustSteps'], isTrue);
    expect(formArgs!['stepSwaps'], hasLength(1));
    expect(formArgs!['isTemplate'], isTrue);
    await tester.tap(find.text('close form'));
    await tester.pump();
    verify(
      () => vm.replaceEntryRecipe(
        entryId: 'e1',
        recipeId: formSaves!.id,
        recipeTitle: 'Lasagne, mjölkfri',
        recipeImageUrl: any(named: 'recipeImageUrl'),
      ),
    ).called(1);
    // The week's page is now the own recipe.
    expect(shown?['recipe'], formSaves);
    expect(shown?['weekEntryId'], 'e1');
    expect(shown?['cookedPortions'], 8);
  });

  testWidgets('the own version keeps the guests\' needs when the week on '
      'screen has moved on', (tester) async {
    formSaves = dish().copyWith(title: 'Lasagne, mjölkfri');
    when(
      () => vm.replaceEntryRecipe(
        entryId: any(named: 'entryId'),
        recipeId: any(named: 'recipeId'),
        recipeTitle: any(named: 'recipeTitle'),
        recipeImageUrl: any(named: 'recipeImageUrl'),
      ),
    ).thenAnswer((_) async {
      when(() => vm.plan).thenReturn(null);
      return true;
    });
    await pumpContent(
      tester,
      adapt: RecipeAdapt(fromWeek: true, link: link()),
    );
    page.showGuestNeeds(GuestNeeds(const {'nötter'}, variants: [_swap]));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Justera stegen'));
    await tester.tap(find.text('Justera stegen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('close form'));
    await tester.pump();

    expect(shown?['recipe'], formSaves);
    expect(shown?['guestNeeds'], const GuestNeeds({'nötter'}));
  });

  testWidgets('the own version of a dish whose week was never read is still '
      'not checked for guests', (tester) async {
    formSaves = dish().copyWith(title: 'Lasagne, mjölkfri');
    when(
      () => vm.replaceEntryRecipe(
        entryId: any(named: 'entryId'),
        recipeId: any(named: 'recipeId'),
        recipeTitle: any(named: 'recipeTitle'),
        recipeImageUrl: any(named: 'recipeImageUrl'),
      ),
    ).thenAnswer((_) async {
      when(() => vm.plan).thenReturn(null);
      return true;
    });
    await pumpContent(
      tester,
      adapt: RecipeAdapt(fromWeek: true, link: link()),
    );
    page.showGuestNeeds(const GuestNeeds.unread());
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Justera stegen'));
    await tester.tap(find.text('Justera stegen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('close form'));
    await tester.pump();

    expect(shown?['guestNeeds'], const GuestNeeds.unread());
  });

  testWidgets('a saved version the week did not take is said', (tester) async {
    formSaves = dish().copyWith(title: 'Lasagne, mjölkfri');
    when(
      () => vm.replaceEntryRecipe(
        entryId: any(named: 'entryId'),
        recipeId: any(named: 'recipeId'),
        recipeTitle: any(named: 'recipeTitle'),
        recipeImageUrl: any(named: 'recipeImageUrl'),
      ),
    ).thenAnswer((_) async => false);
    await pumpContent(
      tester,
      adapt: RecipeAdapt(fromWeek: true, link: link()),
    );

    await tester.ensureVisible(find.text('Justera stegen'));
    await tester.tap(find.text('Justera stegen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('close form'));
    await tester.pumpAndSettle();

    expect(
      find.text('Receptet är sparat, men veckan har kvar den gamla rätten.'),
      findsOneWidget,
    );
    expect(shown, isNull);
  });

  testWidgets('Justera stegen on a household member’s recipe leaves their '
      'photos behind', (tester) async {
    recipe = dish(
      createdBy: 'u2',
    ).copyWith(imageUrls: const ['https://x/u2/p.jpg']);
    page = viewModel([_swap]);
    await pumpContent(
      tester,
      adapt: RecipeAdapt(fromWeek: true, link: link(), publicCopy: true),
    );
    await tester.tap(find.text('Instruktioner'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Justera stegen'));
    await tester.tap(find.text('Justera stegen'));
    await tester.pumpAndSettle();

    final opened = formArgs!['initialRecipe'] as Recipe;
    expect(opened.ingredients.first, '2 dl havregrädde');
    expect(opened.imageUrls, isEmpty);
  });

  testWidgets('Justera stegen left without saving leaves the week alone', (
    tester,
  ) async {
    await pumpContent(
      tester,
      adapt: RecipeAdapt(fromWeek: true, link: link()),
    );

    await tester.ensureVisible(find.text('Justera stegen'));
    await tester.tap(find.text('Justera stegen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('close form'));
    await tester.pumpAndSettle();

    verifyNever(
      () => vm.replaceEntryRecipe(
        entryId: any(named: 'entryId'),
        recipeId: any(named: 'recipeId'),
        recipeTitle: any(named: 'recipeTitle'),
        recipeImageUrl: any(named: 'recipeImageUrl'),
      ),
    );
  });
}

WeeklyMenuPlanEntry _entry(List<EntryVariant> variants) => WeeklyMenuPlanEntry(
  id: 'e1',
  day: DayOfWeek.thu,
  slot: MealSlot.middag,
  recipeId: 'r-gryta',
  recipeTitle: 'Lasagne',
  variants: variants,
);
