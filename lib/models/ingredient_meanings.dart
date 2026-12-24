/// `households/{hid}.ingredientMeanings` (BUT-2483): what the household says
/// an ingredient the app does not know is, as line key
/// (`HouseholdMeaningKey.of`) to an id in the `ingredients` registry.
/// `firestore.rules` holds the same shapes and bound.
abstract final class IngredientMeanings {
  static const int maxEntries = 300;

  static final RegExp keyShape = RegExp(r'^[a-zåäö0-9_]{1,60}$');

  static final RegExp idShape = RegExp(r'^[^/]{1,128}$');

  /// An entry the rules would not have accepted is dropped rather than failing
  /// the whole household read.
  static Map<String, String> read(Object? raw) {
    if (raw is! Map) return const {};
    return {
      for (final e in raw.entries)
        if ((e.key, e.value) case (
          final String key,
          final String id,
        ) when keyShape.hasMatch(key) && idShape.hasMatch(id))
          key: id,
    };
  }
}
