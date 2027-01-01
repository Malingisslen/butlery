import 'package:butlery/services/import/parsers/bare_food_row.dart';
import 'package:butlery/services/import/post_text/dish_name_allergens.dart';
import 'package:butlery/services/import/post_text/plain_refusal.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/run_on_listed_rows.dart';
import 'package:butlery/services/import/post_text/run_together_signs.dart';
import 'package:butlery/utils/text/swedish_pluralization.dart';

/// The foods named in what stands over a list on the list's own line:
/// "Jordnötter. God kaka. 2 dl mjölk 3 dl vetemjöl" (BUT-2742).
///
/// Nothing there says whether it is a title, talk or the first row. A food left
/// out reads as FREE, and a row too many can be taken away in the form.
abstract final class FoodsOverList {
  /// The foods [over] the list that none of the [read] rows has, each a row:
  /// food alone as it was written, and only the name of one in a sentence. Not
  /// the dish the text is about, when its name adds no allergen to the rows.
  static List<String> missingFrom(List<String> over, Iterable<String> read) {
    if (over.isEmpty) return const [];
    final named = {for (final row in read) ..._namesIn(row)};
    final stems = {
      for (final row in read)
        for (final word in PostFoodWords.wordsOf(row))
          DishNameAllergens.stemOf(word),
    };
    final rows = <String>[];
    final sentences = [
      for (final o in over) ...o.split(RunOnListedRows.sentenceEnd),
    ];
    final title = {
      for (final word in PostFoodWords.wordsOf(sentences.first))
        DishNameAllergens.stemOf(word),
    };
    for (final said in sentences) {
      // Malin 2026-12-22: only the recipe's own rows count (BUT-2609).
      if (_statesContents.hasMatch(said) || PlainRefusal.matches(said)) {
        continue;
      }
      final foods = _foodsIn(
        said
            .replaceAll(_without, ' ')
            .replaceAllMapped(
              _replaced,
              (m) => DishNameAllergens.mayOpenList(m[1]!) ? m[0]! : ' ',
            ),
      );
      final missing = <String>{};
      for (final food in foods) {
        final stem = DishNameAllergens.stemOf(food);
        if (_isNamed(food, named) ||
            title.contains(stem) && DishNameAllergens.addNothing(food, read) ||
            !stems.add(stem)) {
          continue;
        }
        missing.add(food);
      }
      if (missing.isEmpty) continue;
      final own = said.replaceFirst(_endMarks, '').trim();
      rows.addAll(
        missing.containsAll(foods) && BareFoodRow.matches(own)
            ? [own]
            : [for (final food in missing) _asClaimed(food, said)],
      );
      named.addAll(missing);
    }
    return rows;
  }

  /// The sentences of [over] whose food gives no row, since they refuse it or
  /// state what the dish holds. The recipe has to keep them: a food it names
  /// nowhere reads as free.
  static List<String> saidOnlyIn(List<String> over) => [
    for (final o in over)
      for (final said in o.split(RunOnListedRows.sentenceEnd))
        if (_statesContents.hasMatch(said) ||
            _without.hasMatch(said) ||
            PlainRefusal.matches(said))
          said.trim(),
  ];

  /// "Mörk sirap" is in "1 dl sirap". "Peanut butter" is not in "butter".
  static bool _isNamed(String food, Set<String> named) {
    if (named.contains(food) ||
        named.contains(_dishOf.firstMatch(food)?.group(1))) {
      return true;
    }
    final words = food.split(' ');
    return words.length > 1 &&
        named.contains(words.last) &&
        words.every((w) => named.contains(w) || !PostFoodWords.isFood(w));
  }

  static Set<String> _foodsIn(String text) {
    final foods = PostFoodWords.foodsIn(text).toSet();
    return {
      ...foods,
      for (final word in PostFoodWords.wordsOf(text))
        if (_shortFirst.hasMatch(word) && !foods.any((f) => f.contains(word)))
          word,
    };
  }

  static Iterable<String> _namesIn(String row) sync* {
    yield* PostFoodWords.foodsIn(row);
    for (final word in PostFoodWords.wordsOf(row)) {
      final one = SwedishPluralization.normalizeToSingular(word);
      yield* [word, one, word.replaceFirst(_cut, '')];
      // "räkor" is the "räk" of "räksallad".
      yield one.replaceFirst(_lastA, '');
      // "Flingsalt".
      if (word.endsWith('salt')) yield 'salt';
    }
  }

  /// "Glutenfri pasta" is not the pasta that has gluten.
  static String _asClaimed(String food, String said) =>
      RunTogetherSigns.signOf(
        '(?<!\\p{L})(?:$_free|vegansk[at]?|växtbaserade?)\\s+'
        '${RegExp.escape(food)}(?!\\p{L})',
      ).stringMatch(said.toLowerCase()) ??
      food;

  /// "Tomatsoppa" over "4 tomater" names nothing more. Not "laxpasta" or
  /// "vitlöksbröd", whose last part is food too.
  static final _dishOf = RunTogetherSigns.signOf(
    r'^(\p{L}{3,}?)s?(?:soppa|gryta|gröt|wok|stroganoff|sallad|kak(?:a|or)|'
    r'rut(?:a|or))(?:e?n|na)?$',
  );

  /// "Räksallad", "nötkaka": the word list knows neither.
  static final _shortFirst = RunTogetherSigns.signOf(
    r'^(?:räk(?!n)|nöt|ägg|ost|lax|mussel)\p{L}{3,}$',
  );
  static final _lastA = RegExp(r'a$');
  static final _cut = RegExp(r'(?:filé(?:er)?|färs|gryn)$');
  static final _endMarks = RegExp(r'[\s.,:;!?…]+$');

  /// "Innehåller jordnötter", "Allergener: mjölk".
  static final _statesContents = RunTogetherSigns.signOf(
    r'(?<!\p{L})(?:innehåll(?:er|a)|spår av|allergen\p{L}*|contains?)(?!\p{L})',
  );

  /// "Florsocker istället för strösocker". With an allergen in it the food is
  /// still a row: the swap may be a tip and not the recipe.
  static final _replaced = RunTogetherSigns.signOf(
    r'(?<!\p{L})(?:i ?stället för|instead of)\s+(\p{L}+)',
  );

  static const _free =
      r'(?:\p{L}+-(?:,|\s(?:och|eller))\s+)*\p{L}+-?fri(?:a|tt)?';

  /// "utan mjölk eller ägg", "mjölk- och äggfri". In "inte på mjöl utan mandel"
  /// the almond is there.
  static final _without = RunTogetherSigns.signOf(
    r'(?<!(?<!\p{L})(?:inte|ej|icke|aldrig|never)(?!\p{L})[^.!?]*)(?<!\p{L})'
    r'(?:utan|without|fri(?:a|tt)? från|free (?:of|from))\s+\p{L}+'
    r'(?:\s(?:eller|or)\s\p{L}+)*|'
    '(?<!\\p{L})$_free(?!\\p{L})',
  );
}
