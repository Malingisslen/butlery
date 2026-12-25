import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/models/import_result_v2.dart';
import 'package:butlery/services/import/models/photo_ai_recipes.dart';

/// Strategy pattern interface for recipe import (text, URL, photo, archive).
abstract class ImportStrategy {
  /// The page's markup, for a page the user already has on the screen: it is
  /// not fetched again.
  static const pageHtmlOption = 'pageHtml';

  String get strategyName;
  bool canHandle(String input);
  Future<ImportResult> import(String input, {Map<String, dynamic>? options});
  bool validateInput(String input);
  String get inputExample;
  String get description;
}

/// Result of an import operation
class ImportResult {
  final bool isSuccess;
  final Recipe? recipe;
  final String? errorMessage;
  final List<String>? warnings;
  final Map<String, dynamic>? metadata;
  final bool needsAssistance;
  final String? extractedText;
  final String? suggestedTitle;
  final List<int>? likelyIngredientLines;

  /// Why a failure happened, as a code the screen can choose its text from.
  /// Null on success and assistance, and on a failure no cause was found for.
  final ImportErrorCode? errorCode;

  /// Set by the photo AI reading only; `aiRecipes.recipes.first` is [recipe].
  final PhotoAiRecipes? aiRecipes;

  ImportResult.success(
    this.recipe, {
    this.warnings,
    this.metadata,
    this.aiRecipes,
  }) : assert(
         aiRecipes == null || identical(aiRecipes.recipes.first, recipe),
         'aiRecipes.recipes.first must be the recipe',
       ),
       isSuccess = true,
       errorMessage = null,
       errorCode = null,
       needsAssistance = false,
       extractedText = null,
       suggestedTitle = null,
       likelyIngredientLines = null;

  ImportResult.failure(
    this.errorMessage, {
    this.warnings,
    this.metadata,
    this.errorCode,
  }) : aiRecipes = null,
       isSuccess = false,
       recipe = null,
       needsAssistance = false,
       extractedText = null,
       suggestedTitle = null,
       likelyIngredientLines = null;

  ImportResult.assistance({
    required this.extractedText,
    this.suggestedTitle,
    this.likelyIngredientLines,
    this.metadata,
  }) : aiRecipes = null,
       isSuccess = false,
       needsAssistance = true,
       recipe = null,
       errorMessage = null,
       errorCode = null,
       warnings = null;

  ImportResult._copy(ImportResult r, this.metadata, {Recipe? recipe})
    : isSuccess = r.isSuccess,
      recipe = recipe ?? r.recipe,
      errorMessage = r.errorMessage,
      warnings = r.warnings,
      needsAssistance = r.needsAssistance,
      extractedText = r.extractedText,
      suggestedTitle = r.suggestedTitle,
      likelyIngredientLines = r.likelyIngredientLines,
      errorCode = r.errorCode,
      aiRecipes = r.aiRecipes;

  /// The same result with [extra] merged over its metadata.
  ImportResult withMetadata(Map<String, dynamic> extra) =>
      ImportResult._copy(this, {...?metadata, ...extra});

  /// The same result carrying [recipe]. Not for a photo AI result, whose
  /// [aiRecipes] must start with its recipe.
  ImportResult withRecipe(Recipe recipe) {
    assert(aiRecipes == null, 'withRecipe would split recipe from aiRecipes');
    return ImportResult._copy(this, metadata, recipe: recipe);
  }

  bool get hasWarnings => warnings != null && warnings!.isNotEmpty;
  bool get hasMetadata => metadata != null && metadata!.isNotEmpty;
}

mixin ImportValidationMixin {
  bool isValidRecipeName(String name) {
    return name.trim().isNotEmpty && name.trim().length >= 2;
  }

  bool isValidIngredients(List<String> ingredients) {
    return ingredients.isNotEmpty &&
        ingredients.any((ingredient) => ingredient.trim().isNotEmpty);
  }

  bool isValidInstructions(List<String> instructions) {
    return instructions.isNotEmpty &&
        instructions.any((instruction) => instruction.trim().isNotEmpty);
  }

  String normalizeText(String input) {
    return input
        .replaceAll(
          RegExp(
            r'[\u{1F300}-\u{1F9FF}]|' // Misc Symbols, Emoticons, Dingbats
            r'[\u{1FA00}-\u{1FAFF}]|' // Symbols Extended-A (includes 🫑)
            r'[\u{2600}-\u{26FF}]|' // Misc Symbols (☀️, ⚡, etc.)
            r'[\u{2700}-\u{27BF}]|' // Dingbats
            r'[\u{FE00}-\u{FE0F}]|' // Variation Selectors
            r'\u{200D}', // Zero Width Joiner
            unicode: true,
          ),
          '',
        ) // Remove emojis first
        .split('\n') // Process line by line to preserve newlines
        .map(
          (line) => line.replaceAll(RegExp(r'[ \t]+'), ' ').trim(),
        ) // Normalize spaces/tabs per line
        .join('\n') // Rejoin with newlines
        .trim();
  }

  int? extractNumber(String text) {
    final match = RegExp(r'\d+').firstMatch(text);
    return match != null ? int.tryParse(match.group(0)!) : null;
  }

  // A reader count after the score marks the page's average from its
  // readers, not the user's own rating.
  static final _readerCount = RegExp(
    r'^\s*\(?\s*\d+\s*(?:röster|betyg|omdömen|recensioner|votes|ratings|reviews)',
    caseSensitive: false,
  );

  double? extractRating(String text) {
    final match = RegExp(
      r'(\d+(?:[.,]\d+)?)\s*(?:av\s*5|/5|\*|⭐|★)',
    ).firstMatch(text);
    if (match != null) {
      if (_readerCount.hasMatch(text.substring(match.end))) return null;
      final rating = double.tryParse(match.group(1)!.replaceAll(',', '.'));
      return rating != null && rating >= 1.0 && rating <= 5.0 ? rating : null;
    }
    // ShareService writes a rating as one ★ per star ("★★★★"), no number.
    // A lone ★ is a bullet or a label as often as a rating, so it needs a
    // number before it ("1 ★") to count.
    final run = RegExp(r'(?<!★)★{2,5}(?!★)').firstMatch(text);
    return run?.group(0)?.length.toDouble();
  }
}
