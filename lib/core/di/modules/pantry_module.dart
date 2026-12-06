library;

import 'package:get_it/get_it.dart';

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
import 'package:butlery/repositories/interfaces/meal_box_repository.dart';
import 'package:butlery/services/menu/meal_box_service.dart';

import 'package:butlery/services/ingredient_match_service.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/shopping/shopping_checkoff_pantry_service.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/user_service.dart';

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
  ];

  // Priority between TaggingModule (5) and ContentModule (10) so the
  // pantry is available to any downstream module that wants to surface
  // pantry data (recipe matching etc.).
  @override
  int get priority => 7;

  @override
  Future<void> configureUserScope(GetIt container) async {
    final app = GetIt.instance;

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
      container.registerLazySingleton<PantryRepository>(
        () => FirebasePantryRepository(),
      );
      container.registerLazySingleton<MealBoxRepository>(
        () => FirebaseMealBoxRepository(
          authRepository: container<AuthRepository>(),
          auditRepository: container<FirebaseAuditRepository>(),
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
