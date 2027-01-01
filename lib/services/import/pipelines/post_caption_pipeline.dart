/// Reads a recipe from the text under a post on TikTok or Instagram.
///
/// In this order, cheapest first: the rules, the recipe page the text links
/// to, the AI, and last the user, who marks up the text or takes a screenshot.
library;

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:clock/clock.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe/source_artefact.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/caption_rules_reader.dart';
import 'package:butlery/services/import/import_strategy.dart';
import 'package:butlery/services/import/llm/llm_enhancement_service.dart';
import 'package:butlery/services/import/models/ai_not_read.dart';
import 'package:butlery/services/import/models/import_result_v2.dart';
import 'package:butlery/services/import/pipelines/captioned_post.dart';
import 'package:butlery/services/parsing/yield_portions.dart';
import 'package:butlery/services/import/post_text/post_text_cleaner.dart';
import 'package:butlery/services/import/post_text/recipe_link_finder.dart';
import 'package:butlery/services/import/post_text/recipe_place_phrases.dart';

/// A caption rewritten for the AI, with [lines] ingredients picked out.
typedef CaptionForAi = ({String text, int lines});

abstract class PostCaptionPipeline extends ImportStrategy
    with ImportValidationMixin {
  /// [importPage] reads the recipe page a caption links to, without AI. Null
  /// where links in the text are not followed.
  PostCaptionPipeline({
    required LlmEnhancementService llmService,
    Future<ImportResult> Function(String url)? importPage,
    CaptionRulesReader? rules,
  }) : _llmService = llmService,
       _importPage = importPage,
       _rules = rules ?? CaptionRulesReader();

  final LlmEnhancementService _llmService;
  final Future<ImportResult> Function(String url)? _importPage;
  final CaptionRulesReader _rules;

  @visibleForTesting
  CaptionRulesReader get rules => _rules;

  /// The platform's name as the user knows it.
  String get platformName;

  SourceArtefactType get artefactType;

  /// The metadata key the post's address is kept under.
  String get addressKey;

  /// The messages for a post that could not be read, one without a recipe,
  /// one the AI found none in, and a spent AI quota.
  ({String unread, String noRecipe, String notFound, String quota})
  get messages;

  /// The address of the post [input] links to, without the query, which can
  /// say who shared the link: the recipe keeps this address, and people it is
  /// shared with read it.
  Uri? addressOf(String input);

  /// Null when the page could not be read.
  Future<CaptionedPost?> fetchPost(Uri address);

  String? titleOf(String caption);

  /// [caption] with its ingredients picked out for the AI, or null when it is
  /// sent as it stands.
  CaptionForAi? forAi(String caption) => null;

  /// The server refuses a shorter text, and a refusal counts towards pausing
  /// AI reading in the app.
  static const _minAiChars = 20;

  static final _betweenSentences = RegExp(r'(?<=[.!?:])\s+');

  @override
  bool canHandle(String input) => addressOf(input) != null;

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
    final address = addressOf(link);
    final post = address == null ? null : await fetchPost(address);
    final input = '${post?.address ?? address ?? link}';
    final caption = (post?.caption).orEmpty();

    if (caption.isEmpty) {
      AppLogger.warning('$platformName: No caption available');
      return ImportNeedsScreenshot(
        platform: platformName,
        url: input,
        thumbnailUrl: post?.coverUrl,
        message: messages.unread,
      );
    }

    AppLogger.info('$platformName: Got caption (${caption.length} chars)');

    final byRules = await _rules.read(
      caption,
      artefactType: artefactType,
      sourceUrl: input,
      fallbackTitle: titleOf(caption),
    );
    if (byRules != null) return _ruled(byRules, input, post);

    // The finder reads what stands on a link's own line and the line above.
    // In a caption without line breaks that would be the whole text.
    final sentences = caption.replaceAll(_betweenSentences, '\n');
    final recipeLink = RecipeLinkFinder.find(sentences);
    final importPage = _importPage;
    final page = recipeLink == null || importPage == null
        ? null
        : await _recipeAt(recipeLink.url, importPage);
    if (page != null) {
      return ImportSuccess(
        recipe: _withCover(page, post),
        confidence: 0.6,
        pipeline: strategyName,
        tier: 1,
        method: 'caption-link',
        requiresReview: true,
        metadata: {
          'successfulTier': 'RuleBased',
          addressKey: input,
          'authorName': post?.authorName,
          'thumbnailUrl': post?.coverUrl,
        },
      );
    }

    final listed = CaptionRulesReader.listsIngredients(caption);
    if (listed) {
      final own = await _rules.read(
        caption,
        artefactType: artefactType,
        sourceUrl: input,
        fallbackTitle: titleOf(caption),
        bar: CaptionBar.pageUnread,
      );
      if (own != null) return _ruled(own, input, post);
    }

    // What this text holds is a part of a recipe that is somewhere else. The
    // AI would present the part as the whole.
    // The phrases are looked for in the unsplit caption, since they run over
    // "Full recipe: link in bio" and "Hela receptet? Länk i bio".
    if (!listed &&
        (caption.split('\n').any(RecipePlacePhrases.isElsewhere) ||
            RecipeLinkFinder.saysRecipeIsElsewhere(sentences))) {
      return _screenshot(input, post, const {});
    }

    // Tier 2: a caption that lists its ingredients is structured before the
    // model reads it. Either way the model is asked once (BUT-2239).
    final structured = forAi(caption);
    final aiText = structured?.text ?? caption;

    if (options?['skipLlm'] == true ||
        aiText.trim().length < _minAiChars ||
        !CaptionRulesReader.mayHoldRecipe(caption)) {
      return _withoutRecipe(caption, input, post, const {});
    }

    // Tier 3: LLM extraction
    final llmResult = await _llmService.extractFromPostText(
      aiText,
      input,
    );

    if (llmResult is ImportSuccess &&
        CaptionRulesReader.namesIngredients(llmResult.recipe)) {
      // BUT-980: persist the post's URL so the detail view can link back to
      // the original. LLM-extracted recipes don't carry source — has to be
      // wired in here on the success path.
      final llmRecipe = _withCover(llmResult.recipe, post);
      final makes = makesInText(caption) ?? llmRecipe.core.yieldText;
      // BUT-1045: persist the caption payload for offline re-extract.
      final artefact = SourceArtefact(
        type: artefactType,
        payload: caption,
        fetchedAt: clock.now(),
      );
      return ImportSuccess(
        recipe: llmRecipe.copyWith(
          title: PostTextCleaner.cleanTitle(llmRecipe.title),
          portions: portionsBesideYield(llmRecipe.portions, makes),
          yieldText: makes,
          sourceUrl: input,
          sourceArtefact: artefact,
        ),
        confidence: structured != null ? 0.7 : 0.65,
        pipeline: strategyName,
        tier: structured != null ? 2 : 3,
        method: structured != null ? 'emoji-llm' : 'caption-llm',
        usedLlm: true,
        requiresReview: true,
        metadata: {
          ...llmResult.llmUse,
          'successfulTier': 'LLM',
          addressKey: input,
          'authorName': post?.authorName,
          'thumbnailUrl': post?.coverUrl,
          'emojiIngredientCount': ?structured?.lines,
        },
      );
    }

    final notRead = llmResult is ImportFailure ? llmResult.aiNotRead : null;
    if (notRead != null) {
      final part = await _rules.read(
        caption,
        artefactType: artefactType,
        sourceUrl: input,
        fallbackTitle: titleOf(caption),
        bar: CaptionBar.aiUnread,
      );
      if (part != null) return _ruled(part, input, post, notRead: notRead);
    }

    // Check for rate limit
    if (llmResult is ImportFailure &&
        llmResult.errorCode == ImportErrorCode.rateLimited) {
      return ImportNeedsAssistance(
        extractedText: caption,
        suggestedTitle: titleOf(caption),
        thumbnailUrl: post?.coverUrl,
        message: messages.quota,
        partialData: {
          ...?notRead?.asMetadata,
          addressKey: input,
          'authorName': post?.authorName,
        },
      );
    }

    return _withoutRecipe(
      caption,
      input,
      post,
      llmResult.llmUse,
      notRead: notRead,
    );
  }

  // A normal editor image, so removing it also removes the suggestion.
  // Never replace a photo from a linked recipe.
  Recipe _withCover(Recipe recipe, CaptionedPost? post) {
    final cover = post?.coverUrl?.trim();
    if (cover == null || cover.isEmpty || recipe.imageUrls.isNotEmpty) {
      return recipe;
    }
    final uri = Uri.tryParse(cover);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return recipe;
    }
    return recipe.copyWith(imageUrls: [cover]);
  }

  ImportSuccess _ruled(
    Recipe recipe,
    String input,
    CaptionedPost? post, {
    AiNotRead? notRead,
  }) => ImportSuccess(
    recipe: _withCover(recipe, post),
    confidence: 0.6,
    pipeline: strategyName,
    tier: 1,
    method: 'caption-rules',
    requiresReview: true,
    metadata: {
      'successfulTier': 'RuleBased',
      ...?notRead?.asMetadata,
      addressKey: input,
      'authorName': post?.authorName,
      'thumbnailUrl': post?.coverUrl,
    },
  );

  /// Tier 4: the caption for the user to mark up, or a screenshot request when
  /// there is nothing in it to mark up. [llmUse] is the model call already
  /// made.
  ImportResultV2 _withoutRecipe(
    String caption,
    String input,
    CaptionedPost? post,
    Map<String, dynamic> llmUse, {
    AiNotRead? notRead,
  }) {
    // Hashtags and a sentence about the dish are no recipe, and marking them
    // up gives none. Without the AI's own answer the user may know better,
    // unless the text was too bare to ask about.
    final nothingToMark =
        !CaptionRulesReader.mayHoldRecipe(caption) ||
        llmUse['usedLlm'] == true &&
            notRead == null &&
            !CaptionRulesReader.mayHoldRows(caption);
    if (caption.length > 50 && !nothingToMark) {
      return ImportNeedsAssistance(
        extractedText: caption,
        suggestedTitle: titleOf(caption),
        thumbnailUrl: post?.coverUrl,
        message: messages.notFound,
        partialData: {
          ...llmUse,
          ...?notRead?.asMetadata,
          addressKey: input,
          'authorName': post?.authorName,
        },
      );
    }

    return _screenshot(input, post, llmUse, notRead: notRead);
  }

  ImportNeedsScreenshot _screenshot(
    String input,
    CaptionedPost? post,
    Map<String, dynamic> llmUse, {
    AiNotRead? notRead,
  }) => ImportNeedsScreenshot(
    platform: platformName,
    url: input,
    thumbnailUrl: post?.coverUrl,
    message: messages.noRecipe,
    usedLlm: llmUse['usedLlm'] == true,
    llmCost: (llmUse['llmCost'] as num?)?.toDouble(),
    aiNotRead: notRead,
  );

  Future<Recipe?> _recipeAt(
    String url,
    Future<ImportResult> Function(String url) importPage,
  ) async {
    try {
      final result = await importPage(url);
      return CaptionRulesReader.foundRecipe(result) ? result.recipe : null;
    } catch (e) {
      AppLogger.debug(
        '$platformName: linked page not read (${e.runtimeType})',
      );
      return null;
    }
  }
}
