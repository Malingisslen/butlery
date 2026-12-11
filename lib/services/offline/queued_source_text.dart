// lib/services/offline/queued_source_text.dart
//
// The owner's delete of a link import's page text, on the device's side.
// Split out of offline_user_storage.dart to keep that file under the size
// limit; OfflineUserStorage.clearQueuedSourceText calls it.
library;

import 'dart:convert';

import 'package:drift/drift.dart';

import 'package:butlery/core/storage/drift/app_database.dart';
import 'package:butlery/models/recipe/recipe_serialization.dart';

/// Takes the page text off [userId]'s device copy of [recipeId], so a queued
/// write of it cannot send a text the owner has deleted. The rest of the row,
/// its unsent state included, is left as it is; without a row or a text
/// nothing is written.
Future<void> clearDeviceSourceText(
  AppDatabase db,
  String recipeId,
  String userId,
) => db.transaction(() async {
  final row = await db.recipeDao.getRecipe(recipeId, userId);
  if (row == null) return;
  final json = jsonDecode(row.recipeJson) as Map<String, dynamic>;
  if (!json.containsKey(RecipeSerialization.deviceSourceTextKey)) return;
  json.remove(RecipeSerialization.deviceSourceTextKey);
  await (db.update(db.offlineRecipes)..where(
        (r) => r.id.equals(recipeId) & r.userId.equals(userId),
      ))
      .write(OfflineRecipesCompanion(recipeJson: Value(jsonEncode(json))));
});
