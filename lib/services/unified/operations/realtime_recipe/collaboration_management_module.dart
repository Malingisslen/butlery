// lib/services/unified/operations/realtime_recipe/collaboration_management_module.dart

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/permissions/resource_permission.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/operations/modules/recipe_share_grants.dart';

/// Makes a personal recipe shared and personal again, the "Samarbete" toggle on
/// the recipe detail screen. The recipe keeps its id, so nothing is copied or
/// deleted (BUT-2607). Nothing here writes `realtime_recipes`.
class CollaborationManagementModule {
  final List<Recipe> Function() _getRecipes;
  final Future<bool> Function(String recipeId, RecipeSocialData socialData)
  _startSharing;
  final Future<bool> Function(String recipeId) _stopSharing;
  final String? Function() _getOwnerDisplayName;
  final PermissionService _permissionService;

  CollaborationManagementModule({
    required List<Recipe> Function() getRecipes,
    required Future<bool> Function(
      String recipeId,
      RecipeSocialData socialData,
    )
    startSharing,
    required Future<bool> Function(String recipeId) stopSharing,
    required String? Function() getOwnerDisplayName,
    required PermissionService permissionService,
  }) : _getRecipes = getRecipes,
       _startSharing = startSharing,
       _stopSharing = stopSharing,
       _getOwnerDisplayName = getOwnerDisplayName,
       _permissionService = permissionService;

  /// Enable collaborative editing for a personal recipe
  Future<bool> enableCollaborativeEditing(
    String recipeId,
    List<String> memberIds,
  ) async {
    try {
      final recipe = _getRecipes().where((r) => r.id == recipeId).firstOrNull;
      if (recipe == null) {
        AppLogger.error(
          'Cannot enable collaborative editing: Recipe not found',
        );
        return false;
      }

      if (recipe.isCollaborative) {
        AppLogger.warning('Recipe is already collaborative');
        return true;
      }

      if (!_permissionService.isRecipeOwner(recipeId)) {
        AppLogger.error('Only recipe owner can enable collaborative editing');
        return false;
      }

      if (memberIds.isEmpty) {
        AppLogger.error(
          'At least one member must be specified to enable collaboration',
        );
        return false;
      }

      final ownerId = _permissionService.currentUserId;
      if (ownerId == null || ownerId.isEmpty) return false;
      final others = memberIds.where((id) => id != ownerId).toSet();
      final shared = await _startSharing(
        recipeId,
        RecipeSocialData(
          ownerId: ownerId,
          ownerDisplayName: _getOwnerDisplayName().orEmpty(),
          memberPermissions: {
            for (final id in others) id: ResourcePermission.editor,
            ownerId: ResourcePermission.admin,
          },
          grants: RecipeShareGrants.fromFlatShare(
            memberIds: others,
            groupIds: const [],
            excludeUserId: ownerId,
          ),
        ),
      );
      if (shared) {
        AppLogger.success(
          'Enabled collaborative editing for recipe: ${recipe.title}',
        );
      }
      return shared;
    } catch (e) {
      AppLogger.error('Failed to enable collaborative editing', e);
      return false;
    }
  }

  /// Disable collaborative editing and convert back to personal recipe
  Future<bool> disableCollaborativeEditing(String recipeId) async {
    try {
      final recipe = _getRecipes().where((r) => r.id == recipeId).firstOrNull;
      if (recipe == null) {
        AppLogger.error(
          'Cannot disable collaborative editing: Recipe not found',
        );
        return false;
      }

      if (!recipe.isCollaborative) {
        AppLogger.warning('Recipe is not collaborative');
        return true;
      }

      if (!_permissionService.isRecipeOwner(recipeId)) {
        AppLogger.error('Only recipe owner can disable collaborative editing');
        return false;
      }

      final personal = await _stopSharing(recipeId);
      if (personal) {
        AppLogger.success(
          'Disabled collaborative editing for recipe: ${recipe.title}',
        );
      }
      return personal;
    } catch (e) {
      AppLogger.error('Failed to disable collaborative editing', e);
      return false;
    }
  }
}
