import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:clock/clock.dart';

import 'package:butlery/models/recipe/source_artefact.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/import_strategy.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/post_text_cleaner.dart';
import 'package:butlery/services/import/post_text/recipe_link_finder.dart';
import 'package:butlery/services/import/text_import_strategy.dart';

/// Reads the text under a post, or a video's transcript, with the rule-based
/// text parser before any AI is asked, the same order a photo gets.
///
/// The text parser can report success with no ingredients and no steps, so
/// its success alone never counts as having found a recipe: [holdsRecipe] is
/// the bar every caller holds a rules read to.
class CaptionRulesReader {
  CaptionRulesReader({TextImportStrategy? text}) : _text = text;

  final TextImportStrategy? _text;

  @visibleForTesting
  TextImportStrategy? get text => _text;

  static const _minIngredients = 2;
  static const _maxTitleLength = 100;

  /// Whether a rules read holds a recipe worth keeping without AI.
  static bool foundRecipe(ImportResult result) =>
      result.isSuccess && holdsRecipe(result.recipe);

  /// The bar itself, for a caller that holds the recipe without its result.
  static bool holdsRecipe(Recipe? recipe) {
    if (recipe == null || !namesIngredients(recipe)) return false;
    return recipe.instructions.any((s) => s.trim().isNotEmpty);
  }

  /// The bar for an AI answer: a post often shows the steps and lists the
  /// ingredients only, so there an answer without steps is still a recipe.
  /// The rules are held to [holdsRecipe], since they may have missed the steps.
  static bool namesIngredients(Recipe recipe) =>
      recipe.ingredients.where((i) => i.trim().isNotEmpty).length >=
      _minIngredients;

  static final _amount = RegExp(
    r'(?:\d[\d.,/]*\s*[½¼¾⅓⅔⅛]?|[½¼¾⅓⅔⅛])\s*(?:dl|cl|ml|l|liter|msk|tsk|krm|kg|hg|g|gram|st|cups?|'
    r'tbsp|tablespoons?|tsp|teaspoons?|oz|lbs?)(?![\wåäö])',
    caseSensitive: false,
  );
  static final _inParentheses = RegExp(r'\([^)]*\)');
  static const _amountsInOneRow = 3;

  /// Two ingredients and a step, the least [holdsRecipe] accepts.
  static const _minRows = 3;

  /// Whether a list of ingredients in [text] has lost its line breaks, as a
  /// TikTok caption has: there are fewer lines than a recipe has rows, or one
  /// line holds most of the amounts.
  ///
  /// The rules read one row per line. From such a line they keep some foods
  /// and drop others ("2 tsk bakpulver 1 uppvispat ägg 1 msk smör" lost the
  /// egg), and the result looks like a whole recipe.
  static bool isRunTogether(String text) {
    final lines = text.split('\n').where((l) => l.trim().isNotEmpty);
    if (lines.length < _minRows) return true;
    var all = 0;
    var most = 0;
    for (final line in lines) {
      final own = _amount
          .allMatches(line.replaceAll(_inParentheses, ' '))
          .length;
      all += own;
      if (own > most) most = own;
    }
    return most >= _amountsInOneRow && most * 2 > all;
  }

  static final _listHeading = RegExp(
    r'(?<![a-zåäö])(?:ingrediens(?:er)?|ingredients|du\s+behöver)(?![a-zåäö])',
    caseSensitive: false,
  );
  static const _amountsInAList = 4;

  /// Whether [text] holds a list of ingredients of its own: the heading, and
  /// amounts after it. Such a text is read also when it says that the whole
  /// recipe is on a page that could not be opened, since only the steps are
  /// missing.
  static bool listsIngredients(String text) => _listHeading
      .allMatches(text)
      .any((m) => _amount.allMatches(text, m.end).length >= _amountsInAList);

  static final _hashtag = RegExp(r'#[\wåäöéü]+', caseSensitive: false);

  /// Whether [text] states an amount or names several foods outside its
  /// hashtags, so it may hold ingredient rows.
  static bool mayHoldRows(String text) {
    final own = text.replaceAll(_hashtag, ' ');
    return _amount.hasMatch(own) || PostFoodWords.foodsIn(own).length >= 3;
  }

  /// The recipe the rules find in [text], or null.
  ///
  /// The recipe keeps the RAW [text] as its [artefactType] artefact, so a
  /// later re-read starts from what was fetched, and links back to
  /// [sourceUrl]. [fallbackTitle] replaces a title the rules left empty or
  /// made from a hashtag line or a whole paragraph.
  Future<Recipe?> read(
    String text, {
    required SourceArtefactType artefactType,
    required String sourceUrl,
    String? fallbackTitle,
  }) async {
    final recipe = await _read(text, {TextImportStrategy.postTextOption: true});
    return recipe?.copyWith(
      title: PostTextCleaner.cleanTitle(
        _usableTitle(recipe.title) ?? fallbackTitle ?? recipe.title,
      ),
      sourceUrl: sourceUrl,
      sourceArtefact: SourceArtefact(
        type: artefactType,
        payload: text,
        fetchedAt: clock.now(),
      ),
    );
  }

  /// [read] for a text that may not be kept: the recipe links to [sourceUrl]
  /// and carries no copy of the text, not in its artefact, its description or
  /// a snapshot. Its title is [title], never a line of the text.
  Future<Recipe?> readUnstored(
    String text, {
    required String title,
    required String sourceUrl,
  }) async {
    final recipe = await _read(text, {
      TextImportStrategy.postTextOption: true,
      TextImportStrategy.unstoredTextOption: true,
      TextImportStrategy.titleOption: title,
    });
    return recipe == null ? null : linkedOnly(recipe, title, sourceUrl);
  }

  /// [recipe] as it may be kept when it was read from a text that may not.
  static Recipe linkedOnly(Recipe recipe, String title, String sourceUrl) =>
      recipe.copyWith(
        title: title,
        description: '',
        imageUrls: const [],
        sourceText: null,
        sourceUrl: sourceUrl,
        sourceArtefact: SourceArtefact(
          type: SourceArtefactType.url,
          payload: sourceUrl,
          fetchedAt: clock.now(),
        ),
      );

  Future<Recipe?> _read(String text, Map<String, dynamic> options) async {
    if (RecipeLinkFinder.saysRecipeIsElsewhere(text)) return null;
    if (isRunTogether(text)) return null;
    final result = await (_text ?? TextImportStrategy()).import(
      text,
      options: options,
    );
    return foundRecipe(result) ? result.recipe : null;
  }

  static String? _usableTitle(String title) {
    final t = title.trim();
    if (t.isEmpty || t.length >= _maxTitleLength || t.contains('#')) {
      return null;
    }
    return t;
  }
}
