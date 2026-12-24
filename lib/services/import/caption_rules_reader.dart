import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:clock/clock.dart';

import 'package:butlery/models/recipe/source_artefact.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/import_strategy.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/post_text_cleaner.dart';
import 'package:butlery/services/import/post_text/reading_cover.dart';
import 'package:butlery/services/import/post_text/recipe_link_finder.dart';
import 'package:butlery/services/import/post_text/run_together_text.dart';
import 'package:butlery/services/import/post_text/step_traces.dart';
import 'package:butlery/services/import/post_text/styled_letters.dart';
import 'package:butlery/services/import/step_splitter.dart';
import 'package:butlery/services/import/text_import_strategy.dart';

/// What a rules read of a post has to hold to be used without AI.
enum CaptionBar {
  /// The whole recipe, in a text that does not say it is somewhere else.
  whole,

  /// The whole recipe, also when the text links to a page that has it: the
  /// page could not be read.
  pageUnread,

  /// The ingredients the rules can find: the AI could not be asked.
  aiUnread,
}

/// Reads the text under a post, or a video's transcript, with the rule-based
/// text parser before any AI is asked, the same order a photo gets.
///
/// The text parser can report success with no ingredients and no steps, so
/// its success alone never counts as having found a recipe: [holdsRecipe] is
/// the bar every caller holds a rules read to.
class CaptionRulesReader {
  CaptionRulesReader({
    TextImportStrategy? text,
    bool Function()? splitsRunTogether,
  }) : _text = text,
       _splitsRunTogether = splitsRunTogether ?? _never;

  static bool _never() => false;

  final TextImportStrategy? _text;

  /// Whether a caption without line breaks may be split into rows here. Off,
  /// it is left to the AI.
  final bool Function() _splitsRunTogether;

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

  // Bounded runs: another person's text may hold thousands of digits.
  static final _amount = RegExp(
    r'(?:\d[\d.,/]{0,9}\s{0,4}[½¼¾⅓⅔⅛]?|[½¼¾⅓⅔⅛])\s{0,4}(?:dl|cl|ml|l|liter|msk|tsk|krm|kg|hg|g|gram|st|cups?|'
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
    final lines = StyledLetters.plain(
      text,
    ).split('\n').where((l) => l.trim().isNotEmpty);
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
  static bool listsIngredients(String text) {
    final plain = StyledLetters.plain(text);
    return _listHeading
        .allMatches(plain)
        .any(
          (m) => _amount.allMatches(plain, m.end).length >= _amountsInAList,
        );
  }

  // "innehåller 59g protein", "P: 59g K: 45g". "50 g proteinpulver" is a row.
  static final _nutrition = RegExp(
    r'\d[\d.,]{0,5}\s{0,3}g(?:ram)?\s{1,3}(?:protein|kolhydrater|fett)(?![a-zåäö])|'
    r'(?<![a-zåäö])(?:p|k|f|c|protein|kolhydrater|fett|carbs|fat)\s{0,3}:\s{0,3}'
    r'\d[\d.,]{0,5}\s{0,3}g(?![a-zåäö])',
    caseSensitive: false,
  );

  static final _hashtag = RegExp(r'#[\wåäöéü]+', caseSensitive: false);

  /// Whether [text] states an amount or names several foods outside its
  /// hashtags, so it may hold ingredient rows.
  static bool mayHoldRows(String text) {
    final own = StyledLetters.plain(
      text,
    ).replaceAll(_hashtag, ' ').replaceAll(_nutrition, ' ');
    return _amount.hasMatch(own) || PostFoodWords.foodsIn(own).length >= 3;
  }

  static const _wordsInARecipe = 40;

  /// Whether [text] is worth an AI reading. A few words without an amount or
  /// a list of foods hold no recipe, and the AI made one up from them.
  static bool mayHoldRecipe(String text) =>
      mayHoldRows(text) ||
      PostFoodWords.wordsOf(text.replaceAll(_hashtag, ' ')).length >=
          _wordsInARecipe;

  /// The recipe the rules find in [text], or null.
  ///
  /// The recipe keeps the RAW [text] as its [artefactType] artefact, so a
  /// later re-read starts from what was fetched, and links back to
  /// [sourceUrl]. [fallbackTitle] replaces a title the rules left empty or
  /// made from a hashtag line or a whole paragraph. Null also when the text
  /// calls the dish nothing but a plea, unless the AI could not be asked.
  Future<Recipe?> read(
    String text, {
    required SourceArtefactType artefactType,
    required String sourceUrl,
    String? fallbackTitle,
    CaptionBar bar = CaptionBar.whole,
  }) async {
    final recipe = await _read(text, bar, {
      TextImportStrategy.postTextOption: true,
    });
    if (recipe == null) return null;
    final title =
        _titleOnTop(text) ??
        _usableTitle(recipe.title) ??
        (fallbackTitle != null && !PostTextCleaner.isPlea(fallbackTitle)
            ? fallbackTitle
            : null);
    // "Spara receptet!" is all the text calls the dish. The AI can name it.
    if (title == null &&
        bar != CaptionBar.aiUnread &&
        PostTextCleaner.isPlea(fallbackTitle ?? recipe.title)) {
      return null;
    }
    return recipe.copyWith(
      title: PostTextCleaner.cleanTitle(title ?? recipe.title),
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
    CaptionBar bar = CaptionBar.whole,
  }) async {
    final recipe = await _read(text, bar, {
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

  Future<Recipe?> _read(
    String text,
    CaptionBar bar,
    Map<String, dynamic> options,
  ) async {
    if (bar == CaptionBar.whole &&
        RecipeLinkFinder.saysRecipeIsElsewhere(text)) {
      return null;
    }
    RunTogetherText? split;
    if (isRunTogether(text)) {
      split = _splitsRunTogether() ? RunTogetherText.of(text) : null;
      if (split == null) return null;
    }
    final result = await (_text ?? TextImportStrategy()).import(
      split?.text ?? text,
      options: options,
    );
    final parsed = result.recipe;
    if (!result.isSuccess || parsed == null || !namesIngredients(parsed)) {
      return null;
    }
    // A run-together text has its own rule for where a step ends.
    final recipe = split == null ? recipeWithParagraphSplit(parsed) : parsed;
    if (split != null &&
        (recipe.ingredients.length != split.rows ||
            !ReadingCover.stepsHoldNoRow(split.steps, recipe))) {
      return null;
    }
    if (bar == CaptionBar.aiUnread) return recipe;
    final cleaned = PostTextCleaner.clean(split?.text ?? text);
    // A row the rules lost may be an allergen, so the AI reads such a text.
    if (!ReadingCover.holdsFoodsOf(StepTraces.listIn(cleaned), recipe)) {
      return null;
    }
    if (holdsRecipe(recipe)) return recipe;
    if (StepTraces.mayBeIn(cleaned)) return null;
    // Without steps, a time stands in a row: "lasagneplattor (koktid 20 min)".
    return _saysTime.hasMatch(text)
        ? recipe
        : recipe.copyWith(timeMinutes: null);
  }

  static final _saysTime = RegExp(
    r'(?<![a-zåäö])(?:tid|tillagningstid|time|total\s*tid)\s*:',
    caseSensitive: false,
  );

  /// The first line of a post, when it names a dish: what stands nearer the
  /// list is often talk ("Så gott och värmande").
  static String? _titleOnTop(String text) {
    final line = PostTextCleaner.cleanTitle(
      StyledLetters.plain(text).trimLeft().split('\n').first,
    );
    if (line.length > _maxTopTitle ||
        line.contains(_notInTitle) ||
        PostTextCleaner.isPlea(line) ||
        !PostFoodWords.namesFood(line)) {
      return null;
    }
    return _calm(
      line.endsWith('.') ? line.substring(0, line.length - 1) : line,
    );
  }

  /// "LAX MED RIS" as "Lax med ris".
  static String _calm(String title) =>
      title.length > 1 && title == title.toUpperCase()
      ? title[0] + title.substring(1).toLowerCase()
      : title;

  static const _maxTopTitle = 70;
  static final _notInTitle = RegExp(r'[#@:?\d]|https|[.!]\s');

  static String? _usableTitle(String title) {
    final t = title.trim();
    if (t.isEmpty ||
        t.length >= _maxTitleLength ||
        t.contains('#') ||
        PostTextCleaner.isPlea(t)) {
      return null;
    }
    return _calm(t);
  }
}
