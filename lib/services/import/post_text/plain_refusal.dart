import 'package:butlery/services/import/post_text/dish_name_allergens.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/run_on_listed_rows.dart';
import 'package:butlery/services/import/post_text/run_together_signs.dart';

/// Whether a sentence says that the dish is without a food, and nothing else:
/// "Den här kakan är utan jordnötter." (BUT-2742).
///
/// Only whole sentences in fixed forms count. "Går inte att göra utan
/// jordnötter", a question and every form not listed here are no refusal, so
/// the food is kept.
abstract final class PlainRefusal {
  static bool matches(String sentence) {
    if (sentence.contains('?')) return false;
    final text = sentence
        .toLowerCase()
        .replaceAll(_spaces, ' ')
        .replaceAll(_ends, '');
    return _claims.any((claim) {
          final m = claim.firstMatch(text);
          return m != null && _areFoods(m.namedGroup('foods')!, _andOr);
        }) ||
        switch (_dishWithout.firstMatch(text)) {
          final m? => _areFoods(m.namedGroup('foods')!, _or),
          null => false,
        };
  }

  /// [text] without its refusing sentences, and those sentences. None when the
  /// rest, or what stands [beside] it, names the food too: "Den är utan senap.
  /// Toppa med senap!"
  static ({String rest, List<String> refused}) outOf(
    String text, {
    String beside = '',
  }) {
    final sentences = text.split(RunOnListedRows.sentenceEnd);
    final refused = sentences.where(matches).toList();
    final rest = sentences.where((s) => !refused.contains(s)).join(' ');
    return refused.isEmpty ||
            _stemsIn(refused.join(' ')).any(
              _stemsIn('$rest $beside').contains,
            )
        ? (rest: text, refused: const [])
        : (rest: rest, refused: refused);
  }

  static Set<String> _stemsIn(String text) => {
    for (final food in PostFoodWords.foodsIn(text))
      DishNameAllergens.stemOf(food),
  };

  /// "Mandel, jordnötter eller ägg". A comma with no "eller" after it may go on
  /// as the list itself: "utan mandel, jordnötter".
  static bool _areFoods(String list, RegExp last) {
    final ends = list.split(last);
    if (ends.length > 2 || ends.length == 1 && list.contains(',')) return false;
    return [...ends.first.split(','), ...ends.skip(1)].every((item) {
      final words = item.trim().split(' ');
      return words.length <= 3 &&
          PostFoodWords.isFood(words.last) &&
          words.every(
            (w) =>
                PostFoodWords.isFood(w) ||
                _ofFood.contains(w) ||
                RunTogetherSigns.prepared.hasMatch(w),
          );
    });
  }

  static RegExp _re(String s) => RunTogetherSigns.signOf(s);

  /// Never a word that joins: "utan mandel med jordnötter" has peanuts.
  static const _ofFood = {
    'några', 'någon', 'något', 'any', 'rostade', 'malda', 'malen', 'salta', //
    'saltade', 'färska', 'färsk', 'vanlig', 'vanligt', 'tillsatt',
  };
  static const _foods = r'(?<foods>[\p{L} ,-]+)$';
  static const _not =
      r'(?!(?:ingen|inget|intet|någon|något|hälften|resten|toppingen|'
      r'fyllningen|botten|bottnen|såsen|degen)(?!\p{L}))';

  /// "Den", "den här goda kakan", "receptet". Not a part of the dish.
  static const _dish =
      '$_not(?:(?:den|det|de|denna|detta|dessa|min|mina|mitt|vår|våra|vårt)'
      '(?: (?:här|där))?(?: $_not\\p{L}+){0,2}|\\p{L}{3,}(?:en|et|an|na))';
  static const _dishEn = r'(?:this|it|the|these|they|my)(?: \p{L}+){0,2}';
  static const _wholly =
      r'(?:(?:helt|alldeles|garanterat|också|dessutom|även) )*';

  static final _claims = [
    _re(
      '^$_dish (?:är|blir) $_wholly(?:(?:gjord|gjort|gjorda|bakad|bakat|'
      'bakade|lagad|lagat|lagade) )?$_wholly(?:utan|fri(?:a|tt)? från) $_foods',
    ),
    _re(
      '^(?:och )?$_dish (?:innehåller|har) $_wholly'
      '(?:inte|ej|inga|ingen|inget) $_foods',
    ),
    _re('^(?:$_dish )?saknar $_foods'),
    _re('^$_dish (?:görs|bakas|lagas) $_wholly(?:utan) $_foods'),
    _re(
      '^(?:helt )?(?:utan|fri(?:a|tt)? från|innehåller (?:inte|ej|inga|'
      'ingen|inget)|inga) $_foods',
    ),
    _re(
      '^(?:$_dishEn )?(?:(?:is|are) (?:(?:completely|totally|also) )?'
      '(?:without|free (?:of|from))|contains? no|ha(?:s|ve) no|'
      'do(?:es)? not contain) $_foods',
    ),
  ];

  /// "God kaka helt utan jordnötter": the name of a dish, never "tråkig utan".
  static final _dishWithout = _re(
    r'^(?:(?:en|ett|god|goda|gott|enkel|enkla|saftig|saftiga|krämig|krämiga|'
    r'mormors|världens|godaste|klassisk|klassiska|snabb|snabba) )*'
    r'\p{L}*(?:kak(?:a|an|or)|tårt(?:a|an|or)|paj(?:en|er)?|bröd(?:et)?|'
    r'bull(?:e|en|ar)|boll(?:en|ar)|muffins?|biff(?:en|ar)|gryt(?:a|an|or)|'
    r'sopp(?:a|an|or)|sallad(?:en|er)?|pasta|gratäng(?:en|er)?|pannkak(?:a|or)|'
    r'sås(?:en|er)?|pizz(?:a|or)|glass(?:en)?|recept(?:et)?|pesto|granola|'
    '(?:cake|cookie|bread|soup|salad|stew)s?) '
    '$_wholly(?:utan|fri(?:a|tt)? från|without) $_foods',
  );

  static final _andOr = _re(r',? (?:eller|och|or|and|samt) ');
  static final _or = _re(r',? (?:eller|or) ');
  static final _spaces = RegExp(r'\s+');
  static final _ends = _re(r'^[^\p{L}]+|[^\p{L}]+$');
}
