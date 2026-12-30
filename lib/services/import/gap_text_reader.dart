/// What an import left out of a recipe, and what a text the user adds for one
/// such gap gives. Deterministic and free: no AI call and nothing is sent.
library;

import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/models/recipe/recipe_line_limits.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/recipe_title_picker.dart';
import 'package:butlery/services/import/step_splitter.dart';
import 'package:butlery/services/parsing/yield_portions.dart';

/// The parts of a recipe the review marks when the import did not find them.
enum ImportGap { title, ingredients, steps, portions }

/// The most servings the form saves.
const int _maxPortions = 100;

/// A title a reader put in because it found none.
bool isPlaceholderTitle(String title) {
  final t = title.trim();
  return t.isEmpty ||
      t.toLowerCase() == 'imported recipe' ||
      t.toLowerCase() == 'importerat recept' ||
      t == AppLocale.current.llmUnknownRecipe;
}

Set<ImportGap> importGapsOf(Recipe recipe) => {
  if (isPlaceholderTitle(recipe.title)) ImportGap.title,
  if (recipe.ingredients.every((i) => i.trim().isEmpty)) ImportGap.ingredients,
  if (recipe.instructions.every((i) => i.trim().isEmpty)) ImportGap.steps,
  if ((recipe.portions ?? 0) <= 0 && recipe.core.yieldText == null)
    ImportGap.portions,
};

/// The user has said what the text is, so its lines are taken as they are.
class GapTextReader {
  const GapTextReader();

  String? title(String text) {
    final first = _lines(text).firstOrNull;
    if (first == null) return null;
    var title = RecipeTitlePicker.cleanedTitle(
      first.replaceFirst(
        RegExp(r'^(titel|rubrik)\s*:\s*', caseSensitive: false),
        '',
      ),
    );
    if (title.length > RecipeLineLimits.title) {
      title = title.substring(0, RecipeLineLimits.title).trim();
    }
    return title.length < RecipeLineLimits.titleMin ? null : title;
  }

  /// Null when the text states no servings; a number is never made up.
  int? portions(String text) {
    final trimmed = text.trim();
    final stated = RegExp(r'^\d{1,3}$').hasMatch(trimmed)
        ? int.tryParse(trimmed)
        : portionsInText(trimmed);
    return stated != null && stated >= 1 && stated <= _maxPortions
        ? stated
        : null;
  }

  /// What the text says the recipe makes ("20 bullar"), or null.
  String? makes(String text) {
    final trimmed = text.trim();
    return makesInText(trimmed) ??
        (trimmed.contains('\n') ? null : readYield(trimmed).makes);
  }

  /// The ingredient rows or the steps in [text]; empty when it holds none.
  ///
  /// A row left out here is never seen by the allergen check, so the text is
  /// cut only when it has a heading for both parts. Otherwise every row is
  /// kept and only the asked part's own heading is left out.
  List<String> lines(ImportGap gap, String text) {
    assert(gap == ImportGap.ingredients || gap == ImportGap.steps);
    final steps = gap == ImportGap.steps;
    final own = steps ? _stepHeadings : _ingredientHeadings;
    final other = steps ? _ingredientHeadings : _stepHeadings;
    final all = _lines(text);
    final cut =
        all.any((l) => own.contains(_bare(l))) &&
        all.any((l) => other.contains(_bare(l)));
    final kept = <String>[];
    var inOwnPart = !cut;
    for (final line in all) {
      final bare = _bare(line);
      if (own.contains(bare)) {
        inOwnPart = true;
      } else if (cut && other.contains(bare)) {
        inOwnPart = false;
      } else if (inOwnPart) {
        kept.add(line);
      }
    }
    return _clean(kept, steps: steps);
  }

  static List<String> _lines(String text) => [
    for (final line in text.split('\n'))
      if (line.trim().isNotEmpty) line.trim(),
  ];

  static List<String> _clean(Iterable<String> lines, {required bool steps}) {
    final cleaned = [
      for (final line in lines)
        line
            .replaceFirst(RegExp(r'^\s*[-•–*▪◦·]\s+'), '')
            .replaceFirst(
              steps
                  ? RegExp(
                      r'^(?:(?:steg|step)\s*\d{1,2}\s*[.):]?|\d{1,2}\s*[.)])\s+',
                      caseSensitive: false,
                    )
                  : RegExp(r'^(?!)'),
              '',
            )
            .trim(),
    ].where((l) => l.isNotEmpty).toList();
    return steps ? splitLongSteps(cleaned).steps : cleaned;
  }

  static String _bare(String line) =>
      line.toLowerCase().replaceFirst(RegExp(r'\s*:\s*$'), '').trim();

  // Whole lines only: "Ingredienser till såsen:" is a row of the list, not the
  // start of it.
  static const _ingredientHeadings = {
    'ingrediens',
    'ingredienser',
    'ingredienserna',
    'ingredients',
    'du behöver',
    'råvaror',
  };

  static const _stepHeadings = {
    'gör så här',
    'gör såhär',
    'så gör du',
    'tillagning',
    'instruktioner',
    'instruktion',
    'instructions',
    'method',
    'directions',
    'steg',
  };
}
