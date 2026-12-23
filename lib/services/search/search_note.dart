import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/search/search_terms.dart';
import 'package:butlery/services/search/wish_text.dart';

/// What the search did to find anything.
class SearchNote {
  const SearchNote({this.corrected = const [], this.skipped = const []});

  /// The words searched for in place of ones no recipe has.
  final List<String> corrected;

  /// The words left out.
  final List<String> skipped;

  /// The same words as they were typed in [query] and as they are spelled in
  /// the recipes [found], since the search itself reads plain letters.
  SearchNote asWritten(String query, List<Recipe> found) {
    String written(String folded, Iterable<String> texts) => texts
        .expand(WishText.tokens)
        .firstWhere(
          (word) => WishText.fold(WishText.plain(word)) == folded,
          orElse: () => SearchTerms.spelled(folded) ?? folded,
        );
    String phrase(String said, Iterable<String> texts) =>
        said.split(' ').map((word) => written(word, texts)).join(' ');
    return SearchNote(
      corrected: {
        for (final word in corrected)
          SearchTerms.spelled(word) ??
              phrase(word, found.expand((r) => [r.title, ...r.ingredients])),
      }.toList(),
      skipped: {
        for (final said in skipped) phrase(said, [query]),
      }.toList(),
    );
  }
}
