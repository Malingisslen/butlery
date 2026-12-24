import 'package:butlery/services/import/parsers/ingredient_row_judge.dart';
import 'package:butlery/services/import/parsers/recipe_section_detector.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';

/// Whether a post holds anything that could be a step.
///
/// A post often lists the ingredients and shows the steps in the film. Such a
/// list is a whole answer and needs no AI, but only when it is certain that
/// the rules did not miss the steps. So any doubt here is a yes.
abstract final class StepTraces {
  /// The lines of the list in [cleaned]: from its heading or its first row to
  /// the first step.
  static List<String> listIn(String cleaned) {
    final lines = [
      for (final line in cleaned.split('\n'))
        if (line.trim().isNotEmpty) line.trim(),
    ];
    final start = lines.indexWhere(
      (l) =>
          _opensOnAmount.hasMatch(l) ||
          _amountLast.hasMatch(l) ||
          l.length < _headingLength &&
              RecipeSectionDetector.isIngredientHeader(l.toLowerCase()),
    );
    if (start < 0) return const [];
    return lines
        .skip(start)
        .takeWhile(
          (l) =>
              !_stepNumber.hasMatch(l) &&
              !RecipeSectionDetector.isInstructionHeader(l.toLowerCase()) &&
              !IngredientRowJudge.opensOnVerb(l) &&
              RecipeSectionDetector.instructionScore(l) < 2,
        )
        .toList();
  }

  /// [cleaned] is the text as the cleaner leaves it.
  static bool mayBeIn(String cleaned) {
    final lines = [
      for (final line in cleaned.split('\n'))
        if (line.trim().isNotEmpty) line.trim(),
    ];
    final list = lines.indexWhere(
      (l) => _opensOnAmount.hasMatch(l) || _amountLast.hasMatch(l),
    );
    if (list < 0) return true;
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (_stepNumber.hasMatch(line) ||
          // "hur du gör, steg för steg" in the talk over the list.
          (i > list || line.length < _headingLength) &&
              RecipeSectionDetector.isInstructionHeader(line.toLowerCase()) ||
          IngredientRowJudge.opensOnVerb(line) ||
          // "9 lasagneplattor (koktid 20 minuter)" is still a row.
          RecipeSectionDetector.instructionScore(
                _opensOnAmount.hasMatch(line)
                    ? line.replaceAll(_inParentheses, ' ')
                    : line,
              ) >=
              2) {
        return true;
      }
      if (i > list && _isTalk(line)) return true;
    }
    return false;
  }

  /// Below the first row, anything longer than a row or a greeting.
  static bool _isTalk(String line) {
    final outside = _opensOnAmount.hasMatch(line)
        ? line.replaceAll(_inParentheses, ' ')
        : line;
    if (_timeOrHeat.hasMatch(outside) || _then.hasMatch(outside)) return true;
    if (_opensOnAmount.hasMatch(line) || _amountLast.hasMatch(line)) {
      return false;
    }
    final own = line
        .replaceAll(_inParentheses, ' ')
        .replaceFirst(_toTaste, '')
        .trim();
    if (own.endsWith(':')) return false;
    return PostFoodWords.wordsOf(own).length > _wordsInARow;
  }

  static const _wordsInARow = 4;
  static const _headingLength = 45;

  static final _stepNumber = RegExp(r'^\d{1,2}[.)]\s+\D');
  static final _opensOnAmount = RegExp(
    r'^[^\p{L}\p{N}]*(?:ca\.?\s*|cirka\s+)?\p{N}(?!\d*[.)]\s)',
    caseSensitive: false,
    unicode: true,
  );
  static final _amountLast = RegExp(
    r',\s*(?:ca\s*)?\p{N}[^,.!?]*$',
    unicode: true,
  );
  static final _timeOrHeat = RegExp(
    r'\d\s*(?:min|tim|sek|grad|°|h(?![a-zåäö]))',
    caseSensitive: false,
  );
  static final _then = RegExp(
    r'(?<![a-zåäö])(?:sedan|sen|därefter|tills|medan|ihop|until|then|while|'
    r'together)(?![a-zåäö])',
    caseSensitive: false,
  );
  static final _inParentheses = RegExp(r'\([^)]*\)');
  static final _toTaste = RegExp(
    r'\s+(?:efter\s+(?:smak|behag|behov)|to\s+taste)\W*$',
    caseSensitive: false,
  );
}
