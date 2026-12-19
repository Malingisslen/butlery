import 'package:butlery/models/recipe/recipe_ingredient.dart';

/// "4 portioner risotto (se grundrecept)" under a heading "Risotto
/// grundrecept": the food is made from the rows of that part, which already
/// count, so the line is no gap of its own.
class NutritionOwnParts {
  NutritionOwnParts._();

  static final _seeRef = RegExp(
    r'\(\s*se\s+\[?([a-zåäö]{4,})',
    caseSensitive: false,
  );
  static final _digit = RegExp(r'\d');
  static final _leadingAmount = RegExp(
    r'^[\d½¼¾.,/\s]*(?:(?:portioner|portion|st)(?=\s))?\s*',
  );

  /// A row with no amount that names the food of the row after it ("Tofu"
  /// above "400 g fast tofu"): a heading the import did not know, not a food
  /// of its own that lacks an amount.
  static bool labelsNext(List<RecipeIngredient> rows, int index) {
    if (index + 1 >= rows.length) return false;
    final row = rows[index];
    final label = row.raw.trim().toLowerCase();
    if (row.amount != null || label.length < 3 || _digit.hasMatch(label)) {
      return false;
    }
    if (label.split(RegExp(r'\s+')).length > 3 || label.contains(',')) {
      return false;
    }
    final next = rows[index + 1];
    // Dart's `\b` knows only ASCII letters, so the end of the word is bounded
    // by hand; the word may be the end of a compound ("Spenat" above
    // "babyspenat") but not sit inside another word ("Ris" in "grisfärs").
    final named = RegExp(
      '${RegExp.escape(label)}(?![a-zåäö])',
    ).hasMatch(next.raw.toLowerCase());
    return named && _digit.hasMatch(next.raw);
  }

  /// Whether row [index] points to a part of the same recipe. The heading is
  /// a section of another row, or another row with no amount and no digit
  /// when the import did not know the word; both the food and the word after "se" must be in it.
  static bool refersTo(List<RecipeIngredient> rows, int index) {
    final raw = rows[index].raw;
    final ref = _seeRef.firstMatch(raw);
    if (ref == null) return false;
    final head = raw
        .substring(0, raw.indexOf('('))
        .toLowerCase()
        .replaceAll(_leadingAmount, '')
        .trim();
    if (head.length < 3) return false;
    final word = ref.group(1)!.toLowerCase();
    for (var i = 0; i < rows.length; i++) {
      if (i == index) continue;
      final row = rows[i];
      final part =
          row.section ??
          (row.amount == null && !_digit.hasMatch(row.raw) ? row.raw : null);
      if (part == null) continue;
      final text = part.toLowerCase();
      if (text.contains(head) && text.contains(word)) return true;
    }
    return false;
  }
}
