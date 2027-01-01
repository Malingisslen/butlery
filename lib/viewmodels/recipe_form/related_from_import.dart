import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/recipe_form/missing_part_matcher.dart';

/// Sides and variants an import named ("Pressgurka"), offered in the editor
/// as links to the user's own recipes (BUT-2518/2519 del 5c). A name with no
/// matching own recipe gives no band, and a link is written only after the
/// dish is saved, both ways, through [link].
class RelatedFromImport {
  RelatedFromImport(Iterable<String> names)
    : names = List.unmodifiable({
        for (final n in names)
          if (n.trim().isNotEmpty) n.trim(),
      });

  final List<String> names;
  final Set<String> _chosen = {};

  /// One entry per name that has exactly one own recipe it could mean, the
  /// recipe left out when it is the dish itself or already linked.
  List<({String name, Recipe recipe})> offers(
    List<Recipe> own, {
    String? dishId,
    Iterable<String> alreadyLinked = const [],
  }) {
    final taken = alreadyLinked.toSet();
    final result = <({String name, Recipe recipe})>[];
    for (final name in names) {
      final hits = [
        for (final r in MissingPartMatcher.candidates(
          EmbeddedPart(
            heading: name,
            sourceTitle: name,
            status: EmbeddedPartStatus.missing,
          ),
          own,
          dishId: dishId,
        ))
          if (!taken.contains(r.id)) r,
      ];
      if (hits.length == 1) result.add((name: name, recipe: hits.single));
    }
    return result;
  }

  bool get hasChosen => _chosen.isNotEmpty;

  bool isChosen(String recipeId) => _chosen.contains(recipeId);

  void toggle(String recipeId) {
    if (!_chosen.remove(recipeId)) _chosen.add(recipeId);
  }

  /// Writes the links for the chosen recipes to [dishId]. A refused link is
  /// logged and never stops the save the user already saw succeed.
  Future<void> link(
    String dishId,
    Future<bool> Function(String a, String b) linkRecipes,
  ) async {
    final ids = _chosen.toList();
    _chosen.clear();
    for (final id in ids) {
      try {
        if (!await linkRecipes(dishId, id)) {
          AppLogger.warning('Related recipe link from import was refused');
        }
      } catch (e) {
        AppLogger.warning('Related recipe link from import failed: $e');
      }
    }
  }
}
