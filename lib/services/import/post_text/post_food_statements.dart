import 'package:butlery/services/import/post_text/post_food_contains.dart';
import 'package:butlery/services/import/post_text/post_food_sentence.dart';
import 'package:butlery/services/import/post_text/post_food_warnings.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';

/// Reads what a post says is in the food: "Innehåller jordnötter", "Contains
/// no milk, but may contain traces of nuts", "Inte för nötallergiker".
///
/// Every food in such a sentence is stated, unless [PostFoodSentence] can explain
/// the words around it as a denial. A row too many can be deleted, a warning
/// lost is seen by nobody.
abstract final class PostFoodStatements {
  /// The foods stated in [text], in order.
  static List<StatedFood> foodsIn(String text) {
    final found = <String, StatedFood>{};
    void read(String sentence) {
      for (final stated in PostFoodSentence(sentence).foods()) {
        found.putIfAbsent(stated.food, () => stated);
      }
    }

    // "Allergener:" over a list of foods, one per line.
    String? label;
    var isLabelUsed = false;
    var isAfterGap = false;
    // What the next sentence or line goes on from: "Innehåller mjölk," and
    // "Glutenfri?".
    String? unfinished;
    // Whether [unfinished] is a question, and whether something was said
    // since, so that only a plain reply is still the answer.
    var wasAsked = false;
    var isLate = false;
    // Whether the sentence before this one stated something.
    var follows = false;

    for (final line in text.split(_lineBreak)) {
      if (line.trim().isEmpty) {
        isAfterGap = isLabelUsed;
        follows = false;
        continue;
      }
      var isListed = false;
      if (label != null && !_says.hasMatch(line)) {
        final words = PostFoodWords.wordsOf(line).length;
        isListed = PostFoodWords.namesFood(line) && !(isAfterGap && words > 5);
        if (isListed) {
          isLabelUsed = true;
        } else if (isAfterGap ||
            line.trimRight().endsWith(':') &&
                !PostFoodSentence(line).isWaiting) {
          label = null;
        }
      }
      final parts = isListed
          ? [line.replaceFirst(_bullet, '')]
          : _allergenLabel.hasMatch(line)
          ? [line]
          : line.trimRight().split(_sentenceEnd);
      for (final (at, part) in parts.indexed) {
        if (isLate && !PostFoodSentence(part).isReply) unfinished = null;
        final sentence = unfinished == null ? part : '$unfinished $part';
        unfinished = null;
        final reading = PostFoodSentence(sentence);
        // The answer may be the next sentence or line, or come after "haha".
        final isAsked =
            reading.isWaiting ||
            !wasAsked && reading.isUnanswered && at < parts.length - 1;
        isLate =
            isAsked && reading.hasAside && (wasAsked || at == parts.length - 1);
        // An alert or a label after a question stands on its own.
        final own = wasAsked ? part : sentence;
        // "Glutenfri" with "nej" on the next line.
        wasAsked = isAsked || reading.isBareClaim;
        if (wasAsked) unfinished = isAsked ? sentence : '$sentence -';
        if (isListed) {
          read('$label $part');
          if (own != sentence) read('$label $sentence');
          continue;
        }

        final says = _says.hasMatch(sentence);
        final triggers = says || reading.triggers;
        follows = triggers || follows && _goesOn(own, isSameLine: at > 0);
        if (follows) read(sentence);
        // Joined to a question, "inte nötfri" no longer opens its line.
        final last = PostFoodSentence(own);
        if (own != sentence && last.triggers) read(own);

        final namesNone =
            PostFoodWords.foodsIn(own).every(PostFoodWarnings.isCondition) &&
            last.foods().isEmpty;
        if (triggers && (says ? _openEnd : _openTrigger).hasMatch(own)) {
          if (namesNone) {
            label = own;
            isLabelUsed = isAfterGap = false;
          } else {
            unfinished = isAsked ? sentence : own;
            isLate = false;
          }
        } else if (triggers &&
            namesNone &&
            !last.hasNegation &&
            _fewWords.hasMatch(own)) {
          // "OBS!" and "Innehåller, oj!".
          unfinished = isAsked ? sentence : own;
          isLate = false;
        }
      }
    }
    return found.values.toList();
  }

  /// Every food [label] names, but not those it says are not there.
  static List<StatedFood> namedIn(String label) =>
      PostFoodSentence(label).foods();

  static final _lineBreak = RegExp(r'\r\n?|\n');

  /// Not a cross, which says no to what it stands before.
  static final _bullet = RegExp(r'^[^\p{L}❌✗✘🚫⛔✖✕❎👎🙅]+', unicode: true);

  /// "Contains... peanuts" and "innehåller mjölk! ägg!" go on after the sign,
  /// and so does "t.ex. Jordnötter". A question goes on into its answer.
  static final _sentenceEnd = RegExp(
    r'(?<=(?<![.…])[.!])'
    r'(?<!(?<!\p{L})(?:t\.\s?ex|e\.\s?g|i\.\s?e|bl\.\s?a|ev|ca|inkl|incl|etc)\.)'
    r'\s+(?!\P{L}*\p{Ll})',
    unicode: true,
  );

  static const _contains = PostFoodContains.contains;
  static const _trace = PostFoodContains.trace;
  static const _label =
      r'allergen\p{L}*|allergi(?:varning|info)\p{L}*|'
      r'allerg[iy]\p{L}*\s+(?:warning|alert|advice|info\p{L}*|varning)|'
      r'(?:allerg[iy]\p{L}*|varning|warning)(?=\s*:)';

  static final _says = _word('$_contains|$_trace|ingår|includes|$_label');
  static final _allergenLabel = _word('(?:$_label)[^.!?:]*(?=:)');

  static RegExp _word(String pattern) => RegExp(
    '(?<!\\p{L})(?:$pattern)(?!\\p{L})',
    unicode: true,
    caseSensitive: false,
  );

  /// The line ends before its food, or in the middle of its foods.
  static final _openEnd = RegExp(
    '(?:[:,&+/]|(?<!\\p{L})(?:$_contains|$_trace|allergen\\p{L}*|och|and|'
    r'samt|eller|or|av|of|med|with))[^\p{L}\p{N}.!?]*$',
    unicode: true,
    caseSensitive: false,
  );

  /// "Not for you who are allergic to:" and "Det finns:" over the foods.
  static final _openTrigger = RegExp(
    r'(?:(?:(?:allerg|intoleran|känslig|sensitiv)\p{L}*|finns|are|is|obs|'
    r'viktigt|notera|note|important)\s*:|[,&+/]|(?<!\p{L})(?:mot|to|för|for|'
    r'och|and|eller|or|av|of|med|with)\s*:?)\s*$',
    unicode: true,
    caseSensitive: false,
  );

  static final _fewWords = RegExp(r'^\s*(?:\S+\s+){0,3}\S*\s*$');

  static const _more = {
    'och', 'samt', 'men', 'även', 'också', 'dessutom', 'plus', 'bara', //
    'endast', 'dock', 'förutom', 'utom', 'and', 'but', 'also', 'only', 'just',
    'except',
  };

  /// "Innehåller mjölk. Dock ej nötter. Ägg? Ja!" A short sentence on the
  /// same line is still about what is in the food. On a line of its own it
  /// may be an ingredient row or a step, so there it needs more to go on.
  static bool _goesOn(String sentence, {required bool isSameLine}) {
    final words = PostFoodWords.wordsOf(sentence);
    if (words.isEmpty) return false;
    return isSameLine && words.length <= 8 ||
        _more.contains(words.first) ||
        RegExp(r'^\s*[(&+]').hasMatch(sentence) ||
        words.every((w) => _more.contains(w) || PostFoodWords.isFood(w));
  }
}
