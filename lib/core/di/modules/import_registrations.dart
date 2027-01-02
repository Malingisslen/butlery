/// BUT-1508: what the import manager and the URL import reach for, handed to
/// them by `ContentModule` as lookups on the container the user signed in
/// under.
library;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;

import 'package:butlery/models/account/user_consent.dart';
import 'package:butlery/services/account/ai_reading_no_store.dart';
import 'package:butlery/services/account/consent_service.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/extraction/web_scraper.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/guest/guest_import_session.dart';
import 'package:butlery/services/guest/guest_status.dart';
import 'package:butlery/services/import/models/ai_not_read.dart';
import 'package:butlery/services/import/caption_rules_reader.dart';
import 'package:butlery/services/import/import_links.dart';
import 'package:butlery/services/import/import_rate_limiter.dart';
import 'package:butlery/services/import/import_strategy.dart';
import 'package:butlery/services/import/llm/llm_enhancement_service.dart';
import 'package:butlery/services/import/page_lines/left_out_food.dart';
import 'package:butlery/services/import/page_lines/page_lines_reading.dart';
import 'package:butlery/services/import/pasted_text_ai_strategy.dart';
import 'package:butlery/services/import/pipelines/instagram_pipeline.dart';
import 'package:butlery/services/import/pipelines/instagram_post_page.dart';
import 'package:butlery/services/import/pipelines/tiktok_pipeline.dart';
import 'package:butlery/services/import/text_import_strategy.dart';
import 'package:butlery/services/import/url_import_strategy.dart';
import 'package:butlery/services/import/youtube/youtube_import_strategy.dart';
import 'package:butlery/services/parsing/cache/parsed_recipe_cache.dart';
import 'package:butlery/services/parsing/ingredient_parsing_strategy.dart';
import 'package:butlery/services/parsing/recipe_parser_service.dart';
import 'package:butlery/services/tagging/tagging_service.dart';

abstract final class ImportRegistrations {
  static ImportLinks links(GetIt container) => ImportLinks(
    youtube: () => container<YouTubeImportStrategy>(),
    tiktok: () => container<TikTokPipeline>(),
    instagram: () => container<InstagramPipeline>(),
    rateLimiter: () => container<ImportRateLimiter>(),
    tagging: () => container<TaggingService>(),
    analytics: () => _ifRegistered<AnalyticsService>(container),
    httpClient: () => _ifRegistered<http.Client>(container),
    recipeParser: () => container<RecipeParserService>(),
    parsedRecipeCache: () => _ifRegistered<ParsedRecipeCache>(container),
    llmEnhancement: () => container<LlmEnhancementService>(),
    ingredientStrategy: () =>
        _ifRegistered<IngredientParsingStrategy>(container),
    pageLines: () => _pageLines(container),
    aiReadingNo: () => _ifRegistered<AiReadingNoStore>(container),
    whyNoAi: () => _whyNoAi(container),
  );

  /// Null while `enable_ai_page_lines` is off, and then a link is read as it
  /// was before the page-line question existed.
  static PageLinesReading? _pageLines(GetIt container) {
    final flags = _ifRegistered<FeatureFlagService>(container);
    if (flags == null || !flags.isEnabled(FeatureFlags.enableAiPageLines)) {
      return null;
    }
    return PageLinesReading(
      llmEnhancement: () => container<LlmEnhancementService>(),
      whyNoAi: () => _whyNoAi(container),
      saidNo: () => container<AiReadingNoStore>().saidNo(),
      allergensOf: allergensThrough(
        (recipe) => container<TaggingService>().readTags(recipe),
      ),
    );
  }

  /// The text read that YouTube, TikTok and Instagram try before any AI.
  static CaptionRulesReader captionRules(GetIt container) => CaptionRulesReader(
    text: TextImportStrategy(
      ingredientStrategy: links(container).ingredientStrategy,
      parsedRecipeCache: links(container).parsedRecipeCache,
    ),
    splitsRunTogether: () => container<FeatureFlagService>().isEnabled(
      FeatureFlags.enableOwnTextSplit,
    ),
  );

  /// Null when the user has consented to AI and has AI imports left. A guest
  /// with none left is not sent on to a refusal from the server, which would
  /// open the account sheet over an import that works without AI.
  static Future<AiNotRead?> _whyNoAi(GetIt container) async {
    if (container<AuthService>().isGuest) {
      final session = container<GuestImportSession>();
      await session.load();
      // Not asked for a consent that would buy nothing.
      if (session.remaining <= 0) return AiNotRead.quotaUsed;
    }
    final consented = await container<ConsentService>().hasConsent(
      ConsentPurpose.aiProcessing,
    );
    return consented ? null : AiNotRead.consentMissing;
  }

  /// The AI read of pasted text the rules found few ingredients in.
  static PastedTextAiStrategy pastedTextAi(GetIt container) =>
      PastedTextAiStrategy(
        llmEnhancement: links(container).llmEnhancement,
        whyNoAi: () => _whyNoAi(container),
      );

  /// The recipe page a YouTube description links to, read like any other
  /// link but never with AI: the video's import has its own AI step.
  ///
  /// A stranger chose the address, so it is only fetched over HTTP, where
  /// every redirect is checked. The headless browser would run the page's
  /// scripts and follow them anywhere.
  static Future<ImportResult> Function(String url) linkedPage(
    GetIt container, {
    @visibleForTesting WebScraper Function()? webScraperFactory,
  }) {
    UrlImportStrategy? pages;
    return (url) {
      final to = links(container);
      final strategy = pages ??= UrlImportStrategy(
        httpClient: to.httpClient(),
        recipeParser: to.recipeParser,
        parsedRecipeCache: to.parsedRecipeCache,
        ingredientStrategy: to.ingredientStrategy,
        webScraperFactory: webScraperFactory,
      );
      return strategy.import(
        url,
        options: const {
          'skipLlm': true,
          UrlImportStrategy.plainHttpOnlyOption: true,
        },
      );
    };
  }

  /// An Instagram post's page, loaded in a headless browser. A new browser
  /// each time, since one cannot be used again once it is disposed.
  static Future<String?> Function(String url) instagramPage({
    @visibleForTesting WebScraper Function()? webScraperFactory,
  }) => (url) async {
    final browser = webScraperFactory?.call() ?? WebScraper();
    try {
      return await browser.fetchInstagramPage(
        url,
        isLoaded: InstagramPostPage.isLoaded,
      );
    } finally {
      browser.dispose();
    }
  };

  /// The guest's session while the signed-in user is a guest, else null.
  static GuestImportSession? guestSession(GetIt container) =>
      container<AuthService>().isGuest ? container<GuestImportSession>() : null;

  static T? _ifRegistered<T extends Object>(GetIt container) =>
      container.isRegistered<T>() ? container<T>() : null;
}
