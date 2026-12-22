// lib/services/unified/modules/service_adapters/recipe_service_adapter.dart

import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/core/exceptions/repository_exception.dart';
import 'package:butlery/core/storage/drift/recipe_revision_record.dart';
import 'package:butlery/repositories/interfaces/recipe_repository.dart';
import 'package:butlery/repositories/interfaces/trash_repository.dart';
import 'package:butlery/repositories/interfaces/comments_repository.dart';
import 'package:butlery/repositories/interfaces/ratings_repository.dart';
import 'package:butlery/repositories/interfaces/notifications_repository.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/recipe_comment.dart';
import 'package:butlery/services/notifications/notification_types.dart';
import 'package:butlery/services/offline/queued_recipe_writer.dart';
import 'package:butlery/core/utils/logger.dart';

/// Service adapter that provides repository pattern access for UnifiedRecipeService modules
/// This adapter abstracts Firebase operations through repository interfaces,
/// allowing modules to follow clean architecture principles while maintaining
/// backward compatibility with existing code.
class RecipeServiceAdapter implements QueuedRecipeWriter {
  final RecipeRepository _recipeRepository;
  final CommentsRepository? _commentsRepository;
  final RatingsRepository? _ratingsRepository;
  final NotificationsRepository? _notificationsRepository;

  /// BUT-907: required, so a construction site that forgets it does not
  /// compile and its deletes cannot skip the trash.
  final TrashRepository _trashRepository;

  /// The revisions this adapter's own writes produced, per recipe id, so a
  /// second save from a copy read before the first is not a conflict with
  /// itself (BUT-2213's rule for the queue, kept in memory for the web).
  final Map<String, Map<String, dynamic>> _ownRevisions = {};

  RecipeServiceAdapter({
    required RecipeRepository recipeRepository,
    required TrashRepository trashRepository,
    CommentsRepository? commentsRepository,
    RatingsRepository? ratingsRepository,
    NotificationsRepository? notificationsRepository,
  }) : _recipeRepository = recipeRepository,
       _trashRepository = trashRepository,
       _commentsRepository = commentsRepository,
       _ratingsRepository = ratingsRepository,
       _notificationsRepository = notificationsRepository;

  /// Create a new recipe using repository pattern
  Future<String?> createRecipe(Recipe recipe) async {
    try {
      AppLogger.info(
        '🔄 [RecipeServiceAdapter] Creating recipe: ${recipe.title}, id: ${recipe.id}',
      );
      final createdRecipe = await _recipeRepository.create(recipe);
      _ownRevisions[createdRecipe.id] = RecipeRevisionRecord.advanced(
        const <String, dynamic>{},
        sentRev: null,
        newRev: 0,
        created: true,
      );
      AppLogger.success('✅ Recipe created via repository: ${createdRecipe.id}');
      return createdRecipe.id;
    } catch (e, stackTrace) {
      AppLogger.error('❌ Failed to create recipe via repository: $e');
      AppLogger.error('Stack trace: $stackTrace');
      return null;
    }
  }

  /// Update an existing recipe using repository pattern
  Future<bool> updateRecipe(Recipe recipe) async {
    try {
      await _recipeRepository.update(recipe);
      AppLogger.success('✅ Recipe updated via repository: ${recipe.id}');
      return true;
    } catch (e) {
      AppLogger.error('❌ Failed to update recipe via repository', e);
      return false;
    }
  }

  /// Like [updateRecipe] but written only on the revision the recipe was built
  /// on (BUT-2401: the web has no queue, so this is its only conflict check).
  /// Throws [RecipeRevisionConflictException] when another save got there
  /// first.
  Future<bool> updateRecipeOnRevision(Recipe recipe) async {
    try {
      final stored = _ownRevisions[recipe.id];
      final base = RecipeRevisionRecord.baseFor(recipe.rev, stored);
      final newRev = await _recipeRepository.updateAtRevision(
        recipe,
        expectedRev: base,
      );
      _ownRevisions[recipe.id] = RecipeRevisionRecord.advanced(
        stored ?? const <String, dynamic>{},
        sentRev: base,
        newRev: newRev,
        created: false,
      );
      return true;
    } on RecipeRevisionConflictException {
      _ownRevisions.remove(recipe.id);
      rethrow;
    } catch (e) {
      AppLogger.error('❌ Failed to update recipe on revision', e);
      return false;
    }
  }

  /// BUT-2607: [RecipeRepository.startSharing]; null when it failed, and the
  /// recipe is then as it was.
  Future<Recipe?> startSharing(String recipeId, RecipeSocialData socialData) =>
      _changeSharing(
        () => _recipeRepository.startSharing(recipeId, socialData),
      );

  /// BUT-2607: [RecipeRepository.stopSharing]; null when it failed, and the
  /// recipe is then as it was.
  Future<Recipe?> stopSharing(String recipeId) =>
      _changeSharing(() => _recipeRepository.stopSharing(recipeId));

  Future<Recipe?> _changeSharing(Future<Recipe> Function() change) async {
    try {
      return await change();
    } catch (e) {
      AppLogger.error('Failed to change recipe sharing via repository', e);
      return null;
    }
  }

  /// Moves a recipe to the trash. What others left on it (comments, ratings,
  /// cook snaps, shares) is deleted by `onRecipeDeleted` on the server.
  Future<bool> deleteRecipe(String recipeId) async {
    try {
      await delete(recipeId);
      return true;
    } catch (e) {
      AppLogger.error('Failed to delete recipe via repository', e);
      return false;
    }
  }

  @override
  Future<int> create(Recipe recipe) => _recipeRepository.createOnce(recipe);

  @override
  Future<int> update(Recipe recipe) =>
      _recipeRepository.updateAtRevision(recipe, expectedRev: recipe.rev);

  /// BUT-907: the recipe goes to the trash with its photos, in one write
  /// that also deletes it; a failed trash write fails the delete. The photos are deleted when the trash row
  /// is (`onTrashItemDeleted`), never here.
  ///
  /// A recipe already gone writes nothing and throws
  /// [ResourceNotFoundException], so a queued delete sent twice stays
  /// harmless.
  @override
  Future<void> delete(String recipeId) async {
    final recipe = await _recipeRepository.read(recipeId);
    if (recipe == null) {
      throw ResourceNotFoundException(
        'Recipe not found',
        resourceType: 'recipe',
        resourceId: recipeId,
      );
    }
    await _trashRepository.moveRecipeToTrash(recipe);
    AppLogger.success('Recipe moved to trash via repository: $recipeId');
  }

  /// Get recipes for user using repository pattern
  Future<List<Recipe>> getRecipesForUser(String userId) async {
    try {
      return await _recipeRepository.fetchUserRecipes(userId);
    } catch (e) {
      AppLogger.error('❌ Failed to get recipes for user via repository', e);
      return [];
    }
  }

  /// Send notification using repository pattern
  Future<void> sendNotification({
    required String userId,
    required NotificationType type,
    required String title,
    required String body,
    Map<String, dynamic>? data,
  }) async {
    if (_notificationsRepository == null) {
      AppLogger.warning('⚠️ NotificationsRepository not available');
      return;
    }
    try {
      await _notificationsRepository.sendNotification(
        userId: userId,
        type: type,
        title: title,
        body: body,
        data: data,
      );
    } catch (e) {
      AppLogger.error('❌ Failed to send notification via repository', e);
    }
  }

  /// Get bulk rating statistics using repository pattern
  Future<Map<String, RatingStatistics>> getBulkRatingStatistics(
    List<String> recipeIds,
  ) async {
    if (_ratingsRepository == null) {
      AppLogger.warning('⚠️ RatingsRepository not available');
      return {};
    }
    try {
      return await _ratingsRepository.getBulkRatingStatistics(recipeIds);
    } catch (e) {
      AppLogger.error(
        '❌ Failed to get bulk rating statistics via repository',
        e,
      );
      return {};
    }
  }

  /// Get comments stream using repository pattern
  Stream<List<RecipeComment>> getCommentsStream(String recipeId) {
    if (_commentsRepository == null) {
      AppLogger.warning('⚠️ CommentsRepository not available');
      return Stream.value([]);
    }
    return _commentsRepository.getCommentsStream(recipeId);
  }

  /// Get rating statistics stream using repository pattern
  Stream<RatingStatistics> getRatingStatisticsStream(String recipeId) {
    if (_ratingsRepository == null) {
      AppLogger.warning('⚠️ RatingsRepository not available');
      return Stream.value(
        RatingStatistics(
          recipeId: recipeId,
          averageRating: 0.0,
          totalRatings: 0,
          ratingDistribution: {1: 0, 2: 0, 3: 0, 4: 0, 5: 0},
        ),
      );
    }
    return _ratingsRepository.getRatingStatisticsStream(recipeId);
  }
}
