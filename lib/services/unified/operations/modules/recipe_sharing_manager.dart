// lib/services/unified/operations/modules/recipe_sharing_manager.dart

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/notification_helper.dart';
import 'package:butlery/services/notifications/notification_service.dart';
import 'package:butlery/services/notifications/notification_types.dart';
import 'package:butlery/services/recipe/recipe_photo_copier.dart';
import 'package:butlery/models/recipe/recipe_factory.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:uuid/uuid.dart';
import 'package:butlery/services/social/activity_feed_service.dart';
import 'package:butlery/models/social/activity_event.dart';
import 'package:butlery/services/social/blocking/blocked_user_filter.dart';
import 'package:butlery/core/utils/stored_display_name.dart';
import 'package:butlery/services/notifications/notification_translations.dart';

/// Shares a recipe the way the ordinary share dialog does, with friends or with
/// whole groups. False when it did not reach everyone.
typedef ShareRecipeFn =
    Future<bool> Function({
      required String recipeId,
      required List<String> friendIds,
      required List<String> groupIds,
    });

/// Takes the whole recipe: a list of fields here drops every field it does
/// not name (BUT-2599).
typedef CreatePersonalRecipeFn = Future<String?> Function(Recipe draft);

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
  final ShareRecipeFn _shareRecipe;
  final CreatePersonalRecipeFn _createPersonalRecipe;
  final bool Function() _serverTellsRecipients;

  final NotificationService? _notificationService;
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
    required ShareRecipeFn shareRecipe,
    required CreatePersonalRecipeFn createPersonalRecipe,
    required NotificationService? notificationService,
    required ActivityFeedService activityFeedService,
    required BlockedUserFilter? blockedUserFilter,
    void Function(String)? onShareError,
    bool Function()? serverTellsRecipients,
  }) : _serverTellsRecipients = serverTellsRecipients ?? (() => false),
       _getCurrentUserId = getCurrentUserId,
       _getCurrentUserDisplayName = getCurrentUserDisplayName,
       _getRecipes = getRecipes,
       _shareRecipe = shareRecipe,
       _createPersonalRecipe = createPersonalRecipe,
       _notificationService = notificationService,
       _onShareError = onShareError,
       _activityFeedService = activityFeedService,
       _blockedUserFilter = blockedUserFilter;

  /// Shares a recipe from a friend's profile or a group's page. The share itself
  /// is the ordinary dialog's (BUT-2649); the push, and a group share's feed
  /// event, are sent here, since that path sends neither.
  Future<String?> shareRecipe({
    required String recipeId,
    required List<String> memberIds,
    required Map<String, String> memberDisplayNames,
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

      final recipe = _getRecipes().where((r) => r.id == recipeId).firstOrNull;
      if (recipe == null) {
        AppLogger.error('❌ Recipe not found: $recipeId');
        return null;
      }

      // BUT-955: cap-guard. Union of (owner + existing members + new members)
      // must fit under Recipe.maxSharesPerRecipe to keep the doc under 1MB.
      final ownerId = _getCurrentUserId();
      final sharesCopies = _serverTellsRecipients();
      final existingMembers =
          recipe.socialData?.memberPermissions?.keys.toSet() ?? <String>{};
      final projected = <String>{
        ?ownerId,
        ...existingMembers,
        ...memberIds,
      };
      if (!sharesCopies && projected.length > Recipe.maxSharesPerRecipe) {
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

      final groupIds = categoryIds ?? const <String>[];
      final shared = await _shareRecipe(
        recipeId: recipeId,
        friendIds: groupIds.isEmpty ? memberIds : const [],
        groupIds: groupIds,
      );
      if (!shared) return null;

      if (!sharesCopies) {
        await _sendSharingNotifications(
          recipeId: recipeId,
          recipeTitle: recipe.title,
          memberIds: [
            for (final id in memberIds)
              if (id != ownerId) id,
          ],
        );
      }

      // Emit activity event (fire-and-forget). It reaches every friend of the
      // sharer, so only a share with a group makes one: a share with chosen
      // friends stays between them (BUT-2647, Malin 2026-12-22).
      if (groupIds.isNotEmpty) {
        try {
          // The feed shows the dish for a share, which has no cook-snap photo.
          // Only the sharer's own photo of their own recipe goes out.
          final firstImage = ownerId != null && recipe.createdBy == ownerId
              ? RecipePhotoCopier.firstOwnPhoto(recipe.imageUrls, ownerId)
              : null;
          _activityFeedService.emitEvent(
            ActivityEventType.shared,
            recipeId,
            recipe.title,
            extraData: {
              'memberCount': memberIds.length,
              'recipeImageUrl': ?firstImage,
            },
          );
        } catch (_) {}
      }

      AppLogger.success('✅ Recipe sharing completed successfully');
      return recipeId;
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
      final Recipe collaborativeRecipe;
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
      final ownerId = _getCurrentUserId().orEmpty();
      final personalRecipeId = await _createPersonalRecipe(
        RecipeFactory.newPersonalFrom(
          collaborativeRecipe.copyWith(
            title: newTitle,
            isOwnerCopy: newTitle == null,
            // Another person's tag names are theirs.
            personalTags: collaborativeRecipe.createdBy == ownerId
                ? collaborativeRecipe.core.personalTags
                : null,
          ),
          ownerId: ownerId,
          id: const Uuid().v4(),
        ),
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

  /// Send sharing notifications to all members
  Future<void> _sendSharingNotifications({
    required String recipeId,
    required String recipeTitle,
    required List<String> memberIds,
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
        'collaborativeRecipeId': recipeId,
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
  /// new group's ordinary state. Refused here rather than reported as a share that worked.
  bool _hasRecipients(List<String> memberIds) {
    if (_hasOtherThanSharer(memberIds)) return true;
    _onShareError?.call(AppLocale.current.groupNoMembersToShare);
    return false;
  }

  bool _hasOtherThanSharer(List<String> memberIds) {
    final currentUserId = _getCurrentUserId();
    return memberIds.any((id) => id != currentUserId);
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
}
