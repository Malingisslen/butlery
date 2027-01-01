import 'package:butlery/services/import/parsers/words_beside_amount.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/run_on_headings.dart';
import 'package:butlery/services/import/post_text/run_together_signs.dart';
import 'package:butlery/services/tagging/match_certainty.dart';

/// Words that may be a food nobody here knows, "zhoug". The word lists cannot
/// miss it, so a text with one is never said to be read whole (BUT-2746). A
/// word that is wrongly taken for one leaves the text as it was.
abstract final class UnknownWords {
  static bool areIn(String line) {
    final words = PostFoodWords.wordsOf(line.replaceAll(_heading, ' '));
    final foods = PostFoodWords.foodsAt(words);
    final ofFood = {
      for (final (:at, :food) in foods)
        for (var i = 0; i < food.split(' ').length; i++) at + i,
    };
    return words.indexed.any((w) => !ofFood.contains(w.$1) && !_isKnown(w.$2));
  }

  static bool _isKnown(String word) =>
      _plain.contains(word) ||
      RunTogetherSigns.unitWord.hasMatch(word) ||
      RunTogetherSigns.prepared.hasMatch(word) ||
      WordsBesideAmount.filler.contains(word) ||
      WordsBesideAmount.participle.hasMatch(word) ||
      WordsBesideAmount.describes(word) ||
      MatchCertainty.describes(word);

  static final _heading = RunTogetherSigns.signOf(
    '(?<!\\p{L})(?:${RunOnHeadings.listWord}|topping|deg|sås|såsen|fyllning|'
    r'garnering|servering|portioner|port|personer|pers|förpackning(?:ar)?)'
    r'(?!\p{L})',
  );

  static const _plain = {
    'och', 'eller', 'samt', 'med', 'till', 'för', 'i', 'på', 'efter', 'smak', //
    'ca', 'cirka', 'and', 'or', 'with', 'for', 'to', 'in', 'on',
  };
}
