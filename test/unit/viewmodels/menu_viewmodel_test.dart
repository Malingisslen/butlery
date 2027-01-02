import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/viewmodels/menu/menu_state_manager.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/services/unified/operations/social_menu_operations.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/analytics/trackers/menu_events_tracker.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/menu/week_template_entry.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/shared_menu.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_root_actions.dart'
    show menuSignature, weekEntriesForShare;
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/models/diner_profile.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/repositories/interfaces/diner_profile_repository.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/user_service.dart';

import '../../test_support/base_unit_test.dart';
import '../../infrastructure/builders/recipe_builder.dart';
import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/mock_factory.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../infrastructure/helpers/own_preferences_stub.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/services/menu/menu_scoring.dart';

// Local pure-Mock MenuService — the centralized one has concrete @override
// methods that prevent mocktail stubbing with when().
class _MockMenuService extends Mock implements MenuService {}

class _MockHouseholdRepository extends Mock implements HouseholdRepository {}

class _MockDinerProfileRepository extends Mock
    implements DinerProfileRepository {}

class _MockPermissionService extends Mock implements PermissionService {}

// Local pure-Mock AnalyticsService — the centralized one's delegate methods
// return null instead of Future<void>, crashing await calls.
class _MockAnalyticsService extends Fake implements AnalyticsService {
  // Real tracker mock for the `.menu` getter so milestone calls
  // (`logFirstMealPlanIfMilestone`) resolve to a no-op Future<bool>.
  final MockMenuEventsTracker _menuTracker = MockMenuEventsTracker();

  @override
  MenuEventsTracker get menu => _menuTracker;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.isMethod) return Future<void>.value();
    return super.noSuchMethod(invocation);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('MenuViewModel', () {
    late MenuViewModel viewModel;
    late MockUnifiedRecipeService mockRecipeService;
    late _MockMenuService mockMenuService;
    late _MockAnalyticsService mockAnalyticsService;
    late MockUserService mockUserService;

    final testUserId = 'user123';
    final testFriendId = 'friend456';

    final testRecipe = RecipeBuilder()
        .withId('recipe1')
        .withTitle('Kottbullar')
        .withMealType('Middag')
        .withPortions(4)
        .withTimeMinutes(30)
        .build();

    final testRecipe2 = RecipeBuilder()
        .withId('recipe2')
        .withTitle('Pannkakor')
        .withMealType('Frukost')
        .withPortions(4)
        .withTimeMinutes(15)
        .build();

    final testMenuSnapshot = <String, List<Recipe>>{
      'Middag': [testRecipe],
      'Frukost': [testRecipe2],
    };

    setUpAll(() async {
      await BaseUnitTest.setupUnit();
      await TestServiceLocator.initialize();
      production.ServiceLocator.initialize(DIContainer());
      registerFallbackValue(testRecipe);
      registerFallbackValue(
        SharedMenu.create(
          sharedByUserId: testUserId,
          sharedByDisplayName: 'Test',
          sharedToUserIds: [testFriendId],
          menuTitle: 'Fallback',
          menuSnapshot: testMenuSnapshot,
          shareMessage: '',
        ),
      );
      // generateMenuFromPrompt gained named params (23f3a586c re-rolls
      // against the live pantry) — stubs need matchable fallback values.
      registerFallbackValue(MenuScoringContext.empty);
      registerFallbackValue(const <String>{});
    });

    setUp(() async {
      SharedPreferences.setMockInitialValues({});

      mockRecipeService = MockFactory.createUnifiedRecipeService();
      mockMenuService = _MockMenuService();
      mockAnalyticsService = _MockAnalyticsService();

      // BUT-1317: the personal flow now filters by allergen/dietary prefs by
      // default. Default to empty prefs (no filtering) for the baseline
      // tests; the BUT-1317 group overrides this per-test.
      mockUserService = MockUserService();
      // BUT-2009: MenuStorage stamps the saved menu with the profile name.
      when(
        () => mockUserService.attributionDisplayName,
      ).thenReturn('Test User');
      stubOwnPreferences(
        mockUserService,
        const UserAllergenPreferences(
          trackedAllergens: {},
          trackedDietary: {},
        ),
      );
      TestServiceLocator.registerMock<UserService>(mockUserService);

      mockRecipeService.setRecipeState(
        recipes: [testRecipe, testRecipe2],
        currentUserId: testUserId,
        currentUserDisplayName: 'Test User',
        isInitialized: true,
        isLoading: false,
        error: null,
      );

      when(
        () => mockMenuService.generateMenuFromPrompt(
          any(),
          any(),
          recentlyUsedRecipeIds: any(named: 'recentlyUsedRecipeIds'),
          scoringContext: any(named: 'scoringContext'),
          onlyMeal: any(named: 'onlyMeal'),
        ),
      ).thenAnswer((_) async => testMenuSnapshot);

      TestServiceLocator.registerMock<UnifiedRecipeService>(mockRecipeService);
      TestServiceLocator.registerMock<MenuService>(mockMenuService);
      TestServiceLocator.registerMock<AnalyticsService>(mockAnalyticsService);

      viewModel = MenuViewModel(
        recipeService: mockRecipeService,
        menuService: mockMenuService,
        analyticsService: mockAnalyticsService,
      );
    });

    tearDown(() {
      viewModel.dispose();
    });

    tearDownAll(() async {
      await TestServiceLocator.reset();
      await BaseUnitTest.teardownUnit();
    });

    // -- Initialization -------------------------------------------------------

    group('Initialization', () {
      test('should initialize with correct defaults', () {
        expect(viewModel.hasMenu, isFalse);
        expect(viewModel.isGenerating, isFalse);
        expect(viewModel.error, isNull);
        expect(viewModel.hasError, isFalse);
        expect(viewModel.menu, isEmpty);
        expect(viewModel.totalRecipeCount, equals(0));
        expect(viewModel.lastPrompt, isEmpty);
        expect(viewModel.savedMenus, isEmpty);
        expect(viewModel.hasAvailableRecipes, isTrue);
      });
    });

    // -- Generation -----------------------------------------------------------

    group('Menu Generation', () {
      test('BUT-2498: a retry stays pantry-first only for the prompt that '
          'was run pantry-first', () async {
        when(
          () => mockMenuService.generateMenuFromPrompt(
            any(),
            any(),
            recentlyUsedRecipeIds: any(named: 'recentlyUsedRecipeIds'),
            scoringContext: any(named: 'scoringContext'),
            onlyMeal: any(named: 'onlyMeal'),
          ),
        ).thenAnswer((_) async => testMenuSnapshot);

        await viewModel.generateMenu('5 middagar', pantryFocus: true);
        expect(viewModel.pantryFocusFor(' 5 middagar '), isTrue);
        expect(viewModel.pantryFocusFor('vegetariskt'), isFalse);

        await viewModel.generateMenu('5 middagar');
        expect(viewModel.pantryFocusFor('5 middagar'), isFalse);
      });

      test('should generate menu with valid prompt', () async {
        const prompt = 'Vegetarisk veckomeny';
        when(
          () => mockMenuService.generateMenuFromPrompt(
            prompt,
            any(),
            recentlyUsedRecipeIds: any(named: 'recentlyUsedRecipeIds'),
            scoringContext: any(named: 'scoringContext'),
            onlyMeal: any(named: 'onlyMeal'),
          ),
        ).thenAnswer((_) async => testMenuSnapshot);

        await viewModel.generateMenu(prompt);

        expect(viewModel.hasMenu, isTrue);
        expect(viewModel.menu, equals(testMenuSnapshot));
        expect(viewModel.menu.containsKey('Middag'), isTrue);
        expect(viewModel.totalRecipeCount, equals(2));
        expect(viewModel.lastPrompt, equals(prompt));
        verify(
          () => mockMenuService.generateMenuFromPrompt(
            prompt,
            any(),
            recentlyUsedRecipeIds: any(named: 'recentlyUsedRecipeIds'),
            scoringContext: any(named: 'scoringContext'),
            onlyMeal: any(named: 'onlyMeal'),
          ),
        ).called(1);
      });

      test('should reject empty prompt', () async {
        await viewModel.generateMenu('');

        expect(viewModel.hasMenu, isFalse);
        expect(viewModel.error, equals('Ange vad du vill ha för meny'));
        verifyNever(
          () => mockMenuService.generateMenuFromPrompt(
            any(),
            any(),
            recentlyUsedRecipeIds: any(named: 'recentlyUsedRecipeIds'),
            scoringContext: any(named: 'scoringContext'),
            onlyMeal: any(named: 'onlyMeal'),
          ),
        );
      });

      test('should reject whitespace-only prompt', () async {
        await viewModel.generateMenu('   ');

        expect(viewModel.hasMenu, isFalse);
        expect(viewModel.error, equals('Ange vad du vill ha för meny'));
        verifyNever(
          () => mockMenuService.generateMenuFromPrompt(
            any(),
            any(),
            recentlyUsedRecipeIds: any(named: 'recentlyUsedRecipeIds'),
            scoringContext: any(named: 'scoringContext'),
            onlyMeal: any(named: 'onlyMeal'),
          ),
        );
      });

      test('should handle generation error', () async {
        when(
          () => mockMenuService.generateMenuFromPrompt(
            any(),
            any(),
            recentlyUsedRecipeIds: any(named: 'recentlyUsedRecipeIds'),
            scoringContext: any(named: 'scoringContext'),
            onlyMeal: any(named: 'onlyMeal'),
          ),
        ).thenThrow(Exception('Generation failed'));

        await viewModel.generateMenu('Valid prompt');

        expect(viewModel.hasMenu, isFalse);
        expect(viewModel.hasError, isTrue);
      });

      test('should track generating state', () async {
        bool wasGenerating = false;
        viewModel.addListener(() {
          if (viewModel.isGenerating) wasGenerating = true;
        });

        when(
          () => mockMenuService.generateMenuFromPrompt(
            any(),
            any(),
            recentlyUsedRecipeIds: any(named: 'recentlyUsedRecipeIds'),
            scoringContext: any(named: 'scoringContext'),
            onlyMeal: any(named: 'onlyMeal'),
          ),
        ).thenAnswer((_) async => testMenuSnapshot);

        await viewModel.generateMenu('Valid prompt');

        expect(wasGenerating, isTrue);
        expect(viewModel.isGenerating, isFalse);
      });

      test('should regenerate section', () async {
        when(
          () => mockMenuService.generateMenuFromPrompt(
            any(),
            any(),
            recentlyUsedRecipeIds: any(named: 'recentlyUsedRecipeIds'),
            scoringContext: any(named: 'scoringContext'),
            onlyMeal: any(named: 'onlyMeal'),
          ),
        ).thenAnswer((_) async => testMenuSnapshot);
        await viewModel.generateMenu('Initial prompt');

        // regenerateMenuSection passes the original prompt (not '1 Middag')
        // so re-stub the any() matcher to return the regenerated section
        final regenerated = <String, List<Recipe>>{
          'Middag': [testRecipe2],
        };
        when(
          () => mockMenuService.generateMenuFromPrompt(
            any(),
            any(),
            recentlyUsedRecipeIds: any(named: 'recentlyUsedRecipeIds'),
            scoringContext: any(named: 'scoringContext'),
            onlyMeal: any(named: 'onlyMeal'),
          ),
        ).thenAnswer((_) async => regenerated);

        await viewModel.regenerateSection('Middag');

        expect(viewModel.menu['Middag']?.length, equals(1));
        expect(viewModel.menu['Middag']?.first.id, equals('recipe2'));
      });

      test('should not regenerate section without menu', () async {
        await viewModel.regenerateSection('Middag');

        expect(viewModel.hasMenu, isFalse);
        verifyNever(
          () => mockMenuService.generateMenuFromPrompt(
            any(),
            any(),
            recentlyUsedRecipeIds: any(named: 'recentlyUsedRecipeIds'),
            scoringContext: any(named: 'scoringContext'),
            onlyMeal: any(named: 'onlyMeal'),
          ),
        );
      });
    });

    // -- Saving ---------------------------------------------------------------

    group('Menu Saving', () {
      test('should save menu with name and comment', () async {
        when(
          () => mockMenuService.generateMenuFromPrompt(
            any(),
            any(),
            recentlyUsedRecipeIds: any(named: 'recentlyUsedRecipeIds'),
            scoringContext: any(named: 'scoringContext'),
            onlyMeal: any(named: 'onlyMeal'),
          ),
        ).thenAnswer((_) async => testMenuSnapshot);
        await viewModel.generateMenu('Valid prompt');

        final result = await viewModel.saveMenuWithNameAndComment(
          'Test Menu',
          'Test comment',
        );

        expect(result, isTrue);
      });

      test(
        'a menu saved and shared carries its saved id to the share',
        () async {
          final ops =
              production.ServiceLocator.get<SocialMenuOperations>()
                  as MockSocialMenuOperations;
          when(
            () => ops.shareMenuWithFriends(
              menu: any(named: 'menu'),
              friendUserIds: any(named: 'friendUserIds'),
              message: any(named: 'message'),
              customTitle: any(named: 'customTitle'),
              originalMenuId: any(named: 'originalMenuId'),
            ),
          ).thenAnswer((_) async => true);
          when(
            () => mockMenuService.generateMenuFromPrompt(
              any(),
              any(),
              recentlyUsedRecipeIds: any(named: 'recentlyUsedRecipeIds'),
              scoringContext: any(named: 'scoringContext'),
              onlyMeal: any(named: 'onlyMeal'),
            ),
          ).thenAnswer((_) async => testMenuSnapshot);
          await viewModel.generateMenu('Valid prompt');

          await viewModel.saveMenuWithNameAndComment(
            'Test Menu',
            'Test comment',
            shareWithFriends: true,
            selectedFriendIds: ['friend-1'],
          );

          final id =
              verify(
                    () => ops.shareMenuWithFriends(
                      menu: any(named: 'menu'),
                      friendUserIds: ['friend-1'],
                      message: any(named: 'message'),
                      customTitle: 'Test Menu',
                      originalMenuId: captureAny(named: 'originalMenuId'),
                    ),
                  ).captured.single
                  as String?;
          expect(id, isNotNull);
          expect(id, isNotEmpty);
        },
      );

      test('the week places given to the save reach the share call', () async {
        final ops =
            production.ServiceLocator.get<SocialMenuOperations>()
                as MockSocialMenuOperations;
        when(
          () => ops.shareMenuWithFriends(
            menu: any(named: 'menu'),
            friendUserIds: any(named: 'friendUserIds'),
            message: any(named: 'message'),
            customTitle: any(named: 'customTitle'),
            originalMenuId: any(named: 'originalMenuId'),
            weekEntries: any(named: 'weekEntries'),
          ),
        ).thenAnswer((_) async => true);
        await viewModel.generateMenu('Valid prompt');
        const places = [
          WeekTemplateEntry(
            day: DayOfWeek.thu,
            slot: MealSlot.middag,
            recipeId: 'recipe1',
            recipeTitle: '',
          ),
        ];

        await viewModel.saveMenuWithNameAndComment(
          'Test Menu',
          'Test comment',
          shareWithFriends: true,
          selectedFriendIds: ['friend-1'],
          weekEntries: places,
        );

        final sent =
            verify(
                  () => ops.shareMenuWithFriends(
                    menu: any(named: 'menu'),
                    friendUserIds: any(named: 'friendUserIds'),
                    message: any(named: 'message'),
                    customTitle: any(named: 'customTitle'),
                    originalMenuId: any(named: 'originalMenuId'),
                    weekEntries: captureAny(named: 'weekEntries'),
                  ),
                ).captured.single
                as List<WeekTemplateEntry>;
        expect(sent, hasLength(1));
        expect(sent.single.day, DayOfWeek.thu);
        expect(sent.single.slot, MealSlot.middag);
        expect(sent.single.recipeId, 'recipe1');
      });

      test('weekEntriesForShare: no plan gives no places', () async {
        await viewModel.generateMenu('Valid prompt');

        expect(
          weekEntriesForShare(null, viewModel, placedSignature: null),
          isEmpty,
        );
      });

      test('weekEntriesForShare: only dishes in the menu keep their day and '
          'meal', () async {
        await viewModel.generateMenu('Valid prompt');
        final inMenu = viewModel.menu.values.first.first.id;
        final plan =
            WeeklyMenuPlan.empty(
              userId: 'u',
              date: DateTime(2026, 4, 6),
            ).copyWith(
              entries: [
                WeeklyMenuPlanEntry.create(
                  day: DayOfWeek.fri,
                  slot: MealSlot.middag,
                  recipeId: inMenu,
                  recipeTitle: 'Köttbullar',
                ),
                WeeklyMenuPlanEntry.create(
                  day: DayOfWeek.mon,
                  slot: MealSlot.lunch,
                  recipeId: 'not-in-menu',
                  recipeTitle: 'Annat',
                ),
              ],
            );

        final places = weekEntriesForShare(
          plan,
          viewModel,
          placedSignature: menuSignature(viewModel.menu),
        );

        expect(places, hasLength(1));
        expect(places.single.recipeId, inMenu);
        expect(places.single.day, DayOfWeek.fri);
        expect(places.single.slot, MealSlot.middag);
      });

      test('should reject saving without menu', () async {
        final result = await viewModel.saveMenuWithNameAndComment(
          'Test Menu',
          'Comment',
        );

        expect(result, isFalse);
        expect(viewModel.error, equals('Ingen meny att spara'));
      });

      test('should reject saving with empty name', () async {
        when(
          () => mockMenuService.generateMenuFromPrompt(
            any(),
            any(),
            recentlyUsedRecipeIds: any(named: 'recentlyUsedRecipeIds'),
            scoringContext: any(named: 'scoringContext'),
            onlyMeal: any(named: 'onlyMeal'),
          ),
        ).thenAnswer((_) async => testMenuSnapshot);
        await viewModel.generateMenu('Valid prompt');

        final result = await viewModel.saveMenuWithNameAndComment(
          '',
          'Comment',
        );

        expect(result, isFalse);
        expect(viewModel.error, equals('Ange ett namn för menyn'));
      });
    });

    // -- Loading --------------------------------------------------------------

    group('Menu Loading', () {
      test('should report false when menu not found', () async {
        final result = await viewModel.loadSavedMenu('nonexistent');

        expect(result, isFalse);
        expect(viewModel.error, equals('Menyn kunde inte hittas'));
      });
    });

    // -- Management -----------------------------------------------------------

    group('Menu Management', () {
      test('should clear current menu', () async {
        when(
          () => mockMenuService.generateMenuFromPrompt(
            any(),
            any(),
            recentlyUsedRecipeIds: any(named: 'recentlyUsedRecipeIds'),
            scoringContext: any(named: 'scoringContext'),
            onlyMeal: any(named: 'onlyMeal'),
          ),
        ).thenAnswer((_) async => testMenuSnapshot);
        await viewModel.generateMenu('Valid prompt');
        expect(viewModel.hasMenu, isTrue);

        viewModel.clearMenu();

        expect(viewModel.hasMenu, isFalse);
        expect(viewModel.menu, isEmpty);
        expect(viewModel.lastPrompt, isEmpty);
        expect(viewModel.error, isNull);
      });

      test('should delete saved menu', () async {
        final result = await viewModel.deleteSavedMenu('menu123');
        // With FakeFirestore and no pre-existing menu, delete returns false
        expect(result, isA<bool>());
      });

      test('own-share marks and recipient profiles come from the social '
          'operations', () async {
        final socialOps =
            production.ServiceLocator.get<SocialMenuOperations>()
                as MockSocialMenuOperations;
        final erik = UserProfile.fromMap('e', {'displayName': 'Erik'});
        when(() => socialOps.getOwnMenuShares()).thenAnswer(
          (_) async => {
            'm9': {'e'},
          },
        );
        when(
          () => socialOps.getShareRecipientProfiles(['e']),
        ).thenAnswer((_) async => [erik]);

        expect(await viewModel.getOwnMenuShares(), {
          'm9': {'e'},
        });
        expect(await viewModel.getShareRecipientProfiles(['e']), [erik]);
      });

      test('should refresh saved menus', () async {
        final socialOps =
            production.ServiceLocator.get<SocialMenuOperations>()
                as MockSocialMenuOperations;
        when(
          () => socialOps.getMenusSharedWithMe(),
        ).thenAnswer((_) async => <Map<String, dynamic>>[]);

        await viewModel.refreshSavedMenus();
        expect(viewModel.savedMenus, isA<List<SavedMenuInfo>>());
      });

      test('refreshSavedMenus reports a failed load instead of an empty '
          'list', () async {
        final socialOps =
            production.ServiceLocator.get<SocialMenuOperations>()
                as MockSocialMenuOperations;
        when(
          () => socialOps.getMenusSharedWithMe(),
        ).thenAnswer((_) => Future<List<Map<String, dynamic>>>.error('down'));

        await expectLater(viewModel.refreshSavedMenus(), throwsA('down'));
      });
    });

    // -- Social ---------------------------------------------------------------

    group('Social Features', () {
      test('should get available shared menus', () async {
        final menus = await viewModel.getAvailableSharedMenus();
        expect(menus, isA<List<Map<String, dynamic>>>());
      });

      test('should import shared menu', () async {
        final result = await viewModel.importSharedMenu('shared123');
        expect(result, isA<bool>());
      });

      test('should mark shared menu as viewed', () async {
        await viewModel.markSharedMenuAsViewed('shared123');
        // void method, verify no throw
        expect(
          () => viewModel.markSharedMenuAsViewed('shared123'),
          returnsNormally,
        );
      });
    });

    // -- Recipe Operations ----------------------------------------------------

    group('Recipe Operations', () {
      test('should expose available recipes from service', () async {
        final pool = await viewModel.getAvailableRecipesAsync();
        expect(pool, isNotEmpty);
        expect(viewModel.hasAvailableRecipes, isTrue);
        expect(pool, contains(testRecipe));
        expect(pool, contains(testRecipe2));
      });

      test('should track menu state after generation', () async {
        when(
          () => mockMenuService.generateMenuFromPrompt(
            any(),
            any(),
            recentlyUsedRecipeIds: any(named: 'recentlyUsedRecipeIds'),
            scoringContext: any(named: 'scoringContext'),
            onlyMeal: any(named: 'onlyMeal'),
          ),
        ).thenAnswer((_) async => testMenuSnapshot);
        await viewModel.generateMenu('Valid prompt');

        expect(viewModel.menu['Middag'], hasLength(1));
        expect(viewModel.menu['Frukost'], hasLength(1));
        expect(viewModel.totalRecipeCount, equals(2));
      });
    });

    // -- Error Handling -------------------------------------------------------

    group('Error Handling', () {
      test('should clear error', () async {
        await viewModel.generateMenu('');
        expect(viewModel.hasError, isTrue);

        viewModel.clearError();

        expect(viewModel.error, isNull);
        expect(viewModel.hasError, isFalse);
      });

      // BUT-1628: dispose() disposes _stateManager before super.dispose(), and
      // MenuStateManager.clearError() notifies unconditionally. A late
      // clearError() from a view teardown must be an inert no-op, not a crash.
      test('clearError after dispose is a no-op instead of throwing', () {
        final disposable = MenuViewModel(
          recipeService: mockRecipeService,
          menuService: mockMenuService,
          analyticsService: mockAnalyticsService,
        );
        var notified = 0;
        disposable.addListener(() => notified++);

        disposable.dispose();

        expect(disposable.clearError, returnsNormally);
        expect(notified, 0);
      });

      test('should handle concurrent operations', () async {
        when(
          () => mockMenuService.generateMenuFromPrompt(
            any(),
            any(),
            recentlyUsedRecipeIds: any(named: 'recentlyUsedRecipeIds'),
            scoringContext: any(named: 'scoringContext'),
            onlyMeal: any(named: 'onlyMeal'),
          ),
        ).thenAnswer((_) async => testMenuSnapshot);

        final future1 = viewModel.generateMenu('First prompt');
        final future2 = viewModel.generateMenu('Second prompt');

        await Future.wait([future1, future2]);

        expect(viewModel.hasMenu, isTrue);
      });
    });

    // -- Disposal -------------------------------------------------------------

    group('Disposal', () {
      test('should clean up resources on dispose', () {
        final vm = MenuViewModel(
          recipeService: mockRecipeService,
          menuService: mockMenuService,
          analyticsService: mockAnalyticsService,
        );
        expect(() => vm.dispose(), returnsNormally);
      });

      test('should throw on double dispose', () {
        final vm = MenuViewModel(
          recipeService: mockRecipeService,
          menuService: mockMenuService,
          analyticsService: mockAnalyticsService,
        );
        vm.dispose();
        expect(() => vm.dispose(), throwsFlutterError);
      });
    });

    // -- P5-U25: fewer dishes than asked is a partial outcome ------------------
    group('P5-U25 partial generation', () {
      ParsedMenuRequest request(
        Map<String, int> counts, {
        int pins = 0,
        int rulePins = 0,
      }) => ParsedMenuRequest(
        slotRequests: [
          for (final e in counts.entries)
            SlotRequest(
              mealType: e.key,
              subRequests: [RecipeConstraint(count: e.value)],
            ),
        ],
        globalAllergenAvoid: const {},
        globalDietaryRequire: const {},
        dayPins: [
          for (var i = 0; i < pins; i++)
            const DayPin(
              weekdayIndex: 5,
              mealType: 'middag',
              constraint: RecipeConstraint(count: 1),
            ),
          for (var i = 0; i < rulePins; i++)
            const DayPin(
              weekdayIndex: 1,
              mealType: 'middag',
              constraint: RecipeConstraint(count: 1),
              fromRule: true,
            ),
        ],
        trace: const ExtractionTrace(),
        rawPrompt: 'p',
      );

      void answer(Map<String, List<Recipe>> menu, ParsedMenuRequest? parsed) {
        when(
          () => mockMenuService.generateMenuFromPrompt(
            any(),
            any(),
            recentlyUsedRecipeIds: any(named: 'recentlyUsedRecipeIds'),
            scoringContext: any(named: 'scoringContext'),
            onlyMeal: any(named: 'onlyMeal'),
          ),
        ).thenAnswer((_) async => menu);
        when(
          () => mockMenuService.parsePrompt(any()),
        ).thenAnswer((_) async => parsed);
      }

      test('2 of 5 asked is partial and names the short meal type', () async {
        answer({
          'Middag': [testRecipe, testRecipe2],
        }, request({'middag': 5}));

        await viewModel.generateMenu('5 middagar');

        final partial = viewModel.partialOutcome;
        expect(partial, isNotNull);
        expect(partial!.found, 2);
        expect(partial.requested, 5);
        expect(partial.missing.single.mealType, 'middag');
        expect(partial.missing.single.missing, 3);
      });

      test('a day pin asks for one dish more', () async {
        answer({
          'Middag': [testRecipe, testRecipe2],
        }, request({'middag': 2}, pins: 1));

        await viewModel.generateMenu('2 middagar och tacofredag');

        expect(viewModel.partialOutcome!.requested, 3);
        expect(viewModel.partialOutcome!.found, 2);
      });

      test('a saved rule\'s dish is not counted as asked for', () async {
        answer({
          'Middag': [testRecipe, testRecipe2],
        }, request({'middag': 2}, rulePins: 1));

        await viewModel.generateMenu('2 middagar');

        expect(viewModel.partialOutcome, isNull);
      });

      test('everything asked for is not partial', () async {
        answer({
          'Middag': [testRecipe],
          'Frukost': [testRecipe2],
        }, request({'middag': 1, 'frukost': 1}));

        await viewModel.generateMenu('1 middag 1 frukost');

        expect(viewModel.partialOutcome, isNull);
      });

      test('an unparsable prompt never invents a gap', () async {
        answer({
          'Middag': [testRecipe],
        }, null);

        await viewModel.generateMenu('något');

        expect(viewModel.partialOutcome, isNull);
      });

      test(
        'clearing or loading another menu ends the partial outcome',
        () async {
          answer({
            'Middag': [testRecipe],
          }, request({'middag': 4}));
          await viewModel.generateMenu('4 middagar');
          expect(viewModel.partialOutcome, isNotNull);

          viewModel.clearMenu();
          expect(viewModel.partialOutcome, isNull);

          await viewModel.generateMenu('4 middagar');
          expect(viewModel.partialOutcome, isNotNull);
          viewModel.loadFromSharedMenu(
            SharedMenu.create(
              sharedByUserId: testUserId,
              sharedByDisplayName: 'Test',
              sharedToUserIds: [testFriendId],
              menuTitle: 'Delad',
              menuSnapshot: {
                'Middag': [testRecipe],
              },
              shareMessage: '',
            ),
          );
          expect(viewModel.partialOutcome, isNull);
        },
      );
    });

    // -- P6-U01: no matches is an outcome, an empty library an error --------
    //
    // Before P6-U01 an empty result threw errorGeneric ("Ett fel
    // uppstod").
    group('TR::FLOW::01::genererar::0-recept-placerade', () {
      test('an empty result is the no-match outcome, never an error', () async {
        when(
          () => mockMenuService.generateMenuFromPrompt(
            any(),
            any(),
            recentlyUsedRecipeIds: any(named: 'recentlyUsedRecipeIds'),
            scoringContext: any(named: 'scoringContext'),
            onlyMeal: any(named: 'onlyMeal'),
          ),
        ).thenAnswer((_) async => <String, List<Recipe>>{});
        when(() => mockMenuService.parsePrompt(any())).thenAnswer(
          (_) async => const ParsedMenuRequest(
            slotRequests: [],
            globalAllergenAvoid: {},
            globalDietaryRequire: {},
            dayPins: [],
            trace: ExtractionTrace(
              understood: [
                TraceEntry(label: '3 middagar', category: TraceCategory.count),
                TraceEntry(
                  label: 'Under 30 min',
                  category: TraceCategory.time,
                ),
                TraceEntry(
                  label: 'Vegetariskt',
                  category: TraceCategory.dietary,
                ),
                TraceEntry(
                  label: 'inget nötter',
                  category: TraceCategory.allergen,
                ),
              ],
            ),
            rawPrompt: 'p',
          ),
        );

        await viewModel.generateMenu('3 vegetariska middagar under 30 min');

        expect(viewModel.hasError, isFalse);
        expect(viewModel.error, isNull);
        expect(viewModel.hasMenu, isFalse);
        final outcome = viewModel.noMatchOutcome;
        expect(outcome, isNotNull);
        expect(outcome!.poolSize, 2, reason: 'the two recipes in the library');
        expect(
          outcome.constraints,
          ['Under 30 min', 'Vegetariskt', 'utan nötter'],
          reason: 'what stopped it, without the count',
        );
      });

      test(
        'an empty library keeps its own error, not the no-match state',
        () async {
          mockRecipeService.setRecipeState(
            recipes: [],
            currentUserId: testUserId,
            isInitialized: true,
            isLoading: false,
            error: null,
          );

          await viewModel.generateMenu('Veckomeny');

          expect(viewModel.noMatchOutcome, isNull);
          expect(viewModel.hasError, isTrue);
          expect(viewModel.error, contains('Inga recept tillgängliga'));
        },
      );

      test('a later match or clearing ends the no-match outcome', () async {
        when(
          () => mockMenuService.generateMenuFromPrompt(
            any(),
            any(),
            recentlyUsedRecipeIds: any(named: 'recentlyUsedRecipeIds'),
            scoringContext: any(named: 'scoringContext'),
            onlyMeal: any(named: 'onlyMeal'),
          ),
        ).thenAnswer((_) async => <String, List<Recipe>>{});
        await viewModel.generateMenu('omöjligt');
        expect(viewModel.noMatchOutcome, isNotNull);

        viewModel.clearMenu();
        expect(viewModel.noMatchOutcome, isNull);

        await viewModel.generateMenu('omöjligt');
        when(
          () => mockMenuService.generateMenuFromPrompt(
            any(),
            any(),
            recentlyUsedRecipeIds: any(named: 'recentlyUsedRecipeIds'),
            scoringContext: any(named: 'scoringContext'),
            onlyMeal: any(named: 'onlyMeal'),
          ),
        ).thenAnswer((_) async => testMenuSnapshot);
        await viewModel.generateMenu('Veckomeny');
        expect(viewModel.noMatchOutcome, isNull);
        expect(viewModel.hasMenu, isTrue);
      });
    });

    // -- BUT-1317: Personal flow allergen/dietary safety -----------------------
    //
    // The personal weekly-menu flow must filter out recipes containing the
    // user's tracked allergens / failing dietary prefs BY DEFAULT (honoring
    // includeUnknownInMenu).
    // Before BUT-1317 the MenuViewModel constructed MenuGenerator with the
    // filter flags defaulting OFF, so a nut-allergic user could be served nut
    // recipes. These tests construct the real MenuViewModel (exercising the
    // exact wiring the bug lived in) and assert the unsafe recipes are gone.
    // They would FAIL on the old default (filters off => unsafe recipe kept).
    group('BUT-1317 personal flow allergen/dietary safety', () {
      TagResult tagWith({
        Map<String, TriState>? allergen,
        Map<String, TriState>? dietary,
      }) {
        return TagResult(
          tags: const {},
          allergenStatus: allergen ?? const {},
          dietaryStatus: dietary ?? const {},
          coverage: 1.0,
          generatedAt: DateTime.now(),
          // Fresh version: these tests pin UNKNOWN-vs-FREE handling for
          // TRUSTED tags. An unversioned (stale) FREE downgrades to UNKNOWN
          // by design since BUT-1464 — that path is tested in
          // menu_household_allergen_test.dart.
          generatorVersion: kTagGeneratorVersion,
        );
      }

      Recipe recipeWith(String id, TagResult tag) {
        return RecipeBuilder()
            .withId(id)
            .withTitle(id)
            .withMealType('Middag')
            .withTagResult(tag)
            .build();
      }

      // Re-create the VM with a UserService whose prefs we control, plus a
      // recipe pool seeded for the scenario under test.
      MenuViewModel buildVmWith({
        required UserAllergenPreferences prefs,
        required List<Recipe> recipes,
      }) {
        stubOwnPreferences(mockUserService, prefs);
        mockRecipeService.setRecipeState(
          recipes: recipes,
          currentUserId: testUserId,
          currentUserDisplayName: 'Test User',
          isInitialized: true,
          isLoading: false,
          error: null,
        );
        return MenuViewModel(
          recipeService: mockRecipeService,
          menuService: mockMenuService,
          analyticsService: mockAnalyticsService,
        );
      }

      test(
        'the vote sheet\'s async pool drops a child\'s fish recipe',
        () async {
          final householdRepo = _MockHouseholdRepository();
          final dinerRepo = _MockDinerProfileRepository();
          final permission = _MockPermissionService();
          when(() => permission.currentUserId).thenReturn('u1');
          when(() => householdRepo.getActiveForUser('u1')).thenAnswer(
            (_) async => Household(
              id: 'hh1',
              name: Household.defaultName,
              members: const [],
              createdBy: 'u1',
              createdAt: DateTime(2026),
              updatedAt: DateTime(2026),
            ),
          );
          when(() => dinerRepo.getByHousehold('hh1')).thenAnswer(
            (_) async => [
              DinerProfile(
                id: 'kid',
                householdId: 'hh1',
                name: 'Testbarn',
                ageBand: DinerAgeBand.child,
                allergenPreferences: const UserAllergenPreferences(
                  trackedAllergens: {'fisk'},
                  trackedDietary: {},
                ),
                createdBy: 'u1',
              ),
            ],
          );
          TestServiceLocator.registerMock<HouseholdRepository>(householdRepo);
          TestServiceLocator.registerMock<DinerProfileRepository>(dinerRepo);
          TestServiceLocator.registerMock<PermissionService>(permission);
          addTearDown(() {
            TestServiceLocator.unregister<HouseholdRepository>();
            TestServiceLocator.unregister<DinerProfileRepository>();
            TestServiceLocator.unregister<PermissionService>();
          });

          final fish = recipeWith(
            'fish',
            tagWith(allergen: {'fisk': TriState.contains}),
          );
          final veg = recipeWith(
            'veg',
            tagWith(allergen: {'fisk': TriState.free}),
          );
          final vm = buildVmWith(
            prefs: const UserAllergenPreferences(
              trackedAllergens: {},
              trackedDietary: {},
            ),
            recipes: [fish, veg],
          );
          addTearDown(vm.dispose);

          final pool = await vm.getAvailableRecipesAsync();
          expect(pool.map((r) => r.id), ['veg']);
        },
      );

      test(
        'BUT-1820: loading a shared menu forgets the last pool stats, so no '
        'allergen hint describes a menu it never filtered',
        () async {
          final nutFree = recipeWith(
            'nut_free',
            tagWith(allergen: {'nötter': TriState.free}),
          );
          final containsNuts = recipeWith(
            'contains_nuts',
            tagWith(allergen: {'nötter': TriState.contains}),
          );
          final vm = buildVmWith(
            prefs: const UserAllergenPreferences(
              trackedAllergens: {'nötter'},
              trackedDietary: {},
              includeUnknownInMenu: true,
            ),
            recipes: [nutFree, containsNuts],
          );
          addTearDown(vm.dispose);

          await vm.getAvailableRecipesAsync();
          expect(vm.hiddenByFamilyCount, 1);

          vm.loadFromSharedMenu(
            SharedMenu.create(
              sharedByUserId: testFriendId,
              sharedByDisplayName: 'Vän',
              sharedToUserIds: [testUserId],
              menuTitle: 'Delad',
              menuSnapshot: {
                'Middag': [containsNuts],
              },
              shareMessage: '',
            ),
          );
          expect(vm.hiddenByFamilyCount, 0);
        },
      );

      test(
        'criterion 1: excludes a recipe CONTAINING a tracked allergen by default',
        () async {
          final nutFree = recipeWith(
            'nut_free',
            tagWith(allergen: {'nötter': TriState.free}),
          );
          final containsNuts = recipeWith(
            'contains_nuts',
            tagWith(allergen: {'nötter': TriState.contains}),
          );

          final vm = buildVmWith(
            prefs: const UserAllergenPreferences(
              trackedAllergens: {'nötter'},
              trackedDietary: {},
              includeUnknownInMenu: true,
            ),
            recipes: [nutFree, containsNuts],
          );
          addTearDown(vm.dispose);

          final ids = (await vm.getAvailableRecipesAsync())
              .map((r) => r.id)
              .toSet();
          expect(ids, contains('nut_free'));
          expect(
            ids,
            isNot(contains('contains_nuts')),
            reason:
                'nut-allergic user must never get a nut recipe in the personal menu',
          );
        },
      );

      test(
        'criterion 2: excludes a recipe failing a tracked dietary preference',
        () async {
          final vegetarian = recipeWith(
            'vegetarian',
            tagWith(dietary: {'vegetarisk': TriState.free}),
          );
          final notVegetarian = recipeWith(
            'not_vegetarian',
            tagWith(dietary: {'vegetarisk': TriState.contains}),
          );

          final vm = buildVmWith(
            prefs: const UserAllergenPreferences(
              trackedAllergens: {},
              trackedDietary: {'vegetarisk'},
              includeUnknownInMenu: true,
            ),
            recipes: [vegetarian, notVegetarian],
          );
          addTearDown(vm.dispose);

          final ids = (await vm.getAvailableRecipesAsync())
              .map((r) => r.id)
              .toSet();
          expect(ids, contains('vegetarian'));
          expect(ids, isNot(contains('not_vegetarian')));
        },
      );

      test(
        'criterion 3: includeUnknownInMenu=false excludes UNKNOWN-status recipes',
        () async {
          final free = recipeWith(
            'free',
            tagWith(allergen: {'nötter': TriState.free}),
          );
          final unknown = recipeWith(
            'unknown',
            tagWith(allergen: {'nötter': TriState.unknown}),
          );

          final vm = buildVmWith(
            prefs: const UserAllergenPreferences(
              trackedAllergens: {'nötter'},
              trackedDietary: {},
              includeUnknownInMenu: false,
            ),
            recipes: [free, unknown],
          );
          addTearDown(vm.dispose);

          final ids = (await vm.getAvailableRecipesAsync())
              .map((r) => r.id)
              .toSet();
          expect(
            ids,
            equals({'free'}),
            reason: 'strict mode must drop UNKNOWN-status recipes',
          );
        },
      );

      test(
        'criterion 3: includeUnknownInMenu=true keeps UNKNOWN-status recipes',
        () async {
          final free = recipeWith(
            'free',
            tagWith(allergen: {'nötter': TriState.free}),
          );
          final unknown = recipeWith(
            'unknown',
            tagWith(allergen: {'nötter': TriState.unknown}),
          );

          final vm = buildVmWith(
            prefs: const UserAllergenPreferences(
              trackedAllergens: {'nötter'},
              trackedDietary: {},
              includeUnknownInMenu: true,
            ),
            recipes: [free, unknown],
          );
          addTearDown(vm.dispose);

          final ids = (await vm.getAvailableRecipesAsync())
              .map((r) => r.id)
              .toSet();
          expect(
            ids,
            equals({'free', 'unknown'}),
            reason: 'tolerant mode must keep UNKNOWN-status recipes',
          );
        },
      );

      test(
        'no-regression: with no tracked prefs the full pool is still available',
        () async {
          final a = recipeWith(
            'a',
            tagWith(allergen: {'nötter': TriState.free}),
          );
          final b = recipeWith(
            'b',
            tagWith(allergen: {'nötter': TriState.contains}),
          );

          final vm = buildVmWith(
            prefs: const UserAllergenPreferences(
              trackedAllergens: {},
              trackedDietary: {},
            ),
            recipes: [a, b],
          );
          addTearDown(vm.dispose);

          // Filtering is ON but there is nothing to filter against, so the pool
          // is unchanged — confirms we didn't over-filter when prefs are empty.
          final ids = (await vm.getAvailableRecipesAsync())
              .map((r) => r.id)
              .toSet();
          expect(ids, equals({'a', 'b'}));
        },
      );
    });
  });
}
