import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/reading_cover.dart';

/// A step's word for a whole kind of food, for `LeftOutFood`.
abstract final class CategoryHead {
  static const _heads = {'ost', 'buljong', 'korv', 'nötter'};

  static final _substituteRow = RegExp(
    r'vegansk|vegetabilisk|växtbaserad|\p{L}fri(?:a|tt)?(?!\p{L})|'
    r'(?:vegan|vego|soja|soy|tofu|quorn|havre|oat|kokos|coconut|'
    r'mandel|almond|cashew|ris|rice|jord|muskot)',
    caseSensitive: false,
    unicode: true,
  );

  static final _agedCheese = RegExp(
    r'parmesan|prästost|västerbotten|pecorino',
    caseSensitive: false,
    unicode: true,
  );

  static final _nonCheeseOst = RegExp(
    r'(?:most|rost|post|kost)$',
    caseSensitive: false,
    unicode: true,
  );

  /// Whether a generic category word in a step ("ost", "buljong", "korven",
  /// "nötter") refers to a specific compound already listed in [rows]
  /// ("färskost", "fiskbuljong", "falukorv", "pinjenötter").
  ///
  /// Never matches choice rows ("fetaost eller oliver"), aged lactose-free
  /// cheeses for bare "ost", non-cheese "*most/*rost/*post/*kost" words, or
  /// plant/peanut/coconut substitutes.
  static bool isCoveredBy(List<String> rows, String span) {
    final words = PostFoodWords.wordsOf(span);
    if (words.length != 1) return false;
    final head = _heads
        .where((h) => ReadingCover.isSameWord(words.single, h))
        .firstOrNull;
    if (head == null) return false;
    return rows.any((row) {
      if (choice.hasMatch(row) || _substituteRow.hasMatch(row)) return false;
      if (head == 'ost' && _agedCheese.hasMatch(row)) return false;
      return PostFoodWords.wordsOf(row).any(
        (w) =>
            w.length > head.length &&
            w.endsWith(head) &&
            (head != 'ost' || !_nonCheeseOst.hasMatch(w)),
      );
    });
  }

  /// A row that leaves the food to the user.
  static final choice = RegExp(
    r'(?<!\p{L})(?:eller|or|alt|alternativt)(?!\p{L})|'
    r'(?<=\p{L})\s?/\s?(?=\p{L})',
    caseSensitive: false,
    unicode: true,
  );
}
