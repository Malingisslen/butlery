import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/run_together_signs.dart';
import 'package:butlery/services/import/post_text/run_together_splitter.dart';

/// Whether rows cut out of a running text can be trusted. Two foods in one row
/// or a sentence in the list means that a cut is missing or in the wrong place.
abstract final class RunTogetherDoubt {
  static final _servings = RegExp(
    r'\(\s*(?:ca\s*)?\d+\s*(?:pers|port)',
    caseSensitive: false,
  );

  /// What is wrong with [rows], or null. Never the row itself: it is another
  /// person's text.
  static String? of(List<String> rows, bool bulleted) {
    final foodsRows = rows
        .where((r) => !RunTogetherSplitter.isHeading(r))
        .toList();
    if (foodsRows.length < 3) return 'few-rows';
    for (final row in foodsRows) {
      final bare = row.replaceAll(RegExp(r'\([^)]*\)'), ' ').trim();
      if (bare.isEmpty) return 'only-parenthesis';
      // "4 små scones ( 2pers )" is what the recipe gives.
      if (_servings.hasMatch(row)) return 'servings';
      final foods = PostFoodWords.foodsIn(bare);
      if (RunTogetherSigns.signOf(r'\p{L}{5,}[.!?]\s+\S').hasMatch(bare)) {
        return 'sentence';
      }
      final a = RunTogetherSigns.amount.firstMatch(bare);
      if (foods.isEmpty &&
          a == null &&
          !bulleted &&
          !RunTogetherSigns.lead.hasMatch('$bare ')) {
        return 'no-food';
      }
      if (a != null &&
          !RunTogetherSigns.signOf(
            r'\p{L}{2}',
          ).hasMatch(bare.substring(a.end))) {
        return 'amount-only';
      }
      final body = bare.substring(a?.end ?? 0);
      for (final m in RunTogetherSigns.innerAmount.allMatches(body)) {
        final before = body.substring(0, m.start);
        if (a == null && foods.isNotEmpty) continue;
        if (before.trim().isNotEmpty &&
            !RunTogetherSigns.linked.hasMatch(before)) {
          return 'two-amounts';
        }
      }
      if (RunTogetherSigns.goesOnAfter.hasMatch(bare)) {
        return 'more-after-prepared';
      }
      final n = PostFoodWords.wordsOf(bare).length;
      if (n >
          (RunTogetherSigns.signOf(
                r',|(?<!\p{L})(?:eller|or|and|och)(?!\p{L})',
              ).hasMatch(bare)
              ? 15
              : 9)) {
        return 'long';
      }
      final at = PostFoodWords.foodsAt(PostFoodWords.wordsOf(bare))
          .where(
            (f) =>
                !RunTogetherSigns.describes.hasMatch(f.food) &&
                !RunTogetherSigns.notAFood.contains(f.food),
          )
          .toList();
      final linked = RunTogetherSigns.signOf(
        r'[,&/+]|(?<!\p{L})(?:eller|och|or|and|med|i|with|of|av|från|till|to|for|à|utan)(?!\p{L})',
      ).hasMatch(bare);
      if (at.length > 1 && !linked) {
        for (var k = 1; k < at.length; k++) {
          if (at[k].at - at[k - 1].at - at[k - 1].food.split(' ').length > 0) {
            return 'two-foods';
          }
        }
        if (at.length > 3) return 'two-foods';
      }
    }
    return null;
  }
}
