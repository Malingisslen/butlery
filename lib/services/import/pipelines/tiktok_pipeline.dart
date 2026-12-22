/// Reads a recipe from the text under a TikTok video.
///
/// The text comes from the video's public page ([TikTokVideoPage]) and is read
/// in this order, cheapest first: the rules, the recipe page the text links
/// to, the AI, and last the user, who marks up the text or takes a screenshot.
library;

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:clock/clock.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe/source_artefact.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/caption_rules_reader.dart';
import 'package:butlery/services/import/fetchers/http_content_fetcher.dart';
import 'package:butlery/services/import/import_strategy.dart';
import 'package:butlery/services/import/llm/llm_enhancement_service.dart';
import 'package:butlery/services/import/models/import_result_v2.dart';
import 'package:butlery/services/import/pipelines/tiktok_video_page.dart';
import 'package:butlery/services/import/post_text/recipe_link_finder.dart';
import 'package:butlery/services/import/post_text/recipe_place_phrases.dart';

class TikTokPipeline extends ImportStrategy with ImportValidationMixin {
  @override
  String get strategyName => 'tiktok';

  @override
  String get description =>
      'Importera recept från TikTok-videor genom att analysera beskrivningen';

  @override
  String get inputExample => 'https://www.tiktok.com/@user/video/123456789';

  /// Swedish cooking-related emojis for ingredient detection.
  static const _cookingEmojis = [
    // Ingredients
    '\u{1F95A}', // egg
    '\u{1F95B}', // milk
    '\u{1F9C8}', // butter
    '\u{1F9C0}', // cheese
    '\u{1F35E}', // bread
    '\u{1FAD3}', // flatbread
    '\u{1F956}', // baguette
    '\u{1F950}', // croissant
    '\u{1F95E}', // pancakes
    '\u{1F953}', // bacon
    '\u{1F969}', // meat
    '\u{1F357}', // chicken leg
    '\u{1F41F}', // fish
    '\u{1F990}', // shrimp
    '\u{1F980}', // crab
    '\u{1F99E}', // lobster
    '\u{1F955}', // carrot
    '\u{1F966}', // broccoli
    '\u{1F952}', // cucumber
    '\u{1F345}', // tomato
    '\u{1FAD2}', // olive
    '\u{1F9C5}', // onion
    '\u{1F9C4}', // garlic
    '\u{1F954}', // potato
    '\u{1F360}', // sweet potato
    '\u{1F33D}', // corn
    '\u{1FAD1}', // bell pepper
    '\u{1F336}', // hot pepper
    '\u{1F344}', // mushroom
    '\u{1F951}', // avocado
    '\u{1F34B}', // lemon
    '\u{1F34A}', // orange
    '\u{1F34E}', // apple
    '\u{1F353}', // strawberry
    '\u{1FAD0}', // blueberries
    '\u{1F347}', // grapes
    '\u{1F34C}', // banana
    '\u{1F965}', // coconut
    '\u{1F95C}', // peanuts
    '\u{1F330}', // chestnut
    '\u{1F36B}', // chocolate
    '\u{1F36F}', // honey
    '\u{1F9C2}', // salt
    // Cooking tools/actions
    '\u{1F373}', // cooking/frying pan
    '\u{1F372}', // pot of food
    '\u{1F958}', // pan with food
    '\u{1F37D}', // plate with cutlery
    '\u{2728}', // sparkles (often used for presentation)
  ];

  final LlmEnhancementService _llmService;
  final CaptionRulesReader _rules;

  @visibleForTesting
  CaptionRulesReader get rules => _rules;
  final HttpContentFetcher _pages;
  final Future<ImportResult> Function(String url) _importPage;
  final bool Function() _enabled;

  /// [importPage] reads the recipe page a caption links to, without AI.
  /// [enabled] off, no page is fetched and the user is asked for a screenshot.
  TikTokPipeline({
    required LlmEnhancementService llmService,
    required HttpContentFetcher pages,
    required Future<ImportResult> Function(String url) importPage,
    CaptionRulesReader? rules,
    bool Function() enabled = _always,
  }) : _llmService = llmService,
       _pages = pages,
       _importPage = importPage,
       _rules = rules ?? CaptionRulesReader(),
       _enabled = enabled;

  /// The server refuses a shorter text, and a refusal counts towards pausing
  /// AI reading in the app.
  static const _minAiChars = 20;

  static bool _always() => true;

  static final _betweenSentences = RegExp(r'(?<=[.!?:])\s+');

  @override
  bool canHandle(String input) => TikTokVideoPage.addressOf(input) != null;

  @override
  bool validateInput(String input) => canHandle(input);

  @override
  Future<ImportResult> import(
    String input, {
    Map<String, dynamic>? options,
  }) async {
    final resultV2 = await importV2(input, options: options);
    return resultV2.toLegacyResult();
  }

  /// Import using V2 result types.
  Future<ImportResultV2> importV2(
    String link, {
    Map<String, dynamic>? options,
  }) async {
    final address = TikTokVideoPage.addressOf(link);
    // Without the query, which can say who shared the link: the recipe keeps
    // this address, and people it is shared with read it.
    final input = address == null ? link : '$address';
    final video = await _fetchVideo(address);
    final caption = (video?.caption).orEmpty();

    if (caption.isEmpty) {
      AppLogger.warning('TikTokPipeline: No caption available');
      return ImportNeedsScreenshot(
        platform: 'TikTok',
        url: input,
        thumbnailUrl: video?.coverUrl,
        message: AppLocale.current.tiktokCouldNotFetchDescription,
      );
    }

    AppLogger.info('TikTokPipeline: Got caption (${caption.length} chars)');

    final byRules = await _rules.read(
      caption,
      artefactType: SourceArtefactType.tiktokCaption,
      sourceUrl: input,
      fallbackTitle: _extractTitleFromCaption(caption),
    );
    if (byRules != null) {
      return ImportSuccess(
        recipe: byRules,
        confidence: 0.6,
        pipeline: 'tiktok',
        tier: 1,
        method: 'caption-rules',
        requiresReview: true,
        metadata: {
          'successfulTier': 'RuleBased',
          'videoUrl': input,
          'authorName': video?.authorName,
          'thumbnailUrl': video?.coverUrl,
        },
      );
    }

    // The finder reads what stands on a link's own line and the line above.
    // In a caption without line breaks that would be the whole text.
    final sentences = caption.replaceAll(_betweenSentences, '\n');
    final recipeLink = RecipeLinkFinder.find(sentences);
    final page = recipeLink == null ? null : await _recipeAt(recipeLink.url);
    if (page != null) {
      return ImportSuccess(
        recipe: page,
        confidence: 0.6,
        pipeline: 'tiktok',
        tier: 1,
        method: 'caption-link',
        requiresReview: true,
        metadata: {
          'successfulTier': 'RuleBased',
          'videoUrl': input,
          'authorName': video?.authorName,
          'thumbnailUrl': video?.coverUrl,
        },
      );
    }

    // What this text holds is a part of a recipe that is somewhere else. The
    // AI would present the part as the whole.
    // The phrases are looked for in the unsplit caption, since they run over
    // "Full recipe: link in bio" and "Hela receptet? Länk i bio".
    if (caption.split('\n').any(RecipePlacePhrases.isElsewhere) ||
        RecipeLinkFinder.saysRecipeIsElsewhere(sentences)) {
      return _screenshot(input, video, const {});
    }

    // Tier 2: an emoji-formatted caption is structured before the model
    // reads it. Either way the model is asked once (BUT-2239).
    final emojiParsed = _parseEmojiIngredients(caption);
    final emojiCount = emojiParsed?.ingredients.length ?? 0;
    final emojiInput = emojiParsed != null && emojiCount >= 3
        ? _formatEmojiParsedForLlm(emojiParsed, caption)
        : null;
    final fromEmoji = emojiInput != null;
    if (fromEmoji) {
      AppLogger.info(
        'TikTokPipeline: Emoji parsing found $emojiCount ingredients',
      );
    }

    if (options?['skipLlm'] == true ||
        (emojiInput ?? caption).trim().length < _minAiChars) {
      return _withoutRecipe(caption, input, video, const {});
    }

    // Tier 3: LLM extraction
    // Page text and not a transcript: a caption is written, not spoken.
    final llmResult = await _llmService.extractFromPageText(
      emojiInput ?? caption,
      input,
    );

    if (llmResult is ImportSuccess && _namesIngredients(llmResult.recipe)) {
      // BUT-980: persist TikTok video URL so the detail view can link back to
      // the original. LLM-extracted recipes don't carry source — has to be
      // wired in here on the success path.
      final llmRecipe = llmResult.recipe;
      // BUT-1045: persist the caption payload for offline re-extract.
      final artefact = SourceArtefact(
        type: SourceArtefactType.tiktokCaption,
        payload: caption,
        fetchedAt: clock.now(),
      );
      return ImportSuccess(
        recipe: llmRecipe.copyWith(
          sourceUrl: input,
          sourceArtefact: artefact,
        ),
        confidence: fromEmoji ? 0.7 : 0.65,
        pipeline: 'tiktok',
        tier: fromEmoji ? 2 : 3,
        method: fromEmoji ? 'emoji-llm' : 'caption-llm',
        usedLlm: true,
        requiresReview: true,
        metadata: {
          ...llmResult.llmUse,
          'successfulTier': 'LLM',
          'videoUrl': input,
          'authorName': video?.authorName,
          'thumbnailUrl': video?.coverUrl,
          if (fromEmoji) 'emojiIngredientCount': emojiCount,
        },
      );
    }

    // Check for rate limit
    if (llmResult is ImportFailure &&
        llmResult.errorCode == ImportErrorCode.rateLimited) {
      return ImportNeedsAssistance(
        extractedText: caption,
        suggestedTitle: _extractTitleFromCaption(caption),
        thumbnailUrl: video?.coverUrl,
        message: AppLocale.current.tiktokAiQuotaExhausted,
        partialData: {
          'videoUrl': input,
          'authorName': video?.authorName,
        },
      );
    }

    return _withoutRecipe(caption, input, video, llmResult.llmUse);
  }

  /// Tier 4: the caption for the user to mark up, or a screenshot request when
  /// it is too short to hold a recipe. [llmUse] is the model call already made.
  ImportResultV2 _withoutRecipe(
    String caption,
    String input,
    TikTokVideo? video,
    Map<String, dynamic> llmUse,
  ) {
    if (caption.length > 50) {
      return ImportNeedsAssistance(
        extractedText: caption,
        suggestedTitle: _extractTitleFromCaption(caption),
        thumbnailUrl: video?.coverUrl,
        message: AppLocale.current.tiktokCouldNotExtractRecipe,
        partialData: {
          ...llmUse,
          'videoUrl': input,
          'authorName': video?.authorName,
        },
      );
    }

    return _screenshot(input, video, llmUse);
  }

  static ImportNeedsScreenshot _screenshot(
    String input,
    TikTokVideo? video,
    Map<String, dynamic> llmUse,
  ) => ImportNeedsScreenshot(
    platform: 'TikTok',
    url: input,
    thumbnailUrl: video?.coverUrl,
    message: AppLocale.current.tiktokNoRecipeInDescription,
    usedLlm: llmUse['usedLlm'] == true,
    llmCost: (llmUse['llmCost'] as num?)?.toDouble(),
  );

  /// A video often shows the steps and lists the ingredients only, so an
  /// answer without steps is still a recipe here.
  static bool _namesIngredients(Recipe recipe) =>
      recipe.ingredients.where((i) => i.trim().isNotEmpty).length >= 2;

  Future<Recipe?> _recipeAt(String url) async {
    try {
      final result = await _importPage(url);
      return CaptionRulesReader.foundRecipe(result) ? result.recipe : null;
    } catch (e) {
      AppLogger.debug(
        'TikTokPipeline: linked page not read (${e.runtimeType})',
      );
      return null;
    }
  }

  Future<TikTokVideo?> _fetchVideo(Uri? address) async {
    if (address == null || !_enabled()) return null;
    try {
      final html = await _pages.fetchHtmlWithTimeout('$address');
      return html == null ? null : TikTokVideoPage.read(html);
    } on HttpFetchException {
      AppLogger.warning('TikTokPipeline: The page is too large');
      return null;
    }
  }

  /// Parse emoji-formatted ingredients from TikTok caption.
  _EmojiParsedRecipe? _parseEmojiIngredients(String caption) {
    final ingredients = <String>[];
    final instructions = <String>[];

    // Split by newlines and look for emoji patterns
    final lines = caption.split(RegExp(r'[\n\r]'));

    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;

      // Check if line starts with a cooking emoji
      final hasEmoji = _cookingEmojis.any((emoji) => trimmed.contains(emoji));

      if (hasEmoji) {
        // Extract the text after the emoji
        String ingredient = trimmed;

        // Remove the emoji and clean up
        for (final emoji in _cookingEmojis) {
          ingredient = ingredient.replaceAll(emoji, '').trim();
        }

        // Check if it looks like a measurement
        if (_looksLikeMeasurement(ingredient)) {
          ingredients.add(ingredient);
        } else if (ingredient.length > 20) {
          // Longer text is likely an instruction
          instructions.add(ingredient);
        }
      }
    }

    if (ingredients.isEmpty && instructions.isEmpty) {
      return null;
    }

    return _EmojiParsedRecipe(
      ingredients: ingredients,
      instructions: instructions,
    );
  }

  /// Check if text looks like a measurement.
  bool _looksLikeMeasurement(String text) {
    final patterns = [
      RegExp(r'\d+\s*(dl|cl|ml|l|msk|tsk|krm|g|kg|st)\b', caseSensitive: false),
      RegExp(r'^\d+[\s,.]'),
      RegExp(r'(ca|cirka|ungefär)\s*\d+', caseSensitive: false),
    ];

    return patterns.any((p) => p.hasMatch(text));
  }

  /// Format emoji-parsed content for LLM processing.
  String _formatEmojiParsedForLlm(_EmojiParsedRecipe parsed, String original) {
    final buffer = StringBuffer();

    buffer.writeln(AppLocale.current.tiktokOriginalText);
    buffer.writeln(original);
    buffer.writeln();

    if (parsed.ingredients.isNotEmpty) {
      buffer.writeln(AppLocale.current.tiktokIdentifiedIngredients);
      for (final ing in parsed.ingredients) {
        buffer.writeln('- $ing');
      }
      buffer.writeln();
    }

    if (parsed.instructions.isNotEmpty) {
      buffer.writeln('Möjliga instruktioner:');
      for (final inst in parsed.instructions) {
        buffer.writeln('- $inst');
      }
    }

    return buffer.toString();
  }

  /// Extract a title from the caption.
  String? _extractTitleFromCaption(String caption) {
    // Look for common title patterns
    final patterns = [
      RegExp(r'^([^!?.]+[!?.])', multiLine: true), // First sentence
      RegExp(
        r'#([A-Za-zÅÄÖåäö]+recept)',
        caseSensitive: false,
      ), // Recipe hashtag
      RegExp(r'recept på\s+([^!?.]+)', caseSensitive: false), // "recept på X"
    ];

    for (final pattern in patterns) {
      final match = pattern.firstMatch(caption);
      if (match != null) {
        String title = match.group(1) ?? match.group(0) ?? '';
        // Clean up
        title = title
            .replaceAll(RegExp(r'#\w+'), '')
            .replaceAll(RegExp(r'@\w+'), '')
            .trim();
        if (title.length >= 5 && title.length <= 100) {
          return title;
        }
      }
    }

    // Fallback: first 50 chars
    if (caption.length > 10) {
      return '${caption.substring(0, caption.length > 50 ? 50 : caption.length)}...';
    }

    return null;
  }
}

/// Parsed recipe from emoji-formatted content.
class _EmojiParsedRecipe {
  final List<String> ingredients;
  final List<String> instructions;

  _EmojiParsedRecipe({
    required this.ingredients,
    required this.instructions,
  });
}
