import 'package:butlery/services/import/parsers/bare_food_row.dart';
import 'package:butlery/services/import/parsers/ingredient_row_judge.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/run_together_signs.dart';

/// "Tips: servera med bröd" after a list. It names food the recipe does not
/// use, so it is no ingredient (BUT-2746).
///
/// A row taken for a tip is never read for allergens, and the list can go on
/// after the tip on the same line. So a tip is only what reads as plain
/// sentences to its end, and everything else is left as it was written.
abstract final class ListTip {
  static const _label =
      r'tips?(?:\s(?:för|for|till)\s[^:.,;]{1,30})?\s*:\s*(?=\S)';
  static final _tip = _re('(?<![^\\s.,;!?])$_label');

  static RegExp _re(String s) => RunTogetherSigns.signOf(s);

  static final _sentenceEnd = RegExp(r'[.,;!?](?:\s|$)');

  /// "håller 3 dagar", "i 10 minuter".
  static final _time = _re(
    r'\d+(?:\s?[-–]\s?\d+)?\s?(?:min(?:uter|utes?)?|tim(?:me|mar)?|hours?|'
    r'dag(?:ar)?|dygn|days?|veck(?:a|or)|weeks?|månad(?:er)?|months?|'
    r'grader|degrees)(?!\p{L})',
  );

  /// Words with one space between them, and a capital on the first alone.
  static final _plainWords = RegExp(
    r"^\p{L}[\p{Ll}'’-]*(?: [\p{Ll}'’-]+)+$",
    unicode: true,
  );

  /// How much there is of a food, or the part of the dish it is for.
  static final _ofRow = _re(
    r'(?<!\p{L})(?:två|tre|fyra|fem|sex|two|three|four|five|six|'
    r'lite|litet|några|nypa|nypor|näve|nävar|skvätt|klick|kläm|'
    r'stänk|matsked|tesked|smak|some|little|few|pinch|handful|dash|taste|'
    r'tablespoons?|teaspoons?|cups?|splash|dollop|'
    r'topping(?:en)?|\p{L}*fyllning(?:en)?|garnering(?:en)?|garnish|dekoration|'
    r'\p{L}*deg(?:en)?|\p{L}*såsen|glasyr(?:en)?|frosting(?:en)?|filling|'
    r'marinad(?:en)?|övrigt|ingredienser(?:na)?|ingredients)(?!\p{L})',
  );
  static final _opensPart = _re(r'^(?:till|för|for|to)\s');

  static const _joins = {'och', 'eller', 'samt', 'and', 'or'};
  static const _beside = {
    'med', 'mot', 'på', 'i', 'över', 'utan', 'with', 'on', 'in', 'over', //
    'without',
  };
  static const _before = {..._beside, 'till', 'to'};
  static const _goesOn = {
    ..._joins, 'på', 'i', 'vid', 'som', 'innan', 'om', 'så', 'on', 'in', //
    'if', 'before', 'when',
  };

  /// Where the tip [text] ends on starts, or null.
  static int? startIn(String text) {
    final tip = _tip.firstMatch(text);
    if (tip == null) return null;
    final sentences = text
        .substring(tip.end)
        .replaceAll(_time, 'en stund')
        .trim()
        .split(_sentenceEnd)
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty);
    return sentences.isNotEmpty && sentences.every(_isPlain) ? tip.start : null;
  }

  static bool _isPlain(String sentence) =>
      _plainWords.hasMatch(sentence) &&
      !_ofRow.hasMatch(sentence) &&
      !_opensPart.hasMatch(sentence) &&
      !BareFoodRow.matches(sentence) &&
      _tellsOfFoods(sentence);

  /// Whether each food in [sentence] follows a word that puts it in the
  /// sentence, "med bröd", "med rostat bröd och ost", and none just stands
  /// after another.
  static bool _tellsOfFoods(String sentence) {
    final words = PostFoodWords.wordsOf(sentence);
    final foods = PostFoodWords.foodsAt(words);
    var end = 0;
    for (final (at: at, food: food) in foods) {
      final before = words.sublist(end, at);
      final isTold = end > 0 && before.length > 2
          ? false
          : before.isNotEmpty &&
                (_before.contains(before.last) ||
                    end > 0 && _joins.contains(before.last) ||
                    _isDescribed(before, isFirst: end == 0) ||
                    end == 0 &&
                        before.length == 1 &&
                        IngredientRowJudge.opensOnVerb(sentence));
      if (!isTold) return false;
      end = at + food.split(' ').length;
    }
    return foods.isEmpty || end == words.length || _goesOn.contains(words[end]);
  }

  /// "med rostat (bröd)", not "till såsen (sojasås)".
  static bool _isDescribed(List<String> before, {required bool isFirst}) =>
      before.length > 1 &&
      !(before.last.length > 2 && before.last.endsWith('en')) &&
      (_beside.contains(before[before.length - 2]) ||
          !isFirst && _joins.contains(before[before.length - 2]));

  /// What [line] says from a tip that may go on as a list, or null.
  static String? goingOn(String line) {
    final tip = startIn(line) == null ? _tip.firstMatch(line) : null;
    return tip == null ? null : line.substring(tip.start);
  }

  /// [text] without the tips that stand in one of the [rows] read from it, and
  /// those tips. A tip that was read as talk is left where it stands.
  static ({String text, List<String> tips}) outOf(
    String text,
    Iterable<String> rows,
  ) {
    final read = rows.map(_lettersOf).toList();
    final tips = <String>[];
    final lines = text.split('\n');
    for (var i = 0; i < lines.length; i++) {
      final start = startIn(lines[i]);
      if (start == null) continue;
      final tip = lines[i].substring(start).trim();
      if (!read.any((r) => r.contains(_lettersOf(tip)))) continue;
      tips.add(tip);
      lines[i] = lines[i].substring(0, start).replaceFirst(_sign, '');
    }
    return (text: lines.join('\n'), tips: tips);
  }

  static String _lettersOf(String s) =>
      s.toLowerCase().replaceAll(_noLetter, '');
  static final _noLetter = _re(r'[^\p{L}]');
  static final _sign = RegExp(r'[\s,;|/+·•–-]+$');
}
