import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/serialization_utils.dart';
import 'package:butlery/models/recipe/recipe_invitation.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/recipe_personal_tag.dart';

/// Reads `users/{uid}/invited_recipes/{copyId}`: the owner's `core` with what
/// this user keeps for themselves (`mine`) laid over it. Null when the document
/// is not a recipe this user can be shown now.
Recipe? invitedRecipeFrom(String copyId, Map<String, dynamic> data) {
  final ownerId = SerializationUtils.safeString(data, 'ownerId');
  final recipeId = SerializationUtils.safeString(data, 'recipeId');
  final core = data['core'];
  if (ownerId.isEmpty ||
      recipeId.isEmpty ||
      core is! Map ||
      data['state'] != 'active') {
    return null;
  }
  try {
    return Recipe(
      core: RecipeCore.fromMap(recipeId, {
        ...Map<String, dynamic>.from(core),
        // Whose collection the recipe lies in decides whose it is, and so
        // whose word its corrections are (BUT-2607).
        'createdBy': ownerId,
        ..._mineOver(data['mine']),
      }),
      type: RecipeType.personal,
      invitation: RecipeInvitation(
        copyId: copyId,
        ownerId: ownerId,
        ownerDisplayName: SerializationUtils.safeString(
          data,
          'ownerDisplayName',
        ),
        acceptedAt: SerializationUtils.safeDateTime(data, 'acceptedAt'),
      ),
    );
  } catch (e, stackTrace) {
    // One copy that cannot be read must not take the others with it. The copy
    // id holds the owner's uid, so it stays out of the log.
    AppLogger.error(
      'Unreadable invited recipe',
      e,
      'InvitedRecipe',
      stackTrace,
    );
    return null;
  }
}

/// All five keys, whatever is stored, so nothing under the same name in `core`
/// can show through as this user's own.
Map<String, dynamic> _mineOver(Object? stored) {
  final mine = stored is Map
      ? Map<String, dynamic>.from(stored)
      : const <String, dynamic>{};
  final tags = _personalTags(mine);
  final count = mine['cookCount'];
  return {
    'isFavorite': mine['isFavorite'] == true,
    'personalTagIds': [for (final tag in tags) tag.tagId],
    'personalTags': [for (final tag in tags) tag.toMap()],
    'cookCount': count is num && count > 0 ? count.toInt() : 0,
    'lastCookedAt': mine['lastCookedAt'],
  };
}

/// The ids decide which tags there are, as the filters do; the rich list gives
/// each its name. `RecipeCore` wants the two to agree.
List<RecipePersonalTag> _personalTags(Map<String, dynamic> mine) {
  final rich = mine['personalTags'];
  final byId = {
    if (rich is List)
      for (final entry in rich.whereType<Map>())
        '${entry['tagId']}': RecipePersonalTag.fromMap(
          Map<String, dynamic>.from(entry),
        ),
  };
  final ids = mine['personalTagIds'];
  return [
    if (ids is List)
      for (final id in ids.whereType<String>().toSet())
        if (id.isNotEmpty)
          byId[id] ?? RecipePersonalTag.manual(tagId: id, name: id),
  ];
}
