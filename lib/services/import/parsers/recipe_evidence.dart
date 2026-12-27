import 'package:butlery/services/import/parsers/heading_word_lists.dart';
import 'package:butlery/services/import/parsers/page_text_rows.dart';
import 'package:butlery/services/import/parsers/recipe_section_detector.dart';
import 'package:butlery/services/import/post_text/run_on_sentence.dart';

/// Whether a web page read as plain text holds a recipe at all (BUT-2629).
/// The text readers find a row or a step in almost any prose: "Gör en
/// budget" opens like a step and "21 december 2026" like a row.
abstract final class RecipeEvidence {
  /// True when the page states amounts of food, puts food under an
  /// ingredient header beside a method, or puts cooking steps under a method
  /// header.
  static bool holds({
    required String pageText,
    required List<String> ingredients,
    required List<String> steps,
  }) {
    var measured = 0;
    for (final row in ingredients) {
      // A sentence that lists several amounts is one row where it could not be
      // cut.
      final listed = RunOnSentence.opensOnLead(row)
          ? RunOnSentence.amountsOfFoodIn(row)
          : 0;
      if (listed > 1) {
        measured += listed;
      } else if (PageTextRows.isMeasuredRow(row)) {
        measured++;
      }
    }
    if (measured >= 2) return true;
    if (steps.isEmpty) return false;

    final lines = [
      for (final line in pageText.split('\n'))
        if (line.trim().isNotEmpty) line.trim(),
    ];
    if (ingredients.where(PageTextRows.namesFood).length >= 3 &&
        _followed(
          lines,
          (line) =>
              RecipeSectionDetector.isIngredientHeader(line) ||
              HeadingWordLists.ingredientBlockMarkers.contains(_label(line)),
          PageTextRows.namesFood,
          // A portion stepper ("Minska", "4", "port", "Öka") can come first.
          within: 10,
        )) {
      return true;
    }
    return _followed(
      lines,
      (line) => HeadingWordLists.instructionBlockMarkers.contains(_label(line)),
      (line) =>
          RecipeSectionDetector.instructionScore(line) >= 2 &&
          PageTextRows.namesFood(line),
      // "Steg 1", "Sätt ugnen på 200 grader", "Steg 2" can come first.
      within: 6,
    );
  }

  static String _label(String line) =>
      line.toLowerCase().replaceFirst(RegExp(r'\s*:$'), '');

  /// Whether a line that is a [header] has one that [fits] [within] the
  /// lines under it.
  static bool _followed(
    List<String> lines,
    bool Function(String) header,
    bool Function(String) fits, {
    required int within,
  }) {
    for (var i = 0; i < lines.length; i++) {
      if (header(lines[i]) && lines.skip(i + 1).take(within).any(fits)) {
        return true;
      }
    }
    return false;
  }
}
