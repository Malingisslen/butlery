import 'dart:async';
import 'package:butlery/repositories/interfaces/repository.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/recipe_window.dart';
import 'package:butlery/models/recipe_change.dart';
import 'package:butlery/core/mixins/stream_management_mixin.dart';

/// Repository interface for recipe data operations.
abstract class RecipeRepository extends Repository<Recipe>
    with StreamManagementMixin {
  /// BUT-2213: creates [entity] for the offline queue and returns its
  /// revision; a create sent twice does not replace a later save.
  Future<int> createOnce(Recipe entity);

  /// BUT-2213: saves [entity] only while the server's recipe is at revision
  /// [expectedRev] (null: not compared), and returns the revision after the
  /// save. Throws `RecipeRevisionConflictException` carrying the server's
  /// recipe when it has moved on to other content.
  Future<int> updateAtRevision(Recipe entity, {int? expectedRev});

  /// BUT-2607: shares the signed-in user's own recipe [recipeId] with the
  /// people in [socialData], in place, and returns it as written. What is the
  /// owner's alone (`RecipeOwnerFields`) is kept where only they can read it.
  /// Needs a connection; a failed call changes nothing.
  Future<Recipe> startSharing(String recipeId, RecipeSocialData socialData);

  /// Makes the signed-in user's own recipe [recipeId] personal again, with
  /// what [startSharing] kept back on it. Needs a connection; a failed call
  /// changes nothing.
  Future<Recipe> stopSharing(String recipeId);

  /// BUT-2682: makes the change from [from] to [to] in who the signed-in
  /// user's own recipe [recipeId] is shared with, on the server's own list,
  /// and returns the recipe as the server then has it. A null [from] shares a
  /// recipe not shared before. [update] never writes the sharing. Needs a
  /// connection; a failed call changes nothing.
  Future<Recipe> changeMembers(
    String recipeId, {
    required RecipeSocialData? from,
    required RecipeSocialData to,
  });

  /// The page text a link import of [recipeId] read, as stored for the
  /// signed-in user (`users/{uid}/recipe_source_texts`), or null when there
  /// is none. Only the owner can read it.
  Future<String?> readSourceText(String recipeId);

  /// Deletes the signed-in user's stored page text of [recipeId], leaving
  /// the recipe as it is. False when the delete failed.
  Future<bool> deleteSourceText(String recipeId);

  /// "Ta med nästa vecka" (BUT-2541): writes `core.nextWeekAt` on the
  /// signed-in user's own recipe, or removes it when [at] is null. One write
  /// of that field and `core.updatedAt`; offline it waits in the queue.
  Future<void> setNextWeekAt(String recipeId, DateTime? at);

  /// Stream of recipes for the specified user.
  ///
  /// Returns the most recent [pageSize] recipes ordered by `core.updatedAt` desc
  /// (default 100). Use [loadMoreRecipes] to fetch the next page when the user
  /// scrolls past the initial set. The watcher itself stays bounded so account-
  /// level pagination doesn't multiply listener cost.
  Stream<List<Recipe>> watchRecipes(String userId, {int pageSize = 100});

  /// Subscribe to recipe changes for real-time collaboration.
  ///
  /// Bounded to [pageSize] most recent recipes (default 100) for the same
  /// reason as [watchRecipes]: the live listener should not stream unbounded
  /// history. Older recipes are reachable via [loadMoreRecipes].
  ///
  /// A removal means the recipe is deleted. One that only fell out of the most
  /// recent [pageSize] is not reported (BUT-2705).
  ///
  /// [onWindow] is called after [onData] each time the server has confirmed
  /// what the listener covers. The rest can be read from there (BUT-2707).
  StreamSubscription subscribeToUserRecipes(
    String userId,
    void Function(List<RecipeChange>) onData, {
    Function? onError,
    void Function(bool hasPendingWrites, bool isFromCache)? onSyncStatusChanged,
    void Function(RecipeWindow window)? onWindow,
    int pageSize = 100,
  });

  /// Cursor-paginated next-page fetch for a user's recipe collection.
  ///
  /// Order matches [watchRecipes] (`core.updatedAt` desc). Pass the
  /// `core.updatedAt` of the oldest currently-loaded recipe as
  /// [afterUpdatedAt] (and its id as [afterRecipeId] to disambiguate ties).
  /// Returns up to [pageSize] older recipes; an empty list signals exhaustion.
  ///
  /// Replaces the previous arbitrary 500-cap on [watchRecipes] — callers
  /// stitch the live initial page with this paginated tail.
  Future<List<Recipe>> loadMoreRecipes(
    String userId, {
    required DateTime afterUpdatedAt,
    required String afterRecipeId,
    int pageSize = 100,
  });

  /// Batch add multiple recipes.
  Future<void> addRecipes(List<Recipe> recipes);

  /// Fetch all public archive recipes.
  Future<List<Recipe>> fetchArchiveRecipes();

  /// Fetch specific archive recipe by ID.
  Future<Recipe> fetchArchiveRecipe(String id);

  /// Fetch recipes for a specific user with optional limit.
  Future<List<Recipe>> fetchUserRecipes(String userId, {int limit = 50});

  /// One page of the recipes [userId] shows on their profile, newest change
  /// first, read from the server-written copies rather than the recipes
  /// themselves. [after] is the last recipe of the previous page.
  Future<List<Recipe>> fetchPublicUserRecipes(
    String userId, {
    int limit = 20,
    Recipe? after,
  });

  /// Read a single recipe owned by [ownerId] (cross-user). Authorized by
  /// Firestore rules — succeeds only when the current user is the owner or a
  /// member in the recipe's `socialData.memberPermissions`. Returns null on
  /// not-found or permission-denied so callers can fall back gracefully.
  Future<Recipe?> readSharedRecipe({
    required String ownerId,
    required String recipeId,
  });

  /// [readSharedRecipe], live: emits on every change to the recipe, and null
  /// once it is gone or no longer shared with the current user.
  Stream<Recipe?> watchSharedRecipe({
    required String ownerId,
    required String recipeId,
  });

  /// Fetch all recipes for a user using cursor-based pagination.
  /// Unlike [fetchUserRecipes], this has no hard limit and will fetch
  /// all recipes in batches. Use for batch operations like statistics.
  Future<List<Recipe>> fetchAllUserRecipes(
    String userId, {
    int batchSize = 500,
  });

  /// Renames a personal tag's denormalized name across all user recipes.
  /// Queries by tag ID in personalTagIds, updates name in personalTags array.
  /// personalTagIds is unchanged since it stores UUIDs.
  /// Returns the number of recipes updated.
  Future<int> renamePersonalTagInRecipes(String tagId, String newName);

  /// Removes a personal tag from all user recipes that contain it.
  /// Removes from both personalTagIds and personalTags arrays.
  /// Returns the number of recipes updated.
  Future<int> removePersonalTagFromRecipes(String tagId);

  /// Fetches recipes that have a specific personal tag ID.
  /// Returns up to [limit] recipes ordered by update date.
  Future<List<Recipe>> fetchRecipesByTagId(String tagId, {int limit = 100});

  /// Counts recipes that have a specific personal tag ID.
  /// Uses Firestore arrayContains query on personalTagIds.
  Future<int> countRecipesByTagId(String tagId);

  /// Find recipes by source URL (exact match).
  /// Used for duplicate detection during import.
  Future<List<Recipe>> findBySourceUrl(String url);

  /// Find recipes by title (normalized, case-insensitive match).
  /// Used for duplicate detection during import when no source URL is available.
  Future<List<Recipe>> findByTitle(String title);
}
