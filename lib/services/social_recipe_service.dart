/// Answers who a recipe or a shopping list is shared with.
library;

import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/repositories/firebase/firebase_shared_recipe_repository.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/mixins/stream_management_mixin.dart';
import 'package:butlery/core/mixins/error_handling_mixin.dart';
import 'package:butlery/services/social/modules/social_participant_resolver_module.dart';

class SocialRecipeService with StreamManagementMixin, ErrorHandlingMixin {
  final ProfileDirectory _userService;
  final PermissionService _permissionService;
  final FirebaseSharedRecipeRepository _sharedRecipeRepository;

  /// Resolved lazily to avoid cross-module dependency ordering issues
  /// (UnifiedShoppingService lives in CollaborationModule)
  final UnifiedShoppingService? Function() _getShoppingService;
  UnifiedShoppingService? get _shoppingService => _getShoppingService();

  // Modules
  late final SocialParticipantResolverModule _participantResolver;

  SocialRecipeService({
    required ProfileDirectory userService,
    required PermissionService permissionService,
    required FirebaseSharedRecipeRepository sharedRecipeRepository,
    UnifiedShoppingService? Function()? getShoppingService,
  }) : _getShoppingService = getShoppingService ?? (() => null),
       _userService = userService,
       _permissionService = permissionService,
       _sharedRecipeRepository = sharedRecipeRepository {
    _participantResolver = SocialParticipantResolverModule(
      userService: _userService,
      sharedRecipeRepository: _sharedRecipeRepository,
      getShoppingService: () => _shoppingService,
    );
  }

  /// The people a recipe is shared with, or null when [userId] has not shared
  /// it. One lookup answers both questions the status view asks.
  Future<List<UserProfile>?> getOwnRecipeParticipants(
    String recipeId,
    String userId,
  ) async {
    try {
      if (userId != _permissionService.currentUserId) return null;
      return await _participantResolver.getOwnRecipeParticipants(recipeId);
    } catch (e) {
      AppLogger.error('Failed to check if recipe is shared', e);
      return null;
    }
  }

  /// Check if shopping list is shared by user
  Future<bool> isShoppingListSharedByUser(String listId, String userId) async {
    try {
      final shoppingService = _shoppingService;
      if (shoppingService == null) {
        AppLogger.warning(
          'Shopping service not available - cannot check sharing status',
        );
        return false;
      }

      final collaborativeLists = shoppingService.collaborative.getAllLists();
      final list = collaborativeLists.where((l) => l.id == listId).firstOrNull;

      if (list == null) {
        AppLogger.debug('Shopping list $listId not found');
        return false;
      }

      // List is shared if:
      // 1. The user is the owner AND
      // 2. The list has at least one member (shared with someone)
      final isOwner = list.ownerId == userId;
      final hasMembers = list.memberPermissions.isNotEmpty;

      return isOwner && hasMembers;
    } catch (e) {
      AppLogger.error('Failed to check if shopping list is shared', e);
      return false;
    }
  }

  Future<List<UserProfile>> getRecipeParticipants(String recipeId) =>
      _participantResolver.getRecipeParticipants(recipeId);

  Future<List<UserProfile>> getShoppingListParticipants(String listId) =>
      _participantResolver.getShoppingListParticipants(listId);

  void dispose() {
    disposeStreamResources();
  }
}
