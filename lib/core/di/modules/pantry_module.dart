library;

import 'dart:async';

import 'package:get_it/get_it.dart';

import 'package:butlery/core/utils/logger.dart';

import 'package:butlery/core/di/home_household_from_locator.dart';
import 'package:butlery/core/di/interfaces/di_module.dart';
import 'package:butlery/core/di/interfaces/service_health.dart';
import 'package:butlery/core/di/modules/core_module.dart';
import 'package:butlery/core/di/modules/tagging_module.dart';

import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/repositories/interfaces/pantry_repository.dart';
import 'package:butlery/repositories/firebase/firebase_pantry_repository.dart';
import 'package:butlery/repositories/firebase/firebase_meal_box_repository.dart';
import 'package:butlery/repositories/firebase/firebase_audit_repository.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/repositories/interfaces/meal_box_repository.dart';
import 'package:butlery/repositories/home_household_scope_sync.dart';
import 'package:butlery/repositories/household_pantry_scope.dart';
import 'package:butlery/repositories/meal_box_router.dart';
import 'package:butlery/core/di/meal_box_feature_from_locator.dart';
import 'package:butlery/repositories/pantry_router.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/pantry/household_pantry_merge_service.dart';
import 'package:butlery/services/menu/meal_box_service.dart';

import 'package:butlery/services/ingredient_match_service.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/shopping/shopping_checkoff_pantry_service.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/user_service.dart';

/// The own boxes' repository; stateless, so the router and the merge's count
/// each build one.
FirebaseMealBoxRepository _ownMealBoxes(GetIt container) =>
    FirebaseMealBoxRepository(
      authRepository: container<AuthRepository>(),
      auditRepository: container<FirebaseAuditRepository>(),
    );

class PantryModule implements DIModule {
  @override
  String get name => 'Pantry';

  @override
  List<Type> get dependencies => [CoreModule, TaggingModule];

  @override
  List<Type> get provides => [
    PantryRepository,
    IngredientMatchService,
    PantryService,
    ShoppingCheckoffPantryService,
    MealBoxRepository,
    MealBoxService,
    HouseholdPantryScope,
    HomeHouseholdScopeSync,
    HouseholdPantryMergeService,
  ];

  // Priority between TaggingModule (5) and ContentModule (10) so the
  // pantry is available to any downstream module that wants to surface
  // pantry data (recipe matching etc.).
  @override
  int get priority => 7;

  @override
  Future<void> configureUserScope(GetIt container) async {
    final app = GetIt.instance;

    // BUT-2561 del 4: which pantry the person uses, kept for the session.
    // HouseholdRepository registers in SocialModule (priority 20), after
    // this module, so it is read at call time.
    container.registerLazySingleton<HouseholdPantryScope>(() {
      final flags = app<FeatureFlagService>();
      return HouseholdPantryScope(
        weekEnabled: () => flags.isEnabled(FeatureFlags.enableHouseholdWeek),
        listEnabled: () => flags.isEnabled(FeatureFlags.enableHouseholdList),
        standing: (userId) =>
            container<HouseholdRepository>().shareStanding(userId),
      );
    });
    registerHomeHouseholdScopeSync(container);
    container.registerLazySingleton<HouseholdPantryMergeService>(
      () => HouseholdPantryMergeService(
        scope: container<HouseholdPantryScope>(),
        // The OWN pantry, whichever pantry the router has in scope.
        countOwnRows: FirebasePantryRepository().countAll,
        merge: () =>
            container<HouseholdRepository>().mergeOwnPantryIntoHousehold(),
        // The OWN boxes, likewise.
        countOwnBoxes: _ownMealBoxes(container).countAll,
        mergeBoxes: () =>
            container<HouseholdRepository>().mergeOwnMealBoxesIntoHousehold(),
        boxesEnabled: mealBoxesEnabled,
      ),
    );

    container.registerLazySingleton<IngredientMatchService>(
      () => IngredientMatchService(
        lookupService: container<IngredientLookupService>(),
        ingredientRepository: app<IngredientRepository>(),
      ),
      dispose: (s) => s.dispose(),
    );

    container.registerLazySingleton<PantryService>(
      () => PantryService(
        pantryRepository: app<PantryRepository>(),
        ingredientRepository: app<IngredientRepository>(),
        matchService: container<IngredientMatchService>(),
      ),
      dispose: (s) => s.dispose(),
    );

    // BUT-2486 part 5: fridge and freezer boxes sit beside the pantry.
    container.registerLazySingleton<MealBoxService>(
      () => MealBoxService(repository: app<MealBoxRepository>()),
      dispose: (s) => s.dispose(),
    );

    // BUT-1306: the policy seam wired from shopping-list checkoff. Resolved
    // lazily, so UserService (registered by SocialModule, priority 20 — after
    // this module's priority 7) is available by the time the first checkoff
    // actually fires it at runtime.
    container.registerLazySingleton<ShoppingCheckoffPantryService>(
      () => ShoppingCheckoffPantryService(
        pantryService: container<PantryService>(),
        userService: container<UserService>(),
      ),
      dispose: (s) => s.dispose(),
    );
  }

  @override
  Future<void> configure(GetIt container) async {
    try {
      // PantryRepository is app-scoped — it takes an explicit userId on
      // every call so it doesn't need to be torn down on logout.
      // BUT-2561 del 4: every pantry reader goes through the router, which
      // picks the own pantry or the household's for the signed-in scope.
      container.registerLazySingleton<PantryRepository>(
        () => PantryRouter(
          personal: FirebasePantryRepository(),
          scope: () => container.isRegistered<HouseholdPantryScope>()
              ? container<HouseholdPantryScope>()
              : null,
          household: (householdId) => FirebasePantryRepository.household(
            householdId,
            currentUserId: () => container<AuthRepository>().currentUserId,
            auditRepository: container<FirebaseAuditRepository>(),
          ),
        ),
      );
      // BUT-2561: the router picks the own boxes or the household's, as the
      // pantry's does.
      container.registerLazySingleton<MealBoxRepository>(
        () => MealBoxRouter(
          personal: _ownMealBoxes(container),
          scope: () => container.isRegistered<HouseholdPantryScope>()
              ? container<HouseholdPantryScope>()
              : null,
          currentUserId: () => container<AuthRepository>().currentUserId,
          household: (householdId) => FirebaseMealBoxRepository.household(
            householdId,
            authRepository: container<AuthRepository>(),
            auditRepository: container<FirebaseAuditRepository>(),
          ),
        ),
      );
    } catch (e) {
      throw DIModuleException(
        name,
        'configuration',
        'Failed to configure pantry services',
        e,
      );
    }
  }

  @override
  Future<void> initialize() async {
    try {
      final container = GetIt.instance;

      // User-scoped service — only initialize if user session is active.
      if (container.isRegistered<PantryService>()) {
        await container<PantryService>().initialize();
      }
      // BUT-2561 del 4: own pantry rows written after a merge (an older app,
      // an offline start) join the household's. One count read when merged.
      final userId = container<AuthRepository>().currentUserId;
      if (userId != null &&
          container.isRegistered<HouseholdPantryMergeService>()) {
        unawaited(
          container<HouseholdPantryMergeService>()
              .sweepLeftovers(userId)
              .catchError(
                (Object e) => AppLogger.warning('Pantry sweep failed: $e'),
              ),
        );
      }
    } catch (e) {
      throw DIModuleException(
        name,
        'initialization',
        'Failed to initialize pantry services',
        e,
      );
    }
  }

  @override
  Future<bool> healthCheck() async {
    try {
      final container = GetIt.instance;

      final services = <String, dynamic>{
        'PantryRepository': container<PantryRepository>(),
      };

      if (container.isRegistered<IngredientMatchService>()) {
        services['IngredientMatchService'] =
            container<IngredientMatchService>();
      }

      if (container.isRegistered<PantryService>()) {
        services['PantryService'] = container<PantryService>();
      }

      for (final entry in services.entries) {
        final service = entry.value;
        if (service is HealthCheckable) {
          final isHealthy = await service.healthCheck();
          if (!isHealthy) return false;
        }
        if (service == null) return false;
      }

      return true;
    } catch (e) {
      return false;
    }
  }
}

/// Factory for creating [PantryModule] instances.
class PantryModuleFactory {
  static PantryModule create() => PantryModule();
}
