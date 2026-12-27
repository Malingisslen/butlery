/// Test Service Locator matching production DI patterns
///
/// This service locator mimics the production ServiceLocator.get() pattern
/// while providing test-specific mock registration and management.
library;

import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:butlery/core/di/service_roles_registration.dart';
import '../factories/mock_factory.dart';
import '../mocks/production_mocks.dart';
import '../mocks/service_mocks.dart';
import '../mocks/fallback_values.dart';
import '../mocks/firestore_singleton.dart';
import 'generated/production_mock_fallbacks.dart';
import 'package:butlery/services/feature_flags/recipe_invitations_gate.dart';
import 'package:butlery/services/feature_flags/recipe_links_gate.dart';

// Repository interfaces
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/recipe_repository.dart';
import 'package:butlery/repositories/interfaces/trash_repository.dart';
import 'package:butlery/repositories/interfaces/user_repository.dart';
import 'package:butlery/repositories/interfaces/shopping_repository.dart';
import 'package:butlery/repositories/firestore_repository.dart';
import 'package:butlery/repositories/interfaces/comments_repository.dart';
import 'package:butlery/repositories/interfaces/ratings_repository.dart';
import 'package:butlery/repositories/interfaces/notifications_repository.dart';
import 'package:butlery/repositories/interfaces/messaging_repository.dart';
import 'package:butlery/repositories/interfaces/friends_repository.dart';
import 'package:butlery/repositories/interfaces/analytics_repository.dart';
import 'package:butlery/services/menu/usual_week_days.dart';
import 'package:butlery/services/import/heirloom_bridge.dart';

// Service interfaces
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/connectivity_monitoring_service.dart';
import 'package:butlery/services/storage_service.dart';
import 'package:butlery/services/image_picker_service.dart';
import 'package:butlery/services/voice/voice_capture_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/services/unified/unified_friends_service.dart';
import 'package:butlery/services/unified/operations/social_menu_operations.dart';

// Family-rating layer (production: social_module). Registered here so any
// view/widget test that renders RecipeDetailView (→ FamilyRatingBreakdown
// resolves these at build time) doesn't throw "not registered" (BUT-1448).
import 'package:mocktail/mocktail.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/repositories/interfaces/diner_profile_repository.dart';
import 'package:butlery/services/family/household_roster_service.dart';
import 'package:butlery/services/family/family_rating_service.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/family_rating.dart';

// ViewModel imports
import 'package:butlery/viewmodels/photo_import_viewmodel.dart';
import 'package:butlery/viewmodels/recipe_list_viewmodel.dart';
import 'package:butlery/viewmodels/shared_content/shared_content_coordinator_viewmodel.dart';
import 'package:butlery/viewmodels/social/activity_feed_viewmodel.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/nutrition/nutrient_values.dart';
import 'package:butlery/services/nutrition/nutrition_calculator.dart';
import 'package:butlery/services/nutrition/nutrition_service.dart';
import 'package:butlery/services/nutrition/nutrition_table.dart';
import '../mocks/widget_mocks.dart';

// Service imports for Phase 4
// (ActivityService removed - dead code)

// View testing specific imports (mock_view_models.dart not wired up)

// Core interfaces - production ServiceLocator integration removed for E2E simplification

// BUT-1448: lightweight mocks for the family-rating layer. Stubbed to the
// "no ratings" path so FamilyRatingBreakdown renders nothing (its default)
// without Firebase. Tests that exercise family ratings register their own via
// TestServiceLocator.registerSingleton (which unregisters-first).
class _MockHouseholdRepository extends Mock implements HouseholdRepository {}

class _MockDinerProfileRepository extends Mock
    implements DinerProfileRepository {}

// BUT-643: the recipe detail's nutrition section builds a NutritionViewModel
// on open; an empty summary keeps it quiet (nothing counted, strip hidden).
class _FakeNutritionService extends Fake implements NutritionService {
  @override
  Future<NutritionSummary> summarize(Recipe recipe) async =>
      const NutritionSummary(
        total: NutrientValues.zero,
        basePortions: null,
        lines: [],
      );

  @override
  Future<NutritionTable> table() async => NutritionTable.fromJsonStrings(
    foodsJson: '{"version":"","foods":[]}',
    matchingJson: '{"ingredients":{}}',
  );
}

class _MockHouseholdRosterService extends Mock
    implements HouseholdRosterService {}

class _MockFamilyRatingService extends Mock implements FamilyRatingService {}

/// Test service locator that matches production patterns
///
/// Usage:
/// ```dart
/// final authService = ServiceLocator.get<AuthService>();
/// ```
class ServiceLocator {
  /// GetIt instance for dependency injection
  static final GetIt _getIt = GetIt.instance;

  /// Whether the service locator has been initialized
  static bool _initialized = false;

  /// Get a service matching production pattern
  ///
  /// This matches the production pattern:
  /// `ServiceLocator.get<T>()`
  static T get<T extends Object>() {
    if (!_initialized) {
      throw StateError(
        'TestServiceLocator not initialized. Call TestServiceLocator.initialize() first.',
      );
    }
    return _getIt.get<T>();
  }

  /// Check if a service is registered
  static bool isRegistered<T extends Object>() {
    return _initialized && _getIt.isRegistered<T>();
  }
}

/// Test service locator initialization and management
class TestServiceLocator {
  /// Private constructor to prevent instantiation
  TestServiceLocator._();

  /// Initialize the test service locator with mocks
  static Future<void> initialize() async {
    if (ServiceLocator._initialized) {
      await reset();
    }

    // Register all fallback values for Mocktail's any() matcher
    registerAllFallbackValues();

    // Register all mocks matching production services
    await _registerRepositories();
    await _registerServices();
    await _registerViewModels();
    await _registerUtilities();

    // Last, so a hand-written fake above always wins; anything production
    // registers that nothing here covers gets a mock instead of "not registered".
    registerProductionMockFallbacks(ServiceLocator._getIt);

    ServiceLocator._initialized = true;

    // Skip production ServiceLocator initialization for E2E tests to avoid circular dependencies
    if (kDebugMode) {
      debugPrint(
        '✅ TestServiceLocator initialized - skipping production ServiceLocator for E2E testing',
      );
    }
  }

  /// Clear state without resetting registrations
  static Future<void> clearState() async {
    // Clear Firestore data aggressively
    await FirestoreSingleton.clearData();

    // Reset mock states if they have state
    try {
      // Get all registered mocks and reset their states
      if (ServiceLocator._getIt.isRegistered<AuthRepository>()) {
        final authRepo = ServiceLocator._getIt.get<AuthRepository>();
        if (authRepo is FakeAuthRepository) {
          authRepo.setAuthState(userId: null, user: null);
        }
      }
    } catch (e) {
      // Services might not be registered, continue
      debugPrint('Error clearing state: $e');
    }
  }

  /// Complete reset of service locator with aggressive cleanup
  static Future<void> reset() async {
    // Reset GetIt instance completely
    if (ServiceLocator._initialized) {
      try {
        // First clear all states
        await clearState();

        // reset(dispose: true) unregisters everything — no need for manual
        // per-type unregister (the old _unregisterAll was a no-op anyway:
        // it passed Type objects to isRegistered(instance:), which always
        // returned false).
        await ServiceLocator._getIt.reset(dispose: true);
        AnalyticsService.unbindTryLog();
        ServiceLocator._initialized = false;

        // BUT-1155: no real-timer await here. `reset()` runs inside the
        // `testWidgets` fake-async zone for view tests (via
        // teardownViewTestEnvironment); a real `Future.delayed` never fires
        // un-pumped and hangs the runner for the full timeout. The old
        // "GC delay" was folklore — `getIt.reset(dispose: true)` is already
        // awaited and Dart GC is not nudged by awaiting a timer.
      } catch (e) {
        debugPrint('Error during service locator reset: $e');
        // Force reset on error by creating new instance
        try {
          await ServiceLocator._getIt.reset(dispose: true);
        } catch (_) {
          // Ignore secondary error
        }
        ServiceLocator._initialized = false;
      }
    }

    // Production ServiceLocator integration removed for E2E testing simplification

    // Force Firestore hard reset
    await FirestoreSingleton.hardReset();
  }

  /// Register a custom mock (for test-specific overrides)
  static void registerMock<T extends Object>(T mock) {
    if (ServiceLocator._getIt.isRegistered<T>()) {
      ServiceLocator._getIt.unregister<T>();
    }
    ServiceLocator._getIt.registerSingleton<T>(mock);
  }

  /// Register a factory mock
  static void registerFactory<T extends Object>(T Function() factory) {
    if (ServiceLocator._getIt.isRegistered<T>()) {
      ServiceLocator._getIt.unregister<T>();
    }
    ServiceLocator._getIt.registerFactory<T>(factory);
  }

  /// Register a singleton mock (alias for registerMock)
  static void registerSingleton<T extends Object>(T mock) {
    registerMock<T>(mock);
  }

  /// Unregister a service (for test-specific cleanup between cases)
  static void unregister<T extends Object>() {
    if (ServiceLocator._getIt.isRegistered<T>()) {
      ServiceLocator._getIt.unregister<T>();
    }
  }

  /// Get a service from the service locator
  static T get<T extends Object>() {
    return ServiceLocator.get<T>();
  }

  /// Check if a service is registered
  static bool isRegistered<T extends Object>() {
    return ServiceLocator.isRegistered<T>();
  }

  /// Register all repository mocks
  static Future<void> _registerRepositories() async {
    final getIt = ServiceLocator._getIt;

    // Auth Repository
    getIt.registerSingleton<AuthRepository>(
      MockFactory.createAuthRepository(isAuthenticated: false),
    );

    // Recipe Repository
    getIt.registerSingleton<RecipeRepository>(
      MockFactory.createRecipeRepository(),
    );

    // BUT-907: every recipe delete goes through the trash.
    getIt.registerSingleton<TrashRepository>(FakeTrashRepository());

    // User Repository
    getIt.registerSingleton<UserRepository>(
      MockFactory.createUserRepository(),
    );

    // Shopping Repository
    getIt.registerSingleton<ShoppingRepository>(
      MockFactory.createShoppingRepository(),
    );

    // Firestore Repository
    getIt.registerSingleton<FirestoreRepository>(
      MockFactory.createFirestoreRepository(),
    );

    // Comments Repository
    getIt.registerSingleton<CommentsRepository>(
      MockFactory.createCommentsRepository(),
    );

    // Ratings Repository
    getIt.registerSingleton<RatingsRepository>(
      MockFactory.createRatingsRepository(),
    );

    // Notifications Repository
    getIt.registerSingleton<NotificationsRepository>(
      MockFactory.createNotificationsRepository(),
    );

    // Messages Repository
    getIt.registerSingleton<MessagingRepository>(
      MockFactory.createMessagesRepository(),
    );

    // Friends Repository
    getIt.registerSingleton<FriendsRepository>(
      MockFactory.createFriendsRepository(),
    );

    // Groups Repository (no interface exists, register as concrete type)
    getIt.registerSingleton(
      MockFactory.createGroupsRepository(),
    );

    // Analytics Repository
    getIt.registerSingleton<AnalyticsRepository>(
      MockFactory.createAnalyticsRepository(),
    );

    // Family-rating repositories (BUT-1448). ensureForUser is stubbed so the
    // recipe-detail breakdown's load() resolves a household then finds no
    // ratings → renders nothing.
    final householdRepo = _MockHouseholdRepository();
    when(
      () => householdRepo.ensureForUser(any()),
    ).thenAnswer((_) async => Household.create(creatorId: 'test-user-123'));
    // No household and no diner profiles by default: the menu generator reads
    // both, and an unstubbed read throws, which the generator rightly treats
    // as an unreadable family (safety floor).
    when(
      () => householdRepo.getForUser(any()),
    ).thenAnswer((_) async => const []);
    when(
      () => householdRepo.getActiveForUser(any()),
    ).thenAnswer((_) async => null);
    getIt.registerSingleton<HouseholdRepository>(householdRepo);

    final dinerRepo = _MockDinerProfileRepository();
    when(
      () => dinerRepo.getByHousehold(any()),
    ).thenAnswer((_) async => const []);
    getIt.registerSingleton<DinerProfileRepository>(dinerRepo);

    final nutritionService = _FakeNutritionService();
    getIt.registerSingleton<NutritionService>(nutritionService);
  }

  /// Register all service mocks
  static Future<void> _registerServices() async {
    final getIt = ServiceLocator._getIt;

    // Off, as the app ships: a generated mock would answer `isOn` with null.
    getIt.registerSingleton<RecipeInvitationsGate>(
      RecipeInvitationsGate(featureFlags: () => null),
    );
    getIt.registerSingleton<RecipeLinksGate>(
      RecipeLinksGate(featureFlags: () => null),
    );

    // Auth Service
    getIt.registerSingleton<AuthService>(
      MockFactory.createAuthService(isAuthenticated: false),
    );

    // User Service
    getIt.registerSingleton<UserService>(
      MockFactory.createUserService(),
    );
    registerUserServiceRoles(getIt);

    // Permission Service
    getIt.registerSingleton<PermissionService>(
      MockFactory.createPermissionService(),
    );

    // Family-rating services (BUT-1448). getMemberRatings/getRoster stubbed
    // empty so the recipe-detail breakdown settles on the no-ratings path.
    final rosterService = _MockHouseholdRosterService();
    when(
      () => rosterService.getRoster(any()),
    ).thenAnswer((_) async => const <HouseholdRosterMember>[]);
    when(
      () => rosterService.dinersChanged,
    ).thenAnswer((_) => const Stream<void>.empty());
    getIt.registerSingleton<HouseholdRosterService>(rosterService);

    final familyRatingService = _MockFamilyRatingService();
    when(
      () => familyRatingService.getMemberRatings(
        householdId: any(named: 'householdId'),
        recipeId: any(named: 'recipeId'),
      ),
    ).thenAnswer((_) async => const <FamilyRating>[]);
    getIt.registerSingleton<FamilyRatingService>(familyRatingService);

    // Unified Recipe Service
    getIt.registerSingleton<UnifiedRecipeService>(
      MockFactory.createUnifiedRecipeService(),
    );

    // Unified Shopping Service
    getIt.registerSingleton<UnifiedShoppingService>(
      MockFactory.createUnifiedShoppingService(),
    );

    // Unified Friends Service
    getIt.registerSingleton<UnifiedFriendsService>(
      MockFactory.createUnifiedFriendsService(),
    );
    registerFriendsServiceRoles(getIt);

    // Messaging Service
    getIt.registerSingleton(
      MockFactory.createMessagingService(),
    );

    // Notification Service
    getIt.registerSingleton(
      MockFactory.createNotificationService(),
    );

    // Menu Service
    getIt.registerSingleton(
      MockFactory.createMenuService(),
    );

    // Import Manager
    getIt.registerSingleton(
      MockFactory.createImportManager(),
    );

    // Search Service
    getIt.registerSingleton(
      MockFactory.createSearchService(),
    );

    // Recipe Discovery Service
    getIt.registerSingleton(
      MockFactory.createRecipeDiscoveryService(),
    );

    // Analytics Service
    getIt.registerSingleton<AnalyticsService>(
      MockFactory.createAnalyticsService(),
    );
    AnalyticsService.bindTryLog(
      () => getIt.isRegistered<AnalyticsService>()
          ? getIt<AnalyticsService>()
          : null,
    );

    // Storage Service
    getIt.registerSingleton<StorageService>(
      MockFactory.createStorageService(),
    );

    // Image Picker Service
    getIt.registerSingleton<ImagePickerService>(
      MockFactory.createImagePickerService(),
    );

    // Voice Capture Service (VoicePromptButton resolves it in initState —
    // needed by any tree containing a mic, e.g. the comment form)
    getIt.registerSingleton<VoiceCaptureService>(
      MockFactory.createVoiceCaptureService(),
    );

    // The usual week (meny-inkop 3d): a real one, signed out, so the week
    // menu's views get every middag day and no lunchbox day, as production
    // does before any choice. A mock's null futures would break their build.
    getIt.registerSingleton<UsualWeekDays>(
      UsualWeekDays(currentUserId: () => null),
    );

    // Dialog Service
    getIt.registerSingleton(
      MockFactory.createDialogService(),
    );

    // Connectivity Service
    getIt.registerSingleton(
      MockFactory.createConnectivityService(),
    );

    // Connectivity Monitoring Service
    getIt.registerSingleton<ConnectivityMonitoringService>(
      MockFactory.createConnectivityMonitoringService(),
    );

    // Social Menu Operations (needed by MenuViewModel)
    getIt.registerSingleton<SocialMenuOperations>(
      MockSocialMenuOperations(),
    );
  }

  /// Register all ViewModel mocks
  static Future<void> _registerViewModels() async {
    final getIt = ServiceLocator._getIt;

    // Auth ViewModel
    getIt.registerFactory(
      () => MockFactory.createAuthViewModel(),
    );

    // Recipe Form ViewModel
    getIt.registerFactory(
      () => MockFactory.createRecipeFormViewModel(),
    );

    // Recipe List ViewModel
    getIt.registerFactory<RecipeListViewModel>(
      () => MockFactory.createRecipeListViewModel(),
    );

    // Shopping ViewModel
    getIt.registerFactory<MockShoppingViewModel>(
      () => MockFactory.createShoppingViewModel(),
    );

    // Menu ViewModel
    getIt.registerFactory(
      () => MockFactory.createMenuViewModel(),
    );

    // Friends ViewModel
    getIt.registerFactory(
      () => MockFactory.createFriendsViewModel(),
    );

    // Activity Feed ViewModel
    getIt.registerFactory<ActivityFeedViewModel>(
      () => MockActivityFeedViewModel(),
    );

    // Profile ViewModel
    getIt.registerFactory(
      () => MockFactory.createProfileViewModel(),
    );

    // Settings ViewModel
    getIt.registerFactory(
      () => MockFactory.createSettingsViewModel(),
    );

    // Photo Import ViewModel
    getIt.registerFactory<PhotoImportViewModel>(
      () => MockFactory.createPhotoImportViewModel(),
    );

    // Shared Content Coordinator ViewModel
    getIt.registerFactory<SharedContentCoordinatorViewModel>(
      () => MockFactory.createSharedContentCoordinatorViewModel(),
    );

    // Activity Service removed - dead code
  }

  /// Register utility services
  static Future<void> _registerUtilities() async {
    final getIt = ServiceLocator._getIt;

    // Logger
    getIt.registerSingleton(
      MockFactory.createLogger(),
    );

    // Error Handler
    getIt.registerSingleton(
      MockFactory.createErrorHandler(),
    );

    // Cache Manager
    getIt.registerSingleton(
      MockFactory.createCacheManager(),
    );

    // Network Manager
    getIt.registerSingleton(
      MockFactory.createNetworkManager(),
    );

    // HeirloomBridge — BUT-953 photo-import handoff slot.
    getIt.registerSingleton<HeirloomBridge>(HeirloomBridge());
  }

  /// Configure for specific test scenarios
  static void configureForScenario(TestScenario scenario) {
    switch (scenario) {
      case TestScenario.authenticated:
        _configureAuthenticated();
        break;
      case TestScenario.unauthenticated:
        _configureUnauthenticated();
        break;
      case TestScenario.offline:
        _configureOffline();
        break;
      case TestScenario.error:
        _configureError();
        break;
      case TestScenario.collaborative:
        _configureCollaborative();
        break;
      case TestScenario.viewTesting:
        _configureViewTesting();
        break;
    }
  }

  // ==================== VIEW TESTING SPECIFIC CONFIGURATION ====================

  /// Configure for view testing with enhanced mock capabilities
  static void _configureViewTesting() {
    // ViewModel registrations not yet wired (mock_view_models.dart)
  }

  /// Configure for collaborative view testing scenarios
  static void _configureCollaborative() {
    _configureAuthenticated(); // Base authenticated state
    // Collaborative ViewModel registrations not yet wired (mock_view_models.dart)
  }

  /// Register view-specific mock services
  static Future<void> registerViewTestingServices() async {
    final getIt = ServiceLocator._getIt;

    // Register mock collaborative status service
    getIt.registerSingleton<MockCollaborativeStatusService>(
      MockCollaborativeStatusService(),
    );

    // Register mock view navigation service
    getIt.registerSingleton<MockViewNavigationService>(
      MockViewNavigationService(),
    );

    // Register Swedish localization service
    getIt.registerSingleton<MockSwedishLocalizationService>(
      MockSwedishLocalizationService(),
    );
  }

  /// Quick setup for specific view types
  static Future<void> configureForViewType(ViewType viewType) async {
    switch (viewType) {
      case ViewType.authentication:
        configureForScenario(TestScenario.unauthenticated);
        break;
      case ViewType.recipeEdit:
        configureForScenario(TestScenario.authenticated);
        _configureViewTesting();
        break;
      case ViewType.collaborativeRecipeEdit:
        configureForScenario(TestScenario.collaborative);
        break;
      case ViewType.shopping:
        configureForScenario(TestScenario.authenticated);
        _configureViewTesting();
        break;
      case ViewType.social:
        configureForScenario(TestScenario.authenticated);
        _configureViewTesting();
        break;
      case ViewType.messaging:
        configureForScenario(TestScenario.authenticated);
        _configureViewTesting();
        break;
    }

    await registerViewTestingServices();
  }

  /// Configure for authenticated user scenario
  static void _configureAuthenticated() {
    final authService = MockFactory.createAuthService(
      isAuthenticated: true,
      userId: 'test_user_123',
    );
    registerMock(authService);

    final userService = MockFactory.createUserService();
    registerMock(userService);
  }

  /// Configure for unauthenticated scenario
  static void _configureUnauthenticated() {
    final authService = MockFactory.createAuthService(
      isAuthenticated: false,
    );
    registerMock(authService);
  }

  /// Configure for offline scenario
  static void _configureOffline() {
    final connectivityService = MockFactory.createConnectivityService();
    registerMock(connectivityService);
  }

  /// Configure for error scenario
  static void _configureError() {
    // Configure services to throw errors for testing error handling
  }
}

/// Test scenarios for quick configuration
enum TestScenario {
  authenticated,
  unauthenticated,
  offline,
  error,
  collaborative,
  viewTesting,
}

/// View types for specialized configuration
enum ViewType {
  authentication,
  recipeEdit,
  collaborativeRecipeEdit,
  shopping,
  social,
  messaging,
}

/// Extension to make test context aware of service locator
extension TestServiceLocatorContext on Object {
  /// Get a service from the test container
  T getService<T extends Object>() => ServiceLocator.get<T>();

  /// Check if a service is registered
  bool isServiceRegistered<T extends Object>() =>
      ServiceLocator.isRegistered<T>();
}

// ==================== VIEW TESTING MOCK SERVICES ====================

/// Mock collaborative status service for view testing.
class MockCollaborativeStatusService {
  bool _isCollaborative = false;
  bool _hasConflicts = false;
  List<String> _activeCollaborators = [];

  bool get isCollaborative => _isCollaborative;
  bool get hasConflicts => _hasConflicts;
  List<String> get activeCollaborators => List.from(_activeCollaborators);

  void setCollaborativeState({
    bool? isCollaborative,
    bool? hasConflicts,
    List<String>? collaborators,
  }) {
    if (isCollaborative != null) _isCollaborative = isCollaborative;
    if (hasConflicts != null) _hasConflicts = hasConflicts;
    if (collaborators != null) _activeCollaborators = collaborators;
  }

  Future<void> resolveConflict() async {
    await Future.delayed(const Duration(milliseconds: 200));
    _hasConflicts = false;
  }
}

/// Mock view navigation service for testing navigation in views.
class MockViewNavigationService {
  final List<String> _navigationHistory = [];
  String? _currentRoute;

  List<String> get navigationHistory => List.from(_navigationHistory);
  String? get currentRoute => _currentRoute;

  Future<void> navigateTo(
    String route, {
    Map<String, dynamic>? arguments,
  }) async {
    _navigationHistory.add(route);
    _currentRoute = route;
  }

  Future<void> goBack() async {
    if (_navigationHistory.isNotEmpty) {
      _navigationHistory.removeLast();
      _currentRoute = _navigationHistory.isNotEmpty
          ? _navigationHistory.last
          : null;
    }
  }

  void clearHistory() {
    _navigationHistory.clear();
    _currentRoute = null;
  }
}

/// Mock Swedish localization service for testing Swedish UI.
class MockSwedishLocalizationService {
  final Map<String, String> _swedishTranslations = {
    'login': 'Logga in',
    'register': 'Registrera',
    'email': 'E-post',
    'password': 'Lösenord',
    'save': 'Spara',
    'cancel': 'Avbryt',
    'error': 'Fel',
    'loading': 'Laddar',
    'recipe': 'Recept',
    'ingredients': 'Ingredienser',
    'instructions': 'Instruktioner',
    'portions': 'Portioner',
    'shopping_list': 'Inköpslista',
    'add_item': 'Lägg till vara',
    'friends': 'Vänner',
    'share': 'Dela',
  };

  String translate(String key) {
    return _swedishTranslations[key] ?? key;
  }

  String get currentLocale => 'sv_SE';

  bool get isSwedish => true;

  void addTranslation(String key, String translation) {
    _swedishTranslations[key] = translation;
  }
}
