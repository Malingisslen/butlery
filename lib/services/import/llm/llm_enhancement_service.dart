/// LLM Enhancement Service for recipe import.
///
/// This service integrates LLM capabilities into the import pipeline:
/// - Enhances partial extractions from rule-based methods
/// - Extracts recipes from images when OCR returns raw text
/// - Structures captions and transcripts from TikTok and Instagram
library;

import 'dart:typed_data';

import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/llm/llm_models.dart';
import 'package:butlery/services/parsing/food_heading_rows.dart';
import 'package:butlery/services/parsing/ingredient_conversion.dart';
import 'package:butlery/services/llm/llm_service.dart';
import 'package:butlery/services/import/models/ai_not_read.dart';
import 'package:butlery/services/import/models/photo_ai_recipes.dart';
import 'package:butlery/services/import/models/import_result_v2.dart';
import 'package:butlery/services/import/import_rate_limiter.dart';
import 'package:butlery/services/import/parsers/never_food_rows.dart';
import 'package:butlery/services/import/models/rate_limit_models.dart';
import 'package:butlery/services/parsing/tiers/parsing_tier.dart';
import 'package:butlery/services/parsing/yield_portions.dart';

/// Service for LLM-based recipe enhancement in the import pipeline.
class LlmEnhancementService extends BaseService {
  @override
  String get serviceName => 'LlmEnhancementService';

  final LlmService _llmService;
  final ImportRateLimiter _rateLimiter;

  LlmEnhancementService({
    required LlmService llmService,
    required ImportRateLimiter rateLimiter,
  }) : _llmService = llmService,
       _rateLimiter = rateLimiter;

  /// Enhance a partial extraction result with LLM.
  ///
  /// Takes an [ImportPartial] result and attempts to complete it using LLM.
  /// Returns [ImportSuccess] if enhancement succeeds, or [ImportFailure] if not.
  Future<ImportResultV2> enhance(ImportPartial partial) async {
    AppLogger.debug(
      'LlmEnhancementService: Enhancing partial result '
      '(confidence: ${partial.confidence}, missing: ${partial.missingFields})',
    );

    // Check if we have enough data to enhance
    if (!partial.canEnhance) {
      AppLogger.warning('LlmEnhancementService: Not enough data to enhance');
      return ImportFailure(
        message: AppLocale.current.llmEnhancementNotEnoughData,
        errorCode: ImportErrorCode.parsingFailed,
        pipeline: partial.pipeline,
        tier: partial.tier,
      );
    }

    // Check rate limit first
    final operation = ImportOperation.withLlm(
      'enhance',
      LlmOperationType.enhancement,
    );
    final limitCheck = await _rateLimiter.checkLimit(operation);

    if (limitCheck.isDenied) {
      final denied = limitCheck as RateLimitDenied;
      AppLogger.info('LlmEnhancementService: Rate limited - ${denied.message}');
      return ImportFailure.rateLimited(
        message: denied.swedishMessage,
        retryAfter: denied.retryAfter,
      );
    }

    try {
      // Prepare text for enhancement
      final text = partial.extractedText ?? partial.rawHtml ?? '';

      final response = await _llmService.structureRecipe(
        text: text,
        mode: StructureMode.enhance,
        // The server keeps no sample of an answer about a YouTube video, and
        // knows one by its address.
        sourceUrl: partial.partialData['sourceUrl'] as String?,
        partialData: partial.partialData,
      );

      if (!response.success || response.recipe == null) {
        AppLogger.warning(
          'LlmEnhancementService: Enhancement failed - ${response.error}',
        );
        return ImportFailure(
          message: response.error ?? AppLocale.current.errorAiEnhancementFailed,
          errorCode: ImportErrorCode.parsingFailed,
          pipeline: partial.pipeline,
          tier: partial.tier,
        );
      }

      // Convert to Recipe
      final recipe = _extractedToRecipe(response.recipe!, text: text);

      AppLogger.info(
        'LlmEnhancementService: Successfully enhanced to "${recipe.title}"',
      );

      return ImportSuccess(
        recipe: recipe,
        confidence: 0.85, // LLM-enhanced results have good confidence
        pipeline: partial.pipeline,
        tier: partial.tier + 1, // LLM is the next tier
        method: 'llm-enhancement',
        usedLlm: true,
        requiresReview: true, // LLM results should be reviewed
        metadata: {
          'originalConfidence': partial.confidence,
          'missingFields': partial.missingFields,
          'llmCost': response.estimatedCost,
        },
      );
    } on LlmException catch (e) {
      AppLogger.error('LlmEnhancementService: LLM error - $e');
      return ImportFailure(
        message: e.message,
        errorCode: e.isRateLimited
            ? ImportErrorCode.llmQuotaExceeded
            : ImportErrorCode.parsingFailed,
        retryAfter: e.retryAfter,
        pipeline: partial.pipeline,
        tier: partial.tier,
      );
    } catch (e) {
      AppLogger.error('LlmEnhancementService: Unexpected error - $e');
      return ImportFailure(
        message: 'Ett oväntat fel uppstod vid AI-förbättring.',
        errorCode: ImportErrorCode.unknown,
        technicalDetails: e.toString(),
        pipeline: partial.pipeline,
        tier: partial.tier,
      );
    }
  }

  /// Extract recipe from image using LLM vision.
  ///
  /// This is the final fallback after OCR methods fail.
  ///
  /// [isHandwritten] BUT-684: routes to the handwriting-tuned OCR prompt in
  /// the Cloud Function. Default false = printed-text prompt (unchanged).
  Future<ImportResultV2> extractFromImage(
    Uint8List imageBytes, {
    String? context,
    bool isHandwritten = false,
  }) async {
    AppLogger.debug(
      'LlmEnhancementService: Extracting from image (${imageBytes.length} bytes)',
    );

    // Check rate limit
    final operation = ImportOperation.withLlm('image', LlmOperationType.vision);
    final limitCheck = await _rateLimiter.checkLimit(operation);

    if (limitCheck.isDenied) {
      final denied = limitCheck as RateLimitDenied;
      AppLogger.info('LlmEnhancementService: Rate limited - ${denied.message}');
      return ImportFailure.rateLimited(
        message: denied.swedishMessage,
        retryAfter: denied.retryAfter,
      );
    }

    try {
      final response = await _llmService.ocrRecipeImage(
        imageBytes: imageBytes,
        context: context,
        isHandwritten: isHandwritten,
      );

      if (response.success && response.recipes.isNotEmpty) {
        final recipes = response.recipes
            .map((r) => _extractedToRecipe(r))
            .toList();
        final recipe = recipes.first;
        AppLogger.info(
          'LlmEnhancementService: Successfully extracted ${recipes.length} recipe(s) from image',
        );
        return ImportSuccess(
          recipe: recipe,
          aiRecipes: PhotoAiRecipes(
            recipes,
            firstContinuesFromPreviousPage:
                response.recipes.first.continuesFromPreviousPage,
            droppedRecipeCount: response.droppedRecipeCount,
          ),
          confidence: 0.8,
          pipeline: 'photo',
          tier: 4, // LLM vision is the final tier
          method: 'llm-vision',
          usedLlm: true,
          requiresReview: true,
          metadata: {
            'llmCost': response.estimatedCost,
          },
        );
      }

      // If we got raw text but no structured recipe, return for user assistance
      if (response.rawText != null && response.rawText!.isNotEmpty) {
        AppLogger.info(
          'LlmEnhancementService: Got raw text, returning for user assistance',
        );
        return ImportNeedsAssistance(
          extractedText: response.rawText!,
          imageBytes: imageBytes,
          message: 'AI kunde inte strukturera texten automatiskt.',
        );
      }

      return ImportFailure(
        message: response.error ?? AppLocale.current.errorGeneric,
        errorCode: ImportErrorCode.ocrFailed,
        pipeline: 'photo',
        tier: 4,
      );
    } on LlmException catch (e) {
      AppLogger.error('LlmEnhancementService: LLM error - $e');
      return ImportFailure(
        message: e.message,
        errorCode: e.isRateLimited
            ? ImportErrorCode.llmQuotaExceeded
            : ImportErrorCode.ocrFailed,
        retryAfter: e.retryAfter,
        pipeline: 'photo',
        tier: 4,
      );
    }
  }

  /// Extract a recipe from a web page's readable text, as the final fallback
  /// when every rule-based tier failed. [pageText] is the page with its markup
  /// stripped, never raw HTML (BUT-2239).
  Future<ImportResultV2> extractFromPageText(
    String pageText,
    String url, {
    int currentTier = 3,
  }) => _extractFromText(
    pageText,
    url,
    currentTier: currentTier,
    mode: StructureMode.extract,
  );

  /// [extractFromPageText] for the text under a video or a post. The answer
  /// may hold ingredients and no steps, since a post often only shows them.
  Future<ImportResultV2> extractFromPostText(String text, String url) =>
      _extractFromText(text, url, currentTier: 3, mode: StructureMode.post);

  Future<ImportResultV2> _extractFromText(
    String pageText,
    String url, {
    required int currentTier,
    required StructureMode mode,
  }) async {
    AppLogger.debug(
      'LlmEnhancementService: Extracting from page text (${pageText.length} chars)',
    );

    // Check rate limit
    final operation = ImportOperation.withLlm(
      'website',
      LlmOperationType.fullExtraction,
    );
    final limitCheck = await _rateLimiter.checkLimit(operation);

    if (limitCheck.isDenied) {
      final denied = limitCheck as RateLimitDenied;
      return ImportFailure.rateLimited(
        message: denied.swedishMessage,
        retryAfter: denied.retryAfter,
        aiNotRead: AiNotRead.quotaUsed,
      );
    }

    try {
      final response = await _llmService.structureRecipe(
        text: pageText,
        mode: mode,
        sourceUrl: url,
      );

      if (response.success && response.recipe != null) {
        final recipe = _extractedToRecipe(response.recipe!, text: pageText);
        return ImportSuccess(
          recipe: recipe,
          confidence: 0.8,
          pipeline: 'website',
          tier: currentTier + 1,
          method: 'llm-extraction',
          usedLlm: true,
          requiresReview: true,
          metadata: {
            'llmCost': response.estimatedCost,
            'sourceUrl': url,
          },
        );
      }

      return ImportFailure(
        message: response.error ?? 'AI kunde inte extrahera receptet.',
        errorCode: ImportErrorCode.parsingFailed,
        pipeline: 'website',
        tier: currentTier + 1,
        llmCost: _paidCost(response),
        // An answer that cost nothing came before the model was asked.
        aiNotRead: _paidCost(response) == null ? AiNotRead.unavailable : null,
      );
    } on LlmException catch (e) {
      return ImportFailure(
        message: e.message,
        errorCode: e.isRateLimited
            ? ImportErrorCode.llmQuotaExceeded
            : ImportErrorCode.parsingFailed,
        retryAfter: e.retryAfter,
        pipeline: 'website',
        tier: currentTier + 1,
        aiNotRead: _whyNotRead(e),
      );
    }
  }

  /// Extract a recipe from the text a recipe kept from a post or a video.
  Future<ImportResultV2> extractFromTranscript(
    String transcript,
    String url, {
    String? videoTitle,
  }) async {
    AppLogger.debug(
      'LlmEnhancementService: Extracting from transcript (${transcript.length} chars)',
    );

    // Check rate limit
    final operation = ImportOperation.withLlm(
      'video',
      LlmOperationType.fullExtraction,
    );
    final limitCheck = await _rateLimiter.checkLimit(operation);

    if (limitCheck.isDenied) {
      final denied = limitCheck as RateLimitDenied;
      return ImportFailure.rateLimited(
        message: denied.swedishMessage,
        retryAfter: denied.retryAfter,
      );
    }

    try {
      final response = await _llmService.structureRecipe(
        text: transcript,
        mode: StructureMode.post,
        sourceUrl: url,
      );

      if (response.success && response.recipe != null) {
        final recipe = _extractedToRecipe(
          response.recipe!,
          text: transcript,
        );
        return ImportSuccess(
          recipe: recipe,
          confidence: 0.75, // Transcripts are harder to parse
          pipeline: 'video',
          tier: 5, // LLM is the main tier for video
          method: 'llm-transcript',
          usedLlm: true,
          requiresReview: true,
          metadata: {
            'llmCost': response.estimatedCost,
            'sourceUrl': url,
            'videoTitle': videoTitle,
          },
        );
      }

      // Return for user assistance if LLM fails
      final cost = _paidCost(response);
      return ImportNeedsAssistance(
        extractedText: transcript,
        suggestedTitle: videoTitle,
        message: 'AI kunde inte extrahera receptet från videon.',
        partialData: {
          if (cost != null) ...{'usedLlm': true, 'llmCost': cost},
        },
      );
    } on LlmException catch (e) {
      return ImportFailure(
        message: e.message,
        errorCode: e.isRateLimited
            ? ImportErrorCode.llmQuotaExceeded
            : ImportErrorCode.parsingFailed,
        retryAfter: e.retryAfter,
        pipeline: 'video',
        tier: 5,
      );
    }
  }

  /// See [LlmService.askAboutPageLines].
  Future<PageLinesResponse> askAboutPageLines(PageLinesRequest request) =>
      _llmService.askAboutPageLines(request);

  /// Check if LLM enhancement is available (not rate limited).
  Future<bool> isAvailable() => _llmService.isAvailable();

  bool get isSwitchedOff => _llmService.isSwitchedOff;

  /// The cost of a call that reached the model, or null when the answer came
  /// before any call: a denied or short-circuited request is
  /// answered with a cost of 0, and the server bills at least 0.001.
  static double? _paidCost(StructureRecipeResponse response) =>
      response.estimatedCost > 0 ? response.estimatedCost : null;

  // Private Helpers

  /// Null for a refusal of the text itself, and for a guest whose imports are
  /// used up: the guest import session has its own answer to that.
  static AiNotRead? _whyNotRead(LlmException e) => switch (e.code) {
    LlmException.aiConsentRequiredCode => AiNotRead.consentMissing,
    LlmException.costCeilingCode => AiNotRead.quotaUsed,
    LlmException.guestImportLimitCode ||
    LlmException.guestCallLimitCode ||
    LlmException.guestCapacityCode ||
    'unauthenticated' ||
    'invalid-argument' => null,
    _ => AiNotRead.unavailable,
  };

  /// Convert ExtractedRecipe (from LLM) to Recipe model.
  Recipe _extractedToRecipe(ExtractedRecipe extracted, {String text = ''}) {
    final read = readYield(extracted.yieldText);
    final makes = makesInText(text) ?? read.makes;
    final portions = portionsBesideYield(
      _plausiblePortions(extracted.portions ?? read.portions),
      makes,
    );
    // Infer meal type from tags if available
    final mealType = _inferMealType(extracted.tags);

    // BUT-1228: persist the LLM's structured form (amount/unit/name) instead
    // of discarding it. Both lists derive from the SAME ParsedIngredient list
    // (originalLine == formatted), which guarantees the index-alignment
    // invariant that Recipe.structuredIngredients validates. This seam covers
    // every LLM-built recipe: TikTok/Instagram captions, photo vision
    // fallback, URL Tier-6 fallback, and enhance mode.
    final parsedIngredients = withFoodHeadingsAsRows(extracted.ingredients)
        .map(parsedIngredientFromExtracted)
        .where((i) => !NeverFoodRows.matches(i.originalLine))
        .toList();

    final recipe = Recipe.personal(
      title: extracted.title,
      description: extracted.description.orEmpty(),
      mealType: mealType,
      portions: portions,
      yieldText: makes,
      timeMinutes: _plausibleMinutes(extracted.totalTimeMinutes),
      ingredients: parsedIngredients.map((i) => i.originalLine).toList(),
      structuredIngredients: parsedIngredients
          .map(RecipeIngredient.fromParsed)
          .toList(),
      instructions: extracted.instructions,
      sourceUrl: extracted.source,
    );
    return Recipe(
      type: recipe.type,
      core: recipe.core.copyWith(
        prepTimeMinutes: _plausibleMinutes(extracted.prepTimeMinutes),
        cookTimeMinutes: _plausibleMinutes(extracted.cookTimeMinutes),
        difficulty: extracted.difficulty,
      ),
    );
  }

  // A recipe that states no servings or time is saved without them rather
  // than with a guess that reads as a fact. The bounds are the ones LlmTier
  // rejects an answer for.
  static int? _plausiblePortions(int? portions) =>
      portions != null && portions >= 1 && portions <= ParsingTier.kMaxPortions
      ? portions
      : null;

  static int? _plausibleMinutes(int? minutes) =>
      minutes != null && minutes >= 1 && minutes <= 2880 ? minutes : null;

  /// Infer meal type from recipe tags.
  String _inferMealType(List<String> tags) {
    final lowercaseTags = tags.map((t) => t.toLowerCase()).toList();

    if (lowercaseTags.any(
      (t) => t.contains('frukost') || t.contains('breakfast'),
    )) {
      return 'Frukost';
    }
    if (lowercaseTags.any((t) => t.contains('lunch'))) {
      return 'Lunch';
    }
    if (lowercaseTags.any(
      (t) => t.contains('middag') || t.contains('dinner'),
    )) {
      return 'Middag';
    }
    if (lowercaseTags.any(
      (t) => t.contains('dessert') || t.contains('efterrätt'),
    )) {
      return 'Dessert';
    }
    if (lowercaseTags.any(
      (t) => t.contains('snacks') || t.contains('mellanmål'),
    )) {
      return 'Mellanmål';
    }

    // The menu generator matches a slot's meal type exactly, in the app's
    // Swedish vocabulary, so a recipe that says nothing is a dinner.
    return 'Middag';
  }
}
