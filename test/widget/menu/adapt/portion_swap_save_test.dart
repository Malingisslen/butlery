/// BUT-2488 del 5: "Bara Elsa" reaches the saved week as a swap on her
/// portion, from the dish sheet and from the recipe page. The week's view
/// model, its save and the reading of the household are the real ones.
// claude:large-file-ok — one harness (real view model, save and household read) shared by the sheet and recipe-page cases.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/models/diner_profile.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/family_rating.dart' show HouseholdMemberType;
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/diner_profile_repository.dart';
import 'package:butlery/repositories/interfaces/household_allergen_share_repository.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/cooking/dish_adaptations.dart';
import 'package:butlery/services/family/household_links.dart';
import 'package:butlery/services/family/household_roster_service.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/portion_household_reader.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/views/recipe_detail/handlers/recipe_adapt_handler.dart';
import 'package:butlery/widgets/menu/calendar/meal_actions.dart';
import 'package:butlery/widgets/menu/calendar/week_dish_link.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/own_recipes_only.dart';
import '../../../unit/viewmodels/menu/dish_swap_fixtures.dart';
import 'adapt_harness.dart';

class _Plans extends Mock implements WeeklyMenuPlanRepository {}

class _User extends Mock implements UserService {}

class _Recipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _Shopping extends Mock implements MenuShoppingListGenerator {}

class _Flags extends Mock implements FeatureFlagService {}

class _Permission extends Mock implements PermissionService {}

class _Households extends Mock implements HouseholdRepository {}

class _Diners extends Mock implements DinerProfileRepository {}

class _Roster extends Mock implements HouseholdRosterService {}

class _Members extends Mock implements HouseholdService {}

class _Shares extends Mock implements HouseholdAllergenShareRepository {}

class _FakePlan extends Fake implements WeeklyMenuPlan {}

const _sausageRow = '600 g falukorv';

const _vegetarian = UserAllergenPreferences(
  trackedAllergens: {},
  trackedDietary: {'vegetarisk'},
);

const _milkFree = UserAllergenPreferences(
  trackedAllergens: {'mjölk'},
  trackedDietary: {},
);

/// The line's earlier choice, which the others keep.
final _choice = EntryVariant(
  ingredientIndex: 0,
  lineHash: LineChoices.hashOf(_sausageRow),
  chosen: 'falukorv',
  auto: true,
);

void main() {
  // A week that has not passed, whenever the suite runs.
  final monday = DateTime(2100, 1, 4);

  late SwapRig rig;
  late _Plans plans;
  late _Recipes recipes;
  late WeeklyMenuPlanService service;
  late Recipe dish;
  late MealFit fit;
  late UserAllergenPreferences need;
  late List<WeeklyMenuPlan> saved;

  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
    registerFallbackValue(_FakePlan());
    registerFallbackValue(<String>{});
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await TestServiceLocator.initialize();
    prod.ServiceLocator.initialize(DIContainer());
    final flags = _Flags();
    when(() => flags.isEnabled(any())).thenReturn(true);
    final permission = _Permission();
    when(() => permission.currentUserId).thenReturn('u');
    final user = _User();
    when(() => user.currentUserProfile).thenReturn(
      UserProfile(
        uid: 'u',
        displayName: 'Test',
        email: 't@example.com',
        joinedAt: DateTime(2026),
        lastActiveAt: DateTime(2026),
      ),
    );
    when(() => user.allergenPreferences).thenAnswer((_) => need);
    TestServiceLocator.registerMock<FeatureFlagService>(flags);
    TestServiceLocator.registerMock<PermissionService>(permission);
    TestServiceLocator.registerMock<UserService>(user);
    fit = MealFit.personSwap;
    need = _vegetarian;
    saved = [];
    plans = _Plans();
    recipes = _Recipes();
    when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
    when(() => recipes.getRecipeById(any())).thenAnswer((_) => dish);
    (TestServiceLocator.get<AuthRepository>() as FakeAuthRepository)
        .setAuthState(userId: 'u');
    service = WeeklyMenuPlanService(repository: plans, userService: user);
  });

  tearDown(() async {
    service.onDispose();
    prod.ServiceLocator.reset();
    await TestServiceLocator.reset();
  });

  PortionHouseholdReader reader(_Flags flags) {
    final households = _Households();
    Household home() => Household(
      id: 'hh1',
      name: 'Hemma',
      mealFit: fit,
      members: [
        for (final id in ['u', 'erik'])
          HouseholdMember(
            userId: id,
            permission: SharedListPermission.admin,
            addedAt: DateTime(2026),
          ),
      ],
      createdBy: 'u',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    when(
      () => households.getActiveForUser('u'),
    ).thenAnswer((_) async => home());
    final diners = _Diners();
    when(() => diners.getByHousehold('hh1')).thenAnswer(
      (_) async => [
        DinerProfile(
          id: 'd-elsa',
          householdId: 'hh1',
          name: 'Elsa',
          ageBand: DinerAgeBand.child,
          createdBy: 'u',
          allergenPreferences: need,
        ),
      ],
    );
    final shares = _Shares();
    when(() => shares.getByHousehold('hh1')).thenAnswer((_) async => []);
    final roster = _Roster();
    final people = <HouseholdRosterMember>[
      const HouseholdRosterMember(
        memberId: 'erik',
        type: HouseholdMemberType.user,
        displayName: 'Erik',
        isMinor: false,
      ),
      HouseholdRosterMember(
        memberId: 'd-elsa',
        type: HouseholdMemberType.profile,
        displayName: 'Elsa',
        isMinor: true,
        allergenPreferences: need,
      ),
    ];
    when(() => roster.tryGetRoster(any())).thenAnswer((_) async => people);
    when(() => roster.getRoster(any())).thenAnswer((_) async => people);
    final members = _Members();
    when(() => members.getHouseholdMemberIds()).thenReturn(['u', 'erik']);
    when(() => members.allergenPreferencesByMember(any())).thenAnswer(
      (i) async => {
        for (final id in i.positionalArguments.first as Set<String>)
          id: UserAllergenPreferences.none,
      },
    );
    return PortionHouseholdReader(
      ownProfile: () => null,
      links: () => HouseholdLinks(
        featureFlags: () => flags,
        households: () => households,
        dinerProfiles: () => diners,
        roster: () => roster,
        householdService: () => members,
        allergenShares: () => shares,
        currentUserId: () => 'u',
      ),
    );
  }

  /// The week with [variants] on Monday's sausage, read by the real view
  /// model.
  Future<WeeklyMenuPlanViewModel> week(
    WidgetTester tester, {
    required List<EntryVariant> variants,
    List<String>? home,
    int portions = 4,
    DateTime? start,
    String row = _sausageRow,
  }) async {
    late WeeklyMenuPlanViewModel vm;
    final date = start ?? monday;
    await tester.runAsync(() async {
      rig = await SwapRig.create();
      dish = (await rig.dish('d1', [row, '3 dl ris'])).copyWith(
        title: 'Falukorv med ris',
        portions: portions,
        instructions: [
          'Koka riset.',
          'Stek falukorven i en stekpanna.',
          'Servera med riset.',
        ],
      );
      TestServiceLocator.registerMock<DishAdaptations>(rig.adaptations);
      final stored = WeeklyMenuPlan.empty(userId: 'u', date: date).copyWith(
        presenceBySlot: {
          if (home != null) DayOfWeek.mon: {MealSlot.middag: home},
        },
        entries: [
          WeeklyMenuPlanEntry(
            id: 'e1',
            day: DayOfWeek.mon,
            slot: MealSlot.middag,
            recipeId: 'd1',
            recipeTitle: dish.title,
            variants: variants,
          ),
        ],
      );
      when(
        () => plans.fetchForWeek(
          userId: any(named: 'userId'),
          weekStart: any(named: 'weekStart'),
        ),
      ).thenAnswer((_) async => stored);
      when(() => plans.save(any())).thenAnswer((i) async {
        saved.add(i.positionalArguments.single as WeeklyMenuPlan);
      });
      final flags = TestServiceLocator.get<FeatureFlagService>() as _Flags;
      final household = reader(flags);
      vm = WeeklyMenuPlanViewModel(
        service: service,
        recipeService: recipes,
        shoppingListGenerator: _Shopping(),
        readDislikes: () async => const {},
        allergenScope: (plan) async => MealAllergenScope(
          household: need,
          portions: await household.forPlan(plan),
        ),
        allergenScopeOn: () => false,
        portionHousehold: household,
      );
      await vm.loadWeek(date);
      await pumpEventQueue();
    });
    addTearDown(vm.dispose);
    addTearDown(rig.dispose);
    return vm;
  }

  Future<void> pumpOpener(
    WidgetTester tester,
    Future<void> Function(BuildContext context) open,
  ) async {
    tester.view.physicalSize = const Size(400, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      adaptApp(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => open(context),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> pickForElsa(WidgetTester tester) async {
    await tester.tap(find.text('Vegetarisk'));
    await tester.pumpAndSettle();
    expect(find.text('Bara Elsa'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('adapt-use-vegetarisk')));
    await tester.pumpAndSettle();
  }

  void expectSavedForElsa(WeeklyMenuPlanViewModel vm) {
    final rows = saved.last.entries.single.variants;
    expect(rows, contains(_choice));
    final swap = rows.singleWhere((v) => v != _choice);
    expect(swap.kind, EntryVariantKind.portionSwap);
    expect(swap.reasonKey, 'vegetarisk');
    expect(swap.chosen, contains('vegetarisk'));
    expect(vm.plan!.entries.single.variants, rows);
  }

  testWidgets('from the dish sheet, "Bara Elsa" is saved on her portion and '
      'the others keep their choice', (tester) async {
    final vm = await week(tester, variants: [_choice]);
    await pumpOpener(
      tester,
      (context) => showEntryActions(
        context,
        vm: vm,
        entry: vm.plan!.entries.single,
        openRecipe: (_) {},
        swapSuggestions: () async => const [],
      ),
    );

    await pickForElsa(tester);

    expectSavedForElsa(vm);
  });

  testWidgets('from the recipe page, "Bara Elsa" is saved on her portion and '
      'the others keep their choice', (tester) async {
    TestServiceLocator.registerMock<OwnProfileReader>(
      TestServiceLocator.get<UserService>(),
    );
    final vm = await week(tester, variants: [_choice]);
    final page = _page(dish, const []);
    addTearDown(page.dispose);
    await pumpOpener(
      tester,
      (context) => RecipeAdapt(
        fromWeek: true,
        link: WeekDishLink(week: vm, entryId: 'e1'),
      ).open(context, page, cookOnce: (_) async {}),
    );

    await pickForElsa(tester);

    expectSavedForElsa(vm);
  });

  testWidgets('a view of the week says the portion is Elsas, and leaves it '
      'out when the household keeps to one dish', (tester) async {
    final swap = EntryVariant(
      ingredientIndex: 0,
      lineHash: LineChoices.hashOf(_sausageRow),
      chosen: '600 g vegetarisk korv',
      kind: EntryVariantKind.portionSwap,
      reasonKey: 'vegetarisk',
    );
    for (final (setting, names) in [
      (
        MealFit.personSwap,
        [
          ['Elsa'],
        ],
      ),
      (MealFit.allFit, <List<String>>[]),
    ]) {
      fit = setting;
      final vm = await week(tester, variants: [swap]);

      final shown = vm.variantsToShow(vm.plan!.entries.single, recipe: dish);

      expect(
        [for (final v in shown) v.share?.names],
        names,
        reason: setting.name,
      );
    }
  });

  group('a stored swap that is not made', () {
    final portion = EntryVariant(
      ingredientIndex: 0,
      lineHash: LineChoices.hashOf(_sausageRow),
      chosen: '600 g vegetarisk korv',
      kind: EntryVariantKind.portionSwap,
      reasonKey: 'vegetarisk',
    );
    final whole = EntryVariant(
      ingredientIndex: 0,
      lineHash: LineChoices.hashOf(_sausageRow),
      chosen: '600 g kycklingkorv',
      kind: EntryVariantKind.swap,
    );
    final title = find.text(
      'Vegetarisk korv i stället för falukorv används inte',
    );
    final remove = find.byKey(const ValueKey('dish-sheet-removeIdleSwaps'));

    Future<void> openDish(WidgetTester tester, WeeklyMenuPlanViewModel vm) =>
        pumpOpener(
          tester,
          (context) => showEntryActions(
            context,
            vm: vm,
            entry: vm.plan!.entries.single,
            openRecipe: (_) {},
            swapSuggestions: () async => const [],
          ),
        );

    testWidgets('is told in the dish sheet and can be taken off, and Ångra '
        'puts it back', (tester) async {
      fit = MealFit.allFit;
      final vm = await week(tester, variants: [_choice, portion]);
      await openDish(tester, vm);

      expect(title, findsOneWidget);
      expect(
        find.text(
          'Bytet gäller bara en del av portionerna och görs inte vid den här '
          'måltiden.',
        ),
        findsOneWidget,
      );
      expect(find.text('Spara som eget recept'), findsNothing);
      expect(
        tester.getSemantics(title),
        isSemantics(isButton: false, hasTapAction: false),
      );
      expect(
        tester.getSemantics(remove),
        isSemantics(label: 'Ta bort bytet som inte används', isButton: true),
      );

      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(saved.last.entries.single.variants, [_choice]);

      await tester.tap(find.text('Ångra'));
      await tester.pumpAndSettle();
      expect(
        saved.last.entries.single.variants,
        unorderedEquals([_choice, portion]),
      );
    });

    testWidgets('is told on the recipe page too', (tester) async {
      TestServiceLocator.registerMock<OwnProfileReader>(
        TestServiceLocator.get<UserService>(),
      );
      fit = MealFit.allFit;
      final vm = await week(tester, variants: [portion]);
      final page = _page(dish, const []);
      addTearDown(page.dispose);
      await pumpOpener(
        tester,
        (context) => RecipeAdapt(
          fromWeek: true,
          link: WeekDishLink(week: vm, entryId: 'e1'),
        ).open(context, page, cookOnce: (_) async {}),
      );

      expect(title, findsOneWidget);
      expect(find.text('Spara som eget recept'), findsNothing);
      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(saved.last.entries.single.variants, isEmpty);
    });

    testWidgets('is told when the one who needs it is away', (tester) async {
      final vm = await week(tester, variants: [portion], home: ['erik']);
      await openDish(tester, vm);
      expect(title, findsOneWidget);
    });

    testWidgets('is told beside the warning when too few portions are '
        'cooked', (tester) async {
      need = _milkFree;
      const row = '2 dl grädde';
      final milk = EntryVariant(
        ingredientIndex: 0,
        lineHash: LineChoices.hashOf(row),
        chosen: '2 dl havregrädde',
        kind: EntryVariantKind.portionSwap,
        reasonKey: 'mjölk',
      );
      Future<bool> unsafe(int portions) async => (await week(
        tester,
        variants: [milk],
        portions: portions,
        row: row,
      )).isAllergenUnsafe('e1');
      expect(await unsafe(4), isFalse, reason: 'premise: made for Elsa');

      final vm = await week(tester, variants: [milk], portions: 1, row: row);
      expect(vm.isAllergenUnsafe('e1'), isTrue);
      await openDish(tester, vm);
      expect(
        find.text('Havregrädde i stället för grädde används inte'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('dish-sheet-allergen')),
        findsOneWidget,
      );
    });

    testWidgets('comes off alone where the whole dish has another swap on the '
        'same row', (tester) async {
      fit = MealFit.allFit;
      final vm = await week(tester, variants: [whole, portion]);
      await openDish(tester, vm);
      expect(find.text('Kycklingkorv i stället för falukorv'), findsOneWidget);
      expect(title, findsOneWidget);
      // A swap that is made can be saved; the one that is not, cannot (above).
      expect(find.text('Spara som eget recept'), findsOneWidget);

      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(saved.last.entries.single.variants, [whole]);

      await tester.tap(find.text('Ångra'));
      await tester.pumpAndSettle();
      expect(
        saved.last.entries.single.variants,
        unorderedEquals([whole, portion]),
      );
    });

    testWidgets('stays when the swap that is made comes off', (tester) async {
      fit = MealFit.allFit;
      final vm = await week(tester, variants: [whole, portion]);
      await openDish(tester, vm);
      await tester.tap(find.byKey(const ValueKey('dish-sheet-removeSwaps')));
      await tester.pumpAndSettle();
      expect(saved.last.entries.single.variants, [portion]);
    });

    testWidgets('is only told once the week has passed', (tester) async {
      fit = MealFit.allFit;
      final vm = await week(
        tester,
        variants: [portion],
        start: DateTime(2020, 1, 6),
      );
      await openDish(tester, vm);
      expect(title, findsOneWidget);
      expect(remove, findsNothing);
    });

    testWidgets('is not told of one that is made', (tester) async {
      final vm = await week(tester, variants: [portion]);
      await openDish(tester, vm);
      expect(find.text('Vegetarisk korv åt Elsa'), findsOneWidget);
      expect(title, findsNothing);
      expect(remove, findsNothing);
    });
  });

  testWidgets('the recipe page sends one row for each to the shopping list', (
    tester,
  ) async {
    await week(tester, variants: const []);
    final page = _page(dish, [
      EntryVariant(
        ingredientIndex: 0,
        lineHash: LineChoices.hashOf(_sausageRow),
        chosen: '600 g vegetarisk korv',
        kind: EntryVariantKind.portionSwap,
        reasonKey: 'vegetarisk',
      ).sharedBy((
        group: 0,
        self: false,
        names: const ['Elsa'],
        unnamed: 0,
        nth: 1,
        portions: 1,
        total: 4,
      )),
    ]);
    addTearDown(page.dispose);

    expect(page.recipeToBuy(4).core.ingredients, [
      '450 g falukorv',
      '150 g vegetarisk korv',
      '3 dl ris',
    ]);
  });
}

RecipeDetailViewModel _page(Recipe recipe, List<EntryVariant> variants) =>
    RecipeDetailViewModel(
      recipe: recipe,
      recipeService: MockUnifiedRecipeService()
        ..setRecipeState(recipes: [recipe], isInitialized: true),
      weekVariants: variants,
      logView: false,
    );
