import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/utils/serialization_utils.dart';

/// Where a recipe of the user's own came from (BUT-2660), stored beside `core`
/// and never inside it, so nothing built from the core for someone else, nor a
/// backup, carries it. The server function `invited-recipe-copy.ts` writes the
/// same names.
///
/// Only a create, a restore from the trash and the device's own copy hold it.
/// An ordinary save leaves it out: a phone that has not heard of an erasure
/// would otherwise put [copiedFromUserId] back.
class RecipeOrigin {
  const RecipeOrigin._({
    this.invitedFromId,
    this.copiedFromUserId,
    this.copiedFromRecipeId,
  });

  /// Stands in `createdBy` on a recipe read through an open link (BUT-681),
  /// since the link never says whose recipe it is. Not an account's id.
  static const String linkCreator = 'recipe_link';

  static const String invitedFromIdKey = 'invitedFromId';
  static const String copiedFromUserIdKey = 'copiedFromUserId';
  static const String copiedFromRecipeIdKey = 'copiedFromRecipeId';

  /// The keys as they lie beside `core`.
  static const Set<String> keys = {
    invitedFromIdKey,
    copiedFromUserIdKey,
    copiedFromRecipeIdKey,
  };

  /// The invited recipe this one was kept from when the invitation ended. The
  /// user's own weeks and cook history still name that id.
  final String? invitedFromId;

  /// Whose recipe this is a copy of. The uid and never the name: an erasure
  /// finds it by its value.
  final String? copiedFromUserId;

  /// The recipe on [copiedFromUserId]'s profile this one was saved from, so
  /// the server can count it for them (BUT-2525). Null for a copy that came
  /// any other way, and never without the person.
  final String? copiedFromRecipeId;

  static RecipeOrigin? _orNull(
    String? invitedFromId,
    String? userId, [
    String? recipeId,
  ]) {
    final from = invitedFromId.orEmpty();
    final uid = userId.orEmpty();
    final recipe = recipeId.orEmpty();
    if (from.isEmpty && uid.isEmpty) return null;
    return RecipeOrigin._(
      invitedFromId: from.isEmpty ? null : from,
      copiedFromUserId: uid.isEmpty ? null : uid,
      copiedFromRecipeId: uid.isEmpty || recipe.isEmpty ? null : recipe,
    );
  }

  /// The origin of a new copy of [userId]'s recipe. A starter recipe is
  /// nobody's, and a link never says whose recipe it is. [publicRecipeId] is
  /// given only when it was saved from the recipe on their profile.
  static RecipeOrigin? copyFrom(String? userId, {String? publicRecipeId}) =>
      userId == 'system' || userId == linkCreator
      ? null
      : _orNull(null, userId, publicRecipeId);

  /// Reads a stored recipe. A flat map is a menu's dish or a bare core, which
  /// has no origin of its own.
  static RecipeOrigin? fromStored(Map<String, dynamic> stored) =>
      stored['core'] is! Map
      ? null
      : _orNull(
          SerializationUtils.safeNullableString(stored, invitedFromIdKey),
          SerializationUtils.safeNullableString(stored, copiedFromUserIdKey),
          SerializationUtils.safeNullableString(stored, copiedFromRecipeIdKey),
        );

  Map<String, dynamic> toMap() => {
    invitedFromIdKey: ?invitedFromId,
    copiedFromUserIdKey: ?copiedFromUserId,
    copiedFromRecipeIdKey: ?copiedFromRecipeId,
  };

  /// This origin without the person and the recipe of theirs.
  RecipeOrigin? get withoutPerson => _orNull(invitedFromId, null);

  /// What a draft [ownerId] is about to save as a new recipe keeps, when the
  /// draft was created by [draftCreator]. Someone else's draft may carry where
  /// *they* got it, which is not this user's to store.
  RecipeOrigin? forNewRecipe({
    required String ownerId,
    required String? draftCreator,
  }) {
    final foreign = !{null, '', ownerId}.contains(draftCreator);
    if (foreign) {
      return copiedFromUserId == draftCreator ? copyFrom(draftCreator) : null;
    }
    return copiedFromUserId == ownerId ? withoutPerson : this;
  }
}
