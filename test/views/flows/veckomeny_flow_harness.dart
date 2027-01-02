/// P8-U03: the real VeckomenyView over the test locator, for the flow 01 and
/// flow 02 transitions that only the view decides (the overwrite question
/// before generation, the placement choice and its 7 s receipt).
///
/// What runs for real: VeckomenyView, MenuViewModel, MenuGenerator,
/// WeeklyMenuPlanViewModel, WeeklyMenuPlanService (its distribution too),
/// PersistenceService over mocked SharedPreferences.
///
/// The fakes sit at the edges only:
/// - the plan repository ([MemoryPlanRepository], the Firestore edge);
/// - MenuService's generation call, which reads a lexicon asset and scores
///   recipes; the test decides what comes back and when ([HeldMenuService]);
/// - the signed-in user and allergen settings (UserService);
/// - connectivity (OfflineService) and analytics.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:meta/meta.dart' show isTest;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:butlery/models/menu/menu_week_scope.dart';
import 'package:butlery/services/menu/usual_week_days.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/family/household_trip_service.dart';
import 'package:butlery/services/menu/menu_scoring.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/persistence_service.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/shopping/menu_shopping_links.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/shopping/two_week_pair_store.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/stock_lunch_fill.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/views/veckomeny_view.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';

import '../../helpers/fake_menu_wish_profile.dart';
import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/mock_factory.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/factories/user_profile_factory.dart';
import '../../infrastructure/mocks/production_mocks.dart';

const flowUserId = 'flow-user-1';

/// A Monday morning, so the whole week lies ahead and the distribution skips
/// no day (weekly_menu_plan_service.dart distributeFromGeneratedMenu).
final flowMonday = DateTime(2026, 9, 21, 8);

/// A widget test whose whole body runs on [flowMonday]. The week menu judges
/// the week on screen against the clock (Fyll i resten, Börja planera om), so
/// a tap made after the clock left [flowMonday] would see a week that has
/// ended.
@isTest
void testWidgetsOnMonday(
  String description,
  Future<void> Function(WidgetTester tester) body,
) => testWidgets(
  description,
  (tester) => withClock(Clock.fixed(flowMonday), () => body(tester)),
);

/// The plan repository, in memory. BUT-2215: [save] follows the lineage rule
/// of `firestore.rules` (`weekSaveBuiltOnStored`, and an unchanged
/// `createdAt`), and answers a refusal the way the Firebase repository does,
/// with a [WeekPlanConflictException] carrying the stored week. The recipe
/// scrub writes a new revision of each week it changes, as the Firebase one
/// does.
class MemoryPlanRepository implements WeeklyMenuPlanRepository {
  final Map<String, WeeklyMenuPlan> plans = {};
  final List<WeeklyMenuPlan> saves = [];

  /// Week reads, one per [fetchForWeek] call: the read baseline that menu
  /// changes are measured against.
  int fetches = 0;

  /// Thrown by every read while set, the way an unreachable Firestore read is.
  Object? fetchError;

  /// Thrown by every save while set, the way a refused write is.
  Object? saveError;

  @override
  Future<WeeklyMenuPlan?> fetchForWeek({
    required String userId,
    required DateTime weekStart,
  }) async {
    fetches++;
    final error = fetchError;
    if (error != null) throw error;
    return plans[IsoWeekUtils.weekIdFor(userId, weekStart)];
  }

  /// Box takes are not kept here; the week is what these flows read.
  @override
  Future<void> saveWithMealBoxTakes(
    WeeklyMenuPlan plan,
    List<MealBoxTake> takes,
  ) => save(plan);

  @override
  Future<void> save(WeeklyMenuPlan plan) async {
    final refusal = saveError;
    if (refusal != null) throw refusal;
    final stored = plans[plan.id];
    if (stored != null && !_builtOn(plan, stored)) {
      throw WeekPlanConflictException(stored);
    }
    saves.add(plan);
    plans[plan.id] = plan;
  }

  @override
  Future<int> deleteAllByUser(String userId) async => 0;

  @override
  Future<List<Map<String, dynamic>>> exportAllByUser(
    String userId, {
    int maxDocuments = 260,
  }) async => const [];

  @override
  Future<int> removeRecipeFromAllPlans({
    required String userId,
    required String recipeId,
  }) async {
    var changed = 0;
    for (final stored in plans.values.toList()) {
      if (stored.userId != userId) continue;
      final kept = stored.entries.where((e) => e.recipeId != recipeId).toList();
      if (kept.length == stored.entries.length) continue;
      final next = stored.copyWith(entries: kept).nextRevision();
      plans[next.id] = next;
      changed++;
    }
    return changed;
  }

  static bool _builtOn(WeeklyMenuPlan plan, WeeklyMenuPlan stored) {
    if (!plan.createdAt.isAtSameMomentAs(stored.createdAt)) return false;
    if (plan.revId == null) return true;
    return plan.revId != stored.revId && plan.baseRevId == stored.revId;
  }
}

/// MenuService at its generation edge. [next] is what the next generation
/// returns; [hold] keeps it running until the test completes it.
class HeldMenuService extends Mock implements MenuService {
  Map<String, List<Recipe>> next = const {};

  /// What the prompt reads as; null leaves the requested counts unknown.
  ParsedMenuRequest? parsed;
  Completer<void>? hold;
  int generations = 0;

  /// The scoring context the last generation was handed.
  MenuScoringContext? lastScoringContext;

  /// What the last generation was asked for: the view's hand-off to the view
  /// model, which the generated result cannot show.
  String? lastInput;
  MenuWeekScope? lastScope;

  @override
  Future<Map<String, List<Recipe>>> generateMenuFromPrompt(
    String input,
    List<Recipe> allRecipes, {
    Set<String> recentlyUsedRecipeIds = const {},
    MenuScoringContext scoringContext = MenuScoringContext.empty,
    MenuWeekScope? scope,
    String? onlyMeal,
  }) async {
    generations++;
    lastScoringContext = scoringContext;
    lastInput = input;
    lastScope = scope;
    final gate = hold;
    if (gate != null) await gate.future;
    return next;
  }

  @override
  Future<ParsedMenuRequest?> parsePrompt(
    String input, {
    MenuWeekScope? scope,
  }) async => parsed;
}

class _Users extends Mock implements UserService {
  _Users(this.profile);
  final UserProfile profile;

  @override
  UserProfile? get currentUserProfile => profile;
  @override
  String? get currentUserId => profile.uid;
  @override
  UserAllergenPreferences get allergenPreferences =>
      UserAllergenPreferences.defaults;
}

/// Connectivity the test can switch.
class FlowConnectivity extends ChangeNotifier implements OfflineService {
  bool online = true;

  void set({required bool online}) {
    this.online = online;
    notifyListeners();
  }

  @override
  bool get isOnline => online;
  @override
  bool get isInitialized => true;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A dinner the generator can return.
Recipe flowDinner(int n) => RecipeFactory.build(
  id: 'dinner-$n',
  title: 'Middag $n',
  mealType: 'Middag',
  ingredients: const ['1 gul lök'],
  instructions: const ['Laga.'],
);

/// The flows register what they use in [TestServiceLocator]; a service they
/// never register fails loudly when the generator asks for it.
MenuShoppingLinks _flowLinks() => MenuShoppingLinks(
  menuPlans: () => TestServiceLocator.get<WeeklyMenuPlanService>(),
  recipes: () => TestServiceLocator.get<UnifiedRecipeService>(),
  auth: () => TestServiceLocator.get<AuthRepository>(),
  pantry: () => TestServiceLocator.get<PantryService>(),
  shopping: () => TestServiceLocator.get<UnifiedShoppingService>(),
  analytics: () => TestServiceLocator.get<AnalyticsService>(),
);

class VeckomenyFlowHarness {
  late final MemoryPlanRepository repository;
  late final HeldMenuService menu;
  late final WeeklyMenuPlanService planService;
  late final TwoWeekPairStore weekPairs;
  late final UserProfile user;
  late final MockUnifiedRecipeService _recipes;
  final FlowConnectivity connectivity = FlowConnectivity();

  /// The saved wishes and last week's wish; seed before the view is pumped.
  late FakeMenuWishProfile wishProfile;

  /// Registers every seam. Call from setUp.
  ///
  /// [readDislikes] stands in for the household roster read: memberId → what
  /// that member dislikes. Left out, nobody dislikes anything.
  ///
  /// [weekRepository] puts something in front of [repository], such as the
  /// household router; left out, the service reads [repository] directly.
  ///
  /// [householdTrips] is the trip service the view model and the trip sheet
  /// use (hushållet del 5b); left out, the view model has none.
  ///
  /// [rules] are the fixed days on the profile; [menu] does not read them.
  ///
  /// [mealAllergens] gives the calendar the household's allergies and who is
  /// away, as production does; the test registers the household.
  Future<void> setUp({
    List<Recipe>? library,
    Future<Map<String, Set<String>>> Function()? readDislikes,
    StockLunchFill stockLunchFill = const StockLunchFill(),
    WeeklyMenuPlanRepository Function(MemoryPlanRepository own)? weekRepository,
    HouseholdTripService? householdTrips,
    List<RecurringDayRule> rules = const [],
    bool mealAllergens = false,
  }) async {
    SharedPreferences.setMockInitialValues({});
    weekPairs = TwoWeekPairStore(
      await SharedPreferences.getInstance(),
      () => flowUserId,
    );
    await TestServiceLocator.initialize();
    prod.ServiceLocator.initialize(DIContainer());

    // The signed-in account: the services' auth pre-flight reads it
    // (lib/core/base/base_service.dart _isAuthenticated).
    TestServiceLocator.registerMock<AuthRepository>(
      MockFactory.createAuthRepository(
        isAuthenticated: true,
        userId: flowUserId,
      ),
    );
    // Settings read and empty: the menu filters by nothing (BUT-2085). Left
    // unmerged, the generator would apply the common-allergen floor with
    // UNKNOWN shut and drop every untagged flow recipe.
    user = UserProfileFactory.build(
      uid: flowUserId,
    ).copyWith(settingsMerged: true, recurringDayRules: rules);
    final users = _Users(user);
    TestServiceLocator.registerMock<UserService>(users);
    wishProfile = FakeMenuWishProfile(base: user);
    TestServiceLocator.registerMock<OwnProfileReader>(wishProfile);
    TestServiceLocator.registerMock<OwnProfileEditor>(wishProfile);
    TestServiceLocator.registerMock<UsualWeekDays>(
      UsualWeekDays(currentUserId: () => flowUserId),
    );

    final recipes = _recipes = MockUnifiedRecipeService()
      ..setRecipeState(
        recipes: library ?? [for (var i = 1; i <= 6; i++) flowDinner(i)],
        isInitialized: true,
        currentUserId: flowUserId,
      );
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipes);

    menu = HeldMenuService();
    TestServiceLocator.registerMock<MenuService>(menu);

    final analytics = MockAnalyticsService();
    when(
      () => analytics.logMenuGenerationStarted(
        promptLength: any(named: 'promptLength'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => analytics.logMenuGenerated(
        recipeCount: any(named: 'recipeCount'),
        method: any(named: 'method'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => analytics.logMenuGenerationFailed(
        errorCode: any(named: 'errorCode'),
        errorMessage: any(named: 'errorMessage'),
      ),
    ).thenAnswer((_) async {});
    TestServiceLocator.registerMock<AnalyticsService>(analytics);

    TestServiceLocator.registerMock<OfflineService>(connectivity);
    TestServiceLocator.registerMock<PersistenceService>(PersistenceService());

    repository = MemoryPlanRepository();
    planService = WeeklyMenuPlanService(
      repository: weekRepository?.call(repository) ?? repository,
      userService: users,
    );
    TestServiceLocator.registerMock<WeeklyMenuPlanService>(planService);
    TestServiceLocator.registerFactory<WeeklyMenuPlanViewModel>(
      () => WeeklyMenuPlanViewModel(
        service: planService,
        recipeService: recipes,
        shoppingListGenerator: MenuShoppingListGenerator(links: _flowLinks()),
        weekPairs: weekPairs,
        readDislikes: readDislikes,
        stockLunchFill: stockLunchFill,
        householdTrips: householdTrips,
        allergenScope: mealAllergens
            ? MealAllergenScope.resolveFromLocator
            : null,
        allergenScopeOn: mealAllergens
            ? MealAllergenScope.isOnFromLocator
            : null,
      ),
    );
    // The trip sheet takes the service from the locator; the generated
    // fallback there is an unstubbed mock.
    if (householdTrips != null) {
      TestServiceLocator.registerMock<HouseholdTripService>(householdTrips);
    }
  }

  /// A calendar view model over the same service and recipes the view gets.
  WeeklyMenuPlanViewModel buildPlanViewModel({
    Future<Map<String, Set<String>>> Function()? readDislikes,
  }) => WeeklyMenuPlanViewModel(
    service: planService,
    recipeService: _recipes,
    shoppingListGenerator: MenuShoppingListGenerator(links: _flowLinks()),
    readDislikes: readDislikes,
  );

  Future<void> tearDown() async {
    await TestServiceLocator.reset();
    prod.ServiceLocator.reset();
  }

  /// A saved week with [count] dinners in it, for this Monday's week.
  void seedWeek(int count) {
    final weekStart = IsoWeekUtils.weekStartOf(flowMonday);
    final plan = WeeklyMenuPlan(
      id: IsoWeekUtils.weekIdFor(flowUserId, weekStart),
      userId: flowUserId,
      weekStartDate: weekStart,
      entries: [
        for (var i = 0; i < count; i++)
          WeeklyMenuPlanEntry(
            id: 'saved-$i',
            day: DayOfWeek.values[i],
            slot: MealSlot.middag,
            recipeId: 'saved-recipe-$i',
            recipeTitle: 'Sparad $i',
          ),
      ],
      createdAt: flowMonday,
      updatedAt: flowMonday,
    );
    repository.plans[plan.id] = plan;
  }

  /// Pumps the week menu on a phone.
  Future<void> pump(
    WidgetTester tester, {
    ThemeData? theme,
    Widget home = const VeckomenyView(),
  }) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: theme ?? AppTheme.lightTheme,
        locale: const Locale('sv'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: home,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  /// Opens the wish box by tapping the field, as a user does.
  Future<void> openWish(WidgetTester tester) async {
    await tester.tap(find.byType(TextField).first);
    await tester.pumpAndSettle();
  }

  /// The button that starts a generation: the opened box's when the field
  /// is open, else the footer's.
  Finder get generateButton {
    const wish = ValueKey('test-veckomeny-wish-generate');
    return find.descendant(
      of: find.byKey(
        find.byKey(wish).evaluate().isNotEmpty
            ? wish
            : const ValueKey('test-veckomeny-generate'),
      ),
      matching: find.byType(HeroButton),
    );
  }

  /// Taps a ready-made wish chip; the row scrolls sideways, so the chip may
  /// first have to be brought into view.
  Future<void> tapChip(WidgetTester tester, Finder chip) async {
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
    await tester.tap(chip);
  }

  /// Writes a prompt and taps Generera.
  Future<void> generate(WidgetTester tester, String prompt) async {
    await tester.enterText(find.byType(TextField).first, prompt);
    await tester.pump();
    // The opened box's button scales in with the page's floating slot.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(generateButton);
    await tester.pump();
  }
}
