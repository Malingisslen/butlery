import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:clock/clock.dart';
import 'package:uuid/uuid.dart';
import 'package:http/http.dart' as http;
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe/source_artefact.dart';
import 'package:butlery/services/parsing/ingredient_parsing_strategy.dart';
import 'package:butlery/services/import/import_strategy.dart';
import 'package:butlery/services/import/import_cancel.dart';
import 'package:butlery/services/import/llm/llm_enhancement_service.dart';
import 'package:butlery/services/import/models/import_result_v2.dart';
import 'package:butlery/services/import/text_import_strategy.dart';
import 'package:butlery/services/extraction/bot_challenge_page.dart';
import 'package:butlery/services/extraction/web_scraper.dart';
import 'package:butlery/services/extraction/site_parsers/site_parser_registry.dart';
import 'package:butlery/services/parsing/recipe_parser_service.dart';
import 'package:butlery/services/parsing/cache/parsed_recipe_cache.dart';
import 'package:butlery/services/parsing/feedback/import_correction_snapshot.dart';
import 'package:butlery/models/parsing/parse_metadata.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:butlery/utils/recipe_scraper.dart';

import 'package:butlery/services/import/extractors/schema_org_recipe_extractor.dart';
import 'package:butlery/services/import/utilities/html_utilities.dart';
import 'package:butlery/services/import/heuristics/ingredient_line_detector.dart';
import 'package:butlery/services/import/parsers/recipe_evidence.dart';
import 'package:butlery/services/parsing/recipe_page_content.dart';
import 'package:butlery/services/parsing/sanitizers/html_sanitizer.dart';
import 'package:butlery/services/import/fetchers/http_content_fetcher.dart';
import 'package:butlery/services/import/fallbacks/llm_extraction_fallback.dart';
import 'package:butlery/services/import/source_text_capture.dart';
import 'package:butlery/services/import/recipe_title_picker.dart';
import 'package:butlery/services/import/step_splitter.dart';
import 'package:butlery/services/import/youtube/youtube_link.dart';

/// Imports recipes from web URLs using multi-tier extraction (structured data, scraping, LLM fallback).
class UrlImportStrategy extends ImportStrategy with ImportValidationMixin {
  /// Reads the page without the headless browser.
  static const plainHttpOnlyOption = 'plainHttpOnly';

  static const _uuid = Uuid();

  final HttpContentFetcher _fetcher;
  final LlmExtractionFallback _llmFallback;
  RecipeParserService? _parserService;
  final RecipeParserService? Function() _lookUpParser;
  final ParsedRecipeCache? Function() _lookUpParsedRecipeCache;

  UrlImportStrategy({
    http.Client? httpClient,
    RecipeParserService? Function() recipeParser = _noParser,
    ParsedRecipeCache? Function() parsedRecipeCache = _noCache,
    LlmEnhancementService? Function() llmEnhancement = _noLlm,
    IngredientParsingStrategy? Function() ingredientStrategy = _noIngredients,
    WebScraper Function()? webScraperFactory,
    // BUT-1078: forward a DNS lookup seam to HttpContentFetcher so the
    // DNS-rebinding gate can be driven end-to-end in tests (e.g. a hostname
    // that resolves to 127.0.0.1). Defaults to InternetAddress.lookup in
    // HttpContentFetcher when null.
    Future<List<InternetAddress>> Function(String host)? dnsLookup,
  }) : _fetcher = HttpContentFetcher(
         httpClient: httpClient,
         webScraperFactory: webScraperFactory,
         dnsLookup: dnsLookup,
       ),
       _llmFallback = LlmExtractionFallback(llmEnhancement: llmEnhancement),
       _lookUpParser = recipeParser,
       _lookUpParsedRecipeCache = parsedRecipeCache,
       _lookUpIngredients = ingredientStrategy;

  static RecipeParserService? _noParser() => null;
  static ParsedRecipeCache? _noCache() => null;
  static LlmEnhancementService? _noLlm() => null;
  static IngredientParsingStrategy? _noIngredients() => null;

  final IngredientParsingStrategy? Function() _lookUpIngredients;

  @visibleForTesting
  TextImportStrategy newTextStrategy() => _newTextStrategy();

  TextImportStrategy _newTextStrategy() => TextImportStrategy(
    ingredientStrategy: _lookUpIngredients,
    parsedRecipeCache: _lookUpParsedRecipeCache,
  );

  RecipeParserService? get _recipeParser {
    if (_parserService != null) return _parserService;
    try {
      _parserService = _lookUpParser();
      return _parserService;
    } catch (e) {
      AppLogger.debug(
        'UrlImportStrategy: RecipeParserService not available: $e',
      );
      return null;
    }
  }

  @override
  String get strategyName => 'URL Import';

  @override
  String get description =>
      'Import recipes from web URLs (recipe sites, blogs, social media)';

  @override
  String get inputExample => 'https://www.ica.se/recept/pannkakor-123';

  @override
  bool canHandle(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return false;

    try {
      final uri = Uri.parse(trimmed);
      return uri.hasScheme &&
          (uri.scheme == 'http' || uri.scheme == 'https') &&
          uri.hasAuthority &&
          uri.host.isNotEmpty &&
          !HttpContentFetcher.isBlockedHost(uri.host) &&
          !YouTubeLink.isYouTube(trimmed);
    } catch (e) {
      return false;
    }
  }

  @override
  bool validateInput(String input) => canHandle(input);

  // YouTube's terms forbid reading its pages, and a recipe made here would
  // keep the page's text. A caller can reach [import] without [canHandle].
  ImportResult _youTubeRefused() => ImportResult.failure(
    ImportErrorCode.platformBlocked.swedishMessage,
    errorCode: ImportErrorCode.platformBlocked,
    metadata: {'strategy': strategyName},
  );

  static final _youTubePage = RegExp(
    r'''<link[^>]{1,200}rel=["']?canonical["']?[^>]{1,200}href=["']https?://(?:www\.|m\.)?(?:youtube\.com|youtu\.be)/|'''
    r'''<meta[^>]{1,200}property=["']?og:site_name["']?[^>]{1,200}content=["']YouTube["']''',
    caseSensitive: false,
  );

  /// Every tier that answers with a recipe carries the page text it read as
  /// `pageText`; the recipe keeps it, captured, so the owner can compare the
  /// recipe with its original.
  @override
  Future<ImportResult> import(
    String input, {
    Map<String, dynamic>? options,
  }) async {
    final result = await _importFromPage(input, options);
    final read = result.recipe;
    if (read == null) return result;
    final cleanTitle = RecipeTitlePicker.withoutSiteName(
      RecipeTitlePicker.cleanedTitle(read.title),
      input,
    );
    final recipe = recipeWithStepsSplit(
      cleanTitle == read.title ? read : read.copyWith(title: cleanTitle),
    );
    final pageText = result.metadata?['pageText'];
    final sourceText = pageText is String ? captureSourceText(pageText) : null;
    if (sourceText == null) {
      return identical(recipe, read) ? result : result.withRecipe(recipe);
    }
    return result.withRecipe(recipe.copyWith(sourceText: sourceText));
  }

  Future<ImportResult> _importFromPage(
    String input,
    Map<String, dynamic>? options,
  ) async {
    try {
      final url = input.trim();
      if (YouTubeLink.isYouTube(url)) return _youTubeRefused();
      final domain = _extractDomain(url);

      // Fetch HTML — try simple HTTP first
      final onScreen = options?[ImportStrategy.pageHtmlOption];
      final httpFetch = onScreen is String
          ? HtmlFetch.ok(onScreen)
          : await _fetcher.fetchHtml(url);
      final httpHtml = httpFetch.html;
      AppLogger.debug(
        'UrlImportStrategy: HTTP fetch for $domain → ${httpHtml == null ? "null" : "${httpHtml.length} chars"}',
      );

      if (ImportCancel.requested) return _cancelled();

      // A page can be YouTube's without the address saying so.
      if (httpHtml != null && _youTubePage.hasMatch(httpHtml)) {
        return _youTubeRefused();
      }

      // BUT-1650: a below-threshold enhanced parse (real ingredients but weak
      // overall) is held here as a floor rather than shipped immediately, so the
      // cascade — crucially the Tier 6 LLM escalation — still gets to produce a
      // cleaner recipe. If nothing beats it, the held parse is returned at the
      // end (never a regression: the old code shipped exactly this parse).
      ImportResult? belowThresholdEnhanced;

      // A fetch that failed for want of a connection ends here: no tier below
      // can read a page the phone cannot reach.
      if (httpHtml == null &&
          httpFetch.lostConnection &&
          !await _fetcher.hasNetwork()) {
        return ImportResult.failure(
          'No internet connection.',
          errorCode: ImportErrorCode.network,
          metadata: {'strategy': strategyName, 'url': url},
        );
      }

      // Before any other tier: the headless browser would follow the same
      // address to where the check just stopped.
      if (httpFetch.refused) {
        return httpFetch.leadsToYouTube
            ? _youTubeRefused()
            : _createFailureResult(url, null, httpFetch);
      }

      // Tier 1: Enhanced parser on HTTP HTML
      final parserOutcome = await _tryEnhancedParser(url, httpHtml, options);
      if (parserOutcome != null) {
        final read = _readFrom(
          _withPageImage(parserOutcome.result, httpHtml, url),
          httpHtml,
        );
        if (parserOutcome.quality >= defaultQualityThreshold) return read;
        belowThresholdEnhanced ??= read;
      }

      // Tier 2: Structured data on HTTP HTML
      if (httpHtml != null) {
        final structuredResult = _tryStructuredExtraction(httpHtml, url);
        if (structuredResult != null) {
          final read = _atTier(
            _readFrom(structuredResult, httpHtml),
            'StructuredExtraction',
          );
          if (_hasIngredients(read)) return read;
          belowThresholdEnhanced ??= read;
        }
      }

      // Tier 3: Headless browser HTML — retry parser + structured extraction
      // Covers JS-rendered pages and sites blocking simple HTTP
      final mayBrowse = options?[plainHttpOnlyOption] != true;
      // Loaded once: the text tier below reads the same load.
      final page = mayBrowse ? await _fetcher.tryWebPage(url) : null;
      if (ImportCancel.requested) return _cancelled();
      final scraperHtml = page?.html;
      AppLogger.debug(
        'UrlImportStrategy: WebScraper HTML for $domain → ${scraperHtml == null ? "null" : "${scraperHtml.length} chars"}',
      );
      if (scraperHtml != null && _youTubePage.hasMatch(scraperHtml)) {
        return _youTubeRefused();
      }
      // A robot check holds no recipe, and Tier 4 would read the blog text
      // around it as one.
      final challenged = isBotChallengePage(
        (scraperHtml ?? httpHtml).orEmpty(),
      );
      if (challenged) {
        return belowThresholdEnhanced ??
            _createFailureResult(url, scraperHtml ?? httpHtml, httpFetch);
      }
      if (scraperHtml != null) {
        // BUT-1650: same quality gate for the scraper-HTML enhanced parse — a
        // JS-rendered page can beat the HTTP parse, but a still-weak result is
        // held, not shipped, so the LLM escalation runs.
        final scraperParserOutcome = await _tryEnhancedParser(
          url,
          scraperHtml,
          options,
        );
        if (scraperParserOutcome != null) {
          final read = _readFrom(
            _withPageImage(scraperParserOutcome.result, scraperHtml, url),
            scraperHtml,
          );
          if (scraperParserOutcome.quality >= defaultQualityThreshold) {
            return read;
          }
          belowThresholdEnhanced ??= read;
        }

        final scraperStructuredResult = _tryStructuredExtraction(
          scraperHtml,
          url,
        );
        if (scraperStructuredResult != null) {
          final read = _atTier(
            _readFrom(scraperStructuredResult, scraperHtml),
            'StructuredExtraction',
          );
          if (_hasIngredients(read)) return read;
          belowThresholdEnhanced ??= read;
        }
      }

      // Use best available HTML for remaining tiers
      final bestHtml = scraperHtml ?? httpHtml;
      final post = bestHtml != null && bestHtml.length > 100
          ? recipePostHtml(bestHtml) ?? readRecipePage(bestHtml).html
          : null;
      // Tiers 5 and 6 read the same text: the page with its markup stripped.
      // On a blog, only the post, and never what could be told apart from the
      // recipe.
      final pageText = bestHtml != null && bestHtml.length > 100
          ? HtmlSanitizer.stripToPlainText(post ?? bestHtml)
          : null;

      // Tier 5: HTML text parse
      Future<ImportResult?> readHtmlText() async {
        if (bestHtml == null || pageText == null) return null;
        final textResult = await _tryHtmlTextParse(bestHtml, pageText, url);
        return textResult == null
            ? null
            : _atTier(
                _withPageImage(
                  textResult.withMetadata({'pageText': pageText}),
                  bestHtml,
                  url,
                ),
                'HtmlTextParse',
              );
      }

      // What the page shows holds its other articles too, so a recipe that
      // could be told apart from them is read first.
      if (post != null) {
        final postResult = await readHtmlText();
        if (postResult != null) return postResult;
      }

      // Tier 4: Web scraper text extraction fallback
      final shownText = page?.text;
      final scraperResult = shownText != null && shownText.isNotEmpty
          ? await _tryShownText(url, shownText)
          : null;
      if (scraperResult != null) {
        return _atTier(
          _withPageImage(scraperResult, bestHtml, url),
          'WebScraper',
        );
      }

      if (post == null) {
        final textResult = await readHtmlText();
        if (textResult != null) return textResult;
      }

      // Tier 6: LLM extraction, unless the user chose to go on without AI.
      var llm = LlmFallbackOutcome.none;
      // The server refuses shorter text, and three refusals in a row pause all
      // AI calls. A page that strips to almost nothing is not sent.
      if (ImportCancel.requested) return _cancelled();
      if (pageText != null &&
          pageText.trim().length >= 20 &&
          options?['skipLlm'] != true) {
        llm = await _llmFallback.tryExtraction(pageText, url, strategyName);
        final llmResult = llm.result;
        if (llmResult != null) {
          return _atTier(
            _withPageImage(
              llmResult.withMetadata({'pageText': pageText}),
              bestHtml,
              url,
            ),
            'LLM',
          );
        }
      }
      // A call that found nothing was still paid for: whatever answers the
      // import from here carries its cost.
      ImportResult paid(ImportResult r) =>
          llm.llmUse.isEmpty ? r : r.withMetadata(llm.llmUse);
      // Only a page that gave no recipe says that AI could not read it.
      ImportResult unread(ImportResult r) =>
          paid(r).withMetadata({...?llm.notRead?.asMetadata});

      // BUT-1650: no tier beat the held below-threshold enhanced parse (the
      // Tier 6 LLM included) — return it as the floor rather than dropping to
      // user-assist/failure. It carries real parsed structure, so it is a
      // better outcome than Tier 7 for the user.
      if (belowThresholdEnhanced != null) {
        return paid(belowThresholdEnhanced);
      }

      // Tier 7: User-assisted import
      if (bestHtml != null && bestHtml.length > 100) {
        final assistedResult = _createUserAssistedResult(bestHtml, url);
        if (assistedResult != null) {
          return unread(_atTier(assistedResult, 'UserAssisted'));
        }
      }

      return unread(_createFailureResult(url, bestHtml, httpFetch));
    } catch (e) {
      AppLogger.error('URL import failed', e);
      return ImportResult.failure(
        'Could not import recipe from URL. Please try again.',
        errorCode: ImportErrorCode.parsingFailed,
        metadata: {
          'strategy': strategyName,
        },
      );
    }
  }

  /// Runs the multi-tier enhanced parser (LLM disabled — BUT-1476) and returns
  /// both the converted [ImportResult] and the parse's [overallQuality] so the
  /// caller can quality-gate it (BUT-1650). Null when the parser is unavailable
  /// or produced no recipe.
  Future<({ImportResult result, double quality})?> _tryEnhancedParser(
    String url,
    String? htmlContent,
    Map<String, dynamic>? options,
  ) async {
    final parser = _recipeParser;
    if (parser == null || htmlContent == null) return null;

    // BUT-1476: disable the parser's own LLM tier here so a failed URL import
    // has a SINGLE Gemini escalation owner — the Tier 6 LlmExtractionFallback in
    // import(). _tryEnhancedParser runs up to twice per import (HTTP HTML, then
    // scraper HTML); left enabled, its internal LlmTier could fire Gemini on
    // each pass and the Tier 6 fallback a third time — up to 3 full LLM calls
    // for one failed import. The cheaper structured/scraper tiers still run;
    // only the LLM escalation is funnelled to one point.
    final parseResult = await parser.parseFromUrl(
      url: url,
      htmlContent: htmlContent,
      useLlm: false,
      // The page is fetched anyway, and a kept parse gives back what an older
      // version of the app read (BUT-2609).
      useCache: false,
    );
    if (!parseResult.success || parseResult.recipe == null) return null;

    AppLogger.info(
      'UrlImportStrategy: Enhanced parser extracted "${parseResult.recipe!.title.value}"',
    );
    return (
      result: _convertParsedRecipeToImportResult(parseResult, url),
      quality: parseResult.recipe!.overallQuality,
    );
  }

  /// Some sites leave the rows out of their recipe data and show them on the
  /// page only, so the tiers that read the page get their turn.
  static bool _hasIngredients(ImportResult result) =>
      result.recipe?.core.ingredients.isNotEmpty ?? false;

  ImportResult? _tryStructuredExtraction(String html, String url) {
    final siteParser = SiteParserRegistry.getParser(url);

    Map<String, dynamic>? recipeData;
    String extractionMethod;
    String? siteParserDomain;

    if (siteParser != null) {
      recipeData = siteParser.parseRecipe(html);
      extractionMethod = 'site_specific';
      siteParserDomain = siteParser.domain;
    } else {
      recipeData = extractRecipeFromHtml(html);
      extractionMethod = 'schema.org';
    }

    if (recipeData == null) return null;

    final recipe = SchemaOrgRecipeExtractor.createRecipe(recipeData, url);
    return ImportResult.success(
      recipe,
      metadata: {
        'strategy': strategyName,
        'extraction_method': extractionMethod,
        'data_format': recipeData['@type'] ?? 'Recipe',
        'url': url,
        'site_parser': ?siteParserDomain,
      },
    );
  }

  ImportResult _cancelled() => ImportResult.failure(
    'Import cancelled.',
    metadata: {'strategy': strategyName},
  );

  /// Reads the text the loaded page showed.
  Future<ImportResult?> _tryShownText(
    String url,
    String webScraperResult,
  ) async {
    final textStrategy = _newTextStrategy();
    final textResult = await textStrategy.import(webScraperResult);

    if (!textResult.isSuccess || textResult.recipe == null) return null;
    // The same gate as Tier 5: shipping a page that holds no recipe here
    // would stop the LLM tier from ever seeing it.
    final parsed = textResult.recipe!;
    if (!RecipeEvidence.holds(
      pageText: webScraperResult,
      ingredients: parsed.core.ingredients,
      steps: parsed.core.instructions,
    )) {
      return null;
    }

    final recipe = textResult.recipe!.copyWith(
      sourceUrl: url,
      sourceArtefact: SourceArtefact(
        type: SourceArtefactType.url,
        payload: url,
        fetchedAt: clock.now(),
      ),
    );
    // BUT-1469: the inner TextImportStrategy already stored a correction
    // snapshot tagged ImportSource.text with no domain. Re-tag it url+domain
    // (same recipe id, last write wins) — mirrors the photo override — so
    // corrections from a URL never pollute the pasted-text training bucket and
    // keep their domain attribution for URL alias-learning.
    ImportCorrectionSnapshot.capture(
      recipe,
      source: ImportSource.url,
      domain: _extractDomain(url),
      cache: _lookUpParsedRecipeCache(),
    );
    return ImportResult.success(
      recipe,
      warnings: [
        ...?(textResult.warnings),
        'No structured data found - parsed as plain text',
      ],
      metadata: {
        'strategy': strategyName,
        'extraction_method': 'text_fallback',
        'url': url,
        'pageText': webScraperResult,
      },
    );
  }

  Future<ImportResult?> _tryHtmlTextParse(
    String html,
    String plainText,
    String url,
  ) async {
    if (plainText.length <= 100) return null;

    // BUT-1070: if the page has JSON-LD structured data but no Recipe @type,
    // it's almost certainly a news article / blog post the schema.org tier
    // already rejected. Surface a strong warning so the user understands
    // the result is unlikely to be a real recipe.
    final nonRecipeJsonLdDetected = hasOnlyNonRecipeJsonLd(html);

    final textStrategy = _newTextStrategy();
    final textResult = await textStrategy.import(plainText);

    if (!textResult.isSuccess || textResult.recipe == null) return null;

    // BUT-1077, BUT-2629: a page that holds no recipe falls through to the
    // LLM and user-assisted tiers instead of being saved as one.
    final r = textResult.recipe!;
    if (!RecipeEvidence.holds(
      pageText: plainText,
      ingredients: r.core.ingredients,
      steps: r.core.instructions,
    )) {
      return null;
    }

    final recipe = textResult.recipe!.copyWith(
      sourceUrl: url,
      sourceArtefact: SourceArtefact(
        type: SourceArtefactType.url,
        payload: url,
        fetchedAt: clock.now(),
      ),
    );
    // BUT-1469: re-tag the inner text snapshot as url+domain (see
    // _tryShownText) — same recipe id, last write wins.
    ImportCorrectionSnapshot.capture(
      recipe,
      source: ImportSource.url,
      domain: _extractDomain(url),
      cache: _lookUpParsedRecipeCache(),
    );
    return ImportResult.success(
      recipe,
      warnings: [
        if (nonRecipeJsonLdDetected)
          AppLocale.current.warningUrlImportNotARecipe,
        ...?(textResult.warnings),
        'Extracted from HTML text - quality may vary',
      ],
      metadata: {
        'strategy': strategyName,
        'extraction_method': 'html_text_parse',
        'url': url,
        // BUT-1076: was 3, now matches the Tier 5 source comment.
        'tier': 5,
      },
    );
  }

  /// BUT-1070: returns true when the HTML has at least one JSON-LD block with
  /// an `@type` and NONE of the discovered `@type` values match `Recipe`. Used
  /// to escalate the "this is probably a news article" signal in the
  /// text-fallback tier.
  @visibleForTesting
  bool hasOnlyNonRecipeJsonLd(String html) {
    // Reads the PARSED document, like `_extractJsonLd` does, so this signal
    // and the extraction it escalates cannot disagree about which blocks are
    // JSON-LD. A page whose `+` is entity-encoded HAS JSON-LD, and a matcher
    // blind to that reads it as a page with none, which flips this signal's
    // answer (BUT-2020/BUT-2037).
    final blocks = html_parser
        .parse(html)
        .querySelectorAll('script')
        .where((e) => isJsonLdMediaType(e.attributes['type']));

    var sawAnyType = false;
    var sawRecipe = false;

    for (final block in blocks) {
      final body = block.text.trim();
      if (body.isEmpty) continue;

      dynamic decoded;
      try {
        decoded = decodeJsonLd(body);
      } catch (_) {
        continue;
      }

      void inspect(dynamic node) {
        if (node is List) {
          for (final item in node) {
            inspect(item);
          }
        } else if (node is Map) {
          final type = node['@type'];
          if (type is String) {
            sawAnyType = true;
            if (type == 'Recipe') sawRecipe = true;
          } else if (type is List) {
            for (final t in type) {
              if (t is String) {
                sawAnyType = true;
                if (t == 'Recipe') sawRecipe = true;
              }
            }
          }
          // Walk @graph too — many sites nest items under it.
          final graph = node['@graph'];
          if (graph != null) inspect(graph);
        }
      }

      inspect(decoded);
    }

    return sawAnyType && !sawRecipe;
  }

  ImportResult? _createUserAssistedResult(String html, String url) {
    final plainText = HtmlSanitizer.stripToPlainText(html);
    if (plainText.length <= 50) return null;

    final suggestedTitle = HtmlUtilities.extractTitleFromHtml(html);
    final lines = plainText.split('\n');
    final likelyIngredients = IngredientLineDetector.findIngredientLines(lines);
    // BUT-2237: help is offered for a page that holds something to finish by
    // hand. A login form, or a page with no ingredient line at all, is a
    // failure with its own cause rather than a dead-end help screen.
    if (likelyIngredients.isEmpty || _loginForm.hasMatch(html)) return null;

    AppLogger.info('UrlImportStrategy: Returning for user-assisted import');
    return ImportResult.assistance(
      extractedText: plainText,
      suggestedTitle: suggestedTitle,
      likelyIngredientLines: likelyIngredients,
      // BUT-1076: tier was 5, now matches the Tier 7 source comment.
      metadata: {'strategy': strategyName, 'url': url, 'tier': 7},
    );
  }

  ImportResult _createFailureResult(
    String url,
    String? htmlResult,
    HtmlFetch httpFetch,
  ) {
    final code = failureCodeFor(htmlResult, httpFetch);
    return ImportResult.failure(
      switch (code) {
        ImportErrorCode.urlNotAccessible => 'Could not reach the page.',
        ImportErrorCode.platformBlocked => 'The page requires login.',
        ImportErrorCode.botCheck =>
          'The site blocked the app with a robot check.',
        _ => 'No recipe found on the page.',
      },
      errorCode: code,
      metadata: {
        'strategy': strategyName,
        'url': url,
        'html_fetched': htmlResult != null,
        'html_length': htmlResult?.length ?? 0,
        if (httpFetch.statusCode != null) 'http_status': httpFetch.statusCode,
      },
    );
  }

  /// Why every tier gave up. Only reached after tiers 1–7 all declined, so a
  /// page that WAS read held no structured recipe and no ingredient lines.
  @visibleForTesting
  static ImportErrorCode failureCodeFor(String? html, HtmlFetch httpFetch) {
    if (html != null && isBotChallengePage(html)) {
      return ImportErrorCode.botCheck;
    }
    if (html == null) {
      // Not 403: a site that turns the app away answers it too, and there is
      // no login to be had there.
      return httpFetch.statusCode == 401
          ? ImportErrorCode.platformBlocked
          : ImportErrorCode.urlNotAccessible;
    }
    return _loginForm.hasMatch(html)
        ? ImportErrorCode.platformBlocked
        : ImportErrorCode.noRecipeContent;
  }

  static final _loginForm = RegExp(
    r'''<input[^>]+type\s*=\s*["']?password''',
    caseSensitive: false,
  );

  String? _extractDomain(String url) {
    try {
      final uri = Uri.parse(url);
      return uri.host.replaceFirst(RegExp(r'^www\.'), '').toLowerCase();
    } catch (_) {
      return null;
    }
  }

  /// [result] carrying the text of the [html] its tier read, for the parser
  /// shadow comparison (ADR-0037). In memory only: `ImportManager` drops it
  /// before the result reaches its caller.
  static ImportResult _readFrom(ImportResult result, String? html) =>
      html == null
      ? result
      : result.withMetadata({'pageText': HtmlSanitizer.stripToPlainText(html)});

  /// The text tiers never see markup, so the page's og:image is read from the
  /// HTML here. A photo the tier already found is kept.
  static ImportResult _withPageImage(
    ImportResult result,
    String? html,
    String url,
  ) {
    final recipe = result.recipe;
    if (html == null || recipe == null || recipe.imageUrls.isNotEmpty) {
      return result;
    }
    final image = HtmlUtilities.extractPageImage(html, url);
    if (image == null) return result;
    return ImportResult.success(
      recipe.copyWith(imageUrls: [image]),
      warnings: result.warnings,
      metadata: result.metadata,
    );
  }

  /// Names the tier that answered, for the import's one parse event.
  static ImportResult _atTier(ImportResult result, String tier) =>
      result.withMetadata({'successfulTier': tier});

  ImportResult _convertParsedRecipeToImportResult(
    ParseResult parseResult,
    String url,
  ) {
    final parsed = parsedWithStepsSplit(parseResult.recipe!);
    final recipeId = _uuid.v4();

    // BUT-1469: key the correction-capture snapshot by recipe id (not sourceUrl)
    // so every import path shares one cache scheme. URL keeps its rich, genuine
    // ParsedRecipe here — the other strategies store a lighter snapshot.
    final cache = _lookUpParsedRecipeCache();
    if (cache != null) {
      cache.store(recipeId, parsed);
      AppLogger.debug(
        'Stored ParsedRecipe in cache for import correction: $recipeId',
      );
    }

    final parsedIngredients = parsed.ingredients.value;
    final ingredients =
        parsedIngredients?.map((i) => i.originalLine).toList() ?? [];
    final instructions = parsed.instructions.value ?? [];

    final recipe = Recipe(
      core: RecipeCore(
        id: recipeId,
        title: parsed.title.value ?? 'Imported Recipe',
        description: parsed.description.orEmpty(),
        ingredients: ingredients,
        // BUT-1216: persist the parser's structured form (amount/unit/name)
        // instead of discarding it — index-aligned with `ingredients`.
        structuredIngredients: parsedIngredients
            ?.map(RecipeIngredient.fromParsed)
            .toList(),
        instructions: instructions,
        portions: parsed.portions.value,
        yieldText: parsed.yieldText,
        timeMinutes: parsed.totalTime.value?.inMinutes,
        mealType: 'Middag',
        imageUrls: parsed.imageUrl != null ? [parsed.imageUrl!] : [],
        sourceUrl: url,
        sourceArtefact: SourceArtefact(
          type: SourceArtefactType.url,
          payload: url,
          fetchedAt: clock.now(),
        ),
        createdAt: clock.now(),
        updatedAt: clock.now(),
        createdBy: '',
      ),
      type: RecipeType.personal,
    );

    return ImportResult.success(
      recipe,
      metadata: {
        'strategy': strategyName,
        'extraction_method': 'enhanced_parser',
        'url': url,
        'tier': 'multi',
        'fromCache': parseResult.fromCache,
        'parseTime': parseResult.totalTime.inMilliseconds,
        'overallQuality': parsed.overallQuality,
        'parserVersion': parserVersion,
        'successfulTier': ?parseResult.tierResults
            .where((t) => t.success)
            .lastOrNull
            ?.tierName,
        'tierAttempts': [
          for (final t in parseResult.tierResults)
            {
              'tier': t.tierName,
              'success': t.success,
              'quality': t.quality,
              'durationMs': t.duration.inMilliseconds,
            },
        ],
        if (parseResult.unknownDomain) 'unknownDomain': true,
      },
    );
  }
}
