// lib/services/unified/modules/social_recipe/social_recipe_sharing_service.dart

import 'package:butlery/services/moderation/content_filter_service.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'dart:async';
import 'package:collection/collection.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/social/blocking/blocked_user_filter.dart';
import 'package:butlery/services/unified/operations/modules/recipe_share_grants.dart';
import 'package:butlery/models/shared_recipe.dart';
import 'package:butlery/models/permissions/resource_permission.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/services/unified/types/recipe_types.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/repositories/firebase/firebase_shared_recipe_repository.dart';
import 'package:butlery/core/l10n/app_locale.dart';

/// BUT-1503: outcome of a recipe share, distinguishing "the recipient can open
/// the recipe" from "the share is also discoverable in inbox/group queries".
///
/// - [accessGranted] is true once the primary `memberPermissions` write
///   succeeds (rules-based access), regardless of the secondary
///   `shared_recipes` discovery doc.
/// - [fullyShared] is true only when BOTH writes succeeded.
///
/// Callers that only need access to exist (accepting a share request, notifying
/// the recipient) act on [accessGranted]; UI callers that offer a retry act on
/// [fullyShared] — the idempotent secondary write self-heals on the next try.
enum RecipeShareResult {
  failed(accessGranted: false, fullyShared: false),
  partial(accessGranted: true, fullyShared: false),
  full(accessGranted: true, fullyShared: true);

  const RecipeShareResult({
    required this.accessGranted,
    required this.fullyShared,
  });

  final bool accessGranted;
  final bool fullyShared;
}

/// Social Recipe Sharing Service
/// Handles ONLY sharing and unsharing operations for recipes.
/// This includes sharing with users, groups, and managing shared access.
class SocialRecipeSharingService extends BaseService with UserContextMixin {
  @override
  String get serviceName => 'SocialRecipeSharingService';

  /// BUT-1503: bounded self-heal for the idempotent secondary `shared_recipes`
  /// write. Attempts include the first try; backoff grows linearly per attempt.
  /// The waits add up to the 3 s `firestore.rules` requires between two new
  /// `shared_content` rows, so several recipes shared in a row all land.
  static const int _maxSecondaryWriteAttempts = 3;
  static const Duration _secondaryWriteBackoff = Duration(seconds: 1);
  static final ContentFilterService _wordFilter = ContentFilterService();

  final String? Function() _getCurrentUserId;
  final String? Function() _getCurrentUserDisplayName;
  final void Function(String) _setError;
  final Future<Recipe?> Function(String) _getRecipe;
  final Future<bool> Function(Recipe) _saveRecipe;
  final void Function() _notifyListeners;
  final FirebaseSharedRecipeRepository _sharedRecipeRepository;
  final FriendCategory? Function(String groupId) _findFriendGroup;
  final ShareRecipientFilter _filterShareRecipients;

  SocialRecipeSharingService({
    required String? Function() getCurrentUserId,
    required String? Function() getCurrentUserDisplayName,
    required void Function(String) setError,
    required void Function() notifyListeners,
    required Future<Recipe?> Function(String) getRecipe,
    required Future<bool> Function(Recipe) saveRecipe,
    required FirebaseSharedRecipeRepository sharedRecipeRepository,
    required FriendCategory? Function(String groupId) findFriendGroup,
    required ShareRecipientFilter filterShareRecipients,
  }) : _findFriendGroup = findFriendGroup,
       _filterShareRecipients = filterShareRecipients,
       _getCurrentUserId = getCurrentUserId,
       _getCurrentUserDisplayName = getCurrentUserDisplayName,
       _setError = setError,
       _notifyListeners = notifyListeners,
       _getRecipe = getRecipe,
       _saveRecipe = saveRecipe,
       _sharedRecipeRepository = sharedRecipeRepository {
    // Set the user ID provider for the mixin
    setUserIdProvider(getCurrentUserId);
  }

  /// Share a personal recipe with specific users
  Future<RecipeShareResult> shareRecipeWithUsers(
    String recipeId,
    List<String> userIds,
    ResourcePermission permission, {

    /// BUT-1797: which group(s) reached each member, when this share came from
    /// picking groups. Absent means a plain user share, recorded as 'direct'.
    Map<String, List<String>>? grantsByUserId,
    String? message,

    /// BUT-2271: the groups picked, recorded on the discovery row so a group
    /// page can find it.
    List<String>? groupIds,
  }) async {
    final currentUserId = _getCurrentUserId();
    if (currentUserId == null) {
      _setError(AppLocale.current.errorMustBeLoggedIn);
      return RecipeShareResult.failed;
    }

    try {
      // BUT-2169: nothing new is shared across a block, in either direction.
      userIds = await _filterShareRecipients(userIds);
      if (userIds.isEmpty) {
        _setError(AppLocale.current.errorNoRecipientsFound);
        return RecipeShareResult.failed;
      }
      AppLogger.info('Sharing recipe $recipeId with ${userIds.length} users');

      // 1. Loading the recipe
      final recipe = await _getRecipe(recipeId);
      if (recipe == null) {
        _setError(AppLocale.current.errorRecipeNotFound);
        return RecipeShareResult.failed;
      }

      // Check if current user can share this recipe
      if (recipe.createdBy != currentUserId &&
          recipe.socialData?.ownerId != currentUserId) {
        _setError(AppLocale.current.errorNoPermissionToShare);
        return RecipeShareResult.failed;
      }

      // Malin 2026-12-21: sharing is where the word filter applies, with the
      // really coarse words only. A private recipe is never held back.
      final sharedText = [
        recipe.title,
        recipe.description,
        ?recipe.yieldText,
        ...recipe.ingredients,
        ...recipe.instructions,
      ];
      if (!sharedText.every(
        (t) =>
            _wordFilter.ensureCleanForSharing(t, fieldName: 'recipe').isClean,
      )) {
        _setError(AppLocale.current.contentFilterWarning);
        return RecipeShareResult.failed;
      }

      // BUT-955: cap-guard. Existing members + owner + new userIds (deduped)
      // must fit under the Recipe.maxSharesPerRecipe ceiling. Computed against
      // the union so re-share calls don't double-count existing members.
      final existing =
          recipe.socialData?.memberPermissions?.keys.toSet() ?? <String>{};
      final projected = {currentUserId, ...existing, ...userIds};
      if (projected.length > Recipe.maxSharesPerRecipe) {
        AppLogger.warning(
          'Share denied: recipe $recipeId would have ${projected.length} '
          'shares (cap: ${Recipe.maxSharesPerRecipe})',
        );
        _setError(
          AppLocale.current.errorShareCapReached(Recipe.maxSharesPerRecipe),
        );
        return RecipeShareResult.failed;
      }

      final updatedRecipe = _sharedWith(
        recipe,
        currentUserId: currentUserId,
        userIds: userIds,
        permission: permission,
        grantsByUserId: grantsByUserId,
      );

      // Build the secondary shared_recipes doc BEFORE the primary save so a
      // failure constructing it happens pre-access-grant → a clean
      // RecipeShareResult.failed. After the primary save succeeds, nothing on
      // the path to the return may throw uncaught (the secondary write catches
      // its own), so a post-save outcome is only ever full or partial — never
      // a spurious failed that would leave an accepted request stuck pending.
      // (Issue #014: members added via subcollection, recipientIds passed
      // separately to the repository below.)
      final sharedRecipe = SharedRecipe.create(
        originalRecipeId: recipeId,
        sharedByUserId: currentUserId,
        sharedByDisplayName: _getCurrentUserDisplayName().orEmpty(),
        sharedToUserIds: userIds,
        shareMessage: message,
        recipeSnapshot: updatedRecipe,
        allowCollaboration:
            permission == ResourcePermission.admin ||
            permission == ResourcePermission.editor,
      );

      // 5. Saving to Firebase (primary memberPermissions write = access grant)
      if (!await _saveRecipe(updatedRecipe)) {
        _setError(AppLocale.current.errorCouldNotSaveRecipe);
        return RecipeShareResult.failed;
      }
      var recipients = userIds;
      var allGranted = true;
      if (recipe.isCollaborative) {
        // BUT-2682: an old copy may name someone as already here, or already
        // with this permission or grant, when the server does not, so the save
        // adds nothing for them. It brought the server's sharing in; when the
        // share still changes that, it is made once more.
        final saved = await _getRecipe(recipeId);
        if (saved != null && saved.isCollaborative) {
          final again = _sharedWith(
            saved,
            currentUserId: currentUserId,
            userIds: userIds,
            permission: permission,
            grantsByUserId: grantsByUserId,
          );
          if (!const DeepCollectionEquality().equals(
            again.socialData?.toJson(),
            saved.socialData?.toJson(),
          )) {
            allGranted = await _savedOrFalse(again);
            if (!allGranted) {
              // Only those the server has can open the recipe.
              final members = saved.socialData?.memberPermissions ?? const {};
              recipients = userIds.where(members.containsKey).toList();
            }
          }
        }
      }
      if (recipients.isEmpty) {
        _setError(AppLocale.current.errorCouldNotSaveRecipe);
        return RecipeShareResult.failed;
      }

      // BUT-1503: the primary recipe save (memberPermissions, the source of
      // truth for rules-based access) already succeeded, but the recipient
      // only *finds* the share via this secondary `shared_recipes` doc — group
      // and inbox queries read it, not the recipe's memberPermissions. A
      // silently-dropped secondary write meant the recipient could be granted
      // access yet never see the share, while the caller was told it succeeded.
      //
      // The write is idempotent (BUT-1132: the repository dedupes by
      // (sharedByUserId, originalRecipeId) and addMember uses .set()), so we
      // retry with bounded backoff to self-heal transient failures. If every
      // attempt fails we return RecipeShareResult.partial: access WAS granted
      // (the primary write succeeded), but the share isn't discoverable yet.
      // UI callers that key off [fullyShared] still prompt a retry; callers
      // that only needed access (accept-request, notify) key off
      // [accessGranted] and proceed.
      Object? secondaryError;
      for (var attempt = 1; attempt <= _maxSecondaryWriteAttempts; attempt++) {
        try {
          // Note (Issue #014): Pass recipientIds separately since arrays removed from model
          await _sharedRecipeRepository.createSharedRecipe(
            sharedRecipe,
            recipientIds: recipients,
            groupIds: groupIds,
          );
          secondaryError = null;
          AppLogger.debug('✅ Recipe also written to shared_recipes collection');
          break;
        } catch (e) {
          secondaryError = e;
          AppLogger.warning(
            'shared_recipes write attempt '
            '$attempt/$_maxSecondaryWriteAttempts failed: $e',
          );
          if (attempt < _maxSecondaryWriteAttempts) {
            await Future.delayed(_secondaryWriteBackoff * attempt);
          }
        }
      }

      // Notify UI of the primary save regardless of the secondary outcome —
      // the recipe is now collaborative and any listening view must refresh.
      // Guarded so a throwing listener can't reach the outer catch and turn a
      // granted-access share into a spurious `failed` (which would strand an
      // accepted request pending). Post-save the outcome is only partial/full.
      try {
        _notifyListeners();
      } catch (e) {
        AppLogger.warning('shareRecipeWithUsers listener threw (ignored): $e');
      }

      if (secondaryError != null) {
        AppLogger.error(
          'Failed to write to shared_recipes after '
          '$_maxSecondaryWriteAttempts attempts: $secondaryError',
        );
        _setError(AppLocale.current.errorSharedRecipeMayNotBeVisible);
        return RecipeShareResult.partial;
      }
      if (!allGranted) {
        _setError(AppLocale.current.errorSharedRecipeMayNotBeVisible);
        return RecipeShareResult.partial;
      }

      AppLogger.success('Recipe $recipeId shared with ${userIds.length} users');
      return RecipeShareResult.full;
    } catch (e) {
      AppLogger.error('❌ Could not share recipe: $e');
      _setError(AppLocale.current.errorCouldNotSaveRecipe);
      return RecipeShareResult.failed;
    }
  }

  /// A save after access was granted: a throw is a failed save, not a failed
  /// share.
  Future<bool> _savedOrFalse(Recipe recipe) async {
    try {
      return await _saveRecipe(recipe);
    } catch (e) {
      AppLogger.warning('Second save of a share failed: ${e.runtimeType}');
      return false;
    }
  }

  /// [recipe] as shared with [userIds] too.
  Recipe _sharedWith(
    Recipe recipe, {
    required String currentUserId,
    required List<String> userIds,
    required ResourcePermission permission,
    required Map<String, List<String>>? grantsByUserId,
  }) {
    final applied = RecipeShareGrants.applyShare(
      existingGrants: recipe.socialData?.grants,
      existingCategoryIds: recipe.socialData?.categoryIds,
      userIds: userIds,
      grantsByUserId: grantsByUserId,
      excludeUserId: currentUserId,
    );

    // 2. Converting to collaborative recipe if needed
    if (!recipe.isCollaborative) {
      // Convert personal recipe to collaborative
      final memberPermissions = <String, ResourcePermission>{};
      for (final userId in userIds) {
        memberPermissions[userId] = permission;
      }
      memberPermissions[currentUserId] = ResourcePermission.admin;

      return recipe.copyWith(
        type: RecipeType.collaborative,
        socialData: RecipeSocialData(
          ownerId: currentUserId,
          ownerDisplayName: _getCurrentUserDisplayName(),
          memberPermissions: memberPermissions,
          allowGuestViewing: false,
          allowMemberInvites: true,
          grants: applied.grants,
          categoryIds: applied.categoryIds,
        ),
      );
    } else {
      // 3. Adding users with specified permissions to existing collaborative recipe
      final updatedPermissions = Map<String, ResourcePermission>.from(
        recipe.socialData?.memberPermissions ?? {},
      );
      for (final userId in userIds) {
        // The sharer is not a sharee. `forShare(excludeUserId:)` below covers
        // the GRANT half only; without this the permission half would be
        // guarded solely by a caller two functions away, and a sharer whose
        // uid reached `userIds` would have their own `admin` overwritten with
        // whatever `permission` this share carries.
        //
        // This does NOT make `shareRecipeWithGroups`' own
        // `allMemberIds.remove(currentUserId)` redundant — do not delete it.
        // That one still carries jobs this line cannot: it feeds the
        // empty-group refusal (a group containing only yourself must fail, not
        // silently succeed with zero recipients), it keeps the sharer out of
        // `recipientIds`, and it keeps `ShareScope` at `individual` for a
        // two-person group that contains you.
        //
        // It does NOT keep the sharer out of the stored `sharedToUserIds`:
        // `FirebaseSharedRecipeRepository` seeds that with the sharer's own uid
        // unconditionally. Checked, because an earlier version of this comment
        // claimed otherwise.
        if (userId == currentUserId) continue;
        // Sharing a recipe again never takes away what a member may do.
        final current = updatedPermissions[userId];
        if (current != null && current.canEdit && !permission.canEdit) {
          continue;
        }
        updatedPermissions[userId] = permission;
      }

      return recipe.copyWith(
        socialData: recipe.socialData?.copyWith(
          memberPermissions: updatedPermissions,
          grants: applied.grants,
          categoryIds: applied.categoryIds,
        ),
      );
    }
  }

  /// Share recipe with friend categories/groups
  Future<bool> shareRecipeWithGroups(
    String recipeId,
    List<String> groupIds,
    ResourcePermission permission,
  ) async {
    final currentUserId = _getCurrentUserId();
    if (currentUserId == null) {
      _setError(AppLocale.current.errorMustBeLoggedIn);
      return false;
    }

    try {
      AppLogger.info('Sharing recipe $recipeId with ${groupIds.length} groups');

      // Resolve group IDs to member user IDs. BUT-1797: remember WHICH group
      // each member came through while we still know — the union below throws
      // that away, and without it the share cannot be revoked per group. A
      // member reached through two groups carries both tokens and survives
      // either one being revoked.
      final rosters = <String, List<String>>{};
      for (final groupId in groupIds) {
        rosters[groupId] = await _resolveGroupMemberIds(groupId);
      }

      // Don't share with yourself
      final grantsByUserId = RecipeShareGrants.fromRosters(
        rosters,
        excludeUserId: currentUserId,
      );
      final allMemberIds = grantsByUserId.keys.toSet();

      if (allMemberIds.isEmpty) {
        _setError(AppLocale.current.errorNoGroupMembersFound);
        return false;
      }

      // Use existing shareRecipeWithUsers method for actual sharing.
      // BUT-1503: group-share is UI-facing, so key off fullyShared (a partial
      // share prompts a retry that self-heals the discovery doc).
      final success = (await shareRecipeWithUsers(
        recipeId,
        allMemberIds.toList(),
        permission,
        grantsByUserId: grantsByUserId,
        groupIds: groupIds,
      )).fullyShared;

      if (success) {
        AppLogger.success(
          '✅ Recipe shared with ${allMemberIds.length} group members',
        );
      }

      return success;
    } catch (e) {
      AppLogger.error('❌ Could not share recipe with groups: $e');
      _setError(AppLocale.current.errorCouldNotShareRecipeWithGroups);
      return false;
    }
  }

  /// Unshare recipe (remove all collaborative access)
  Future<bool> unshareRecipe(String recipeId) async {
    final currentUserId = _getCurrentUserId();
    if (currentUserId == null) {
      _setError(AppLocale.current.errorMustBeLoggedIn);
      return false;
    }

    try {
      AppLogger.info('Unsharing recipe $recipeId');

      // 1. Loading the recipe
      final recipe = await _getRecipe(recipeId);
      if (recipe == null) {
        _setError(AppLocale.current.errorRecipeNotFound);
        return false;
      }

      // 2. Checking owner permissions
      if (!recipe.isCollaborative) {
        _setError(AppLocale.current.errorRecipeNotShared);
        return false;
      }

      if (recipe.socialData?.ownerId != currentUserId) {
        _setError(AppLocale.current.errorOnlyOwnerCanUnshare);
        return false;
      }

      final formerMemberIds =
          recipe.socialData?.memberPermissions?.keys
              .where((id) => id != currentUserId)
              .toList() ??
          const <String>[];

      // 3. Converting back to personal recipe
      final unsharedRecipe = recipe.copyWith(
        type: RecipeType.personal,
        socialData: null, // Remove all social data
      );

      // 6. Saving to personal collection
      final success = await _saveRecipe(unsharedRecipe);
      if (!success) {
        _setError(AppLocale.current.errorCouldNotUnshareRecipe);
        return false;
      }

      // The access is already gone; a failed trim only leaves the card in
      // the former members' inbox, so it must not fail the unshare.
      try {
        await _sharedRecipeRepository.removeRecipientsFromOwnShares(
          recipeId: recipeId,
          userIds: formerMemberIds,
        );
      } catch (e) {
        AppLogger.error('Could not trim own shared_content rows', e);
      }

      // Notify UI of changes
      _notifyListeners();

      AppLogger.success('Recipe $recipeId unshared');
      return true;
    } catch (e) {
      AppLogger.error('❌ Could not unshare recipe: $e');
      _setError(AppLocale.current.errorCouldNotUnshareRecipe);
      return false;
    }
  }

  /// Check if recipe is currently shared
  Future<bool> isRecipeShared(String recipeId) async {
    try {
      final recipe = await _getRecipe(recipeId);
      return recipe?.isCollaborative ?? false;
    } catch (e) {
      AppLogger.error('Failed to check if recipe is shared', e);
      return false;
    }
  }

  /// Get list of users a recipe is shared with
  Future<List<String>> getSharedUsers(String recipeId) async {
    try {
      final recipe = await _getRecipe(recipeId);
      if (recipe?.socialData?.memberPermissions == null) {
        return [];
      }

      return recipe!.socialData!.memberPermissions!.keys.toList();
    } catch (e) {
      AppLogger.error('Failed to get shared users', e);
      return [];
    }
  }

  /// Create success result for operations
  RecipeOperationResult createSuccessResult([String? message]) {
    return RecipeOperationResult.success(
      message ?? 'Operation completed successfully',
    );
  }

  /// Create failure result for operations
  RecipeOperationResult createFailureResult(String error) {
    return RecipeOperationResult.failure(error);
  }

  Future<List<String>> _resolveGroupMemberIds(String groupId) async {
    try {
      final group = _findFriendGroup(groupId);
      if (group == null) {
        AppLogger.warning('Group $groupId not found');
        return const <String>[];
      }

      AppLogger.success(
        'Resolved ${group.friendUserIds.length} group members for group "${group.name}"',
      );
      return List<String>.of(group.friendUserIds);
    } catch (e) {
      AppLogger.error('Error resolving group members for $groupId: $e');
      return const <String>[];
    }
  }
}
