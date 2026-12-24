import 'package:butlery/services/import/parsers/ingredient_row_judge.dart';
import 'package:butlery/services/import/parsers/recipe_section_detector.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';

/// The list of ingredients in a post: a paragraph where at least three rows
/// open or end with an amount, with or without a heading over it.
///
/// The rows without an amount in such a paragraph ("Bladspenat, färsk eller
/// fryst", "Kryddor (jag hade paprikapulver, lökpulver)") are ingredients
/// too. Read one by one they look like prose or like nothing at all, and an
/// allergen in them was lost without anyone seeing it.
abstract final class PostIngredientBlock {
  static const _minAmountRows = 3;

  /// The indexes in [lines] of the rows of every such paragraph.
  /// [startsBlock] says which lines follow a blank one.
  static Set<int> rowsOf(List<String> lines, List<bool> startsBlock) {
    final rows = <int>{};
    var start = 0;
    while (start < lines.length) {
      var end = start + 1;
      while (end < lines.length && !startsBlock[end] && !_ends(lines[end])) {
        end++;
      }
      rows.addAll(_rowsIn(lines, start, end));
      start = end;
    }
    return rows;
  }

  static Iterable<int> _rowsIn(List<String> lines, int start, int end) {
    final amounts = [
      for (var i = start; i < end; i++)
        if (_statesAmount(lines[i]) && !_isSentence(lines[i])) i,
    ];
    if (amounts.length < _minAmountRows) return const [];
    return [
      for (var i = amounts.first; i < end; i++)
        if (!_isNoRow(lines[i]) &&
            !RecipeSectionDetector.isGarbage(lines[i]) &&
            IngredientRowJudge.judge(lines[i]) != RowVerdict.noise)
          i,
    ];
  }

  /// "2 dl mjölk", or the amount last: "Mjölk, 2 dl (gärna mer)".
  static bool _statesAmount(String line) =>
      _opensOnAmount.hasMatch(line) ||
      _amountLast.hasMatch(line.replaceAll(_inParentheses, ''));

  /// A step ends the list, since a writer who starts on the method does not
  /// go back to the list in the same paragraph.
  static bool _ends(String line) =>
      _stepNumber.hasMatch(line) ||
      RecipeSectionDetector.isInstructionHeader(line.toLowerCase()) ||
      _isSentence(line);

  static bool _isSentence(String line) {
    final words = line.trim().split(_whitespace).length;
    if (IngredientRowJudge.opensOnVerb(line)) return words >= 2;
    return words >= 4 && _sentenceEnd.hasMatch(line);
  }

  static bool _isNoRow(String line) {
    final text = line.trim();
    return text.endsWith(':') ||
        RecipeSectionDetector.isIngredientHeader(text) ||
        RecipeSectionDetector.isSectionHeader(text) ||
        _fact.hasMatch(text) ||
        _isTalk(text);
  }

  /// "Sedan in i ugnen": several words, no amount and nothing to eat.
  static bool _isTalk(String text) =>
      !_digitOrFraction.hasMatch(text) &&
      text.split(_whitespace).length >= 3 &&
      !PostFoodWords.namesFood(text);

  static final _inParentheses = RegExp(r'\s*\([^)]*\)');
  static final _amountLast = RegExp(
    r',\s*(?:ca\.?\s*)?\p{N}[\p{N}.,/–-]*\s*\p{L}{0,8}\s*$',
    unicode: true,
  );
  static final _digitOrFraction = RegExp(r'\p{N}', unicode: true);

  // "Tid: 30 min", "Ugn 200 grader", "450 kcal", "Portioner: 4".
  static final _fact = RegExp(
    r'^\W*(?:tid|portioner)(?![a-zåäö])|\d\s*(?:min|tim|grad|kcal|kj|°)',
    caseSensitive: false,
  );

  static final _whitespace = RegExp(r'\s+');
  static final _sentenceEnd = RegExp(r'[.!?]\s*$');
  static final _stepNumber = RegExp(r'^\s*\d{1,2}[.)](?:\s|$)');
  static final _opensOnAmount = RegExp(
    r'^[\s•·*–-]*(?:ca\.?\s*|cirka\s+)?(?:\d|[½¼¾⅓⅔⅛])(?!\d*[.)](?:\s|$))',
    caseSensitive: false,
  );
}
