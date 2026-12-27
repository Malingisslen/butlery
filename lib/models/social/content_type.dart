/// Reportable content types in the moderation system.
///
/// `wireName` is the persisted Firestore string (must stay stable —
/// `reports/*` documents in production carry these values). `fromWire`
/// returns null for unknown strings so legacy reports with retired
/// contentTypes (`'rating'`, `'shopping_list'`) don't crash the
/// moderator dashboard — they just get filtered out.
library;

enum ContentType {
  recipe('recipe'),
  comment('comment'),
  message('message'),
  profile('profile'),
  cookSnap('cook_snap'),
  group('group'),

  // Filed only by the server's automatic image check; the image is removed
  // there, so nothing on the client takes it down.
  image('image'),

  // contentId is the shared_content id and dishId names the dish;
  // contentOwnerId is the sharer, never the named creator.
  menuDish('menu_dish'),

  // contentId is the recipe_suggestions id; contentOwnerId is who suggested
  // the change, not the recipe's owner.
  recipeSuggestion('recipe_suggestion'),

  // An open recipe link a moderator closed; only the server files one, and
  // contentId is the recipe id.
  recipeLink('recipe_link');

  const ContentType(this.wireName);

  final String wireName;

  /// Parse a Firestore-persisted contentType string. Returns null for
  /// unknown / legacy / retired values so callers can skip rather than
  /// throw.
  static ContentType? fromWire(String? wire) {
    if (wire == null) return null;
    for (final type in ContentType.values) {
      if (type.wireName == wire) return type;
    }
    return null;
  }
}
