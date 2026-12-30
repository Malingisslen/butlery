/// BUT-956 + BUT-1234: menu→shopping-list GENERATION orchestration contract.
///
/// The pure aggregation math is pinned in `menu_shopping_aggregator_test.dart`
/// — this file pins what the GENERATOR adds on top: one list per ISO week
/// identified by the `generatedForWeek` marker (BUT-1234 — lookup by name was
/// the BUT-956 V1 contract and was deliberately replaced), idempotent
/// regeneration into the marked list even after a user rename, hands-off
/// treatment of identically named UNMARKED user lists, bought-status survival
/// across regeneration (keyed by the SAME Swedish normalization as the
/// aggregation), honest degradation when plan recipes can't be resolved, and
/// the `nothingToGenerate` sentinel for an empty week (null is reserved for
/// FAILURE — the view shows different copy for each).
///
/// Scaffolding note: the generator resolves all three services via
/// `ServiceLocator.get` at call time, and `executeServiceOperation`'s
/// auth pre-flight reads `AuthRepository.currentUserId` directly — the
/// default test registration is UNAUTHENTICATED, which silently returns
/// null (knowledge entry 2026-06-10). Every non-null assertion below carries
/// a loud `reason:` so that trap fails honestly — doubly load-bearing now
/// that null is the documented failure signal.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/models/account/user_consent.dart';
import 'package:butlery/repositories/interfaces/analytics_repository.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/account/consent_service.dart';
import 'package:butlery/services/analytics/trackers/shopping_events_tracker.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/menu/household_week_removed_people.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/shopping/week_list_follow_notice.dart';
import 'package:butlery/services/shopping/week_list_follower.dart';
import 'package:butlery/services/shopping/week_list_reconciler.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';

import 'package:butlery/services/shopping/menu_shopping_links.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import 'personal_merge_stub.dart';

class _MockWeeklyMenuPlanService extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();
}

class _MockPantryService extends Mock implements PantryService {}

class _MockAnalyticsService extends Mock implements AnalyticsService {}

class _MockAnalyticsRepository extends Mock implements AnalyticsRepository {}

class _MockConsentService extends Mock implements ConsentService {}

const _testUserId = 'test-user-123';

/// P6-U02 (PQ-11 = A): a pantry row with an amount, or none ([quantity]
/// null = "har hemma, vet inte hur mycket").
PantryItem _pantryItem(
  String name, {
  double? quantity,
  String unit = 'st',
  DateTime? expiryDate,
  bool isStaple = false,
  int daysAgo = 1,
}) => PantryItem(
  id: 'pantry-$name',
  ingredientName: name,
  quantity: quantity,
  unit: unit,
  location: PantryLocation.pantry,
  // Bought yesterday unless told otherwise (BUT-2491).
  addedAt: clock.now().subtract(Duration(days: daysAgo)),
  expiryDate: expiryDate,
  isStaple: isStaple,
);

/// 2026-06-10 is a Wednesday in ISO week 24 — the expected list name and
/// week marker are asserted as LITERALS so this suite independently pins the
/// name format, the marker format, and the week computation (no tautological
/// re-derivation via IsoWeekUtils in the assertions). The name comes from
/// `AppLocale.current`, which defaults to Swedish in unit tests.
final _date = DateTime(2026, 6, 10);
const _expectedListName = 'Inköpslista vecka 24';
const _expectedWeekKey = '2026-W24';

Recipe _recipe(String id, List<RecipeIngredient> entries) => Recipe(
  core: RecipeCore(
    id: id,
    title: id,
    description: '',
    ingredients: entries.map((e) => e.raw).toList(),
    structuredIngredients: entries,
    instructions: const ['x'],
    mealType: 'Middag',
  ),
  type: RecipeType.personal,
);

WeeklyMenuPlan _plan(List<String> recipeIds) => WeeklyMenuPlan(
  id: 'plan-1',
  userId: _testUserId,
  weekStartDate: IsoWeekUtils.weekStartOf(_date),
  entries: [
    for (final (i, recipeId) in recipeIds.indexed)
      WeeklyMenuPlanEntry(
        id: 'entry-$i',
        day: DayOfWeek.values[i % 7],
        slot: MealSlot.middag,
        recipeId: recipeId,
        recipeTitle: recipeId,
      ),
  ],
  createdAt: DateTime(2026, 6, 8),
  updatedAt: DateTime(2026, 6, 8),
);

// BUT-1613: explicit-entry plan builder so tests can place the SAME recipe at
// two (day, slot) cells and attach per-slot presence — the two things the
// presence-scaling contract turns on.
WeeklyMenuPlanEntry _entry(String recipeId, DayOfWeek day, MealSlot slot) =>
    WeeklyMenuPlanEntry(
      id: 'e-${day.name}-${slot.name}-$recipeId',
      day: day,
      slot: slot,
      recipeId: recipeId,
      recipeTitle: recipeId,
    );

WeeklyMenuPlan _planWith(
  List<WeeklyMenuPlanEntry> entries, {
  Map<DayOfWeek, Map<MealSlot, List<String>>> presenceBySlot = const {},
  Map<DayOfWeek, Map<MealSlot, int>> eaterCounts = const {},
}) => WeeklyMenuPlan(
  id: 'plan-1',
  userId: _testUserId,
  weekStartDate: IsoWeekUtils.weekStartOf(_date),
  entries: entries,
  createdAt: DateTime(2026, 6, 8),
  updatedAt: DateTime(2026, 6, 8),
  presenceBySlot: presenceBySlot,
  eaterCounts: eaterCounts,
);

// BUT-1613: recipe carrying an authored serving count, the denominator of the
// presence factor. `portions: null` models a recipe that can't form a ratio.
Recipe _recipeWithPortions(
  String id,
  int? portions,
  List<RecipeIngredient> entries,
) => Recipe(
  core: RecipeCore(
    id: id,
    title: id,
    description: '',
    ingredients: entries.map((e) => e.raw).toList(),
    structuredIngredients: entries,
    instructions: const ['x'],
    mealType: 'Middag',
    portions: portions,
  ),
  type: RecipeType.personal,
);

UnifiedShoppingList _list(
  String id,
  String name, {
  List<UnifiedShoppingItem> items = const [],
  String? generatedForWeek,
  List<String>? menuItemIds,
}) => UnifiedShoppingList(
  id: id,
  name: name,
  ownerId: _testUserId,
  ownerDisplayName: 'Test',
  items: items,
  generatedForWeek: generatedForWeek,
  menuItemIds: menuItemIds,
);

WeeklyMenuPlanRead _read(WeeklyMenuPlan plan) =>
    WeeklyMenuPlanRead(plan: plan, readFailed: false);

void main() {
  late _MockWeeklyMenuPlanService menuService;
  late MockUnifiedRecipeService recipeService;
  late MockUnifiedShoppingService shoppingService;
  late _MockPantryService pantryService;
  late MenuShoppingListGenerator generator;
  late MenuShoppingLinks links;

  /// BUT-2140: every list the merge wrote, through the in-memory stub of
  /// [UnifiedShoppingService.applyPersonalMerge].
  late List<UnifiedShoppingList> writes;

  /// BUT-1681: every analytics event the generation emitted, as
  /// (name, parameters). The count is as load-bearing as the content — the
  /// reverted first attempt fired one per generated line.
  late List<(String, Map<String, Object>?)> loggedEvents;

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
    registerFallbackValue(ConsentPurpose.analytics);
    registerFallbackValue(
      UnifiedShoppingList(
        name: 'fallback',
        ownerId: 'x',
        ownerDisplayName: 'x',
      ),
    );
    registerPersonalMergeFallbacks();
  });

  setUp(() async {
    await BaseUnitTest.setupUnit();
    await TestServiceLocator.initialize();

    // executeServiceOperation's auth pre-flight — default registry is
    // unauthenticated and would silently return null (the false-"never ran"
    // trap).
    final authRepo = MockFactory.createAuthRepository(
      isAuthenticated: true,
      userId: _testUserId,
    );
    TestServiceLocator.registerMock<AuthRepository>(authRepo);

    menuService = _MockWeeklyMenuPlanService();
    recipeService = MockUnifiedRecipeService();
    shoppingService = MockUnifiedShoppingService();
    pantryService = _MockPantryService();
    // P6-U02: an empty pantry by default, read from the stream so a failed
    // read can be told from an empty pantry; the pantry tests override this.
    when(
      () => pantryService.watchAll(any()),
    ).thenAnswer((_) => Stream.value(const <PantryItem>[]));
    // Different instances than the ones handed to the generator: a generator
    // that went back to the locator would read these and the stubs on the
    // injected mocks would never answer.
    TestServiceLocator.registerMock<WeeklyMenuPlanService>(
      _MockWeeklyMenuPlanService(),
    );
    TestServiceLocator.registerMock<UnifiedRecipeService>(
      MockUnifiedRecipeService(),
    );
    TestServiceLocator.registerMock<UnifiedShoppingService>(
      MockUnifiedShoppingService(),
    );
    TestServiceLocator.registerMock<PantryService>(_MockPantryService());

    // BUT-1681: a real ShoppingEventsTracker over a mock repository, so the
    // assertions read the parameters production would actually send. Consent
    // must be granted explicitly — BaseTracker fails closed without it.
    loggedEvents = [];
    final analyticsRepo = _MockAnalyticsRepository();
    when(
      () => analyticsRepo.logEvent(
        name: any(named: 'name'),
        parameters: any(named: 'parameters'),
      ),
    ).thenAnswer((invocation) async {
      loggedEvents.add((
        invocation.namedArguments[#name] as String,
        invocation.namedArguments[#parameters] as Map<String, Object>?,
      ));
    });
    final consent = _MockConsentService();
    when(() => consent.hasConsent(any())).thenAnswer((_) async => true);
    final tracker = ShoppingEventsTracker(repository: analyticsRepo)
      ..setConsentService(consent);
    final analytics = _MockAnalyticsService();
    when(() => analytics.shopping).thenReturn(tracker);
    TestServiceLocator.registerMock<AnalyticsService>(analytics);

    // P6-U02: the merged list becomes the active one, so the shopping view
    // opens on it.
    when(
      () => shoppingService.setActiveList(any()),
    ).thenAnswer((_) async => true);
    when(() => shoppingService.deleteList(any())).thenAnswer((_) async => true);
    writes = [];
    stubPersonalMerge(shoppingService, writes);

    links = MenuShoppingLinks(
      menuPlans: () => menuService,
      recipes: () => recipeService,
      auth: () => authRepo,
      pantry: () => pantryService,
      shopping: () => shoppingService,
      analytics: () => analytics,
    );
    generator = MenuShoppingListGenerator(links: links);
  });

  tearDown(() async {
    BaseUnitTest.resetMocks();
    await TestServiceLocator.reset();
  });

  // Two recipes sharing mjöl (dl) so the generated items prove the RESOLVED
  // recipes reached the aggregator (3 dl summed), plus ägg as a second line.
  void seedTwoRecipePlan() {
    when(
      () => menuService.readWeek(any()),
    ).thenAnswer((_) async => _read(_plan(['r1', 'r2'])));
    recipeService.setRecipeState(
      recipes: [
        _recipe('r1', const [
          RecipeIngredient(
            amount: 2,
            unit: 'dl',
            name: 'mjöl',
            raw: '2 dl mjöl',
          ),
        ]),
        _recipe('r2', const [
          RecipeIngredient(
            amount: 1,
            unit: 'dl',
            name: 'mjöl',
            raw: '1 dl mjöl',
          ),
          RecipeIngredient(amount: 3, unit: 'st', name: 'ägg', raw: '3 ägg'),
        ]),
      ],
      isInitialized: true,
    );
  }

  UnifiedShoppingList capturedUpdate() => writes.single;

  // BUT-1613 harness: empty list collection → create → update, so a fresh
  // week generates into "new-list-1". Presence-scaling tests only care about
  // the WRITTEN items, so this hides the create/update plumbing.
  void seedFreshListCreation() {
    shoppingService.setShoppingState(lists: [], personalLists: []);
    when(
      () => shoppingService.createPersonalList(
        any(),
        items: any(named: 'items'),
      ),
    ).thenAnswer((_) async {
      shoppingService.setShoppingState(
        lists: [_list('new-list-1', _expectedListName)],
        personalLists: [_list('new-list-1', _expectedListName)],
      );
      return 'new-list-1';
    });
    // A test may reset the mocks and seed again for a second run.
    writes.clear();
    stubPersonalMerge(shoppingService, writes);
  }

  Map<String, UnifiedShoppingItem> writtenByName() => {
    for (final i in capturedUpdate().items) i.name: i,
  };

  group('MenuShoppingListGenerator (BUT-956)', () {
    test('absent week list: creates "Inköpslista v.NN" and writes the '
        'aggregated items into it', () async {
      // Proves: first generation of a week creates the named list and the
      // items the user sees are the cross-recipe aggregation.
      seedTwoRecipePlan();
      shoppingService.setShoppingState(lists: [], personalLists: []);
      when(
        () => shoppingService.createPersonalList(
          any(),
          items: any(named: 'items'),
        ),
      ).thenAnswer((_) async {
        // Mirror production: after creation the service's list cache holds
        // the new (empty) list, which the generator re-reads to update.
        shoppingService.setShoppingState(
          lists: [_list('new-list-1', _expectedListName)],
          personalLists: [_list('new-list-1', _expectedListName)],
        );
        return 'new-list-1';
      });

      final result = await generator.generateForWeek(_date);

      expect(
        result,
        isNotNull,
        reason:
            'generation must run — a null here usually means the '
            'auth pre-flight silently short-circuited',
      );
      expect(result!.listId, 'new-list-1');
      expect(result.listName, _expectedListName);
      expect(result.recipeCount, 2);
      expect(result.unresolvedRecipes, 0);

      verify(
        () => shoppingService.createPersonalList(
          _expectedListName,
          items: any(named: 'items'),
        ),
      ).called(1);

      final written = capturedUpdate();
      expect(written.id, 'new-list-1');
      expect(
        written.generatedForWeek,
        _expectedWeekKey,
        reason:
            'BUT-1234: a freshly created week list must carry the '
            'generatedForWeek marker so the next regeneration finds it '
            'even if the user renames it',
      );
      final byName = {for (final i in written.items) i.name: i};
      expect(byName.keys, containsAll(['mjöl', 'ägg']));
      expect(
        byName['mjöl']!.amount,
        3,
        reason: '2 dl + 1 dl across the two plan recipes must arrive summed',
      );
      expect(byName['mjöl']!.unit, 'dl');
      expect(byName['ägg']!.amount, 3);
      expect(result.itemCount, written.items.length);
    });

    test(
      'idempotent regeneration: existing week list is updated in place, '
      'never duplicated; a row the week wrote and nobody touched is taken '
      'off, your own rows kept (PQ-10 = A), and a second run adds nothing',
      () async {
        // Proves: re-running the week for the same week targets the existing
        // MARKED list (no "Inköpslista v.24 (2)" pile-up). The rows an earlier
        // merge put there are replaced; a row the user typed is always kept
        seedTwoRecipePlan();
        final stale = WeekListReconciler.stamp([
          UnifiedShoppingItem(
            id: 'stale-row',
            name: 'gammal vara',
            amount: 1,
            unit: 'st',
          ),
        ], ShoppingRowOrigin.plan).single;
        final own = UnifiedShoppingItem(
          id: 'own-row',
          name: 'egen vara',
          amount: 1,
          unit: 'st',
        );
        final existing = _list(
          'existing-1',
          _expectedListName,
          generatedForWeek: _expectedWeekKey,
          items: [stale, own],
          menuItemIds: const ['stale-row'],
        );
        shoppingService.setShoppingState(
          lists: [existing],
          personalLists: [existing],
        );

        final result = await generator.generateForWeek(_date);

        expect(
          result,
          isNotNull,
          reason: 'regeneration must run against the existing list',
        );
        expect(result!.listId, 'existing-1');
        verifyNever(
          () => shoppingService.createPersonalList(
            any(),
            items: any(named: 'items'),
          ),
        );

        final written = capturedUpdate();
        expect(written.id, 'existing-1');
        expect(
          written.items.map((i) => i.name),
          isNot(contains('gammal vara')),
          reason: 'a row an earlier merge put there is replaced',
        );
        expect(
          written.items.map((i) => i.id),
          contains('own-row'),
          reason: 'PQ-10 = A: your own rows are always kept',
        );
        expect(written.items.map((i) => i.name), containsAll(['mjöl', 'ägg']));
        expect(
          written.menuItemIds,
          isNot(contains('own-row')),
          reason: 'the kept row stays yours: identity by id, never by name',
        );

        final rowCount = written.items.length;
        final second = await generator.generateForWeek(_date);

        expect(second!.itemCount, 0, reason: 'nothing left to add');
        expect(writes.last.items, hasLength(rowCount));
        expect(
          writes.last.items.map((i) => i.id),
          unorderedEquals(written.items.map((i) => i.id)),
          reason: 'the same rows, not a second copy',
        );
      },
    );

    test('BUT-1234: a RENAMED generated list is still found via its '
        'generatedForWeek marker and regenerated in place', () async {
      // Proves: lookup is by marker, not name. The user renaming
      // "Inköpslista v.24" to "veckans mat" must not cause a duplicate
      // marker-less "Inköpslista v.24" to spawn next regeneration.
      seedTwoRecipePlan();
      final renamed = _list(
        'renamed-1',
        'veckans mat', // user renamed it — nothing like the generated name
        generatedForWeek: _expectedWeekKey,
      );
      shoppingService.setShoppingState(
        lists: [renamed],
        personalLists: [renamed],
      );

      final result = await generator.generateForWeek(_date);

      expect(
        result,
        isNotNull,
        reason: 'regeneration must run against the renamed marked list',
      );
      expect(result!.listId, 'renamed-1');
      expect(
        result.listName,
        'veckans mat',
        reason:
            'the snackbar must echo the name the user actually sees, '
            'not the default generated name',
      );
      verifyNever(
        () => shoppingService.createPersonalList(
          any(),
          items: any(named: 'items'),
        ),
      );
      expect(capturedUpdate().id, 'renamed-1');
    });

    test('BUT-1234: a user list coincidentally named "Inköpslista v.NN" but '
        'WITHOUT the marker is never touched — a new marked list is created '
        'alongside it', () async {
      // Proves: name collision alone does not make a list the generator's
      // target. The user's own list (and its items) must survive untouched;
      // the duplicate name is the documented acceptable cost.
      seedTwoRecipePlan();
      final userList = _list(
        'user-list-1',
        _expectedListName, // same name, no generatedForWeek marker
        items: [
          UnifiedShoppingItem(name: 'användarens vara', amount: 1, unit: 'st'),
        ],
      );
      shoppingService.setShoppingState(
        lists: [userList],
        personalLists: [userList],
      );
      when(
        () => shoppingService.createPersonalList(
          any(),
          items: any(named: 'items'),
        ),
      ).thenAnswer((_) async {
        shoppingService.setShoppingState(
          lists: [userList, _list('new-list-1', _expectedListName)],
          personalLists: [userList, _list('new-list-1', _expectedListName)],
        );
        return 'new-list-1';
      });

      final result = await generator.generateForWeek(_date);

      expect(
        result,
        isNotNull,
        reason: 'an unmarked name-collision must not abort generation',
      );
      expect(
        result!.listId,
        'new-list-1',
        reason: 'generation must target a NEW list, not the user\'s',
      );
      verify(
        () => shoppingService.createPersonalList(
          _expectedListName,
          items: any(named: 'items'),
        ),
      ).called(1);

      final written = capturedUpdate();
      expect(
        written.id,
        'new-list-1',
        reason:
            'the only write must hit the new list — the user\'s '
            'identically named list stays untouched',
      );
      expect(written.generatedForWeek, _expectedWeekKey);
    });

    test('BUT-1234: a list marked for a DIFFERENT week is never hijacked — '
        'generating a new week creates a new list', () async {
      // Proves: lookup matches the marker VALUE, not mere marker presence.
      // A regression to "find any generated list" would overwrite last
      // week's list every time a new week is generated.
      seedTwoRecipePlan();
      final lastWeek = _list(
        'last-week-1',
        'Inköpslista vecka 23',
        generatedForWeek: '2026-W23',
        items: [
          UnifiedShoppingItem(
            name: 'förra veckans vara',
            amount: 1,
            unit: 'st',
          ),
        ],
      );
      shoppingService.setShoppingState(
        lists: [lastWeek],
        personalLists: [lastWeek],
      );
      when(
        () => shoppingService.createPersonalList(
          any(),
          items: any(named: 'items'),
        ),
      ).thenAnswer((_) async {
        shoppingService.setShoppingState(
          lists: [lastWeek, _list('new-list-1', _expectedListName)],
          personalLists: [lastWeek, _list('new-list-1', _expectedListName)],
        );
        return 'new-list-1';
      });

      final result = await generator.generateForWeek(_date);

      expect(result, isNotNull);
      expect(
        result!.listId,
        'new-list-1',
        reason:
            'a marker for another week must not make a list the '
            'generation target',
      );
      verify(
        () => shoppingService.createPersonalList(
          _expectedListName,
          items: any(named: 'items'),
        ),
      ).called(1);

      final written = capturedUpdate();
      expect(
        written.id,
        'new-list-1',
        reason:
            'the only write must hit the new list — last week\'s '
            'list must receive no write',
      );
      expect(written.generatedForWeek, _expectedWeekKey);
    });

    test('bought-status survives regeneration by name+unit; new lines '
        'default to not bought', () async {
      // Proves: ticking off "mjöl" in the store, then regenerating the week,
      // does not resurrect it as unbought — while genuinely new lines start
      // unbought.
      seedTwoRecipePlan();
      final existing = _list(
        'existing-1',
        _expectedListName,
        generatedForWeek: _expectedWeekKey,
        items: [
          UnifiedShoppingItem(
            id: 'old-mjol',
            name: 'mjöl',
            amount: 2,
            unit: 'dl',
            bought: true,
          ),
        ],
        menuItemIds: const ['old-mjol'],
      );
      shoppingService.setShoppingState(
        lists: [existing],
        personalLists: [existing],
      );

      final result = await generator.generateForWeek(_date);

      expect(
        result,
        isNotNull,
        reason: 'regeneration must reach the merge write',
      );
      final written = capturedUpdate();
      final byName = {for (final i in written.items) i.name: i};
      expect(
        byName['mjöl']!.bought,
        isTrue,
        reason:
            'matching name+unit must carry the bought flag across '
            'regeneration',
      );
      expect(
        byName['ägg']!.bought,
        isFalse,
        reason: 'a line absent from the previous list starts unbought',
      );
    });

    test('bought-status survives a display-casing/diacritic flip between '
        'runs (normalized key, not toLowerCase)', () async {
      // Proves: the bought key uses the SAME SwedishCharacterNormalizer as
      // the aggregation key. Display names keep first-seen casing, so last
      // week's list can say "Mjöl" while this week's recipes spell it
      // "mjol" — a plain toLowerCase key ('mjöl|dl' vs 'mjol|dl') would
      // silently reset bought-status in exactly the regeneration scenario
      // the preservation exists for.
      when(
        () => menuService.readWeek(any()),
      ).thenAnswer((_) async => _read(_plan(['r1'])));
      recipeService.setRecipeState(
        recipes: [
          _recipe('r1', const [
            RecipeIngredient(
              amount: 2,
              unit: 'dl',
              name: 'mjol',
              raw: '2 dl mjol',
            ),
          ]),
        ],
        isInitialized: true,
      );
      final existing = _list(
        'existing-1',
        _expectedListName,
        generatedForWeek: _expectedWeekKey,
        items: WeekListReconciler.stamp([
          UnifiedShoppingItem(
            id: 'old-mjol',
            name: 'Mjöl',
            amount: 2,
            unit: 'dl',
            bought: true,
          ),
        ], ShoppingRowOrigin.plan),
        menuItemIds: const ['old-mjol'],
      );
      shoppingService.setShoppingState(
        lists: [existing],
        personalLists: [existing],
      );

      final result = await generator.generateForWeek(_date);

      expect(
        result,
        isNotNull,
        reason: 'regeneration must reach the merge write',
      );
      final written = capturedUpdate();
      expect(
        written.items,
        hasLength(1),
        reason: '"mjol" is the same ingredient as "Mjöl": no second row',
      );
      expect(written.items.single.id, 'old-mjol');
      expect(
        written.items.single.bought,
        isTrue,
        reason:
            '"Mjöl" ticked off last run must stay ticked when the '
            'fresh aggregation spells it "mjol"',
      );
    });

    test('bought-status survives when the old row spells the unit differently '
        'from the fresh canonical one', () async {
      // Proves: a row ticked off under "matsked" (how older lists stored it,
      // before rows carried their origin) is still recognised against the
      // fresh "msk" row: it is taken over as the week's row, stays ticked and
      // no second row is added beside it.
      when(
        () => menuService.readWeek(any()),
      ).thenAnswer((_) async => _read(_plan(['r1'])));
      recipeService.setRecipeState(
        recipes: [
          _recipe('r1', const [
            RecipeIngredient(
              amount: 1,
              unit: 'msk',
              name: 'salt',
              raw: '1 msk salt',
            ),
          ]),
        ],
        isInitialized: true,
      );
      final existing = _list(
        'existing-1',
        _expectedListName,
        generatedForWeek: _expectedWeekKey,
        items: [
          UnifiedShoppingItem(
            id: 'old-salt',
            name: 'salt',
            amount: 1,
            unit: 'matsked',
            bought: true,
          ),
        ],
        menuItemIds: const ['old-salt'],
      );
      shoppingService.setShoppingState(
        lists: [existing],
        personalLists: [existing],
      );

      final result = await generator.generateForWeek(_date);

      expect(
        result,
        isNotNull,
        reason: 'regeneration must reach the merge write',
      );
      final written = capturedUpdate();
      expect(written.items, hasLength(1));
      expect(written.items.single.id, 'old-salt');
      expect(written.items.single.generatedFrom, 'plan');
      expect(written.items.single.bought, isTrue);
    });

    test('unresolved plan recipe: counted in the result, list still '
        'generated from the rest', () async {
      // Proves: a deleted/uncached recipe on the plan degrades honestly —
      // the list is built from what resolved, and the gap is surfaced so the
      // snackbar can tell the truth.
      when(
        () => menuService.readWeek(any()),
      ).thenAnswer((_) async => _read(_plan(['r1', 'r-deleted'])));
      recipeService.setRecipeState(
        recipes: [
          _recipe('r1', const [
            RecipeIngredient(
              amount: 2,
              unit: 'dl',
              name: 'mjöl',
              raw: '2 dl mjöl',
            ),
          ]),
        ],
        isInitialized: true,
      );
      shoppingService.setShoppingState(lists: [], personalLists: []);
      when(
        () => shoppingService.createPersonalList(
          any(),
          items: any(named: 'items'),
        ),
      ).thenAnswer((_) async {
        shoppingService.setShoppingState(
          lists: [_list('new-list-1', _expectedListName)],
          personalLists: [_list('new-list-1', _expectedListName)],
        );
        return 'new-list-1';
      });

      final result = await generator.generateForWeek(_date);

      expect(
        result,
        isNotNull,
        reason: 'one unresolved recipe must not abort generation',
      );
      expect(result!.unresolvedRecipes, 1);
      expect(result.recipeCount, 1);

      final written = capturedUpdate();
      expect(
        written.items.map((i) => i.name),
        ['mjöl'],
        reason: 'list is generated from the recipes that DID resolve',
      );
    });

    test('empty plan: returns the nothingToGenerate sentinel and '
        'creates/writes nothing', () async {
      // Proves: an unplanned week is a quiet no-op — no empty "Inköpslista
      // v.NN" husk appears in the user's list collection — and the view can
      // tell "nothing planned" (sentinel) apart from "generation failed"
      // (null), which carry different user-facing messages.
      when(() => menuService.readWeek(any())).thenAnswer(
        (_) async =>
            _read(WeeklyMenuPlan.empty(userId: _testUserId, date: _date)),
      );
      shoppingService.setShoppingState(lists: [], personalLists: []);

      final result = await generator.generateForWeek(_date);

      expect(
        result,
        isNotNull,
        reason:
            'an empty plan is NOT a failure — null is reserved for '
            'the error path',
      );
      expect(result!.isEmptyPlan, isTrue);
      verifyNever(
        () => shoppingService.createPersonalList(
          any(),
          items: any(named: 'items'),
        ),
      );
      expect(writes, isEmpty);
      verifyNever(() => shoppingService.updateList(any()));
    });

    test('FAILED read: returns null, never the nothingToGenerate sentinel '
        '(BUT-1962)', () async {
      // The pair that matters is this test and the one directly above it: same
      // stubs, same empty-looking week, and the ONLY difference is whether the
      // read answered. Before BUT-1962 both landed on the sentinel, so a week
      // the app never managed to read was reported to the user as "you have
      // nothing planned".
      when(() => menuService.readWeek(any())).thenAnswer(
        (_) async => WeeklyMenuPlanRead(
          plan: WeeklyMenuPlan.empty(userId: _testUserId, date: _date),
          readFailed: true,
        ),
      );
      shoppingService.setShoppingState(lists: [], personalLists: []);

      final result = await generator.generateForWeek(_date);

      expect(
        result,
        isNull,
        reason:
            'null is the failure channel the view renders as '
            '"Kunde inte skapa inköpslistan"',
      );
      verifyNever(
        () => shoppingService.createPersonalList(
          any(),
          items: any(named: 'items'),
        ),
      );
      expect(writes, isEmpty);
      verifyNever(() => shoppingService.updateList(any()));
    });

    test('plan whose every recipe is unresolvable degrades to '
        'nothingToGenerate without touching any list', () async {
      // Proves: the second sentinel branch — entries exist but none resolve
      // (all deleted/uncached). Generating an empty husk list here would be
      // worse than doing nothing; failing (null) would show the wrong copy.
      when(
        () => menuService.readWeek(any()),
      ).thenAnswer((_) async => _read(_plan(['r-gone-1', 'r-gone-2'])));
      recipeService.setRecipeState(recipes: [], isInitialized: true);
      shoppingService.setShoppingState(lists: [], personalLists: []);

      final result = await generator.generateForWeek(_date);

      expect(
        result,
        isNotNull,
        reason: 'unresolvable plan recipes must degrade, not fail',
      );
      expect(result!.isEmptyPlan, isTrue);
      verifyNever(
        () => shoppingService.createPersonalList(
          any(),
          items: any(named: 'items'),
        ),
      );
      expect(writes, isEmpty);
      verifyNever(() => shoppingService.updateList(any()));
    });

    test('a line stating no amount lands with no number shown', () async {
      // The generator maps the aggregator's amount == null to 0, which the
      // list renders as the name alone; a made-up 1 is not what the recipe
      // said.
      when(
        () => menuService.readWeek(any()),
      ).thenAnswer((_) async => _read(_plan(['r1'])));
      recipeService.setRecipeState(
        recipes: [
          _recipe('r1', [RecipeIngredient.rawOnly('salt')]),
        ],
        isInitialized: true,
      );
      shoppingService.setShoppingState(lists: [], personalLists: []);
      when(
        () => shoppingService.createPersonalList(
          any(),
          items: any(named: 'items'),
        ),
      ).thenAnswer((_) async {
        shoppingService.setShoppingState(
          lists: [_list('new-list-1', _expectedListName)],
          personalLists: [_list('new-list-1', _expectedListName)],
        );
        return 'new-list-1';
      });

      final result = await generator.generateForWeek(_date);

      expect(
        result,
        isNotNull,
        reason: 'raw-only-ingredient weeks must still generate',
      );
      final written = capturedUpdate();
      expect(written.items.single.amount, 0);
      expect(written.items.single.quantityText, '');
    });

    test(
      'a row lands in the category the user moved that name to (i07)',
      () async {
        when(
          () => menuService.readWeek(any()),
        ).thenAnswer((_) async => _read(_plan(['r1'])));
        recipeService.setRecipeState(
          recipes: [
            _recipe('r1', [
              RecipeIngredient.rawOnly('2 dl grädde'),
              RecipeIngredient.rawOnly('1 gul lök'),
            ]),
          ],
          isInitialized: true,
        );
        shoppingService.setShoppingState(lists: [], personalLists: []);
        when(
          () => shoppingService.createPersonalList(
            any(),
            items: any(named: 'items'),
          ),
        ).thenAnswer((_) async {
          shoppingService.setShoppingState(
            lists: [_list('new-list-1', _expectedListName)],
            personalLists: [_list('new-list-1', _expectedListName)],
          );
          return 'new-list-1';
        });
        await stubCategoryOverrides(shoppingService, {'grädde': 'Skafferi'});

        await generator.generateForWeek(_date);

        final items = capturedUpdate().items;
        final cream = items.singleWhere((i) => i.name.contains('grädde'));
        final onion = items.singleWhere((i) => i.name.contains('lök'));
        expect(cream.category, 'Skafferi');
        expect(onion.category, isNot('Skafferi'));
      },
    );

    test('PQ-11 = A: the pantry subtracts known amounts — enough at home '
        'leaves the row off, less adds the difference', () async {
      // 5 dl needed, 2 dl at home -> 3
      // dl on the list; 1 tsk salt needed, 1 dl at home -> not on the list.
      when(
        () => menuService.readWeek(any()),
      ).thenAnswer((_) async => _read(_plan(['r1'])));
      recipeService.setRecipeState(
        recipes: [
          _recipe('r1', const [
            RecipeIngredient(amount: 1, unit: 'tsk', name: 'salt', raw: 'salt'),
            RecipeIngredient(
              amount: 5,
              unit: 'dl',
              name: 'mjölk',
              raw: '5 dl mjölk',
            ),
          ]),
        ],
        isInitialized: true,
      );
      when(() => pantryService.watchAll(_testUserId)).thenAnswer(
        (_) => Stream.value([
          _pantryItem('Salt', quantity: 1, unit: 'dl'),
          _pantryItem('mjölk', quantity: 2, unit: 'dl'),
        ]),
      );
      seedFreshListCreation();

      final result = await generator.generateForWeek(_date);

      expect(result, isNotNull, reason: 'the deduction must not abort');
      // BUT-1296: the pantry is read for THIS user.
      verify(() => pantryService.watchAll(_testUserId)).called(1);

      final written = writtenByName();
      expect(written.keys, ['mjölk'], reason: 'enough salt is at home');
      expect(written['mjölk']!.amount, closeTo(3, 1e-9));
      expect(written['mjölk']!.unit, 'dl');
    });

    test('PQ-11 = A: an old unknown amount or unconvertible unit gives no '
        'deduction and no mark; a row past its date gives '
        'Kolla datum', () async {
      when(
        () => menuService.readWeek(any()),
      ).thenAnswer((_) async => _read(_plan(['r1'])));
      recipeService.setRecipeState(
        recipes: [
          _recipe('r1', const [
            RecipeIngredient(amount: 2, unit: 'dl', name: 'grädde', raw: 'x'),
            RecipeIngredient(amount: 200, unit: 'g', name: 'smör', raw: 'x'),
            RecipeIngredient(amount: 3, unit: 'st', name: 'ägg', raw: 'x'),
          ]),
        ],
        isInitialized: true,
      );
      when(() => pantryService.watchAll(any())).thenAnswer(
        (_) => Stream.value([
          _pantryItem('grädde', daysAgo: 6),
          _pantryItem('smör', quantity: 1, unit: 'dl', daysAgo: 6),
          _pantryItem(
            'ägg',
            quantity: 12,
            unit: 'st',
            expiryDate: DateTime(2020),
          ),
        ]),
      );
      seedFreshListCreation();

      await generator.generateForWeek(_date);

      // BUT-2485: the mark is its own field; the note is left to the user.
      final written = writtenByName();
      expect(written['grädde']!.amount, 2);
      expect(written['grädde']!.pantryMark, isNull);
      expect(written['smör']!.amount, 200);
      expect(
        written['smör']!.pantryMark,
        isNull,
        reason: 'weight is never converted against volume',
      );
      expect(written['ägg']!.amount, 3);
      expect(written['ägg']!.pantryMark, ShoppingRowPantryMark.checkDate);
      expect(written.values.map((i) => i.note), everyElement(isNull));
    });

    test('a failing pantry never blocks generation — the list is built '
        'without deduction', () async {
      when(
        () => menuService.readWeek(any()),
      ).thenAnswer((_) async => _read(_plan(['r1'])));
      recipeService.setRecipeState(
        recipes: [
          _recipe('r1', const [
            RecipeIngredient(amount: 1, unit: 'tsk', name: 'salt', raw: 'salt'),
          ]),
        ],
        isInitialized: true,
      );
      when(
        () => pantryService.watchAll(any()),
      ).thenAnswer((_) => Stream.error(StateError('pantry unavailable')));
      seedFreshListCreation();

      final result = await generator.generateForWeek(_date);

      expect(
        result,
        isNotNull,
        reason: 'a pantry read failure must not fail generation',
      );
      expect(
        capturedUpdate().items.map((i) => i.name),
        ['salt'],
        reason: 'with no pantry data, every ingredient is kept',
      );
    });
  });

  group('MenuShoppingListGenerator presence scaling (BUT-1613)', () {
    test('the SAME recipe planned at TWO placements contributes its '
        'ingredients for BOTH (no week-level dedup)', () async {
      // Regression pin for the removal of the old `.toSet()` dedup: r1 sits at
      // Monday AND Tuesday middag. With portions null (no scaling — factor 1.0
      // both times) each placement adds its 2 dl mjöl, so the list must show
      // 4 dl — roughly double the single-placement 2 dl. A dedup regression
      // would collapse the two back to one line (2 dl) and under-buy.
      when(() => menuService.readWeek(any())).thenAnswer(
        (_) async => _read(
          _planWith([
            _entry('r1', DayOfWeek.mon, MealSlot.middag),
            _entry('r1', DayOfWeek.tue, MealSlot.middag),
          ]),
        ),
      );
      recipeService.setRecipeState(
        recipes: [
          _recipeWithPortions('r1', null, const [
            RecipeIngredient(
              amount: 2,
              unit: 'dl',
              name: 'mjöl',
              raw: '2 dl mjöl',
            ),
          ]),
        ],
        isInitialized: true,
      );
      seedFreshListCreation();

      final result = await generator.generateForWeek(_date);

      expect(
        result,
        isNotNull,
        reason: 'a repeated recipe must still generate',
      );
      expect(
        writtenByName()['mjöl']!.amount,
        4,
        reason: 'two Monday+Tuesday placements of 2 dl mjöl must buy 4 dl',
      );
      expect(
        result!.recipeCount,
        1,
        reason: 'recipeCount is DISTINCT recipes — r1 twice counts once',
      );
      expect(
        result.scaledMeals,
        0,
        reason: 'portions null → factor 1.0 both placements, nothing scaled',
      );
    });

    test('a meal with 3 members present scales a recipe authored for 6 down '
        'to half (factor 3/6)', () async {
      // Presence set for Monday middag = 3 diners; the recipe cooks for 6, so
      // the shopping amount is halved: 6 dl mjölk → 3 dl.
      when(() => menuService.readWeek(any())).thenAnswer(
        (_) async => _read(
          _planWith(
            [_entry('r1', DayOfWeek.mon, MealSlot.middag)],
            presenceBySlot: {
              DayOfWeek.mon: {
                MealSlot.middag: ['anna', 'björn', 'cecilia'],
              },
            },
          ),
        ),
      );
      recipeService.setRecipeState(
        recipes: [
          _recipeWithPortions('r1', 6, const [
            RecipeIngredient(
              amount: 6,
              unit: 'dl',
              name: 'mjölk',
              raw: '6 dl mjölk',
            ),
          ]),
        ],
        isInitialized: true,
      );
      seedFreshListCreation();

      final result = await generator.generateForWeek(_date);

      expect(result, isNotNull);
      expect(
        writtenByName()['mjölk']!.amount,
        3,
        reason: '3 present / 6 authored = 0.5 factor → 6 dl becomes 3 dl',
      );
      expect(
        result!.scaledMeals,
        1,
        reason: 'exactly one meal had a present-count ≠ its serving count',
      );
    });

    test('övrigt is EXEMPT from scaling even when presence-like data exists — '
        'snacks/baking stay whole-household', () async {
      // The BUT-1611→BUT-1625 exemption applied to quantities: an övrigt-slot
      // recipe is bought for the whole household regardless of who's home for
      // the day's meals. Even with a 2-person selection stored against övrigt,
      // the 6-portion recipe's 6 dl mjöl is NOT scaled to 2.
      when(() => menuService.readWeek(any())).thenAnswer(
        (_) async => _read(
          _planWith(
            [_entry('r1', DayOfWeek.mon, MealSlot.ovrigt)],
            presenceBySlot: {
              DayOfWeek.mon: {
                MealSlot.ovrigt: ['anna', 'björn'],
              },
            },
          ),
        ),
      );
      recipeService.setRecipeState(
        recipes: [
          _recipeWithPortions('r1', 6, const [
            RecipeIngredient(
              amount: 6,
              unit: 'dl',
              name: 'mjöl',
              raw: '6 dl mjöl',
            ),
          ]),
        ],
        isInitialized: true,
      );
      seedFreshListCreation();

      final result = await generator.generateForWeek(_date);

      expect(result, isNotNull);
      expect(
        writtenByName()['mjöl']!.amount,
        6,
        reason: 'övrigt is whole-household — 6 dl must stay 6 dl',
      );
      expect(
        result!.scaledMeals,
        0,
        reason: 'övrigt never scales, so no meal counts as scaled',
      );
    });

    Future<double> shoppedMilk({
      required MealSlot slot,
      Map<DayOfWeek, Map<MealSlot, int>> eaterCounts = const {},
      Map<DayOfWeek, Map<MealSlot, List<String>>> presence = const {},
      Set<String> removed = const {},
    }) async {
      when(() => menuService.readWeek(any())).thenAnswer(
        (_) async => _read(
          HouseholdWeekRemovedPeople.without(
            _planWith(
              [_entry('r1', DayOfWeek.mon, slot)],
              presenceBySlot: presence,
              eaterCounts: eaterCounts,
            ),
            removed,
          ),
        ),
      );
      recipeService.setRecipeState(
        recipes: [
          _recipeWithPortions('r1', 4, const [
            RecipeIngredient(
              amount: 4,
              unit: 'dl',
              name: 'mjölk',
              raw: '4 dl mjölk',
            ),
          ]),
        ],
        isInitialized: true,
      );
      seedFreshListCreation();
      await generator.generateForWeek(_date);
      return writtenByName()['mjölk']!.amount.toDouble();
    }

    test('a stored "Vilka äter?" count of 8 doubles a middag authored for 4 '
        '(count / portions)', () async {
      final amount = await shoppedMilk(
        slot: MealSlot.middag,
        eaterCounts: {
          DayOfWeek.mon: {MealSlot.middag: 8},
        },
      );
      expect(amount, 8);
    });

    test('someone removed from the household is one portion less, with and '
        'without a stored count (BUT-2729)', () async {
      const middag = MealSlot.middag;
      const ticked = {
        DayOfWeek.mon: {
          middag: ['anna', 'bo', 'child'],
        },
      };
      Future<double> milk(Set<String> removed, {int? count}) => shoppedMilk(
        slot: middag,
        presence: ticked,
        eaterCounts: {
          if (count != null) DayOfWeek.mon: {middag: count},
        },
        removed: removed,
      );

      expect(await milk({}), 3);
      expect(await milk({'child'}), 2);
      expect(await milk({}, count: 5), 5);
      expect(await milk({'child'}, count: 5), 4);
    });

    test('a stored count of 2 halves a lunch authored for 4', () async {
      final amount = await shoppedMilk(
        slot: MealSlot.lunch,
        eaterCounts: {
          DayOfWeek.mon: {MealSlot.lunch: 2},
        },
      );
      expect(amount, 2);
    });

    test('övrigt WITH a stored count scales by count / portions', () async {
      final amount = await shoppedMilk(
        slot: MealSlot.ovrigt,
        eaterCounts: {
          DayOfWeek.mon: {MealSlot.ovrigt: 8},
        },
      );
      expect(amount, 8);
    });

    test('övrigt WITHOUT a count stays unscaled even when another slot that '
        'day has one', () async {
      final amount = await shoppedMilk(
        slot: MealSlot.ovrigt,
        eaterCounts: {
          DayOfWeek.mon: {MealSlot.middag: 8},
        },
      );
      expect(amount, 4);
    });

    test('null presence (no selection) buys the authored amount, a meal nobody '
        'is home for buys nothing', () async {
      Future<UnifiedShoppingList> runWith(
        Map<DayOfWeek, Map<MealSlot, List<String>>> presence,
      ) async {
        when(() => menuService.readWeek(any())).thenAnswer(
          (_) async => _read(
            _planWith(
              [_entry('r1', DayOfWeek.mon, MealSlot.middag)],
              presenceBySlot: presence,
            ),
          ),
        );
        recipeService.setRecipeState(
          recipes: [
            _recipeWithPortions('r1', 6, const [
              RecipeIngredient(
                amount: 6,
                unit: 'dl',
                name: 'mjölk',
                raw: '6 dl mjölk',
              ),
            ]),
          ],
          isInitialized: true,
        );
        seedFreshListCreation();
        final result = await generator.generateForWeek(_date);
        expect(result, isNotNull);
        expect(result!.scaledMeals, 0, reason: 'fallback keeps factor 1.0');
        return capturedUpdate();
      }

      // Null: no presenceBySlot at all.
      final nullPresence = await runWith(const {});
      expect(
        {for (final i in nullPresence.items) i.name: i}['mjölk']!.amount,
        6,
        reason: 'no selection = everyone → full 6 dl',
      );

      // Empty: slot explicitly emptied.
      when(() => menuService.readWeek(any())).thenAnswer(
        (_) async => _read(
          _planWith(
            [_entry('r1', DayOfWeek.mon, MealSlot.middag)],
            presenceBySlot: {
              DayOfWeek.mon: {MealSlot.middag: const []},
            },
          ),
        ),
      );
      final empty = await generator.sourceForWeek(_date);
      expect(empty!.isEmpty, isTrue);
      expect(empty.scaledMeals, 1);
    });

    test('a recipe with portions == null is left unscaled regardless of '
        'presence', () async {
      // Without an authored serving count there is no ratio to form, so the
      // meal is never scaled even with a 2-person present selection.
      when(() => menuService.readWeek(any())).thenAnswer(
        (_) async => _read(
          _planWith(
            [_entry('r1', DayOfWeek.mon, MealSlot.middag)],
            presenceBySlot: {
              DayOfWeek.mon: {
                MealSlot.middag: ['anna', 'björn'],
              },
            },
          ),
        ),
      );
      recipeService.setRecipeState(
        recipes: [
          _recipeWithPortions('r1', null, const [
            RecipeIngredient(
              amount: 4,
              unit: 'dl',
              name: 'mjölk',
              raw: '4 dl mjölk',
            ),
          ]),
        ],
        isInitialized: true,
      );
      seedFreshListCreation();

      final result = await generator.generateForWeek(_date);

      expect(result, isNotNull);
      expect(
        writtenByName()['mjölk']!.amount,
        4,
        reason: 'no authored portions → no ratio → unscaled 4 dl',
      );
      expect(result!.scaledMeals, 0);
    });

    test('recipeCount stays DISTINCT while scaledMeals counts only the '
        'placements whose factor ≠ 1.0', () async {
      // r1 sits at two placements: Monday middag is scaled (3 present / 6
      // authored = 0.5) while Tuesday middag has no presence (factor 1.0). r2
      // is a second distinct recipe, unscaled. So: 2 distinct recipes, exactly
      // 1 scaled meal — proving recipeCount and scaledMeals count different
      // things (recipes vs placements).
      when(() => menuService.readWeek(any())).thenAnswer(
        (_) async => _read(
          _planWith(
            [
              _entry('r1', DayOfWeek.mon, MealSlot.middag),
              _entry('r1', DayOfWeek.tue, MealSlot.middag),
              _entry('r2', DayOfWeek.wed, MealSlot.middag),
            ],
            presenceBySlot: {
              DayOfWeek.mon: {
                MealSlot.middag: ['anna', 'björn', 'cecilia'],
              },
            },
          ),
        ),
      );
      recipeService.setRecipeState(
        recipes: [
          _recipeWithPortions('r1', 6, const [
            RecipeIngredient(
              amount: 6,
              unit: 'dl',
              name: 'mjöl',
              raw: '6 dl mjöl',
            ),
          ]),
          _recipeWithPortions('r2', 4, const [
            RecipeIngredient(amount: 2, unit: 'st', name: 'ägg', raw: '2 ägg'),
          ]),
        ],
        isInitialized: true,
      );
      seedFreshListCreation();

      final result = await generator.generateForWeek(_date);

      expect(result, isNotNull);
      expect(
        result!.recipeCount,
        2,
        reason: 'r1 (×2 placements) + r2 = 2 DISTINCT recipes',
      );
      expect(
        result.scaledMeals,
        1,
        reason:
            'only Monday r1 has factor ≠ 1.0; Tuesday r1 and r2 are unscaled',
      );
      // r1 mjöl: Monday 6 dl × 0.5 = 3 dl + Tuesday 6 dl × 1.0 = 6 dl → 9 dl.
      expect(
        writtenByName()['mjöl']!.amount,
        9,
        reason: 'per-placement scale then sum: 3 dl + 6 dl = 9 dl',
      );
    });
  });

  // BUT-1681: the generated path was analytically silent (its first
  // implementation was reverted for firing one event per line). It now emits
  // exactly ONE event per genuine creation, tagged so a generated list is
  // distinguishable from a hand-made one.
  group('generation analytics (BUT-1681)', () {
    test(
      'a fresh week logs exactly one menu_generated creation event',
      () async {
        seedTwoRecipePlan();
        seedFreshListCreation();

        final result = await generator.generateForWeek(_date);
        // Analytics is fire-and-forget (it must never delay the user's list),
        // so let the consent check + logEvent chain settle before asserting.
        await Future<void>.delayed(Duration.zero);

        expect(result, isNotNull, reason: 'generation must run');
        expect(
          loggedEvents,
          hasLength(1),
          reason:
              'one summary event per generation — per-line events cost 30-40x '
              'as much and inflate the funnel they exist to measure',
        );
        final (name, params) = loggedEvents.single;
        expect(name, 'shopping_list_created');
        expect(params!['source'], 'menu_generated');
        expect(params['list_type'], 'personal');
        expect(
          params['initial_item_count'],
          2,
          reason: 'the row count is what the per-line events used to carry',
        );
      },
    );

    test('regenerating an existing week logs nothing', () async {
      seedTwoRecipePlan();
      // The week already has its marked list, so nothing is created.
      final existing = _list(
        'week-list',
        _expectedListName,
        generatedForWeek: _expectedWeekKey,
      );
      shoppingService.setShoppingState(
        lists: [existing],
        personalLists: [existing],
      );

      final result = await generator.generateForWeek(_date);
      await Future<void>.delayed(Duration.zero);

      expect(result, isNotNull, reason: 'regeneration must run');
      expect(
        loggedEvents,
        isEmpty,
        reason:
            'weekly regeneration is not a new list — counting it would '
            'inflate list-creation week over week',
      );
    });
  });

  group('the week list follows the week menu (kärnflöde 8B)', () {
    UnifiedShoppingItem weekRow(String id, String name, ShoppingRowOrigin o) =>
        WeekListReconciler.stamp([
          UnifiedShoppingItem(id: id, name: name, amount: 1, unit: 'st'),
        ], o).single;

    UnifiedShoppingList seedList(List<UnifiedShoppingItem> items) {
      final list = _list(
        'existing-1',
        _expectedListName,
        generatedForWeek: _expectedWeekKey,
        items: items,
        menuItemIds: [
          for (final i in items)
            if (i.generatedFrom != null) i.id,
        ],
      );
      shoppingService.setShoppingState(lists: [list], personalLists: [list]);
      return list;
    }

    test(
      'Min resa follows the personal week even with a household list',
      () async {
        seedTwoRecipePlan();
        when(() => menuService.readOwnWeek(any())).thenAnswer(
          (_) async => _read(_plan(['r1'])),
        );
        final personal = seedList([
          weekRow('old', 'kaffe', ShoppingRowOrigin.plan),
        ]);
        final household = UnifiedShoppingList(
          id: UnifiedShoppingList.householdListId,
          name: 'Hemma',
          type: ListType.household,
          ownerId: _testUserId,
          ownerDisplayName: 'Test',
        );
        shoppingService.setShoppingState(
          lists: [household, personal],
          personalLists: [personal],
        );
        final receipt = await generator.syncFollowedWeek(_date, ownWeek: true);
        expect(receipt?.listId, personal.id);
        verify(() => menuService.readOwnWeek(any())).called(1);
        verifyNever(() => menuService.readWeek(any()));
      },
    );

    test('a week without a list is left alone', () async {
      seedTwoRecipePlan();
      shoppingService.setShoppingState(lists: [], personalLists: []);

      final receipt = await generator.syncFollowedWeek(_date);

      expect(receipt, isNull);
      expect(writes, isEmpty);
      verifyNever(() => menuService.readWeek(any()));
    });

    test('a list holding only your own rows or rows from the generated menu '
        'is not rewritten by a save of the week', () async {
      seedTwoRecipePlan();
      seedList([
        UnifiedShoppingItem(id: 'own', name: 'kaffe', amount: 1),
        weekRow('menu-row', 'pasta', ShoppingRowOrigin.menu),
      ]);

      final receipt = await generator.syncFollowedWeek(_date);

      expect(receipt, isNull);
      expect(writes, isEmpty);
      verifyNever(() => menuService.readWeek(any()));
    });

    test('a list holding rows the week plan wrote follows the week without '
        'making the list the active one', () async {
      seedTwoRecipePlan();
      seedList([
        UnifiedShoppingItem(id: 'own', name: 'kaffe', amount: 1),
        weekRow('stale-row', 'gammal vara', ShoppingRowOrigin.plan),
      ]);

      final receipt = await generator.syncFollowedWeek(_date);

      expect(receipt, isNotNull, reason: 'the follow must reach the write');
      final written = writes.single;
      final names = written.items.map((i) => i.name).toList();
      expect(names, containsAll(['kaffe', 'mjöl', 'ägg']));
      expect(names, isNot(contains('gammal vara')));
      verifyNever(() => shoppingService.setActiveList(any()));
    });

    test('a week emptied of dishes still takes its untouched rows off the '
        'list', () async {
      when(
        () => menuService.readWeek(any()),
      ).thenAnswer((_) async => _read(_plan(const [])));
      seedList([
        UnifiedShoppingItem(id: 'own', name: 'kaffe', amount: 1),
        weekRow('week-row', 'mjöl', ShoppingRowOrigin.plan),
      ]);

      await generator.syncFollowedWeek(_date);

      expect(writes.single.items.map((i) => i.id), ['own']);
    });

    test('a week with a recipe that cannot be read writes nothing, rather '
        'than taking that dish\'s rows off', () async {
      when(
        () => menuService.readWeek(any()),
      ).thenAnswer((_) async => _read(_plan(['r1', 'missing'])));
      recipeService.setRecipeState(
        recipes: [
          _recipe('r1', const [
            RecipeIngredient(
              amount: 2,
              unit: 'dl',
              name: 'mjöl',
              raw: '2 dl mjöl',
            ),
          ]),
        ],
      );
      seedList([
        weekRow('week-row', 'mjöl', ShoppingRowOrigin.plan),
        weekRow('missing-row', 'ägg', ShoppingRowOrigin.plan),
      ]);

      final receipt = await generator.syncFollowedWeek(_date);

      expect(receipt, isNull);
      expect(writes, isEmpty);
    });

    test('a pantry that cannot be read writes nothing, rather than every '
        'covered row at full amount', () async {
      seedTwoRecipePlan();
      seedList([weekRow('week-row', 'mjöl', ShoppingRowOrigin.plan)]);
      when(
        () => pantryService.watchAll(any()),
      ).thenAnswer((_) => Stream.error(StateError('offline')));

      final receipt = await generator.syncFollowedWeek(_date);

      expect(receipt, isNull);
      expect(writes, isEmpty);
    });

    group('the notice of what a follow did', () {
      late SharedPreferences prefs;
      late MenuShoppingListGenerator withDevice;

      setUp(() async {
        SharedPreferences.setMockInitialValues({});
        prefs = await SharedPreferences.getInstance();
        withDevice = MenuShoppingListGenerator(
          links: links,
          preferences: prefs,
        );
      });

      test('a follow that wrote rows leaves one notice for that list, taken '
          'once', () async {
        seedTwoRecipePlan();
        seedList([weekRow('stale-row', 'gammal vara', ShoppingRowOrigin.plan)]);

        final receipt = await withDevice.syncFollowedWeek(_date);
        final notice = await withDevice.takeFollowNotice('existing-1');

        expect(receipt, isNotNull, reason: 'the follow must reach the write');
        expect(notice, isNotNull);
        expect(notice!.listId, 'existing-1');
        expect(notice.addedCount, 2, reason: 'mjöl and ägg');
        expect(notice.removedCount, 1, reason: 'the stale row');
        expect(notice.removed.single.name, 'gammal vara');
        expect(await withDevice.takeFollowNotice('existing-1'), isNull);
      });

      test('a follow that writes nothing leaves no notice', () async {
        seedTwoRecipePlan();
        shoppingService.setShoppingState(lists: [], personalLists: []);

        await withDevice.syncFollowedWeek(_date);

        expect(await withDevice.takeFollowNotice('existing-1'), isNull);
      });

      test('the rules saved for the menu reach the follow: the pantry is '
          'still read so staples stay off, and the list is written', () async {
        await MenuShoppingOptionsMemory(
          prefs,
          () => links.auth().currentUserId,
        ).write(const MenuShoppingMergeOptions(subtractPantry: false));
        seedTwoRecipePlan();
        seedList([weekRow('stale-row', 'gammal vara', ShoppingRowOrigin.plan)]);

        final receipt = await withDevice.syncFollowedWeek(_date);

        expect(receipt, isNotNull);
        expect(writes, hasLength(1));
        verify(() => pantryService.watchAll(any())).called(greaterThan(0));
      });

      test('with the pantry switch off a staple is left off the follow and a '
          'non-staple is still bought', () async {
        await MenuShoppingOptionsMemory(
          prefs,
          () => links.auth().currentUserId,
        ).write(const MenuShoppingMergeOptions(subtractPantry: false));
        seedTwoRecipePlan();
        seedList([weekRow('stale-row', 'gammal vara', ShoppingRowOrigin.plan)]);
        when(() => pantryService.watchAll(any())).thenAnswer(
          (_) => Stream.value([
            _pantryItem('mjöl', isStaple: true),
            _pantryItem('ägg', quantity: 12, unit: 'st'),
          ]),
        );

        await withDevice.syncFollowedWeek(_date);

        final names = capturedUpdate().items.map((i) => i.name.toLowerCase());
        expect(names, contains('ägg'));
        expect(names, isNot(contains('mjöl')));
      });

      test('without a saved choice the pantry is read', () async {
        seedTwoRecipePlan();
        seedList([weekRow('stale-row', 'gammal vara', ShoppingRowOrigin.plan)]);

        await withDevice.syncFollowedWeek(_date);

        verify(() => pantryService.watchAll(any())).called(greaterThan(0));
      });

      test('Ångra on a taken notice puts the follow back through the '
          'shopping service', () async {
        seedTwoRecipePlan();
        seedList([weekRow('stale-row', 'gammal vara', ShoppingRowOrigin.plan)]);
        final receipt = await withDevice.syncFollowedWeek(_date);
        final notice = (await withDevice.takeFollowNotice('existing-1'))!;

        final undone = await withDevice.undoFollow(notice);

        expect(undone, isTrue);
        final captured = verify(
          () => shoppingService.undoPersonalMerge(
            captureAny(),
            captureAny(),
            captureAny(),
          ),
        ).captured;
        expect(captured[0], 'existing-1');
        expect(captured[1], unorderedEquals(receipt!.addedItemIds));
        expect(
          (captured[2] as List<UnifiedShoppingItem>).map((i) => i.name),
          ['gammal vara'],
        );
        final names = shoppingService.lists.single.items.map((i) => i.name);
        expect(names, ['gammal vara']);
      });

      test('a follow that ends after sign-out leaves no notice', () async {
        seedTwoRecipePlan();
        seedList([weekRow('stale-row', 'gammal vara', ShoppingRowOrigin.plan)]);
        await withDevice.onDispose();

        await withDevice.syncFollowedWeek(_date);

        expect(
          prefs.containsKey(WeekListFollowNoticeStore.storageKey),
          isFalse,
        );
      });

      test('Ångra when every row was ticked since writes nothing', () async {
        seedTwoRecipePlan();
        seedList([weekRow('stale-row', 'gammal vara', ShoppingRowOrigin.plan)]);
        await withDevice.syncFollowedWeek(_date);
        final notice = (await withDevice.takeFollowNotice('existing-1'))!;
        final list = shoppingService.lists.single;
        final ticked = list.copyWith(
          items: [for (final i in list.items) i.copyWith(bought: true)],
        );
        // The removed row is back on the list too, so nothing is left to undo.
        final withRemoved = ticked.copyWith(
          items: [
            ...ticked.items,
            ...notice.removed.map((r) => r.copyWith(bought: true)),
          ],
        );
        shoppingService.setShoppingState(
          lists: [withRemoved],
          personalLists: [withRemoved],
        );

        expect(await withDevice.undoFollow(notice), isTrue);
        verifyNever(
          () => shoppingService.undoPersonalMerge(any(), any(), any()),
        );
      });

      test('Ångra for a list that is gone is not claimed as done', () async {
        seedTwoRecipePlan();
        seedList([weekRow('stale-row', 'gammal vara', ShoppingRowOrigin.plan)]);
        await withDevice.syncFollowedWeek(_date);
        final notice = (await withDevice.takeFollowNotice('existing-1'))!;
        shoppingService.setShoppingState(lists: [], personalLists: []);

        expect(await withDevice.undoFollow(notice), isFalse);
        verifyNever(
          () => shoppingService.undoPersonalMerge(any(), any(), any()),
        );
      });
    });
  });
  group('lunchboxes in the shopping list (BUT-2486)', () {
    const mjol = RecipeIngredient(
      amount: 8,
      unit: 'dl',
      name: 'mjöl',
      raw: '8 dl mjöl',
    );

    test('a middag is cooked bigger for leftovers: factor '
        '(4+2)/4', () async {
      final plan =
          _planWith([
            _entry('r1', DayOfWeek.mon, MealSlot.middag),
          ]).withLunchbox(
            DayOfWeek.tue,
            const Lunchbox(
              source: LunchboxSource.leftovers,
              fromDay: DayOfWeek.mon,
              portions: 2,
            ),
          );
      when(
        () => menuService.readWeek(any()),
      ).thenAnswer((_) async => _read(plan));
      recipeService.setRecipeState(
        recipes: [
          _recipeWithPortions('r1', 4, const [mjol]),
        ],
        isInitialized: true,
      );

      final source = await generator.sourceForWeek(_date);

      expect(source, isNotNull, reason: 'unauthenticated trap or read failed');
      expect(source!.placements.single.factor, 1.5);
      expect(source.lunchboxPortions, 2);
      // Boxes are not presence: the sheet must not say amounts follow who is
      // home when nobody marked presence.
      expect(source.scaledMeals, 0);
    });

    test('leftovers boxes scale only the middag of their day, not its '
        'lunch', () async {
      final plan =
          _planWith([
            _entry('lunchdish', DayOfWeek.mon, MealSlot.lunch),
            _entry('r1', DayOfWeek.mon, MealSlot.middag),
          ]).withLunchbox(
            DayOfWeek.tue,
            const Lunchbox(
              source: LunchboxSource.leftovers,
              fromDay: DayOfWeek.mon,
              portions: 2,
            ),
          );
      when(
        () => menuService.readWeek(any()),
      ).thenAnswer((_) async => _read(plan));
      recipeService.setRecipeState(
        recipes: [
          _recipeWithPortions('lunchdish', 4, const [mjol]),
          _recipeWithPortions('r1', 4, const [mjol]),
        ],
        isInitialized: true,
      );

      final source = await generator.sourceForWeek(_date);

      final factors = {
        for (final p in source!.placements) p.recipe.id: p.factor,
      };
      expect(factors, {'lunchdish': 1.0, 'r1': 1.5});
    });

    test('a week with only a suggestion box is not empty and buys the '
        'box portions', () async {
      final plan = _planWith(const []).withLunchbox(
        DayOfWeek.wed,
        const Lunchbox(
          source: LunchboxSource.suggestion,
          recipeId: 'boxrecipe',
          portions: 2,
        ),
      );
      when(
        () => menuService.readWeek(any()),
      ).thenAnswer((_) async => _read(plan));
      recipeService.setRecipeState(
        recipes: [
          _recipeWithPortions('boxrecipe', 4, const [mjol]),
        ],
        isInitialized: true,
      );

      final source = await generator.sourceForWeek(_date);

      expect(source, isNotNull);
      expect(source!.isEmpty, isFalse);
      // The recipe appears on no entry, so only a lookup of the box's own
      // dish through the recipe service can have produced this placement.
      expect(source.placements.single.recipe.id, 'boxrecipe');
      expect(source.placements.single.factor, 0.5);
      expect(source.lunchboxPortions, 2);
      verify(() => menuService.readWeek(any())).called(1);
    });

    test('BUT-2485: each row names its dishes with their day and meal, a box '
        'cooked as its own dish as a lunchbox', () async {
      final plan =
          _planWith([
            _entry('r1', DayOfWeek.mon, MealSlot.middag),
            _entry('r1', DayOfWeek.thu, MealSlot.lunch),
          ]).withLunchbox(
            DayOfWeek.wed,
            const Lunchbox(
              source: LunchboxSource.suggestion,
              recipeId: 'boxrecipe',
              portions: 2,
            ),
          );
      when(
        () => menuService.readWeek(any()),
      ).thenAnswer((_) async => _read(plan));
      recipeService.setRecipeState(
        recipes: [
          _recipeWithPortions('r1', 4, const [mjol]),
          _recipeWithPortions('boxrecipe', 4, const [mjol]),
        ],
        isInitialized: true,
      );

      final source = await generator.sourceForWeek(_date);
      final row = MenuShoppingListGenerator.preview(
        source!,
        const MenuShoppingPantry.read([]),
        const MenuShoppingMergeOptions(),
      ).lines.single.toWeekItem();

      expect(
        row.origins!.entries.map((o) => (o.recipeId, o.day, o.meal, o.amount)),
        [
          ('r1', DayOfWeek.mon, ShoppingOriginMeal.middag, 8.0),
          ('r1', DayOfWeek.thu, ShoppingOriginMeal.lunch, 8.0),
          ('boxrecipe', DayOfWeek.wed, ShoppingOriginMeal.lunchbox, 4.0),
        ],
      );
      expect(row.origins!.dishCount, 2, reason: 'dishes, not placements');
      expect(row.note, isNull);
    });
  });

  group('sourceForWeek: another household member\'s dish', () {
    const mjol = RecipeIngredient(
      amount: 2,
      unit: 'dl',
      name: 'mjöl',
      raw: '2 dl mjöl',
    );

    WeeklyMenuPlanEntry annasDish() => WeeklyMenuPlanEntry(
      id: 'e-anna',
      day: DayOfWeek.mon,
      slot: MealSlot.middag,
      recipeId: 'annas',
      recipeTitle: 'annas',
      recipeOwnerId: 'anna',
    );

    void seedWeek() {
      when(
        () => menuService.readWeek(any()),
      ).thenAnswer((_) async => _read(_planWith([annasDish()])));
      recipeService.setRecipeState(recipes: const [], isInitialized: true);
    }

    test('a dish absent from the own cache is read from its owner and '
        'counted', () async {
      seedWeek();
      when(
        () => recipeService.fetchFriendRecipe(
          ownerId: any(named: 'ownerId'),
          recipeId: any(named: 'recipeId'),
        ),
      ).thenAnswer((_) async => _recipe('annas', const [mjol]));

      final source = await generator.sourceForWeek(_date);

      expect(source, isNotNull, reason: 'unauthenticated trap or read failed');
      verify(
        () => recipeService.fetchFriendRecipe(
          ownerId: 'anna',
          recipeId: 'annas',
        ),
      ).called(1);
      expect(source!.unresolvedRecipes, 0);
      expect(source.recipeCount, 1);
      expect(source.placements, hasLength(1));
    });

    test('a failed owner read leaves the dish out without failing the '
        'list', () async {
      seedWeek();
      when(
        () => recipeService.fetchFriendRecipe(
          ownerId: any(named: 'ownerId'),
          recipeId: any(named: 'recipeId'),
        ),
      ).thenThrow(StateError('permission-denied'));

      final source = await generator.sourceForWeek(_date);

      expect(source, isNotNull, reason: 'a throw must not fail the week');
      verify(
        () => recipeService.fetchFriendRecipe(
          ownerId: 'anna',
          recipeId: 'annas',
        ),
      ).called(1);
      expect(source!.unresolvedRecipes, 1);
      expect(source.placements, isEmpty);
    });

    test('an unreadable dish placed on two days is fetched once', () async {
      final tuesday = WeeklyMenuPlanEntry(
        id: 'e-anna-2',
        day: DayOfWeek.tue,
        slot: MealSlot.middag,
        recipeId: 'annas',
        recipeTitle: 'annas',
        recipeOwnerId: 'anna',
      );
      when(() => menuService.readWeek(any())).thenAnswer(
        (_) async => _read(_planWith([annasDish(), tuesday])),
      );
      recipeService.setRecipeState(recipes: const [], isInitialized: true);
      when(
        () => recipeService.fetchFriendRecipe(
          ownerId: any(named: 'ownerId'),
          recipeId: any(named: 'recipeId'),
        ),
      ).thenThrow(StateError('permission-denied'));

      final source = await generator.sourceForWeek(_date);

      expect(source, isNotNull);
      verify(
        () => recipeService.fetchFriendRecipe(
          ownerId: 'anna',
          recipeId: 'annas',
        ),
      ).called(1);
      expect(source!.unresolvedRecipes, 1);
    });

    test(
      'a dish already in the own cache is not fetched from its owner',
      () async {
        when(
          () => menuService.readWeek(any()),
        ).thenAnswer((_) async => _read(_planWith([annasDish()])));
        recipeService.setRecipeState(
          recipes: [
            _recipe('annas', const [mjol]),
          ],
          isInitialized: true,
        );

        final source = await generator.sourceForWeek(_date);

        expect(source!.unresolvedRecipes, 0);
        verifyNever(
          () => recipeService.fetchFriendRecipe(
            ownerId: any(named: 'ownerId'),
            recipeId: any(named: 'recipeId'),
          ),
        );
      },
    );
  });
}
