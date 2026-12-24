import 'dart:math';

import 'package:firebase_core/firebase_core.dart';

import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/invited_recipe_repository.dart';
import 'package:butlery/services/feature_flags/recipe_invitations_gate.dart';
import 'package:butlery/services/moderation/content_filter_service.dart';

enum RecipeCopyFailure {
  offline,

  /// The word filter stopped it.
  coarseWords,
  notOwn,

  /// Sent, but nobody could be reached. Never says why.
  nobody,
  failed,
}

/// Shares a recipe as a copy that does not follow later changes (BUT-2660).
/// The server picks out who may have it, writes the copies and tells them, so
/// a caller sends no notice of its own.
class RecipeCopySender extends BaseService {
  RecipeCopySender({
    required RecipeInvitationsGate gate,
    required InvitedRecipeRepository Function() repository,
    required Future<Recipe?> Function(String) getRecipe,
    required FriendCategory? Function(String groupId) findFriendGroup,
    required String? Function() currentUserId,
  }) : _gate = gate,
       _repository = repository,
       _getRecipe = getRecipe,
       _findFriendGroup = findFriendGroup,
       _currentUserId = currentUserId;

  /// The server's limits for one call (`recipe-recipients.ts`).
  static const maxFriendsPerCall = 50;
  static const maxGroupsPerCall = 10;

  static final _wordFilter = ContentFilterService();

  final RecipeInvitationsGate _gate;
  final InvitedRecipeRepository Function() _repository;
  final Future<Recipe?> Function(String) _getRecipe;
  final FriendCategory? Function(String groupId) _findFriendGroup;
  final String? Function() _currentUserId;

  @override
  String get serviceName => 'RecipeCopySender';

  bool get isOn => _gate.isOn;

  /// How many it reached, or why it reached nobody.
  Future<(RecipeCopiesResult?, RecipeCopyFailure?)> send({
    required String recipeId,
    List<String> friendIds = const [],
    List<String> groupIds = const [],
    String? message,
  }) async {
    try {
      final recipe = await _getRecipe(recipeId);
      final uid = _currentUserId();
      if (recipe == null) return (null, RecipeCopyFailure.failed);
      if (uid == null || recipe.createdBy != uid) {
        return (null, RecipeCopyFailure.notOwn);
      }
      if (!_isClean(recipe)) {
        return (null, RecipeCopyFailure.coarseWords);
      }
      final groups = <RecipeInviteGroup>[];
      for (final id in groupIds.toSet()) {
        final group = _findFriendGroup(id);
        if (group == null) return (null, RecipeCopyFailure.failed);
        groups.add(RecipeInviteGroup(ownerId: group.ownerId, groupId: id));
      }
      final friends = friendIds.toSet().toList();

      // A second call reaches nobody twice: the copy's id is the same.
      var result = const RecipeCopiesResult();
      for (
        var i = 0;
        i * maxFriendsPerCall < friends.length ||
            i * maxGroupsPerCall < groups.length;
        i++
      ) {
        result += await _repository().shareCopies(
          recipeId: recipeId,
          userIds: _slice(friends, i, maxFriendsPerCall),
          groups: _slice(groups, i, maxGroupsPerCall),
          message: message,
        );
      }
      return result.reached == 0
          ? (null, RecipeCopyFailure.nobody)
          : (result, null);
    } on FirebaseException catch (e) {
      AppLogger.warning('Recipe copy not shared: ${e.code}');
      return (
        null,
        e.code == 'unavailable'
            ? RecipeCopyFailure.offline
            : RecipeCopyFailure.failed,
      );
    } catch (e) {
      AppLogger.warning('Recipe copy not shared: ${e.runtimeType}');
      return (null, RecipeCopyFailure.failed);
    }
  }

  static List<T> _slice<T>(List<T> all, int page, int size) => all.sublist(
    min(page * size, all.length),
    min((page + 1) * size, all.length),
  );

  /// The same texts as the sharing that gives read access.
  static bool _isClean(Recipe recipe) =>
      [
        recipe.title,
        recipe.description,
        ?recipe.yieldText,
        ...recipe.ingredients,
        ...recipe.instructions,
      ].every(
        (text) => _wordFilter
            .ensureCleanForSharing(text, fieldName: 'recipe')
            .isClean,
      );
}
