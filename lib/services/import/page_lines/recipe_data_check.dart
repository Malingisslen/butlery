import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/page_lines/skipped_food_search.dart';
import 'package:butlery/services/import/parsers/bare_food_row.dart';
import 'package:butlery/services/import/parsers/page_text_rows.dart';
import 'package:butlery/services/import/post_text/reading_cover.dart';
import 'package:butlery/services/tagging/merged_row.dart';

/// Whether the recipe data a page publishes holds the whole recipe (BUT-2609).
/// Then the app reads it without AI.
abstract final class RecipeDataCheck {
  /// Rows of one list stand this close, with a heading between two groups.
  static const _maxGap = 4;

  static bool isWhole(Recipe data, List<String> page) {
    final rows = [
      for (final row in data.ingredients)
        if (row.trim().isNotEmpty) row,
    ];
    return rows.isNotEmpty &&
        data.instructions.any((step) => step.trim().isNotEmpty) &&
        !rows.any((row) => MergedRow.isMerged(row)) &&
        lackingIn(rows, page).isEmpty;
  }

  /// The rows of the page's own ingredient list whose food the data [rows]
  /// does not name.
  static List<String> lackingIn(List<String> rows, List<String> page) {
    final listed = [
      for (final (i, line) in page.indexed)
        if (line.length <= SkippedFoodSearch.maxRowChars &&
            SkippedFoodSearch.isCovered(line, rows))
          i,
    ];
    final inList = <int>{};
    for (final (n, at) in listed.indexed) {
      final next = n + 1 < listed.length ? listed[n + 1] : null;
      // A food named once in the text is no list.
      final previous = n > 0 ? listed[n - 1] : null;
      final isRun =
          next != null && next - at <= _maxGap ||
          previous != null && at - previous <= _maxGap;
      if (!isRun) continue;
      for (var i = at - 1; i <= at + 1; i++) {
        inList.add(i);
      }
      if (next != null && next - at <= _maxGap) {
        for (var i = at; i < next; i++) {
          inList.add(i);
        }
      }
    }
    return [
      for (final (i, line) in page.indexed)
        if (inList.contains(i) &&
            !listed.contains(i) &&
            line.length <= SkippedFoodSearch.maxRowChars &&
            (PageTextRows.opensWithAmountOfFood(line) ||
                BareFoodRow.matches(line)) &&
            ReadingCover.foodsMissing(line, rows).isNotEmpty)
          line,
    ];
  }
}
