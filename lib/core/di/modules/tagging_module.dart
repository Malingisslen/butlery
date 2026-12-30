/// Tagging module for automatic recipe tag generation.
///
/// This module handles ingredient lookup and tag generation:
/// - Ingredient database access (Firebase Firestore)
/// - User-defined ingredient overrides
/// - 4-phase tag generation system
/// - Allergen and dietary status calculation
///
/// Depends on Core Module for Firestore and Auth access.
library;

import 'package:cloud_functions/cloud_functions.dart';
import 'package:get_it/get_it.dart';

import 'package:butlery/core/di/interfaces/di_module.dart';
import 'package:butlery/core/di/interfaces/service_health.dart';
import 'package:butlery/core/di/home_household_from_locator.dart';
import 'package:butlery/core/di/modules/core_module.dart';
import 'package:butlery/core/providers/application_provider.dart';

import 'package:butlery/repositories/firestore_repository.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/guest/guest_status.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/storage_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/upload/image_upload_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/repositories/interfaces/household_meaning_repository.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/repositories/interfaces/usual_weeks_repository.dart';
import 'package:butlery/repositories/interfaces/invited_recipe_repository.dart';
import 'package:butlery/repositories/interfaces/recipe_repository.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/repositories/firebase/firebase_audit_repository.dart';
import 'package:butlery/repositories/firebase/firebase_household_meaning_repository.dart';
import 'package:butlery/repositories/firebase/firebase_usual_weeks_repository.dart';
import 'package:butlery/repositories/firebase/firebase_ingredient_repository.dart';
import 'package:butlery/repositories/firebase/firebase_user_ingredient_repository.dart';
import 'package:butlery/repositories/firebase/firebase_personal_tag_repository.dart';
import 'package:butlery/repositories/firebase/firebase_personal_tag_group_repository.dart';
import 'package:butlery/repositories/tag_overrides_log_repository.dart';
import 'package:butlery/repositories/interfaces/allergen_confirmation_repository.dart';
import 'package:butlery/repositories/firebase/firebase_allergen_confirmation_repository.dart';

import 'package:butlery/services/nutrition/nutrition_service.dart';
import 'package:butlery/services/ingredients/ingredient_id_resolver.dart';
import 'package:butlery/services/parsing/ingredient_registry_service.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/swapped_dish_service.dart';
import 'package:butlery/services/tagging/tagging_service.dart';
import 'package:butlery/services/tagging/personal_tag_crud_service.dart';
import 'package:butlery/services/tagging/personal_tag_rule_evaluator.dart';
import 'package:butlery/services/tagging/cookbook_service.dart';
import 'package:butlery/services/tagging/personal_tag_service.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/tagging/tag_config_service.dart';
import 'package:butlery/services/tagging/allergen_confirmation_service.dart';
import 'package:butlery/services/family/own_households.dart';
import 'package:butlery/services/menu/usual_weeks_service.dart';
import 'package:butlery/services/tagging/food_correction_sender.dart';
import 'package:butlery/services/tagging/household_meaning_service.dart';
import 'package:butlery/services/tagging/tag_editing_service.dart';
import 'package:butlery/services/tagging/tag_resolution_service.dart';
import 'package:butlery/services/tagging/tagging_events_tracker.dart';
import 'package:butlery/repositories/interfaces/analytics_repository.dart';

// Re-export RetaggingScheduler for app-level integration
// Note: RetaggingScheduler requires callback functions for recipes,
// so it must be instantiated at the app level, not in DI
export 'package:butlery/services/tagging/retagging_scheduler.dart';

/// Tagging module providing automatic recipe tagging services.
///
/// Registers:
/// - [TagConfigService] - Firebase-backed tag configuration with caching
/// - [IngredientRepository] - Global ingredient database access
/// - [UserIngredientRepository] - User-defined ingredient overrides
/// - [IngredientLookupService] - Ingredient matching and lookup
/// - [TaggingService] - Main tagging orchestrator
/// - [FirebasePersonalTagRepository] - User-defined personal tags
/// - [FirebasePersonalTagGroupRepository] - Personal tag groups/folders
/// - [PersonalTagService] - Personal tag management and rule evaluation
class TaggingModule implements DIModule {
  @override
  String get name => 'Tagging';

  @override
  List<Type> get dependencies => [CoreModule];

  @override
  List<Type> get provides => [
    TagConfigService,
    IngredientRepository,
    IngredientIdResolver,
    UserIngredientRepository,
    IngredientLookupService,
    TaggingEventsTracker,
    TaggingService,
    FirebasePersonalTagRepository,
    FirebasePersonalTagGroupRepository,
    PersonalTagCrudService,
    PersonalTagRuleEvaluator,
    PersonalTagService,
    CookbookService,
    TagEditingService,
    TagResolutionService,
    TagOverridesLogRepository,
    AllergenConfirmationRepository,
    AllergenConfirmationService,
    HouseholdMeaningRepository,
    OwnHouseholds,
    HouseholdMeaningService,
    UsualWeeksRepository,
    UsualWeeksService,
    SwappedDishService,
    FoodCorrectionSender,
  ];

  @override
  int get priority => 5; // After Core (1), before Content (10)

  @override
  Future<void> configureUserScope(GetIt container) async {
    final app = GetIt.instance;

    container.registerLazySingleton<UserIngredientRepository>(
      () => FirebaseUserIngredientRepository(
        authRepository: app<AuthRepository>(),
      ),
      dispose: (s) {
        if (s is FirebaseUserIngredientRepository) s.clearAllCaches();
      },
    );

    // IngredientLookupService depends on UserIngredientRepository (user-scoped)
    // so it must also live in user scope to avoid GetIt resolution failures at boot.
    container.registerLazySingleton<IngredientLookupService>(
      () => IngredientLookupService(
        ingredientRepository: app<IngredientRepository>(),
        userIngredientRepository: container<UserIngredientRepository>(),
        registry: ServiceLocator.tryGet<IngredientRegistryService>,
      ),
    );

    // TaggingService depends on IngredientLookupService + UserIngredientRepository
    container.registerLazySingleton<TaggingService>(
      () => TaggingService(
        lookupService: container<IngredientLookupService>(),
        permissionService: app<PermissionService>(),
        tagConfigService: app<TagConfigService>(),
        userIngredientRepository: container<UserIngredientRepository>(),
        eventsTracker: app<TaggingEventsTracker>(),
        // Weighs ingredient lines so tagging can find the main ingredients.
        nutritionService: container.isRegistered<NutritionService>()
            ? container<NutritionService>()
            : null,
        featureFlags: container.isRegistered<FeatureFlagService>()
            ? container<FeatureFlagService>()
            : null,
        householdMeanings: () async =>
            await ServiceLocator.tryGet<HouseholdMeaningService>()
                ?.meaningsForTagging() ??
            const {},
      ),
      // Disposes the ingredient lookup with it, which drops its listener on
      // the app-wide ingredient list.
      dispose: (s) => s.dispose(),
    );

    // PersonalTagRuleEvaluator depends on IngredientLookupService (user-scoped)
    container.registerLazySingleton<PersonalTagRuleEvaluator>(
      () => PersonalTagRuleEvaluator(
        lookupService: container<IngredientLookupService>(),
        authRepository: app<AuthRepository>(),
      ),
    );

    container.registerLazySingleton<PersonalTagCrudService>(
      () => PersonalTagCrudService(
        tagRepository: app<FirebasePersonalTagRepository>(),
        groupRepository: app<FirebasePersonalTagGroupRepository>(),
        getRecipeRepository: () => app<RecipeRepository>(),
        storageService: () =>
            app.isRegistered<StorageService>() ? app<StorageService>() : null,
        getInvitedRecipes: () =>
            container.isRegistered<InvitedRecipeRepository>()
            ? container<InvitedRecipeRepository>()
            : null,
      ),
      // BUT-1055: run full dispose on user-scope teardown so the
      // `tagsMutated` broadcast controller is closed (onDispose). Without
      // this, GetIt drops the singleton without invoking BaseService.dispose
      // and the controller leaks one instance per logout/login cycle.
      dispose: (s) => s.dispose(),
    );

    container.registerLazySingleton<PersonalTagService>(
      () => PersonalTagService(
        crudService: container<PersonalTagCrudService>(),
        ruleEvaluator: container<PersonalTagRuleEvaluator>(),
        tagRepository: app<FirebasePersonalTagRepository>(),
        groupRepository: app<FirebasePersonalTagGroupRepository>(),
      ),
      dispose: (s) => s.resetForLogout(),
    );

    container.registerLazySingleton<CookbookService>(
      () => CookbookService(
        tagService: container<PersonalTagService>(),
        getRecipeService: () => container<UnifiedRecipeService>(),
        getUploadService: () => container<ImageUploadService>(),
        getStorageService: () => container<StorageService>(),
        getPermissionService: () => container<PermissionService>(),
      ),
      dispose: (s) => s.dispose(),
    );
  }

  @override
  Future<void> configure(GetIt container) async {
    try {
      // Tag configuration service with Firebase + SharedPreferences caching
      container.registerLazySingleton<TagConfigService>(
        () => TagConfigService(
          firestore: container<FirestoreRepository>().firestore,
        ),
      );

      // Global ingredient repository with in-memory caching
      container.registerLazySingleton<IngredientRepository>(
        () => FirebaseIngredientRepository(),
      );

      container.registerLazySingleton<IngredientIdResolver>(
        () => IngredientIdResolver(
          ingredientRepository: container<IngredientRepository>(),
        ),
      );

      // IngredientLookupService, TaggingService, PersonalTagRuleEvaluator,
      // UserIngredientRepository, PersonalTagCrudService, PersonalTagService:
      // registered in configureUserScope (depend on user-scoped deps)

      // Tagging analytics tracker (app-scoped, no user dep)
      container.registerLazySingleton<TaggingEventsTracker>(
        () => TaggingEventsTracker(container<AnalyticsRepository>()),
      );

      // Personal tag repository for user-defined tags
      container.registerLazySingleton<FirebasePersonalTagRepository>(
        () => FirebasePersonalTagRepository(
          authRepository: container<AuthRepository>(),
        ),
      );

      // Personal tag group repository for organizing tags
      container.registerLazySingleton<FirebasePersonalTagGroupRepository>(
        () => FirebasePersonalTagGroupRepository(
          authRepository: container<AuthRepository>(),
        ),
      );

      // BUT-1473: fire-and-forget log of allergen tag-override corrections.
      container.registerLazySingleton<TagOverridesLogRepository>(
        () => TagOverridesLogRepository(),
      );

      container.registerLazySingleton<AllergenConfirmationRepository>(
        () => FirebaseAllergenConfirmationRepository(
          firestore: container<FirestoreRepository>().firestore,
          authRepository: container<AuthRepository>(),
        ),
      );
      container.registerLazySingleton<AllergenConfirmationService>(
        () => AllergenConfirmationService(
          repository: container<AllergenConfirmationRepository>(),
          currentUserId: () => container<AuthRepository>().currentUserId,
          accountChanges: container<AuthRepository>().authStateChanges().map(
            (user) => user?.uid,
          ),
        ),
        dispose: (service) => service.dispose(),
      );

      container.registerLazySingleton<HouseholdMeaningRepository>(
        () => FirebaseHouseholdMeaningRepository(
          firestore: container<FirestoreRepository>().firestore,
          authRepository: container<AuthRepository>(),
        ),
      );
      container.registerLazySingleton<OwnHouseholds>(
        () => OwnHouseholds(
          repository: container<HouseholdMeaningRepository>(),
          homeHouseholdFor: homeHouseholdFromProfile(container),
          currentUserId: () => container<AuthRepository>().currentUserId,
          accountChanges: container<AuthRepository>().authStateChanges().map(
            (user) => user?.uid,
          ),
        ),
        dispose: (households) => households.dispose(),
      );
      // Follows the account rather than living in its scope, so the answers
      // are dropped at sign-out before the next account reads a recipe.
      container.registerLazySingleton<HouseholdMeaningService>(
        () => HouseholdMeaningService(
          repository: container<HouseholdMeaningRepository>(),
          ingredients: container<IngredientRepository>(),
          households: container<OwnHouseholds>(),
          ensureHousehold: (userId) async =>
              (await container<HouseholdRepository>().ensureForUser(userId)).id,
          lookup: ServiceLocator.tryGet<IngredientLookupService>,
          tagging: ServiceLocator.tryGet<TaggingService>,
          ownRecipes: () =>
              ServiceLocator.tryGet<UnifiedRecipeService>()?.ownRecipes ??
              const [],
          saveRecipe: (recipe) =>
              container<UnifiedRecipeService>().personal.saveRetagged(recipe),
          onAnswered: (name, ingredientId) =>
              container<FoodCorrectionSender>().ingredientSaid(
                name,
                ingredientId,
              ),
        ),
        dispose: (service) => service.dispose(),
      );

      container.registerLazySingleton<UsualWeeksRepository>(
        () => FirebaseUsualWeeksRepository(
          firestore: container<FirestoreRepository>().firestore,
          authRepository: container<AuthRepository>(),
          auditRepository: container<FirebaseAuditRepository>(),
        ),
      );
      // Here because it shares [OwnHouseholds] with the service above.
      container.registerLazySingleton<UsualWeeksService>(
        () => UsualWeeksService(
          repository: container<UsualWeeksRepository>(),
          households: container<OwnHouseholds>(),
          householdWeekEnabled: () => container<FeatureFlagService>().isEnabled(
            FeatureFlags.enableHouseholdWeek,
          ),
          profiles: ServiceLocator.tryGet<OwnProfileReader>,
          profileEditor: ServiceLocator.tryGet<OwnProfileEditor>,
          rereadProfile: () async =>
              ServiceLocator.tryGet<ProfileSession>()?.retryLoadProfile(),
        ),
        dispose: (service) => service.dispose(),
      );

      // Follows the account for the same reason; its answers carry the uid.
      container.registerLazySingleton<SwappedDishService>(
        () => SwappedDishService(
          lookup: ServiceLocator.tryGet<IngredientLookupService>,
          tagging: ServiceLocator.tryGet<TaggingService>,
          currentUserId: () => container<AuthRepository>().currentUserId,
        ),
        dispose: (service) => service.dispose(),
      );

      container.registerLazySingleton<FoodCorrectionSender>(
        () => FoodCorrectionSender(
          isEnabled: () => container<FeatureFlagService>().isEnabled(
            FeatureFlags.enableFoodCorrections,
          ),
          // Region pin matches the function's deployment.
          functions: () =>
              FirebaseFunctions.instanceFor(region: 'europe-west1'),
          profile: () =>
              ServiceLocator.tryGet<OwnProfileReader>()?.currentUserProfile,
          isGuest: () => ServiceLocator.tryGet<AuthService>()?.isGuest ?? true,
          isOnline: () =>
              ServiceLocator.tryGet<OfflineService>()?.isOnline ?? true,
          judge: (recipe) async => ServiceLocator.tryGet<TaggingService>()
              ?.generatePhase1Preview(recipe),
        ),
      );

      // Tag editing service for user-driven tag overrides
      container.registerLazySingleton<TagEditingService>(
        () => TagEditingService(
          overridesLog: ServiceLocator.tryGet<TagOverridesLogRepository>,
        ),
      );

      // Tag resolution service - unified tag data for recipes
      container.registerLazySingleton<TagResolutionService>(
        () => TagResolutionService(
          tagEditingService: container<TagEditingService>(),
        ),
      );
    } catch (e) {
      throw DIModuleException(
        name,
        'configuration',
        'Failed to configure tagging services',
        e,
      );
    }
  }

  @override
  Future<void> initialize() async {
    try {
      final container = GetIt.instance;

      // Before anything that can fail below: until it runs, the user's own
      // "free from" corrections do not count either (BUT-2607).
      await container<AllergenConfirmationService>().initialize();
      await container<HouseholdMeaningService>().initialize();
      await container<UsualWeeksService>().initialize();
      await container<SwappedDishService>().initialize();

      // Initialize TagConfigService first (loads tag configs from Firebase)
      final tagConfigService = container<TagConfigService>();
      await tagConfigService.initialize();

      // TaggingService, PersonalTagService etc. are user-scoped.
      // Only initialize them if user scope is active (persisted session).
      if (container.isRegistered<TaggingService>()) {
        final taggingService = container<TaggingService>();
        await taggingService.initialize();
      }

      if (container.isRegistered<PersonalTagService>()) {
        final personalTagService = container<PersonalTagService>();
        await personalTagService.initialize();
      }
    } catch (e) {
      throw DIModuleException(
        name,
        'initialization',
        'Failed to initialize tagging services',
        e,
      );
    }
  }

  @override
  Future<bool> healthCheck() async {
    try {
      final container = GetIt.instance;

      // App-scoped services (always available)
      final services = <String, dynamic>{
        'TagConfigService': container<TagConfigService>(),
        'IngredientRepository': container<IngredientRepository>(),
        'FirebasePersonalTagRepository':
            container<FirebasePersonalTagRepository>(),
        'FirebasePersonalTagGroupRepository':
            container<FirebasePersonalTagGroupRepository>(),
        'TagEditingService': container<TagEditingService>(),
        'TagResolutionService': container<TagResolutionService>(),
      };

      // User-scoped services (only available after login)
      if (container.isRegistered<UserIngredientRepository>()) {
        services['UserIngredientRepository'] =
            container<UserIngredientRepository>();
        services['IngredientLookupService'] =
            container<IngredientLookupService>();
        services['TaggingService'] = container<TaggingService>();
        services['PersonalTagCrudService'] =
            container<PersonalTagCrudService>();
        services['PersonalTagRuleEvaluator'] =
            container<PersonalTagRuleEvaluator>();
        services['PersonalTagService'] = container<PersonalTagService>();
      }

      return await areServicesHealthy(services);
    } catch (e) {
      return false;
    }
  }
}

/// Factory for creating TaggingModule instances.
class TaggingModuleFactory {
  static TaggingModule create() => TaggingModule();
}
