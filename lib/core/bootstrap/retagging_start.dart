import 'package:get_it/get_it.dart';

import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/tagging/household_meaning_service.dart';
import 'package:butlery/services/tagging/retagging_scheduler.dart';
import 'package:butlery/services/tagging/tagging_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';

/// Starts the background retag for the signed-in account, once per session.
///
/// Called at app start and again after each new sign-in. The scheduler is
/// registered in the current GetIt scope, the user's, so sign-out disposes it
/// with its timers and its ingredient-list listener.
void startRetagging() {
  try {
    final getIt = GetIt.instance;
    if (getIt.isRegistered<RetaggingScheduler>()) return;
    // TaggingService and UnifiedRecipeService are user-scoped.
    // On cold start (no persisted session) they won't be available yet.
    final taggingService = ServiceLocator.tryGet<TaggingService>();
    final recipeService = ServiceLocator.tryGet<UnifiedRecipeService>();
    if (taggingService == null || recipeService == null) {
      AppLogger.info('📅 RetaggingScheduler skipped (no user session yet)');
      return;
    }

    String? currentUserId() =>
        ServiceLocator.tryGet<PermissionService>()?.currentUserId;
    final startedFor = currentUserId();

    final scheduler = RetaggingScheduler(
      taggingService: taggingService,
      getRecipes: () async {
        // From memory. Shared ones too: nobody else tags them again.
        return recipeService.ownRecipes;
      },
      saveRecipe: (recipe) async {
        // A batch still running at sign-out must not save this account's
        // recipe under the next one.
        if (currentUserId() != startedFor) return false;
        // Deleted while it was being tagged.
        if (recipeService.getRecipeById(recipe.id) == null) return false;
        // Not updateRecipe: that one tags the recipe again and is refused
        // past the client's write limit for edits.
        await recipeService.personal.saveRetagged(recipe);
        return true;
      },
      answerCheck:
          ServiceLocator.tryGet<HouseholdMeaningService>()?.answerCheck,
      userId: currentUserId,
    );
    getIt.registerSingleton<RetaggingScheduler>(
      scheduler,
      dispose: (s) => s.dispose(),
    );

    // Fire-and-forget: the first check runs after a short delay.
    scheduler.scheduleRetaggingCheck();
    scheduler.startPeriodicChecks(intervalHours: 24);

    AppLogger.info('📅 RetaggingScheduler initialized and scheduled');
  } catch (e) {
    // Retagging is not critical, so neither start nor sign-in fails on it.
    AppLogger.warning('⚠️ Failed to initialize RetaggingScheduler: $e');
  }
}
