// lib/services/social/modules/social_participant_resolver_module.dart

import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/repositories/firebase/firebase_shared_recipe_repository.dart';
import 'package:butlery/repositories/firebase/shared_content/shared_recipe_owner_lookup.dart';
import 'package:butlery/core/utils/logger.dart';

/// Module handling participant resolution for shared content.
/// Provides participant lookup and profile resolution for recipes and shopping lists.
class SocialParticipantResolverModule {
  final ProfileDirectory userService;
  final UnifiedShoppingService? Function() getShoppingService;
  final FirebaseSharedRecipeRepository sharedRecipeRepository;

  SocialParticipantResolverModule({
    required this.userService,
    required this.sharedRecipeRepository,
    required this.getShoppingService,
  });

  /// Who the signed-in user has shared [recipeId] with, themselves included.
  /// Empty when they have not shared it.
  Future<List<UserProfile>> getRecipeParticipants(String recipeId) async {
    try {
      return await getOwnRecipeParticipants(recipeId) ?? [];
    } catch (e) {
      AppLogger.error('Failed to get recipe participants', e);
      return [];
    }
  }

  /// Null when the signed-in user has not shared this recipe. Answers "is it
  /// shared" and "with whom" from one lookup, so a status check pays for it once.
  Future<List<UserProfile>?> getOwnRecipeParticipants(String recipeId) async {
    final own = await sharedRecipeRepository.ownShares.find(recipeId);
    if (own == null) return null;
    return _ownerParticipants(recipeId, own);
  }

  /// The share row's own recipient list is the one both writers keep; only
  /// one of them also writes member documents.
  Future<List<UserProfile>> _ownerParticipants(
    String recipeId,
    OwnRecipeShare share,
  ) async {
    final ids = <String>{
      share.ownerId,
      ...share.sharedToUserIds,
    }.toList();
    final result = await userService.getUserProfiles(ids);
    if (result.unavailableIds.isNotEmpty) {
      AppLogger.warning(
        'Could not resolve ${result.unavailableIds.length}/${ids.length} '
        'recipe participant profile(s) for $recipeId',
      );
    }
    return result.profiles;
  }

  /// Get shopping list participants
  Future<List<UserProfile>> getShoppingListParticipants(String listId) async {
    try {
      // If shopping service not available, return empty list
      final shoppingService = getShoppingService();
      if (shoppingService == null) {
        AppLogger.warning(
          'Shopping service not available for participant resolution',
        );
        return [];
      }

      // Get collaborative shopping lists
      final collaborativeLists = shoppingService.collaborative.getAllLists();
      final list = collaborativeLists.where((l) => l.id == listId).firstOrNull;

      if (list == null) {
        AppLogger.debug('Shopping list $listId not found');
        return [];
      }

      // Get all participant IDs (owner + members)
      final participantIds = [
        list.ownerId,
        ...list.memberPermissions.keys,
      ];

      // Resolve user profiles. A member whose profile can't be read is left
      // out of the avatar row rather than turning the whole widget into an
      // error state, with a log so the drop is not invisible. The subset is
      // cached by CollaborativeStatusViewModel, so the drop outlives the read
      // that caused it, until the next refresh (BUT-2027).
      final result = await userService.getUserProfiles(participantIds);
      if (result.unavailableIds.isNotEmpty) {
        AppLogger.warning(
          'Could not resolve ${result.unavailableIds.length}/'
          '${participantIds.length} shopping list participant profile(s) '
          'for $listId',
        );
      }
      return result.profiles;
    } catch (e) {
      AppLogger.error('Failed to get shopping list participants', e);
      return [];
    }
  }
}
