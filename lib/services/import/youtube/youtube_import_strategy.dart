/// Reads a recipe from the text under a YouTube video.
///
/// The server hands over the video's title and description. They are read in
/// this order, cheapest first: the rules, the recipe page the text links to,
/// the AI, and last a screenshot from the user. Every answer is final: the
/// web import must never read YouTube's own pages, and [UrlImportStrategy]
/// refuses them.
///
/// YouTube's terms do not allow the text to be kept. Neither the title nor
/// the description may reach a log, an artefact, a correction snapshot or a
/// result a screen could store; only the link and the recipe itself do.
library;

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/youtube_video_repository.dart';
import 'package:butlery/services/guest/guest_import_session.dart';
import 'package:butlery/services/import/caption_rules_reader.dart';
import 'package:butlery/services/import/fetchers/http_content_fetcher.dart';
import 'package:butlery/services/import/import_strategy.dart';
import 'package:butlery/services/import/llm/llm_enhancement_service.dart';
import 'package:butlery/services/import/models/ai_not_read.dart';
import 'package:butlery/services/import/models/import_result_v2.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/post_text_cleaner.dart';
import 'package:butlery/services/import/post_text/recipe_link_finder.dart';
import 'package:butlery/services/import/recipe_title_picker.dart';
import 'package:butlery/services/import/youtube/youtube_link.dart';

class YouTubeImportStrategy extends ImportStrategy with ImportValidationMixin {
  YouTubeImportStrategy({
    required YouTubeVideoRepository videos,
    required LlmEnhancementService llmService,
    required Future<ImportResult> Function(String url) importPage,
    CaptionRulesReader? rules,
    GuestImportSession? Function() guestSession = _notAGuest,
    Future<bool> Function()? hasNetwork,
  }) : _videos = videos,
       _llmService = llmService,
       _importPage = importPage,
       _rules = rules ?? CaptionRulesReader(),
       _guestSession = guestSession,
       _hasNetwork = hasNetwork ?? HttpContentFetcher().hasNetwork;

  static GuestImportSession? _notAGuest() => null;

  /// The server refuses a shorter text, and three refusals in a row pause
  /// all AI calls.
  static const _minAiChars = 20;

  final YouTubeVideoRepository _videos;
  final LlmEnhancementService _llmService;

  /// Reads the recipe page a description links to, without AI.
  final Future<ImportResult> Function(String url) _importPage;
  final CaptionRulesReader _rules;

  /// The signed-in guest's session, or null for an account.
  final GuestImportSession? Function() _guestSession;
  final Future<bool> Function() _hasNetwork;

  @visibleForTesting
  CaptionRulesReader get rules => _rules;

  @override
  String get strategyName => 'youtube';

  @override
  String get description => 'Importera recept från texten under YouTube-videor';

  @override
  String get inputExample => 'https://www.youtube.com/watch?v=dQw4w9WgXcQ';

  /// Every YouTube link, a channel or playlist included, so that none of
  /// them goes on to a strategy that would read the page.
  @override
  bool canHandle(String input) => YouTubeLink.isYouTube(input);

  @override
  bool validateInput(String input) => YouTubeLink.videoIdOf(input) != null;

  @override
  Future<ImportResult> import(
    String input, {
    Map<String, dynamic>? options,
  }) async => (await importV2(input, options: options)).toLegacyResult();

  Future<ImportResultV2> importV2(
    String input, {
    Map<String, dynamic>? options,
  }) async {
    final videoId = YouTubeLink.videoIdOf(input);
    if (videoId == null) {
      return _failure(
        ImportErrorCode.invalidUrl,
        AppLocale.current.errorInvalidYoutubeUrl,
      );
    }
    final url = YouTubeLink.watchUrl(videoId);

    // The fetch takes one of the guest's imports. The AI step and the photo
    // screen after this one go on under the same id, so the video counts
    // once.
    final guest = _guestSession();
    final video = await _videos.fetchVideoText(
      videoId,
      guestImportId: guest?.currentId,
    );
    AppLogger.info('YouTubeImportStrategy: fetch ${video.status.name}');

    switch (video.status) {
      case YouTubeVideoStatus.ok:
        await guest?.recordSuccess();
        return _read(video, url, skipLlm: options?['skipLlm'] == true);
      case YouTubeVideoStatus.notFound:
        return _failure(ImportErrorCode.videoNotFound);
      case YouTubeVideoStatus.rateLimited:
        return _failure(ImportErrorCode.rateLimited);
      case YouTubeVideoStatus.guestLimit:
        await guest?.recordLimitReached();
        return _failure(ImportErrorCode.rateLimited);
      case YouTubeVideoStatus.noAnswer:
        return _failure(
          await _hasNetwork()
              ? ImportErrorCode.youtubeUnavailable
              : ImportErrorCode.network,
        );
      case YouTubeVideoStatus.quota:
      case YouTubeVideoStatus.unavailable:
        return _failure(ImportErrorCode.youtubeUnavailable);
    }
  }

  Future<ImportResultV2> _read(
    YouTubeVideoText video,
    String url, {
    required bool skipLlm,
  }) async {
    final text = video.description;
    if (text.trim().isEmpty) return _screenshot(url);
    final title = titleOf(video.title);

    final byRules = await _rules.readUnstored(
      text,
      title: title,
      sourceUrl: url,
    );
    if (byRules != null) {
      return _success(byRules, tier: 1, method: 'description-rules');
    }

    // Tried before the AI, and before a rules read of a text that says the
    // whole recipe is on the page: [CaptionRulesReader] refuses such a text.
    final link = RecipeLinkFinder.find(text);
    if (link != null) {
      final page = await _recipeAt(link.url);
      if (page != null) {
        return _success(page, tier: 2, method: 'description-link');
      }
    }

    final listed = CaptionRulesReader.listsIngredients(text);
    if (listed) {
      final own = await _rules.readUnstored(
        text,
        title: title,
        sourceUrl: url,
        bar: CaptionBar.pageUnread,
      );
      if (own != null) {
        return _success(own, tier: 1, method: 'description-rules');
      }
    }

    // What this text holds is a part of a recipe that is somewhere else. The
    // AI would present the part as the whole.
    if (skipLlm ||
        !CaptionRulesReader.mayHoldRecipe('${video.title}\n$text') ||
        RecipeLinkFinder.saysRecipeIsElsewhere(text) && !listed) {
      return _screenshot(url);
    }
    final answer = await _readWithAi(PostTextCleaner.clean(text), title, url);
    final notRead = answer is ImportNeedsScreenshot ? answer.aiNotRead : null;
    if (notRead == null) return answer;
    final part = await _rules.readUnstored(
      text,
      title: title,
      sourceUrl: url,
      bar: CaptionBar.aiUnread,
    );
    return part == null
        ? answer
        : _success(
            part,
            tier: 1,
            method: 'description-rules-part',
            notRead: notRead,
          );
  }

  Future<Recipe?> _recipeAt(String page) async {
    try {
      final result = await _importPage(page);
      return CaptionRulesReader.foundRecipe(result) ? result.recipe : null;
    } catch (e) {
      // The error can hold the address, which is part of the description.
      AppLogger.debug(
        'YouTubeImportStrategy: linked page not read (${e.runtimeType})',
      );
      return null;
    }
  }

  Future<ImportResultV2> _readWithAi(
    String text,
    String title,
    String url,
  ) async {
    if (text.trim().length < _minAiChars) return _screenshot(url);
    final ImportResultV2 answer;
    try {
      answer = await _llmService.extractFromPostText('$title\n\n$text', url);
    } catch (e) {
      AppLogger.warning(
        'YouTubeImportStrategy: AI step failed (${e.runtimeType})',
      );
      return _screenshot(url, notRead: AiNotRead.unavailable);
    }
    if (answer is! ImportSuccess ||
        !CaptionRulesReader.namesIngredients(answer.recipe)) {
      return _screenshot(
        url,
        llmUse: answer.llmUse,
        notRead: answer is ImportFailure ? answer.aiNotRead : null,
      );
    }
    return _success(
      CaptionRulesReader.linkedOnly(answer.recipe, title, url),
      tier: 3,
      method: 'description-llm',
      llmUse: answer.llmUse,
    );
  }

  static final _hashtag = RegExp(r'#[\wåäöéü]+', caseSensitive: false);

  // A Short's title can go on with the whole recipe.
  static final _listInTitle = RegExp(
    r'(?<=\S)\s*[-–—|:]*\s*(?<!\d\s)(?:ingrediens(?:er)?|ingredients)\s*(?::|[-–]?\s*\d).*$',
    caseSensitive: false,
    dotAll: true,
  );

  // "Amerikanska pannkakor | Receptet du behöver!", "Chokladbollar -
  // recept på hur de blir perfekta": what follows talks to the viewer.
  // Any other tail, or one that names a food, may be the dish itself.
  static final _sloganInTitle = RegExp(
    r'(?<=[a-zåäöé]{3}[^|]*)(?:\s+\|(?=.*\s(?:recept|receptet|du|jag|vi)(?![a-zåäöé]))\s.*'
    r'|\s+[-–—]\s+recept(?:et)?(?:\s.*)?)$',
    caseSensitive: false,
    dotAll: true,
  );

  /// The recipe's title from the video's. Never a line of the description.
  @visibleForTesting
  static String titleOf(String videoTitle) {
    final untagged = videoTitle
        .replaceAll(_hashtag, '')
        .replaceFirst(_listInTitle, '')
        .replaceFirstMapped(
          _sloganInTitle,
          (m) => PostFoodWords.namesFood(m[0]!) ? m[0]! : '',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final title = untagged.isEmpty
        ? videoTitle.replaceAll('#', '').trim()
        : untagged;
    final cleaned = RecipeTitlePicker.cleanedTitle(title);
    return PostTextCleaner.cleanTitle(cleaned.isEmpty ? title : cleaned);
  }

  static ImportSuccess _success(
    Recipe recipe, {
    required int tier,
    required String method,
    Map<String, dynamic> llmUse = const {},
    AiNotRead? notRead,
  }) => ImportSuccess(
    recipe: recipe,
    confidence: 0.6,
    pipeline: 'youtube',
    tier: tier,
    method: method,
    usedLlm: llmUse['usedLlm'] == true,
    requiresReview: true,
    metadata: {
      ...llmUse,
      ...?notRead?.asMetadata,
      'successfulTier': llmUse.isEmpty ? 'RuleBased' : 'LLM',
    },
  );

  static ImportNeedsScreenshot _screenshot(
    String url, {
    Map<String, dynamic> llmUse = const {},
    AiNotRead? notRead,
  }) => ImportNeedsScreenshot(
    platform: 'YouTube',
    url: url,
    message: AppLocale.current.youtubeNoRecipeTitle,
    usedLlm: llmUse['usedLlm'] == true,
    llmCost: (llmUse['llmCost'] as num?)?.toDouble(),
    aiNotRead: notRead,
  );

  static ImportFailure _failure(ImportErrorCode code, [String? message]) =>
      ImportFailure(
        message: message ?? code.swedishMessage,
        errorCode: code,
        pipeline: 'youtube',
      );
}
