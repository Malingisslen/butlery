import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/services/search/recipe_search_matcher.dart';
import 'package:flutter/widgets.dart';

/// What a recipe search box says in its empty list when [query] holds a no the
/// app cannot read, with how to write it; null when the query was read. An
/// empty list alone would look as if there were no such recipes.
String? searchUnclearText(BuildContext context, String query) {
  final phrase = RecipeSearchMatcher.unclear(query);
  return phrase == null
      ? null
      : context.l10n.weeklyMealEmptyWishUnclear(phrase);
}
