// lib/services/import/import_manager_result.dart

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/import_strategy.dart';
import 'package:butlery/services/import/models/ai_not_read.dart';
import 'package:butlery/services/import/models/import_result_v2.dart';
import 'package:butlery/services/import/models/photo_ai_recipes.dart';
import 'package:butlery/services/import/models/rate_limit_models.dart';

/// Result of import manager operation
class ImportManagerResult {
  final bool isSuccess;
  final Recipe? recipe;
  final String? errorMessage;
  final String? strategy;
  final List<String>? warnings;
  final Map<String, dynamic>? metadata;
  final List<String>? availableStrategies;

  /// Whether this result requires user assistance to complete.
  final bool needsAssistance;

  /// Extracted text for user-assisted import (only set when needsAssistance=true).
  final String? extractedText;

  /// Suggested title for user-assisted import.
  final String? suggestedTitle;

  /// Thumbnail URL for visual reference.
  final String? thumbnailUrl;

  /// Source URL for the import.
  final String? sourceUrl;

  /// Pre-detected ingredient line indices.
  final List<int>? likelyIngredientLines;

  /// Structured rate-limit denial — present when [strategy] is `rate_limited`.
  /// BUT-1144: lets callers preserve the rate limiter's real `retryAfter` /
  /// `limitType` / `suggestedAction` instead of synthesising defaults from
  /// the error string.
  final RateLimitDenied? rateLimitDenied;

  /// The failing strategy's own cause, carried unchanged from its
  /// [ImportResult.errorCode] so the screen can pick its text by code.
  final ImportErrorCode? errorCode;

  /// Set by the photo AI reading only; `aiRecipes.recipes.first` is [recipe].
  final PhotoAiRecipes? aiRecipes;

  ImportManagerResult.success(
    this.recipe, {
    this.strategy,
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
       availableStrategies = null,
       needsAssistance = false,
       extractedText = null,
       suggestedTitle = null,
       thumbnailUrl = null,
       sourceUrl = null,
       likelyIngredientLines = null,
       rateLimitDenied = null;

  ImportManagerResult.failure(
    this.errorMessage, {
    this.strategy,
    this.warnings,
    this.recipe,
    this.availableStrategies,
    this.metadata,
    this.errorCode,
  }) : aiRecipes = null,
       isSuccess = false,
       needsAssistance = false,
       extractedText = null,
       suggestedTitle = null,
       thumbnailUrl = null,
       sourceUrl = null,
       likelyIngredientLines = null,
       rateLimitDenied = null;

  /// Result indicating user assistance is needed.
  ImportManagerResult.assistance({
    required this.extractedText,
    this.suggestedTitle,
    this.thumbnailUrl,
    this.sourceUrl,
    this.likelyIngredientLines,
    this.strategy,
    this.metadata,
  }) : aiRecipes = null,
       isSuccess = false,
       needsAssistance = true,
       recipe = null,
       errorMessage = null,
       errorCode = null,
       warnings = null,
       availableStrategies = null,
       rateLimitDenied = null;

  /// Rate-limit denial — surfaces the structured [RateLimitDenied] so the
  /// ViewModel can render the limiter's real `retryAfter` / `limitType` /
  /// `suggestedAction` instead of fabricating defaults from the message.
  /// (BUT-1144)
  ImportManagerResult.rateLimit(RateLimitDenied details)
    : aiRecipes = null,
      isSuccess = false,
      recipe = null,
      errorMessage = details.message,
      strategy = 'rate_limited',
      warnings = null,
      metadata = null,
      availableStrategies = null,
      needsAssistance = false,
      extractedText = null,
      suggestedTitle = null,
      thumbnailUrl = null,
      sourceUrl = null,
      likelyIngredientLines = null,
      errorCode = ImportErrorCode.rateLimited,
      rateLimitDenied = details;

  ImportManagerResult._withMetadata(
    ImportManagerResult r,
    Map<String, dynamic> this.metadata,
  ) : isSuccess = r.isSuccess,
      recipe = r.recipe,
      errorMessage = r.errorMessage,
      strategy = r.strategy,
      warnings = r.warnings,
      availableStrategies = r.availableStrategies,
      needsAssistance = r.needsAssistance,
      extractedText = r.extractedText,
      suggestedTitle = r.suggestedTitle,
      thumbnailUrl = r.thumbnailUrl,
      sourceUrl = r.sourceUrl,
      likelyIngredientLines = r.likelyIngredientLines,
      rateLimitDenied = r.rateLimitDenied,
      aiRecipes = r.aiRecipes,
      errorCode = r.errorCode;

  /// This result, carrying a model call an earlier strategy of the same
  /// import made (BUT-2239). A result with a call of its own keeps that one.
  ImportManagerResult withLlmUse(Map<String, dynamic> llmUse) =>
      llmUse.isEmpty || metadata?['usedLlm'] == true
      ? this
      : ImportManagerResult._withMetadata(this, {...?metadata, ...llmUse});

  /// Why AI could not read the text this import needed it for, or null.
  AiNotRead? get aiNotRead => AiNotRead.of(metadata);

  /// AI could have read the page, but the user has not said yes to it. It
  /// stays after a no, unlike [aiNotRead].
  bool get aiCouldRead => metadata?['aiCouldRead'] == true;

  /// This result, keeping the [aiCouldRead] of an earlier strategy of the
  /// same import.
  ImportManagerResult withAiCouldRead(bool earlier) => !earlier || aiCouldRead
      ? this
      : ImportManagerResult._withMetadata(
          this,
          {...?metadata, 'aiCouldRead': true},
        );

  /// This result, saying that AI could not read the text. Null changes
  /// nothing.
  ImportManagerResult withAiNotRead(AiNotRead? reason) => reason == null
      ? this
      : ImportManagerResult._withMetadata(
          this,
          {...?metadata, ...reason.asMetadata},
        );

  /// The result to go on with once the user has been told.
  ImportManagerResult withoutAiNotRead() => aiNotRead == null
      ? this
      : ImportManagerResult._withMetadata(
          this,
          {...metadata!}..remove(AiNotRead.metadataKey),
        );

  /// This result without the page text a link import carries for the parser
  /// shadow comparison.
  ImportManagerResult withoutPageText() =>
      metadata?.containsKey('pageText') != true
      ? this
      : ImportManagerResult._withMetadata(
          this,
          {...metadata!}..remove('pageText'),
        );

  bool get hasWarnings => warnings != null && warnings!.isNotEmpty;

  /// The post was read and holds no recipe text, so a screenshot of the
  /// recipe is the way forward.
  bool get needsScreenshot => metadata?['needsScreenshot'] == true;
  bool get hasMetadata => metadata != null && metadata!.isNotEmpty;

  /// The side/variant names `ImportManager` left in this import's metadata.
  List<String> get relatedRecipeNames => relatedNamesIn(metadata);

  static List<String> relatedNamesIn(Map<String, dynamic>? metadata) {
    final names = metadata?['relatedRecipeNames'];
    if (names is! List) return const [];
    return [
      for (final n in names)
        if (n is String && n.trim().isNotEmpty) n.trim(),
    ];
  }

  // Compatibility getters for ViewModels
  List<Recipe> get importedRecipes => recipe != null ? [recipe!] : [];
  String? get error => errorMessage;
}

/// Result of batch import operation
class BatchImportResult {
  final List<ImportManagerResult> results;
  final List<Recipe> successfulRecipes;
  final List<String> errors;
  final int totalProcessed;
  final int successCount;
  final int failureCount;

  BatchImportResult({
    required this.results,
    required this.successfulRecipes,
    required this.errors,
    required this.totalProcessed,
    required this.successCount,
    required this.failureCount,
  });

  double get successRate =>
      totalProcessed > 0 ? successCount / totalProcessed : 0.0;
  bool get hasErrors => errors.isNotEmpty;
  bool get allSuccessful => successCount == totalProcessed;

  /// Names belong to one recipe, so they are only handed on when the import
  /// gave exactly one; several recipes open no editor to carry them.
  List<String> get relatedRecipeNames {
    final successes = results.where((r) => r.isSuccess).toList();
    return successes.length == 1
        ? successes.first.relatedRecipeNames
        : const [];
  }
}

/// What [ImportManager.importFile] gives the batch preview.
class FileImportResult {
  final List<Recipe> recipes;
  final RateLimitDenied? rateLimitDenied;
  final bool cancelled;

  const FileImportResult(this.recipes)
    : rateLimitDenied = null,
      cancelled = false;

  const FileImportResult.cancelled()
    : recipes = const [],
      rateLimitDenied = null,
      cancelled = true;

  const FileImportResult.rateLimit(RateLimitDenied this.rateLimitDenied)
    : recipes = const [],
      cancelled = false;
}

/// Import suggestion with confidence rating
class ImportSuggestion {
  final ImportStrategy strategy;
  final double confidence;
  final String description;

  ImportSuggestion({
    required this.strategy,
    required this.confidence,
    required this.description,
  });
}
