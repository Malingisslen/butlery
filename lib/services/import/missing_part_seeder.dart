import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/services/import/page_reference_classifier.dart';
import 'package:butlery/services/import/page_reference_cleaner.dart';

/// Puts a missing part on an imported recipe for each part it refers to
/// (BUT-2518/2519 del 5). Pure and deterministic.
///
/// The part goes on the recipe at import, not in the editor, so it holds on
/// every way a recipe is saved: several at once from the picker, a merged
/// photo, and the preview's allergen check, which reads it as
/// "ej kontrollerat" right away.
class MissingPartSeeder {
  const MissingPartSeeder._();

  /// The editor's heading cap (`IngredientSectionState.maxHeadings`).
  static const maxParts = 20;

  /// Takes the cookbook's page references out of an imported [recipe]
  /// ("se sidan 87" means nothing in the app), puts a missing part on it for
  /// each part they name, and adds the side dishes they name to [related].
  static Recipe fromImport(Recipe recipe, {List<String>? related}) {
    final cleaned = PageReferenceCleaner.clean(recipe);
    final found = PageReferenceClassifier.classify(recipe, cleaned);
    related?.addAll(found.related);
    if (found.bakeIn.isNotEmpty || found.related.isNotEmpty) {
      AppLogger.info(
        'Import references: ${found.bakeIn.length} missing parts, '
        '${found.related.length} related',
      );
    }
    return seed(cleaned.recipe, found.bakeIn);
  }

  /// Invariant: each name [PageReferenceClassifier.normalizeName] keeps names
  /// a part on the returned recipe (ready or missing, compared without case),
  /// or the cap was reached and the recipe has at least one missing part.
  ///
  /// A plain ingredient heading with the same name does not count: its rows
  /// may be something else under the same word.
  static Recipe seed(Recipe recipe, List<String> names) {
    if (names.isEmpty) return recipe;
    final core = recipe.core;
    final existing = core.embeddedParts ?? const <EmbeddedPart>[];
    final taken = <String>{
      for (final p in existing) p.heading.trim().toLowerCase(),
    };
    final added = <EmbeddedPart>[];
    var capped = false;
    for (final raw in names) {
      final name = PageReferenceClassifier.normalizeName(raw);
      if (name.isEmpty || !taken.add(name.toLowerCase())) continue;
      if (existing.length + added.length >= maxParts) {
        capped = true;
        // Past the cap one part still goes on, or a dish whose parts are all
        // ready could read "fri från" while it needs this one.
        if (added.isEmpty && !recipe.hasMissingParts) added.add(_missing(name));
        break;
      }
      added.add(_missing(name));
    }
    assert(!capped || added.isNotEmpty || recipe.hasMissingParts);
    if (added.isEmpty) return recipe;
    return Recipe(
      core: core.copyWith(embeddedParts: [...existing, ...added]),
      type: recipe.type,
      socialData: recipe.socialData,
      realtimeData: recipe.realtimeData,
      offlineData: recipe.offlineData,
      rev: recipe.rev,
    );
  }

  static EmbeddedPart _missing(String name) => EmbeddedPart(
    heading: name,
    sourceTitle: name,
    status: EmbeddedPartStatus.missing,
  );
}
