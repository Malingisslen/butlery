// lib/services/unified/operations/modules/recipe_sharing_manager.dart

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/repositories/interfaces/group_shared_content_repository.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/notification_helper.dart';
import 'package:butlery/services/notifications/notification_service.dart';
import 'package:butlery/services/notifications/notification_types.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/parsing/sanitizers/recipe_sanitizer.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/repositories/firebase/rate_limit_stamp.dart';
import 'package:butlery/repositories/firestore_repository.dart';
import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/permissions/resource_permission.dart';
import 'package:butlery/services/unified/operations/modules/recipe_share_grants.dart';
import 'package:butlery/services/social/activity_feed_service.dart';
import 'package:butlery/models/social/activity_event.dart';
import 'package:butlery/services/social/blocking/blocked_user_filter.dart';
import 'package:butlery/core/utils/stored_display_name.dart';
import 'package:butlery/services/notifications/notification_translations.dart';

typedef CreateCollaborativeRecipeFn =
    Future<String?> Function({
      required String title,
      required List<String> memberIds,
      String description,
      List<String> ingredients,
      List<String> instructions,
      List<String> imageUrls,
      String mealType,
      int? portions,
      int? timeMinutes,
      double? rating,
      List<String>? personalTagIds,
      String? sourceUrl,
      String? descriptionCollaborative,
      bool allowGuestViewing,
      bool allowMemberInvites,
      List<String>? categoryIds,
    });

typedef CreatePersonalRecipeFn =
    Future<String?> Function({
      required String title,
      String description,
      List<String> ingredients,
      List<String> instructions,
      List<String> imageUrls,
      String mealType,
      int? portions,
      int? timeMinutes,
      double? rating,
      List<String>? personalTagIds,
      String? sourceUrl,
      bool isOwnerCopy,
    });

/// Focused module for recipe sharing and collaboration setup
/// This module handles ONLY recipe sharing responsibilities:
/// - Converting personal recipes to collaborative format
/// - Converting collaborative recipes back to personal format
/// - Share state management and validation
/// - Basic sharing notifications and member alerts
/// - Share metadata and collaboration settings
/// ❌ DOES NOT CONTAIN: Member management, comments, discovery, ratings, permissions
class RecipeSharingManager {
  final String? Function() _getCurrentUserId;
  final String? Function() _getCurrentUserDisplayName;
  final List<Recipe> Function() _getRecipes;
  final CreateCollaborativeRecipeFn _createCollaborativeRecipe;
  final CreatePersonalRecipeFn _createPersonalRecipe;

  /// BUT-1797: re-sharing an ALREADY-collaborative recipe used to write only the
  /// `shared_recipes` row, so the new people were notified about a recipe they
  /// could not open — `firestore.rules` decides access from `memberPermissions`,
  /// and nothing added them to it. Granting that access needs a write seam; this
  /// is the same one `RecipeMemberManager` uses.
  final Future<bool> Function(Recipe) _updateRecipe;
  final NotificationService? _notificationService;
  final FirestoreRepository _firestoreRepository;
  final PermissionService _permissionService;
  final OwnProfileReader _userService;
  final ActivityFeedService _activityFeedService;
  final BlockedUserFilter? _blockedUserFilter;

  /// BUT-1056: optional sink for user-facing share errors (e.g. cap reached).
  /// Mirrors the `_setError` pattern in `SocialRecipeSharingService` so the
  /// second share callsite can surface the localized `errorShareCapReached`
  /// instead of returning a bare `null` the UI can't distinguish. Additive —
  /// happy path is unaffected when null.
  final void Function(String)? _onShareError;

  RecipeSharingManager({
    required String? Function() getCurrentUserId,
    required String? Function() getCurrentUserDisplayName,
    required List<Recipe> Function() getRecipes,
    required CreateCollaborativeRecipeFn createCollaborativeRecipe,
    required CreatePersonalRecipeFn createPersonalRecipe,
    required Future<bool> Function(Recipe) updateRecipe,
    required NotificationService? notificationService,
    required FirestoreRepository firestoreRepository,
    required PermissionService permissionService,
    required OwnProfileReader userService,
    required ActivityFeedService activityFeedService,
    required BlockedUserFilter? blockedUserFilter,
    void Function(String)? onShareError,
  }) : _getCurrentUserId = getCurrentUserId,
       _getCurrentUserDisplayName = getCurrentUserDisplayName,
       _getRecipes = getRecipes,
       _createCollaborativeRecipe = createCollaborativeRecipe,
       _createPersonalRecipe = createPersonalRecipe,
       _updateRecipe = updateRecipe,
       _notificationService = notificationService,
       _onShareError = onShareError,
       _firestoreRepository = firestoreRepository,
       _permissionService = permissionService,
       _userService = userService,
       _activityFeedService = activityFeedService,
       _blockedUserFilter = blockedUserFilter;

  /// Share a personal recipe with other users (convert to collaborative)
  /// Main entry point for recipe sharing - converts personal recipe to collaborative format
  Future<String?> shareRecipe({
    required String recipeId,
    required List<String> memberIds,
    required Map<String, String> memberDisplayNames,
    String? collaborativeDescription,
    bool allowGuestViewing = false,
    bool allowMemberInvites = true,
    List<String>? categoryIds,
  }) async {
    try {
      // BUT-2169: nothing new is shared across a block, in either direction.
      if (!_hasRecipients(memberIds)) return null;
      memberIds = await BlockedUserFilter.filterShareRecipients(
        _blockedUserFilter,
        memberIds,
      );
      if (!_hasOtherThanSharer(memberIds)) {
        return null;
      }
      AppLogger.info('🔄 Starting recipe share process for recipe: $recipeId');

      // Find the recipe to share (personal OR collaborative)
      dynamic recipeToShare;
      bool isAlreadyCollaborative = false;

      try {
        // Try personal recipe first
        recipeToShare = _getRecipes().firstWhere(
          (r) => r.id == recipeId && r.isPersonal,
        );
        AppLogger.info('📋 Found personal recipe: ${recipeToShare.title}');
      } catch (e) {
        // If not personal, try collaborative
        try {
          recipeToShare = _getRecipes().firstWhere(
            (r) => r.id == recipeId && r.isCollaborative,
          );
          isAlreadyCollaborative = true;
          AppLogger.info(
            '📋 Found collaborative recipe: ${recipeToShare.title}',
          );
        } catch (e2) {
          AppLogger.error('❌ Recipe not found: $recipeId');
          return null;
        }
      }

      // BUT-955: cap-guard. Union of (owner + existing members + new members)
      // must fit under Recipe.maxSharesPerRecipe to keep the doc under 1MB.
      final ownerId = _getCurrentUserId();
      final existingMembers =
          recipeToShare.socialData?.memberPermissions?.keys.toSet() ??
          <String>{};
      final projected = <String>{
        ?ownerId,
        ...existingMembers,
        ...memberIds,
      };
      if (projected.length > Recipe.maxSharesPerRecipe) {
        // BUT-804 polish: user-input validation, not internal error —
        // warning is the right level; error pollutes prod dashboards.
        AppLogger.warning(
          'Share denied: recipe $recipeId would have ${projected.length} '
          'shares (cap: ${Recipe.maxSharesPerRecipe})',
        );
        // BUT-1056: surface the localized cap message to the UI instead of a
        // bare null that reads as a generic "could not save" error.
        _onShareError?.call(
          AppLocale.current.errorShareCapReached(Recipe.maxSharesPerRecipe),
        );
        return null;
      }

      String finalRecipeId;

      if (isAlreadyCollaborative) {
        AppLogger.info('🔄 Re-sharing collaborative recipe to group');

        // BUT-1797: grant the new people access, then record WHY they have it.
        // Previously this branch only wrote the `shared_recipes` row and sent
        // notifications, so the recipients were told about a recipe they could
        // not open. Members already present keep the permission they have — a
        // re-share must never silently demote an editor to viewer — but they do
        // pick up the new grant, so a later revoke of this group reaches them.
        final granted = await _grantAccessOnReshare(
          recipe: recipeToShare,
          memberIds: memberIds,
          categoryIds: categoryIds,
        );
        if (!granted) {
          AppLogger.error('❌ Failed to grant access when re-sharing recipe');
          return null;
        }

        await _syncCollaborativeRecipeToSharedCollection(
          recipe: recipeToShare,
          memberIds: memberIds,
          groupIds: categoryIds,
        );
        finalRecipeId = recipeId;
        AppLogger.success('✅ Collaborative recipe synced to shared collection');
      } else {
        // Create collaborative version for personal recipes
        finalRecipeId =
            await _createCollaborativeRecipe(
              title: recipeToShare.title,
              memberIds: memberIds,
              description: recipeToShare.description,
              ingredients: recipeToShare.ingredients,
              instructions: recipeToShare.instructions,
              imageUrls: recipeToShare.imageUrls,
              mealType: recipeToShare.mealType,
              portions: recipeToShare.portions,
              timeMinutes: recipeToShare.timeMinutes,
              rating: recipeToShare.rating,
              personalTagIds: recipeToShare.personalTagIds,
              sourceUrl: recipeToShare.sourceUrl,
              descriptionCollaborative: collaborativeDescription,
              allowGuestViewing: allowGuestViewing,
              allowMemberInvites: allowMemberInvites,
              categoryIds: categoryIds,
            ) ??
            '';

        if (finalRecipeId.isEmpty) {
          AppLogger.error('❌ Failed to create collaborative recipe');
          return null;
        }

        AppLogger.success('✅ Created collaborative recipe: $finalRecipeId');

        // Write to shared_recipes collection for group discoverability
        await _writeToSharedRecipesCollection(
          recipeId: finalRecipeId,
          recipeTitle: recipeToShare.title,
          memberIds: memberIds,
          recipeData: recipeToShare,
          groupIds: categoryIds,
        );
      }

      // Send sharing notifications to all members
      await _sendSharingNotifications(
        collaborativeRecipeId: finalRecipeId,
        recipeTitle: recipeToShare.title,
        memberIds: memberIds,
        memberDisplayNames: memberDisplayNames,
      );

      // Emit activity event (fire-and-forget)
      try {
        // The feed shows the dish for a share, which has no cook-snap photo.
        // A re-shared collaborative recipe may belong to someone else, and
        // the event reaches every friend of the sharer, so only the sharer's
        // own photo goes out.
        final List<String> shareImages = isAlreadyCollaborative
            ? const []
            : recipeToShare.imageUrls;
        final firstImage = shareImages
            .where((u) => u.trim().isNotEmpty)
            .firstOrNull;
        _activityFeedService.emitEvent(
          ActivityEventType.shared,
          finalRecipeId,
          recipeToShare.title,
          extraData: {
            'memberCount': memberIds.length,
            'recipeImageUrl': ?firstImage,
          },
        );
      } catch (_) {}

      AppLogger.success('✅ Recipe sharing completed successfully');
      return finalRecipeId;
    } catch (e) {
      AppLogger.error('❌ Failed to share recipe', e);
      return null;
    }
  }

  /// Convert collaborative recipe back to personal format
  /// Allows users to take ownership of collaborative recipes as personal copies
  Future<String?> makeRecipePersonal({
    required String collaborativeRecipeId,
    String? newTitle,
  }) async {
    try {
      AppLogger.info(
        '🔄 Converting collaborative recipe to personal: $collaborativeRecipeId',
      );

      // Find the collaborative recipe
      dynamic collaborativeRecipe;
      try {
        collaborativeRecipe = _getRecipes().firstWhere(
          (r) => r.id == collaborativeRecipeId && r.isCollaborative,
        );
      } catch (e) {
        AppLogger.error(
          '❌ Cannot convert recipe: Collaborative recipe not found',
        );
        return null;
      }

      AppLogger.info(
        '📋 Found collaborative recipe: ${collaborativeRecipe.title}',
      );

      // Create personal copy with new title if provided
      final personalRecipeId = await _createPersonalRecipe(
        title: newTitle ?? collaborativeRecipe.title,
        isOwnerCopy: newTitle == null,
        description: collaborativeRecipe.description,
        ingredients: collaborativeRecipe.ingredients,
        instructions: collaborativeRecipe.instructions,
        imageUrls: collaborativeRecipe.imageUrls,
        mealType: collaborativeRecipe.mealType,
        portions: collaborativeRecipe.portions,
        timeMinutes: collaborativeRecipe.timeMinutes,
        rating: collaborativeRecipe.rating,
        personalTagIds: collaborativeRecipe.personalTagIds,
        sourceUrl: collaborativeRecipe.sourceUrl,
      );

      if (personalRecipeId == null) {
        AppLogger.error('❌ Failed to create personal copy of recipe');
        return null;
      }

      AppLogger.success('✅ Created personal copy: $personalRecipeId');

      // Log the conversion for analytics
      _logRecipeConversion(
        originalId: collaborativeRecipeId,
        newId: personalRecipeId,
        conversionType: 'collaborative_to_personal',
      );

      return personalRecipeId;
    } catch (e) {
      AppLogger.error('❌ Failed to convert recipe to personal', e);
      return null;
    }
  }

  /// Duplicate personal recipe for sharing (creates copy before conversion)
  /// Useful when user wants to keep original personal recipe and share a copy
  Future<String?> duplicateAndShareRecipe({
    required String recipeId,
    required List<String> memberIds,
    required Map<String, String> memberDisplayNames,
    String? newTitle,
    String? collaborativeDescription,
    bool allowGuestViewing = false,
    bool allowMemberInvites = true,
    List<String>? categoryIds,
  }) async {
    try {
      // Before the copy exists, so a share nobody can receive leaves no copy.
      if (!_hasRecipients(memberIds)) return null;
      memberIds = await BlockedUserFilter.filterShareRecipients(
        _blockedUserFilter,
        memberIds,
      );
      if (!_hasOtherThanSharer(memberIds)) {
        return null;
      }
      AppLogger.info('🔄 Duplicating and sharing recipe: $recipeId');

      // First, create a duplicate of the personal recipe
      final duplicateId = await _duplicatePersonalRecipe(
        recipeId: recipeId,
        newTitle: newTitle,
      );

      if (duplicateId == null) {
        AppLogger.error('❌ Failed to duplicate recipe for sharing');
        return null;
      }

      // Then share the duplicate
      return await shareRecipe(
        recipeId: duplicateId,
        memberIds: memberIds,
        memberDisplayNames: memberDisplayNames,
        collaborativeDescription: collaborativeDescription,
        allowGuestViewing: allowGuestViewing,
        allowMemberInvites: allowMemberInvites,
        categoryIds: categoryIds,
      );
    } catch (e) {
      AppLogger.error('❌ Failed to duplicate and share recipe', e);
      return null;
    }
  }

  /// Send sharing notifications to all members
  Future<void> _sendSharingNotifications({
    required String collaborativeRecipeId,
    required String recipeTitle,
    required List<String> memberIds,
    required Map<String, String> memberDisplayNames,
  }) async {
    AppLogger.info(
      '📬 Sending sharing notifications to ${memberIds.length} members',
    );

    // Get current user display name for notification
    final currentUserId = _getCurrentUserId();
    final currentUserName = _getCurrentUserDisplayName();

    // Send notifications to all invited members using safe helper
    await NotificationHelper.sendImmediateSafely(
      notificationService: _notificationService,
      operationName: 'Send recipe sharing notifications',
      targetUserIds: memberIds,
      strategy: NotificationStrategy.recipeShared,
      variables: {
        'senderName': knownStoredName(currentUserName).orEmpty(),
        'recipeName': recipeTitle,
      },
      variablesByLocale: localizedVariables(
        (l) => {
          'senderName': storedNameOr(currentUserName, l.displayUnknownUser),
        },
      ),
      additionalData: {
        'collaborativeRecipeId': collaborativeRecipeId,
        'action': 'recipe_shared',
        'senderUserId': currentUserId,
      },
      actions: [
        NotificationAction.viewRecipe,
      ],
    );
  }

  /// Send notification when recipe sharing is enabled for existing recipe
  Future<void> sendCollaborationEnabledNotification({
    required String recipeId,
    required String recipeTitle,
    required List<String> memberIds,
  }) async {
    final currentUserName = _getCurrentUserDisplayName();

    await NotificationHelper.sendImmediateSafely(
      notificationService: _notificationService,
      operationName: 'Send collaboration enabled notification',
      targetUserIds: memberIds,
      strategy: NotificationStrategy.collaborationEnabled,
      variables: {
        'enablerName': knownStoredName(currentUserName).orEmpty(),
        'recipeTitle': recipeTitle,
      },
      variablesByLocale: localizedVariables(
        (l) => {
          'enablerName': storedNameOr(currentUserName, l.displayUnknownUser),
        },
      ),
      additionalData: {
        'recipeId': recipeId,
        'action': 'collaboration_enabled',
      },
    );
  }

  /// Duplicate a personal recipe (used internally)
  Future<String?> _duplicatePersonalRecipe({
    required String recipeId,
    String? newTitle,
  }) async {
    try {
      dynamic originalRecipe;
      try {
        originalRecipe = _getRecipes().firstWhere(
          (r) => r.id == recipeId && r.isPersonal,
        );
      } catch (e) {
        AppLogger.error('❌ Cannot duplicate: Recipe not found');
        return null;
      }

      return await _createPersonalRecipe(
        title: newTitle ?? '${originalRecipe.title} (Kopia)',
        description: originalRecipe.description,
        ingredients: originalRecipe.ingredients,
        instructions: originalRecipe.instructions,
        imageUrls: originalRecipe.imageUrls,
        mealType: originalRecipe.mealType,
        portions: originalRecipe.portions,
        timeMinutes: originalRecipe.timeMinutes,
        rating: originalRecipe.rating,
        personalTagIds: originalRecipe.personalTagIds,
        sourceUrl: originalRecipe.sourceUrl,
      );
    } catch (e) {
      AppLogger.error('❌ Failed to duplicate recipe', e);
      return null;
    }
  }

  /// Validate sharing parameters
  bool validateSharingParams({
    required String recipeId,
    required List<String> memberIds,
    required Map<String, String> memberDisplayNames,
  }) {
    if (recipeId.isEmpty) {
      AppLogger.error('❌ Recipe ID cannot be empty');
      return false;
    }

    if (memberIds.isEmpty) {
      AppLogger.error('❌ Must specify at least one member to share with');
      return false;
    }

    if (memberIds.length != memberDisplayNames.length) {
      AppLogger.error('❌ Member IDs and display names count mismatch');
      return false;
    }

    // Check for duplicate member IDs
    if (memberIds.toSet().length != memberIds.length) {
      AppLogger.error('❌ Duplicate member IDs in sharing list');
      return false;
    }

    return true;
  }

  /// A group's roster always contains its own owner, so "nobody but you" is a
  /// new group's ordinary state. Refused here, before any copy of the recipe
  /// exists, rather than reported as a share that worked.
  bool _hasRecipients(List<String> memberIds) {
    if (_hasOtherThanSharer(memberIds)) return true;
    _onShareError?.call(AppLocale.current.groupNoMembersToShare);
    return false;
  }

  bool _hasOtherThanSharer(List<String> memberIds) {
    final currentUserId = _getCurrentUserId();
    return memberIds.any((id) => id != currentUserId);
  }

  /// Grants [memberIds] access to an already-collaborative [recipe] and records
  /// the provenance of that access.
  ///
  /// A share carrying [categoryIds] came from picking a group, so each member
  /// gets that group's grant token; a share with no group behind it is direct.
  /// `memberPermissions` stays the sole source of truth for access — the grants
  /// only record why, so this cannot widen what anyone may see beyond the
  /// permission entry written right here.
  Future<bool> _grantAccessOnReshare({
    required Recipe recipe,
    required List<String> memberIds,
    required List<String>? categoryIds,
  }) async {
    final permissions = Map<String, ResourcePermission>.from(
      recipe.socialData?.memberPermissions ?? const {},
    );
    final currentUserId = _getCurrentUserId();
    // A group's roster always contains its own owner (friend_categories_operations
    // seeds it that way), so the sharer is excluded here rather than granted a
    // revocable reason to see their own recipe.
    final toGrant = RecipeShareGrants.fromFlatShare(
      memberIds: memberIds,
      groupIds: categoryIds ?? const <String>[],
      excludeUserId: currentUserId,
    );
    if (toGrant == null) {
      AppLogger.error('Re-share to several groups without rosters refused');
      return false;
    }
    for (final memberId in toGrant.keys) {
      permissions.putIfAbsent(memberId, () => ResourcePermission.editor);
    }
    final applied = RecipeShareGrants.applyShare(
      existingGrants: recipe.socialData?.grants,
      existingCategoryIds: recipe.socialData?.categoryIds,
      userIds: toGrant.keys,
      grantsByUserId: toGrant,
      excludeUserId: currentUserId,
    );

    final updated = Recipe(
      core: recipe.core,
      type: recipe.type,
      socialData: (recipe.socialData ?? const RecipeSocialData()).copyWith(
        memberPermissions: permissions,
        grants: applied.grants,
        categoryIds: applied.categoryIds,
      ),
      realtimeData: recipe.realtimeData,
      offlineData: recipe.offlineData,
      rev: recipe.rev,
    );

    return _updateRecipe(updated);
  }

  /// Sync collaborative recipe to shared_recipes collection
  /// Used when re-sharing an already collaborative recipe
  Future<void> _syncCollaborativeRecipeToSharedCollection({
    required Recipe recipe,
    required List<String> memberIds,
    List<String>? groupIds,
  }) async {
    try {
      AppLogger.info('🔄 Syncing collaborative recipe to shared collection');

      // Get existing members from recipe permissions
      final existingMembers =
          recipe.socialData?.memberPermissions?.keys.toList() ?? [];

      // Write to shared_recipes collection with all members included
      await _writeToSharedRecipesCollection(
        recipeId: recipe.id,
        recipeTitle: recipe.title,
        memberIds: [
          ...existingMembers,
          ...memberIds,
        ], // Combine existing + new members
        recipeData: recipe,
        groupIds: groupIds,
      );

      AppLogger.success('✅ Collaborative recipe synced to shared collection');
    } catch (e) {
      AppLogger.error('❌ Failed to sync collaborative recipe', e);
      rethrow;
    }
  }

  /// Log recipe conversion for analytics
  void _logRecipeConversion({
    required String originalId,
    required String newId,
    required String conversionType,
  }) {
    try {
      AppLogger.info('📊 Recipe conversion logged: $conversionType');
      // This could be expanded to send analytics events
      // Analytics.logEvent('recipe_conversion', {
      //   'originalId': originalId,
      //   'newId': newId,
      //   'type': conversionType,
      //   'userId': _getCurrentUserId(),
      // });
    } catch (e) {
      AppLogger.warning('⚠️ Failed to log recipe conversion: $e');
    }
  }

  /// Get sharing statistics for current user
  Map<String, dynamic> getSharingStats() {
    try {
      final userRecipes = _getRecipes()
          .where((r) => r.createdBy == _getCurrentUserId())
          .toList();

      final personalRecipes = userRecipes.where((r) => r.isPersonal).length;
      final collaborativeRecipes = userRecipes
          .where((r) => r.isCollaborative)
          .length;
      final sharedRecipes = userRecipes
          .where(
            (r) =>
                r.isCollaborative &&
                (r.socialData?.memberPermissions?.isNotEmpty ?? false),
          )
          .length;

      return {
        'total_recipes': userRecipes.length,
        'personal_recipes': personalRecipes,
        'collaborative_recipes': collaborativeRecipes,
        'shared_recipes': sharedRecipes,
        'sharing_ratio': userRecipes.isNotEmpty
            ? (sharedRecipes / userRecipes.length * 100).round()
            : 0,
      };
    } catch (e) {
      AppLogger.error('❌ Failed to get sharing stats', e);
      return {'error': 'Failed to calculate stats'};
    }
  }

  /// Write to shared_recipes collection for group discoverability
  /// This allows groups to query and discover shared recipes in their feed
  Future<void> _writeToSharedRecipesCollection({
    required String recipeId,
    required String recipeTitle,
    required List<String> memberIds,
    // Typed, NOT `dynamic`. Dart extension methods are dispatched STATICALLY,
    // so `recipeData.description.orEmpty()` on a dynamic receiver looks for an
    // instance method named `orEmpty` on the runtime String, does not find one,
    // and throws NoSuchMethodError — which the catch at the bottom of this
    // method swallows, so the shared_content row is silently never written.
    // The analyzer cannot see it: every member access on a dynamic is legal.
    //
    // That is exactly what happened on 2026-08-03 when a raw `?? ''` was
    // replaced with `.orEmpty()` to satisfy the BUT-581 arch guard. Typing the
    // parameter is the root-cause fix; both call sites already pass a Recipe.
    required Recipe recipeData,
    List<String>? groupIds,
  }) async {
    try {
      final currentUserId = _permissionService.currentUserId;
      if (currentUserId == null) {
        AppLogger.warning(
          'Cannot write to shared_recipes: No authenticated user',
        );
        return;
      }

      // Ensure owner is included in sharedToUserIds along with members
      final allUserIds = {currentUserId, ...memberIds}.toList();

      // BUT-1812, Malin's decision 2026-08-16: every share writes its OWN
      // auto-id document, exactly like `SocialMenuOperations.shareMenuWithFriends`
      // and `ShoppingSocialShareModule`. This writer used to key the row on the
      // recipeId, which made a second share of the same recipe an UPDATE — and
      // an update of whoever's row already sat at that id.
      //
      // Two failures came out of that, and only the second one is fixable by a
      // payload. The first was ours: `sharedAt` was stamped unconditionally, a
      // resolved serverTimestamp never equals the stored one, and
      // `cannotModify([..., 'sharedAt'])` refused the whole write. The second
      // could not be worked around at all — if the row belonged to ANOTHER user,
      // `allow get` and `allow update` are both false for us by design, so no
      // payload and no retry could add our recipients to `sharedToUserIds`, and
      // they got neither the read grant nor their Art. 15 row.
      //
      // With an auto-id there is no shared slot to collide over, so the probe
      // that guessed create-vs-update is gone with it (it had its own denial
      // mode: `allow get` dereferences `resource.data` and `resource` is null
      // for a document that does not exist, so the FIRST share denied too). This
      // is always a create, and `sharedAt` is always stamped.
      //
      // The alternative Malin was shown and declined was widening `allow update`
      // to let anyone already in `sharedToUserIds` extend that list. It fixes
      // re-sharing by making the recipient list writable by its own members,
      // which is a strictly worse trade than one row per share.
      final sharedContentRef = _firestoreRepository
          .collection(FirestoreCollections.sharedContent)
          .doc();

      final cleanText = sanitizeSharedRecipeText(
        recipeTitle,
        recipeData.description,
      );

      final payload = <String, dynamic>{
        'contentType': 'recipe',
        'recipeId': recipeId,
        // BUT-1819: this manager builds its own payload and never touches
        // `FirebaseSharedRecipeRepository.toFirestore`, so the sanitization
        // there does not reach it — a second writer of the same denormalized
        // text into the same collection, found by the security review. Both now
        // call `sanitizeSharedRecipeText`, so the DECISION lives in one place
        // even though the key spellings differ (`title`/`description` here,
        // `recipeTitle`/`recipeDescription` there); those predate this ticket.
        'title': cleanText.title,
        'description': cleanText.description,
        'sharedByUserId': currentUserId,
        // BUT-1775, applying BUT-1705/BUT-1736: `profileDisplayName`, NOT
        // `permissionService.currentUser`. The latter is built straight from
        // the Firebase Auth user, so it stamps the legal name on the
        // requester's Google/Apple account — never chosen for display, not
        // what `on-profile-updated.ts` propagates, and not what account
        // deletion scrubs. This value is persisted on a document every group
        // member reads and lands verbatim in their GDPR export, so an
        // Auth-sourced stamp would be both unconsented and un-erasable.
        //
        // An unresolved name stamps empty (readers show their own
        // "unknown" label), never an Auth-sourced one.
        'sharedByDisplayName': _userService.profileDisplayName.orEmpty(),
        'sharedByAvatarUrl': _userService.profileAvatarUrl,
        // The single membership field. `firestore.rules` grants
        // recipient read on this, and it is what
        // `BaseSharedContentRepository`, the GDPR export and the deletion
        // cascade all speak. It was briefly written twice, under a second
        // spelling, so rows predating the fix stayed readable — retired
        // 2026-08-03 once it was established the project holds only test data.
        'sharedToUserIds': allUserIds,
        if (groupIds != null && groupIds.isNotEmpty)
          sharedContentGroupIdsField: groupIds,
        'isActive': true,
        'imageUrl': recipeData.imageUrls.isNotEmpty
            ? recipeData.imageUrls.first
            : null,
        'mealType': recipeData.mealType,
        // Always stamped, never conditionally: this row IS this share, so
        // `sharedAt` is its own moment and there is no earlier value to
        // preserve. It is also required by `allow create`.
        'sharedAt': FieldValue.serverTimestamp(),
      };

      // A plain create — no `SetOptions(merge: true)`. Merge existed to fold
      // into a pre-existing row at the recipeId slot; against a fresh auto-id
      // it would only hide a bug, since there is nothing to merge with.
      final firestore = _firestoreRepository.firestore;
      final batch = firestore.batch();
      batch.set(sharedContentRef, payload);
      stampRateLimit(
        batch,
        firestore,
        userId: currentUserId,
        type: 'shared_content',
        guardedDocId: sharedContentRef.id,
      );
      await batch.commit();

      AppLogger.debug(
        '✅ Recipe written to shared_content collection for group discovery',
      );
    } catch (e) {
      // Deliberately non-fatal — the recipe itself is already shared. Logged at
      // ERROR, not warning: a failure here is invisible to the user and costs
      // the recipient their read grant and their Art. 15 row, so it must not
      // sink below the noise floor the way the sharedAt denial did.
      AppLogger.error('Failed to write to shared_content collection', e);
    }
  }
}
