import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe_unified.dart';

/// Which of the user's own recipes could be a missing part (BUT-2518/2519
/// del 5). Pure; the view never matches on its own.
class MissingPartMatcher {
  const MissingPartMatcher._();

  static const _letters = 'A-Za-zåäöÅÄÖéÉüÜ';

  /// A recipe whose title equals the part's name, ignoring case and spacing,
  /// wins alone. Otherwise every title that holds the name as a whole word
  /// ("Vaniljkräm" in "Mormors vaniljkräm"). [dishId] is never offered.
  static List<Recipe> candidates(
    EmbeddedPart part,
    List<Recipe> recipes, {
    String? dishId,
  }) {
    final name = _normalize(part.heading);
    if (name.isEmpty) return const [];
    final own = [
      for (final r in recipes)
        if (r.id.isEmpty || r.id != dishId) r,
    ];
    final exact = [
      for (final r in own)
        if (_normalize(r.title) == name) r,
    ];
    if (exact.isNotEmpty) return exact;
    final word = RegExp(
      '(?<![$_letters])${RegExp.escape(name)}(?![$_letters])',
      caseSensitive: false,
    );
    return [
      for (final r in own)
        if (word.hasMatch(_normalize(r.title))) r,
    ];
  }

  static String _normalize(String text) =>
      text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
}
