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
  const RecipeOrigin._({this.invitedFromId, this.copiedFromUserId});

  static const String invitedFromIdKey = 'invitedFromId';
  static const String copiedFromUserIdKey = 'copiedFromUserId';

  /// The keys as they lie beside `core`.
  static const Set<String> keys = {invitedFromIdKey, copiedFromUserIdKey};

  /// The invited recipe this one was kept from when the invitation ended. The
  /// user's own weeks and cook history still name that id.
  final String? invitedFromId;

  /// Whose recipe this is a copy of. The uid and never the name: an erasure
  /// finds it by its value.
  final String? copiedFromUserId;

  static RecipeOrigin? _orNull(String? invitedFromId, String? userId) {
    final from = invitedFromId.orEmpty();
    final uid = userId.orEmpty();
    if (from.isEmpty && uid.isEmpty) return null;
    return RecipeOrigin._(
      invitedFromId: from.isEmpty ? null : from,
      copiedFromUserId: uid.isEmpty ? null : uid,
    );
  }

  /// The origin of a new copy of [userId]'s recipe. A starter recipe is
  /// nobody's.
  static RecipeOrigin? copyFrom(String? userId) =>
      userId == 'system' ? null : _orNull(null, userId);

  /// Reads a stored recipe. A flat map is a menu's dish or a bare core, which
  /// has no origin of its own.
  static RecipeOrigin? fromStored(Map<String, dynamic> stored) =>
      stored['core'] is! Map
      ? null
      : _orNull(
          SerializationUtils.safeNullableString(stored, invitedFromIdKey),
          SerializationUtils.safeNullableString(stored, copiedFromUserIdKey),
        );

  Map<String, dynamic> toMap() => {
    invitedFromIdKey: ?invitedFromId,
    copiedFromUserIdKey: ?copiedFromUserId,
  };

  /// This origin without the person.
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
