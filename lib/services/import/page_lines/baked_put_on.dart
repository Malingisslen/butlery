import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/reading_cover.dart';
import 'package:butlery/services/import/post_text/run_together_signs.dart';

/// "Toppa med krossade digestivekex", "lägg i strutar": baked food that is no
/// dish to `ServedDishes`, put on the dish or around it. No row says what is in
/// it, so milk and egg stay open also where the rows have gluten.
abstract final class BakedPutOn {
  static String? missingIn(Iterable<String> texts, List<String> rows) {
    final listed = [for (final row in rows) ...PostFoodWords.wordsOf(row)];
    for (final text in texts) {
      for (final m in _puts.allMatches(text)) {
        final word = (m.namedGroup('baked') ?? m.namedGroup('bare'))!;
        if (!listed.any((row) => ReadingCover.isSameWord(row, word))) {
          return word;
        }
      }
    }
    return null;
  }

  static const _baked =
      r'\p{L}*kex(?:smulor)?|\p{L}*skorpor|flarn|rån|strutar|glasstrutar|'
      r'\p{L}*biskvier|maräng\p{L}*|cantuccini|biscotti|wafers?|crackers?|'
      r'cones?|croutons?|rusks|meringues?|ladyfingers|pretzels';

  static final _puts = RunTogetherSigns.signOf(
    r'(?<!\p{L})(?:topp|garner|dekorer|smul|strö|varv|rör|vänd|bland|bred|'
    r'klick|lägg|fördel|häll|servera|top|garnish|sprinkl|crumbl|scatter|stir|'
    r'fold|layer|spread|serve)\p{L}*(?:\s+\p{L}+){0,4}?\s+'
    r'(?:med|över|på|i|ner|with|over|on|in)\s+(?:\p{L}+\s+){0,2}?'
    '(?<baked>$_baked)(?!\\p{L})|'
    r'(?<!\p{L})(?:smula|strö|scatter|sprinkle|crumble)\s+(?:\p{L}+\s+){0,2}?'
    '(?<bare>$_baked)(?!\\p{L})',
  );
}
