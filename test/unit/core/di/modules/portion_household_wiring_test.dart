/// BUT-2725: the one household reader the app registers, and those that ask it
/// whose portion a swap is on. Each asks through the container when it needs
/// the answer, so a lost registration shows as a refused list, never at start.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/di/modules/content_module.dart';
import 'package:butlery/core/di/modules/ui_module.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/models/household.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/diner_profile_repository.dart';
import 'package:butlery/repositories/interfaces/household_allergen_share_repository.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/repositories/interfaces/week_review_repository.dart';
import 'package:butlery/services/family/household_roster_service.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/services/menu/week_review/week_review_service.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/menu/portion_household_reader.dart';

import '../../../../infrastructure/di/test_service_locator.dart';
import '../../../../infrastructure/factories/recipe_factory.dart';
import '../../../../infrastructure/mocks/production_mocks.dart';

class _Flags extends Mock implements FeatureFlagService {}

class _Households extends Mock implements HouseholdRepository {}

class _Diners extends Mock implements DinerProfileRepository {}

class _Roster extends Mock implements HouseholdRosterService {}

class _Members extends Mock implements HouseholdService {}

class _Shares extends Mock implements HouseholdAllergenShareRepository {}

class _Permissions extends Mock implements PermissionService {}

class _Reader extends Mock implements PortionHouseholdReader {}

class _Reviews extends Mock implements WeekReviewRepository {}

class _Auth extends Mock implements AuthRepository {}

class _Shopping extends Mock implements UnifiedShoppingService {}

class _Pantry extends Mock implements PantryService {}

class _Plans extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();
}

const _row = '600 g falukorv';

final _dish = RecipeFactory.build(
  id: 'd1',
  title: 'Korv',
  portions: 4,
  ingredients: const [_row],
);

WeeklyMenuPlan _week() =>
    WeeklyMenuPlan.empty(userId: 'u', date: DateTime(2026, 12, 14)).copyWith(
      entries: [
        WeeklyMenuPlanEntry(
          id: 'e1',
          day: DayOfWeek.mon,
          slot: MealSlot.middag,
          recipeId: 'd1',
          recipeTitle: 'Korv',
          variants: [
            EntryVariant(
              ingredientIndex: 0,
              lineHash: LineChoices.hashOf(_row),
              chosen: '600 g vegetarisk korv',
              kind: EntryVariantKind.portionSwap,
              reasonKey: 'vegetarisk',
            ),
          ],
        ),
      ],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GetIt container;

  void use<T extends Object>(T instance) {
    if (container.isRegistered<T>()) container.unregister<T>();
    container.registerSingleton<T>(instance);
  }

  /// The app's own locator, signed in, for what is read through it.
  Future<void> useAppLocator() async {
    await TestServiceLocator.initialize();
    prod.ServiceLocator.initialize(DIContainer());
    (TestServiceLocator.get<AuthRepository>() as FakeAuthRepository)
        .setAuthState(userId: 'u');
    addTearDown(() async {
      prod.ServiceLocator.reset();
      await TestServiceLocator.reset();
    });
  }

  setUpAll(() {
    registerFallbackValue(_week());
    registerFallbackValue(<String>{});
    registerFallbackValue(DateTime(2026));
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    container = GetIt.asNewInstance();
    addTearDown(container.reset);
  });

  test('UIModule registers one reader, which reads the own week with the '
      'signed-in person\'s own list', () async {
    await useAppLocator();
    final flags = _Flags();
    when(() => flags.isEnabled(any())).thenReturn(true);
    final permissions = _Permissions();
    when(() => permissions.currentUserId).thenReturn('u');
    final households = _Households();
    when(() => households.getActiveForUser('u')).thenAnswer(
      (_) async => Household(
        id: 'hh',
        name: 'Hemma',
        mealFit: MealFit.personSwap,
        members: const [],
        createdBy: 'u',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
    final diners = _Diners();
    when(() => diners.getByHousehold('hh')).thenAnswer((_) async => []);
    final shares = _Shares();
    when(() => shares.getByHousehold('hh')).thenAnswer((_) async => []);
    final roster = _Roster();
    when(
      () => roster.tryGetRoster(any()),
    ).thenAnswer((_) async => const <HouseholdRosterMember>[]);
    final members = _Members();
    when(members.getHouseholdMemberIds).thenReturn(['u']);
    when(
      () => members.allergenPreferencesByMember(any()),
    ).thenAnswer((_) async => {'u': UserAllergenPreferences.none});
    TestServiceLocator.registerMock<FeatureFlagService>(flags);
    TestServiceLocator.registerMock<PermissionService>(permissions);
    TestServiceLocator.registerMock<HouseholdRepository>(households);
    TestServiceLocator.registerMock<DinerProfileRepository>(diners);
    TestServiceLocator.registerMock<HouseholdAllergenShareRepository>(shares);
    TestServiceLocator.registerMock<HouseholdRosterService>(roster);
    TestServiceLocator.registerMock<HouseholdService>(members);

    final users = MockUserService();
    when(() => users.currentUserProfile).thenReturn(
      UserProfile(
        uid: 'u',
        displayName: 'Test',
        email: 't@example.com',
        joinedAt: DateTime(2026),
        lastActiveAt: DateTime(2026),
        allergenPreferences: const UserAllergenPreferences(
          trackedAllergens: {},
          trackedDietary: {'vegetarisk'},
        ),
      ),
    );
    await UIModule().configure(container);
    use<UserService>(users);

    final reader = container<PortionHouseholdReader>();
    expect(container<PortionHouseholdReader>(), same(reader));
    final home = await reader.forPlan(_week());
    expect(home!.on, isTrue);
    expect(home.eaters.single.isSelf, isTrue);
    expect(home.eaters.single.diets, {'vegetarisk'});
  });

  group('ContentModule asks the registered reader about the week', () {
    late _Reader reader;
    late List<WeeklyMenuPlan> asked;

    setUp(() async {
      await ContentModule().configure(container);
      use<SharedPreferences>(await SharedPreferences.getInstance());
      reader = _Reader();
      asked = [];
      when(() => reader.forPlan(any())).thenAnswer((i) async {
        asked.add(i.positionalArguments.single as WeeklyMenuPlan);
        return null;
      });
      use<PortionHouseholdReader>(reader);
      final recipes = MockUnifiedRecipeService()
        ..setRecipeState(recipes: [_dish], isInitialized: true)
        ..setLibraryRecipes([_dish]);
      use<UnifiedRecipeService>(recipes);
      final pantry = _Pantry();
      when(
        () => pantry.getAll(any()),
      ).thenAnswer((_) async => const <PantryItem>[]);
      use<PantryService>(pantry);
    });

    test('for the shopping list, refused when it cannot say', () async {
      await useAppLocator();
      final auth = _Auth();
      when(() => auth.currentUserId).thenReturn('u');
      use<AuthRepository>(auth);
      final shopping = _Shopping();
      when(() => shopping.lists).thenReturn(const []);
      when(() => shopping.personalLists).thenReturn(const []);
      when(() => shopping.isInitialized).thenReturn(true);
      when(() => shopping.householdListAnswered).thenReturn(true);
      use<UnifiedShoppingService>(shopping);
      final plans = _Plans();
      final week = _week();
      when(() => plans.readWeek(any())).thenAnswer(
        (_) async => WeeklyMenuPlanRead(plan: week, readFailed: false),
      );
      use<WeeklyMenuPlanService>(plans);

      final result = await container<MenuShoppingListGenerator>()
          .generateForWeek(week.weekStartDate);

      expect(asked, [same(week)]);
      expect(result, isNull);
    });

    // BUT-2548.
    test('the two-week switch reaches the wish reader and the list '
        'marks', () async {
      await useAppLocator();
      var on = false;
      final flags = _Flags();
      when(() => flags.isEnabled(any())).thenAnswer(
        (i) =>
            on &&
            i.positionalArguments.single == FeatureFlags.enableTwoWeekMenu,
      );
      TestServiceLocator.registerMock<FeatureFlagService>(flags);
      final shopping = _Shopping();
      var opened = false;
      when(() => shopping.isInitialized).thenAnswer((_) => opened);
      when(shopping.initialize).thenAnswer((_) async => opened = true);
      when(
        () => shopping.waitForHouseholdList(
          MenuShoppingListGenerator.householdListTimeout,
        ),
      ).thenAnswer((_) async => true);
      use<UnifiedShoppingService>(shopping);
      use<LexiconProvider>(const CodeLexiconProvider());
      final menus = container<MenuService>();
      final lists = container<MenuShoppingListGenerator>();

      expect(menus.readsWeeks, isFalse);
      expect(await lists.loadListsForWeekMarks(), isFalse);
      on = true;
      expect(menus.readsWeeks, isTrue);
      expect(await lists.loadListsForWeekMarks(), isTrue);
    });

    test('for "Hur gick veckan", which then takes nothing', () async {
      final flags = _Flags();
      when(() => flags.isEnabled(any())).thenReturn(true);
      use<FeatureFlagService>(flags);
      final permissions = _Permissions();
      when(() => permissions.currentUserId).thenReturn('u');
      use<PermissionService>(permissions);
      use<HouseholdWeekScope>(
        HouseholdWeekScope(enabled: () => false, resolve: (_) async => null),
      );
      final week = _week();
      final reviews = _Reviews();
      when(
        () => reviews.readWeekFromServer(
          householdId: any(named: 'householdId'),
          ownerId: any(named: 'ownerId'),
          weekKey: any(named: 'weekKey'),
        ),
      ).thenAnswer((_) async => week);
      when(
        () => reviews.cookEventsBetween(any(), any(), any()),
      ).thenAnswer((_) async => []);
      use<WeekReviewRepository>(reviews);

      final state = await withClock(
        Clock.fixed(DateTime(2026, 12, 24, 12)),
        () => container<WeekReviewService>().check(sundayDinnerCooked: false),
      );

      expect(asked, [same(week)]);
      expect(state, isA<WeekReviewNone>());
    });
  });
}
