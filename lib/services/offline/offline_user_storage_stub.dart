/// Web stub for OfflineUserStorage - no-op implementation for web platform
library;

import 'package:butlery/core/storage/drift/app_database_stub_web.dart';
import 'package:butlery/core/storage/drift/tables/sync_queue.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';

/// Stub implementation of OfflineUserStorage for web platform.
class OfflineUserStorage {
  OfflineUserStorage({required AppDatabase database});

  Future<List<Recipe>> getRecipesForUser(String userId) async => [];

  Future<Recipe?> getRecipeForUser(String recipeId, String userId) async =>
      null;

  Future<int> getRecipeCountForUser(String userId) async => 0;

  Future<String> saveRecipeForUser(
    Recipe recipe,
    String userId, {
    SyncOperation operation = SyncOperation.update,
    bool queueTagging = true,
  }) async => '';

  Future<bool> queueDeleteForUser(String recipeId, String userId) async =>
      false;

  Future<String> queueRecipeImageForUser(
    String imagePath,
    String recipeId,
    String userId,
  ) async => '';

  Future<List<String>> queueImageGroupForUser({
    required List<String> imagePaths,
    required String entityType,
    required String entityId,
    required String userId,
    required String targetPath,
    required Map<String, Object?> metadata,
    bool replaceWaiting = false,
  }) async => const [];

  Future<void> deleteUploadFile(String path) async {}

  Future<bool> hasQueuedGroup(String userId, String entityType) async => false;

  Future<String?> chatImageCopyPath(String messageId, String userId) async =>
      null;

  Future<bool> hasUnsentWrite(String recipeId, String userId) async => false;

  Future<void> clearQueuedSourceText(String recipeId, String userId) async {}

  Future<bool> retagRecipeForUser(
    String recipeId,
    String userId,
    Future<TagResult?> Function(Recipe recipe) tag,
  ) async => false;

  Future<void> clearUserData(String userId) async {}

  Stream<List<Recipe>> watchRecipesForUser(String userId) => Stream.value([]);
}
