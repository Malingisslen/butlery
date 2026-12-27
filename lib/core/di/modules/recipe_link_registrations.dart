/// The open recipe links (BUT-681), called from `ContentModule`.
library;

import 'package:get_it/get_it.dart';

import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/repositories/firebase/firebase_recipe_link_repository.dart';
import 'package:butlery/repositories/firestore_repository.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/recipe_link_repository.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/feature_flags/recipe_links_gate.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/recipe/linked_recipe_service.dart';
import 'package:butlery/services/recipe/own_recipe_link_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';

abstract final class RecipeLinkRegistrations {
  static void register(GetIt container) {
    container.registerLazySingleton<RecipeLinkRepository>(
      () => FirebaseRecipeLinkRepository(
        firestore: container<FirestoreRepository>().firestore,
        authRepository: container<AuthRepository>(),
      ),
    );

    // The recipes and the connection are user-scoped, so they are looked up
    // when a link is opened.
    container.registerLazySingleton<LinkedRecipeService>(
      () => LinkedRecipeService(
        repository: container<RecipeLinkRepository>(),
        readOwnRecipe: (recipeId) async {
          final uid = container<AuthRepository>().currentUserId;
          if (uid == null) return null;
          return ServiceLocator.get<UnifiedRecipeService>().fetchFriendRecipe(
            ownerId: uid,
            recipeId: recipeId,
          );
        },
        isOnline: _isOnline,
      ),
      dispose: (s) => s.dispose(),
    );

    container.registerLazySingleton<RecipeLinksGate>(
      () => RecipeLinksGate(
        featureFlags: () => container.isRegistered<FeatureFlagService>()
            ? container<FeatureFlagService>()
            : null,
      ),
    );

    container.registerLazySingleton<OwnRecipeLinkService>(
      () => OwnRecipeLinkService(
        repository: container<RecipeLinkRepository>(),
        gate: container<RecipeLinksGate>(),
        isOnline: _isOnline,
      ),
      dispose: (s) => s.dispose(),
    );
  }

  static bool _isOnline() =>
      ServiceLocator.tryGet<OfflineService>()?.isOnline ?? true;
}
