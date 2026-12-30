/// Unit tests for `UrlImportStrategy` — the recipe-import orchestrator.
///
/// Two layers covered:
///
/// 1) **canHandle / validateInput / SSRF gating** — pure logic. Pins:
///    - Only http/https schemes accepted; file://, javascript:, data:, mailto:,
///      ftp:// all rejected (SSRF / XSS surface).
///    - Empty / whitespace / missing-host / non-URL inputs rejected.
///    - Internal hosts (localhost, 127/8, 10/8, 172.16/12, 192.168/16,
///      169.254/16, 0.0.0.0, IPv6 ::1 / fc00::/7 / fe80::/10) rejected even
///      when wrapped in a valid HTTPS URL.
///
/// 2) **`import(url)` multi-tier orchestration** — uses the real
///    `UrlImportStrategy(httpClient: ...)` constructor with `MockClient`.
///    URLs use public-IP hosts (`http://8.8.8.8/...`) so that
///    `InternetAddress.lookup` short-circuits without touching DNS.
///
///    The parser (Tier 1), cache and LLM links default to nothing. We then
///    drive Tiers 2 / 5 / 7 / hard-failure through the HTTP response body.
///
///    Pins:
///    - JSON-LD recipe HTML → Tier 2 (schema.org) success with the right
///      `extraction_method` and recipe content carried through.
///    - Long unstructured HTML (no detectable ingredients/instructions) →
///      a `noRecipeContent` failure, never a low-quality Tier 5 success
///      (BUT-1077, BUT-2237).
///    - HTML with detectable recipe structure (ingredients OR instructions) →
///      Tier 5 success with `extraction_method=html_text_parse`.
///    - Tiny HTML body → hard failure carrying `html_fetched=true,
///      html_length=<N>` so the UI can explain "we fetched but found nothing."
///    - HTTP 4xx / 5xx → fetcher returns null → hard failure with
///      `html_fetched=false`.
///    - Non-http(s) scheme reaching `import()` (caller bypassed canHandle):
///      handled gracefully — failure result, no throw, no HTTP send.
///    - Whitespace around the URL is trimmed before fetching.
///    - JSON-LD with missing `recipeIngredient` still succeeds with empty
///      ingredients (extractor degrades; strategy must not crash).
///    - Exception during fetch is swallowed — failure result, no rethrow.
///
/// DNS-rebinding gate (BUT-1078):
///   - `UrlImportStrategy` now accepts a `dnsLookup` ctor seam forwarded to
///     `HttpContentFetcher`, so a hostname that passes the literal-IP SSRF
///     gate but RESOLVES to a private/loopback address can be driven
///     end-to-end. Pinned below: such a host is blocked pre-send.
///
/// Out of scope (no production seam to test cleanly):
///   - Tier 3/4 web-scraper paths (WebScraper requires `flutter_inappwebview`
///     platform code; the existing
///     `test/unit/services/extraction/web_scraper_test.dart` covers it).
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/models/nutrition_info.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/services/import/import_strategy.dart';
import 'package:butlery/services/import/url_import_strategy.dart';
import 'package:butlery/services/import/import_links.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/import/fallbacks/llm_extraction_fallback.dart';
import 'package:butlery/services/import/llm/llm_enhancement_service.dart';
import 'package:butlery/services/extraction/platform_detector.dart'
    show SourcePlatform;
import 'package:butlery/services/extraction/web_scraper.dart';
import 'package:butlery/services/unified/operations/personal_recipe_operations.dart';
import 'package:butlery/services/import/models/ai_not_read.dart';
import 'package:butlery/services/import/models/import_result_v2.dart';
import 'package:butlery/services/import/fetchers/http_content_fetcher.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/parsing/field_result.dart';
import 'package:butlery/models/parsing/parse_metadata.dart';
import 'package:butlery/models/parsing/parsed_ingredient.dart';
import 'package:butlery/models/parsing/parsed_recipe.dart';
import 'package:butlery/models/parsing/tier_result.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart'
    as app_provider;
import 'package:butlery/services/parsing/cache/parsed_recipe_cache.dart';
import 'package:butlery/services/parsing/feedback/import_correction_snapshot.dart';
import 'package:butlery/services/parsing/recipe_parser_service.dart';
import 'package:butlery/services/import/import_event.dart';
import 'package:butlery/services/import/pipelines/tiktok_pipeline.dart';
import 'package:butlery/services/parsing/parse_event_logger.dart';

/// Records every `parseFromUrl` call so the single-escalation contract
/// (BUT-1476) and the below-threshold fall-through (BUT-1650) can be asserted.
class _MockRecipeParserService extends Mock implements RecipeParserService {}

/// Helper to make ImportValidationMixin testable in isolation.
class _ValidationHelper with ImportValidationMixin {}

/// JSON-LD recipe HTML that the schema.org tier parses cleanly.
String _jsonLdRecipeHtml({
  String title = 'Pannkakor',
  List<String> ingredients = const [
    '3 ägg',
    '5 dl mjölk',
    '3 dl vetemjöl',
    '1 krm salt',
  ],
  List<String> instructions = const [
    'Vispa ihop ägg och mjölk.',
    'Tillsätt mjölet i en stråle.',
    'Stek pannkakor i smör.',
  ],
}) {
  final ingredientsJson = ingredients.map((e) => '"$e"').join(',');
  final instructionsJson = instructions.map((e) => '"$e"').join(',');
  return '''
<!doctype html>
<html lang="sv">
<head>
  <meta charset="utf-8">
  <title>$title</title>
  <script type="application/ld+json">
  {
    "@context": "https://schema.org",
    "@type": "Recipe",
    "name": "$title",
    "recipeIngredient": [$ingredientsJson],
    "recipeInstructions": [$instructionsJson],
    "recipeYield": "4"
  }
  </script>
</head>
<body><h1>$title</h1></body>
</html>
''';
}

/// Long, recipe-free prose.
String _unstructuredHtml() {
  return '''
<!doctype html>
<html><head><title>Random blog</title></head>
<body>
<article>
  <h1>An afternoon at the park</h1>
  <p>The leaves were turning amber and the children laughed under the
  oak tree while their parents watched from a bench, sipping coffee
  out of paper cups and discussing nothing in particular.</p>
  <p>It was the sort of afternoon that one remembers without quite
  knowing why, the kind of afternoon that lives in the corners of
  memory long after the trees have gone bare.</p>
</article>
</body>
</html>
''';
}

http.Response _htmlResponse(String body, {int status = 200}) {
  return http.Response(
    body,
    status,
    headers: {'content-type': 'text/html; charset=utf-8'},
  );
}

// What the strategy under test is linked to. A group sets the one it drives
// and puts a DIFFERENT instance in the locator, so a strategy that still looks
// there finds the wrong object and the group fails.
RecipeParserService? _linkedParser;
ParsedRecipeCache? _linkedCache;
LlmEnhancementService? _linkedLlm;

/// Build a strategy whose HTTP fetcher is driven by [responder]. URLs in the
/// tests use IP hosts (e.g. `http://8.8.8.8/recipe`) so `InternetAddress.lookup`
/// short-circuits without going to real DNS.
UrlImportStrategy _strategyWith(
  Future<http.Response> Function(http.Request req) responder,
) {
  final client = MockClient((req) async => responder(req));
  return UrlImportStrategy(
    httpClient: client,
    recipeParser: () => _linkedParser,
    parsedRecipeCache: () => _linkedCache,
    llmEnhancement: () => _linkedLlm,
  );
}

void main() {
  // -----------------------------------------------------------------------
  // canHandle / validateInput / SSRF gating
  // -----------------------------------------------------------------------
  group('UrlImportStrategy.canHandle (URL validation + SSRF gate)', () {
    late UrlImportStrategy strategy;

    setUp(() {
      strategy = UrlImportStrategy();
    });

    /// canHandle is the public gate the ImportManager uses to route inputs.
    /// It must accept plain http/https URLs with a real host.
    test('accepts http and https URLs with hosts', () {
      expect(strategy.canHandle('http://example.com/recipe'), isTrue);
      expect(strategy.canHandle('https://www.ica.se/recept/pannkakor'), isTrue);
      expect(
        strategy.canHandle('https://sub.domain.example.com:8080/x?y=z#a'),
        isTrue,
      );
    });

    /// validateInput must be a strict alias of canHandle — they're the same
    /// gate from the caller's perspective. A future refactor that splits
    /// them is the bug this test catches.
    test('validateInput is the same gate as canHandle', () {
      const cases = [
        'https://example.com',
        'file:///etc/passwd',
        '   ',
        'http://localhost/admin',
        'not-a-url',
      ];
      for (final input in cases) {
        expect(
          strategy.validateInput(input),
          strategy.canHandle(input),
          reason: 'validateInput and canHandle must agree for "$input"',
        );
      }
    });

    /// SSRF guard at the routing layer. canHandle must reject internal
    /// hosts so the ImportManager never even dispatches the import.
    /// Defence in depth — `HttpContentFetcher.fetchHtmlWithTimeout` also
    /// blocks.
    test('rejects URLs pointing at internal / private networks', () {
      const blockedUrls = [
        'http://localhost/x',
        'http://127.0.0.1/admin',
        'http://10.0.0.1/internal',
        'http://192.168.1.1/router',
        'http://172.16.5.5/svc',
        'http://169.254.169.254/latest/meta-data', // EC2 metadata
        'http://0.0.0.0/x',
        'http://[::1]/x',
      ];
      for (final url in blockedUrls) {
        expect(
          strategy.canHandle(url),
          isFalse,
          reason: 'SSRF gate must block $url at the canHandle layer',
        );
      }
    });

    /// Non-HTTP schemes must be rejected — `file://` would read local files,
    /// `data:` would inline content, `javascript:` would be XSS. Only
    /// http(s) is safe.
    test(
      'rejects non-http(s) schemes (file/data/javascript/ftp/mailto/ws)',
      () {
        const rejected = [
          'file:///etc/passwd',
          'file:///C:/Windows/System32/drivers/etc/hosts',
          'data:text/html,<script>alert(1)</script>',
          'javascript:alert(1)',
          'ftp://files.example.com/recipe.txt',
          'mailto:chef@example.com',
          'ws://example.com/socket',
        ];
        for (final url in rejected) {
          expect(
            strategy.canHandle(url),
            isFalse,
            reason: 'non-http scheme must be rejected: $url',
          );
        }
      },
    );

    /// Empty / whitespace / no-host inputs are not URLs and must be
    /// rejected before we spend any cycles on them.
    test('rejects empty, whitespace, and host-less inputs', () {
      expect(strategy.canHandle(''), isFalse);
      expect(strategy.canHandle('   '), isFalse);
      expect(strategy.canHandle('http://'), isFalse);
      expect(strategy.canHandle('https://'), isFalse);
      expect(strategy.canHandle('not-a-url'), isFalse);
    });

    /// canHandle must trim before parsing — URLs pasted from chat apps
    /// arrive with surrounding whitespace all the time.
    test('trims whitespace before parsing', () {
      expect(strategy.canHandle('  https://example.com/recipe  '), isTrue);
    });
  });

  // -----------------------------------------------------------------------
  // import(url) — multi-tier orchestration
  // -----------------------------------------------------------------------
  group('YouTube is never read as a web page (BUT-2609)', () {
    test(
      'its links are refused, asked first or not, without a fetch',
      () async {
        var fetched = 0;
        final strategy = _strategyWith((_) async {
          fetched++;
          return _htmlResponse(_jsonLdRecipeHtml());
        });
        for (final url in [
          'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
          'https://youtu.be/dQw4w9WgXcQ',
          'https://m.youtube.com/shorts/dQw4w9WgXcQ',
          'https://www.youtube.com/@kocken',
        ]) {
          expect(strategy.canHandle(url), isFalse, reason: url);
          expect(strategy.validateInput(url), isFalse, reason: url);
          final result = await strategy.import(url);
          expect(result.isSuccess, isFalse, reason: url);
          expect(result.errorCode, ImportErrorCode.platformBlocked);
        }
        expect(fetched, 0);
      },
    );

    test('a short link that lands on it is refused', () async {
      for (final mark in [
        '<link rel="canonical" href="https://www.youtube.com/watch?v=dQw4w9WgXcQ">',
        '<meta property="og:site_name" content="YouTube">',
      ]) {
        final strategy = _strategyWith(
          (_) async => _htmlResponse(
            _jsonLdRecipeHtml().replaceFirst('</title>', '</title>$mark'),
          ),
        );
        final result = await strategy.import('http://8.8.8.8/abc');
        expect(result.isSuccess, isFalse, reason: mark);
        expect(result.errorCode, ImportErrorCode.platformBlocked);
      }
    });

    test('a recipe page that shows a video from it is still read', () async {
      final strategy = _strategyWith(
        (_) async => _htmlResponse(
          _jsonLdRecipeHtml().replaceFirst(
            '<body>',
            '<body><iframe src="https://www.youtube.com/embed/dQw4w9WgXcQ">'
                '</iframe>',
          ),
        ),
      );
      final result = await strategy.import('http://8.8.8.8/recept');
      expect(result.isSuccess, isTrue);
    });
  });

  group('UrlImportStrategy.import (orchestration over real HTTP fetcher)', () {
    /// Happy path: Tier 2 fires because Tier 1 (`_recipeParser`) is null
    /// (no prod ServiceLocator) and the body has parseable JSON-LD.
    test('JSON-LD page → success with extraction_method=schema.org and recipe '
        'content carried through', () async {
      final strategy = _strategyWith((req) async {
        expect(req.url.toString(), 'http://8.8.8.8/recipe');
        return _htmlResponse(
          _jsonLdRecipeHtml(
            title: 'Köttbullar',
            ingredients: ['500 g köttfärs', '1 dl mjölk', '1 ägg'],
            instructions: ['Blanda.', 'Forma.', 'Stek.'],
          ),
        );
      });

      final result = await strategy.import('http://8.8.8.8/recipe');

      expect(
        result.isSuccess,
        isTrue,
        reason: 'JSON-LD recipe must yield a success result',
      );
      expect(result.recipe, isNotNull);
      expect(
        result.recipe!.core.title,
        'Köttbullar',
        reason: 'title must round-trip from the JSON-LD `name` field',
      );
      expect(
        result.recipe!.core.ingredients,
        containsAll(['500 g köttfärs', '1 dl mjölk', '1 ägg']),
      );
      expect(result.recipe!.core.instructions, hasLength(3));
      expect(result.recipe!.core.sourceUrl, 'http://8.8.8.8/recipe');
      expect(result.metadata?['strategy'], 'URL Import');
      expect(
        result.metadata?['extraction_method'],
        'schema.org',
        reason:
            'Tier 2 uses the schema.org extractor when Tier 1 is unavailable',
      );
      expect(result.metadata?['successfulTier'], 'StructuredExtraction');
      // The page as plain text, for the parser shadow comparison.
      final pageText = result.metadata?['pageText'] as String;
      expect(pageText, contains('Köttbullar'));
      expect(pageText, isNot(contains('<')));
      // The recipe keeps the page text so its owner can compare.
      final sourceText = result.recipe!.core.sourceText!;
      expect(sourceText, contains('Köttbullar'));
      expect(sourceText, isNot(contains('<')));
    });

    test('only the post is kept as the text of a blog page', () async {
      final result = await _strategyWith(
        (req) async => _htmlResponse(
          '<html><head><title>Linsgryta - Matbloggen</title></head><body>'
          '<h1>Linsgryta</h1><div class="entry-content">'
          '<p>Ingredienser</p><p>2 dl linser</p><p>1 gul lök</p>'
          '<p>4 dl vatten</p><p>Gör så här</p>'
          '<p>Skölj linserna i kallt vatten och låt dem rinna av.</p>'
          '<p>Koka linserna i vattnet i 20 minuter under lock.</p></div>'
          '<div class="etiketter">Vardagsmat Soppor</div></body></html>',
        ),
      ).import('http://8.8.8.8/recipe');

      final pageText = result.metadata?['pageText'] as String;
      expect(pageText, contains('2 dl linser'));
      expect(pageText, isNot(contains('Vardagsmat')));
    });

    /// BUT-1077: pure prose (no ingredients, no instructions detectable) must
    /// NOT produce a Tier 5 success — that would present a garbage recipe to
    /// the user. BUT-2237: with no ingredient line to finish by hand, Tier 7
    /// declines too, and the import fails with the cause "no recipe".
    test('unstructured prose HTML (no recipe structure) → noRecipeContent '
        'failure, NOT a Tier 5 low-quality success', () async {
      final strategy = _strategyWith(
        (req) async => _htmlResponse(_unstructuredHtml()),
      );

      final result = await strategy.import('http://8.8.8.8/blog');

      expect(result.isSuccess, isFalse);
      expect(result.needsAssistance, isFalse);
      expect(result.errorCode, ImportErrorCode.noRecipeContent);
      expect(result.metadata?.containsKey('pageText'), isFalse);
    });

    /// BUT-1077: Tier 5 quality gate passes when there IS actual recipe
    /// structure. A page with detectable ingredients or instructions must
    /// still succeed at Tier 5 with `extraction_method=html_text_parse`.
    test('HTML with detectable recipe structure reaches Tier 5 → success with '
        'html_text_parse + quality warning + sourceUrl set', () async {
      // This page has no JSON-LD but has clear ingredient lines with
      // Swedish measurement units that RecipeSectionDetector recognises.
      const recipeHtml = '''
<!doctype html>
<html><head><title>Pannkakor</title></head>
<body>
<h1>Pannkakor</h1>
<h2>Ingredienser</h2>
<ul>
  <li>3 ägg</li>
  <li>5 dl mjölk</li>
  <li>3 dl vetemjöl</li>
  <li>1 krm salt</li>
  <li>2 msk smör</li>
</ul>
<h2>Gör så här</h2>
<ol>
  <li>Vispa ihop ägg och mjölk i en bunke.</li>
  <li>Tillsätt vetemjöl och salt under omrörning tills smeten är slät.</li>
  <li>Hetta upp smör i en stekpanna och stek pannkakor på medelvärme.</li>
</ol>
</body>
</html>
''';

      final strategy = _strategyWith(
        (req) async => _htmlResponse(recipeHtml),
      );

      final result = await strategy.import('http://8.8.8.8/pannkakor');

      expect(
        result.isSuccess,
        isTrue,
        reason: 'page with ingredient/instruction structure must succeed',
      );
      expect(result.recipe, isNotNull);
      expect(
        result.recipe!.core.sourceUrl,
        'http://8.8.8.8/pannkakor',
        reason: 'Tier 5 must stamp the source URL onto the recipe',
      );
      expect(
        result.metadata?['extraction_method'],
        'html_text_parse',
      );
      expect(result.metadata?['tier'], 5);
      expect(result.metadata?['successfulTier'], 'HtmlTextParse');
      expect(result.metadata?['pageText'], contains('3 dl vetemjöl'));
      expect(result.recipe!.core.sourceText, contains('3 dl vetemjöl'));
      expect(result.recipe!.core.sourceText, isNot(contains('<')));
      expect(
        result.warnings,
        contains('Extracted from HTML text - quality may vary'),
        reason:
            'Tier 5 must warn the user that this is a low-quality extraction',
      );
    });

    /// The recipe keeps the page text scrubbed of personal details, while the
    /// raw `pageText` metadata stays untouched: the scrub happens in
    /// `UrlImportStrategy.import`, not upstream.
    test('page text with e-mail and phone → sourceText scrubbed, metadata '
        'pageText still raw', () async {
      const recipeHtml = '''
<!doctype html>
<html><head><title>Pannkakor</title></head>
<body>
<h1>Pannkakor</h1>
<p>Hör av dig till anna@blogg.se eller ring 070-123 45 67.</p>
<h2>Ingredienser</h2>
<ul>
  <li>3 ägg</li>
  <li>5 dl mjölk</li>
  <li>3 dl vetemjöl</li>
  <li>1 krm salt</li>
  <li>2 msk smör</li>
</ul>
<h2>Gör så här</h2>
<ol>
  <li>Vispa ihop ägg och mjölk i en bunke.</li>
  <li>Tillsätt vetemjöl och salt under omrörning tills smeten är slät.</li>
  <li>Hetta upp smör i en stekpanna och stek pannkakor på medelvärme.</li>
</ol>
</body>
</html>
''';
      final strategy = _strategyWith(
        (req) async => _htmlResponse(recipeHtml),
      );

      final result = await strategy.import('http://8.8.8.8/pannkakor');

      expect(result.isSuccess, isTrue);
      final pageText = result.metadata?['pageText'] as String;
      expect(pageText, contains('anna@blogg.se'));
      expect(pageText, contains('070-123 45 67'));
      final sourceText = result.recipe!.core.sourceText!;
      expect(sourceText, contains('[EMAIL]'));
      expect(sourceText, contains('[PHONE]'));
      expect(sourceText, isNot(contains('anna@blogg.se')));
      expect(sourceText, isNot(contains('070-123 45 67')));
      expect(sourceText, contains('3 dl vetemjöl'));
    });

    group('recipe data without a single ingredient', () {
      Future<ImportResult> import(String body) => _strategyWith(
        (req) async => _htmlResponse(
          _jsonLdRecipeHtml(
            ingredients: const [],
          ).replaceFirst('</body>', '$body</body>'),
        ),
      ).import('http://8.8.8.8/pannkakor', options: {'skipLlm': true});

      test('gives way to the list the page shows', () async {
        final result = await import(
          '<p>Ingredienser</p><p>3 ägg</p><p>5 dl mjölk</p>'
          '<p>3 dl vetemjöl</p><p>1 krm salt</p><p>Gör så här</p>'
          '<p>Vispa ihop ägg och mjölk.</p><p>Stek pannkakorna i smör.</p>',
        );

        expect(result.recipe!.core.ingredients, contains('5 dl mjölk'));
      });

      test('is still kept when the page shows no list', () async {
        final result = await import('<p>Välkommen hit.</p>');

        expect(result.recipe!.core.title, 'Pannkakor');
        expect(result.recipe!.core.instructions, hasLength(3));
        expect(result.metadata?['successfulTier'], 'StructuredExtraction');
      });
    });

    test('BUT-2501: a text-tier recipe takes the page\'s og:image only when '
        'it is https', () async {
      String page(String image) =>
          '''
<!doctype html>
<html><head><title>Pannkakor</title>
<meta property="og:image" content="$image"></head>
<body>
<h1>Pannkakor</h1>
<h2>Ingredienser</h2>
<ul>
  <li>3 ägg</li>
  <li>5 dl mjölk</li>
  <li>3 dl vetemjöl</li>
  <li>1 krm salt</li>
  <li>2 msk smör</li>
</ul>
<h2>Gör så här</h2>
<ol>
  <li>Vispa ihop ägg och mjölk i en bunke.</li>
  <li>Tillsätt vetemjöl och salt under omrörning tills smeten är slät.</li>
  <li>Hetta upp smör i en stekpanna och stek pannkakor på medelvärme.</li>
</ol>
</body>
</html>
''';

      final withImage = await _strategyWith(
        (req) async => _htmlResponse(page('https://cdn.example.se/p.jpg')),
      ).import('http://8.8.8.8/pannkakor');
      expect(withImage.metadata?['successfulTier'], 'HtmlTextParse');
      expect(withImage.recipe!.imageUrls, ['https://cdn.example.se/p.jpg']);
      expect(withImage.metadata?['extraction_method'], 'html_text_parse');
      expect(withImage.metadata?['tier'], 5);
      expect(withImage.metadata?['pageText'], contains('3 dl vetemjöl'));
      expect(
        withImage.warnings,
        contains('Extracted from HTML text - quality may vary'),
      );
      expect(withImage.recipe!.core.sourceUrl, 'http://8.8.8.8/pannkakor');

      final insecure = await _strategyWith(
        (req) async => _htmlResponse(page('http://cdn.example.se/p.jpg')),
      ).import('http://8.8.8.8/pannkakor');
      expect(insecure.recipe!.imageUrls, isEmpty);
    });

    /// BUT-1077 boundary: the quality gate is
    /// `ingredients.isEmpty && instructions.isEmpty` — an AND, not an OR.
    /// A page with detectable INSTRUCTIONS but ZERO ingredients must STILL
    /// pass the gate and reach Tier 5. This pins the asymmetric branch the
    /// other Tier 5 tests miss (they all supply both axes): tightening the
    /// gate to `||` (require BOTH) would silently demote instructions-only
    /// pages to Tier 7, and only this test would go red.
    test('BUT-1077: instructions-only page (zero ingredients) still passes the '
        'AND gate → Tier 5 success, NOT Tier 7', () async {
      // Numbered method steps with Swedish cooking verbs that
      // TextImportStrategy recognises as instructions, and no ingredient
      // list at all — so the parsed recipe has empty ingredients.
      const instructionsOnlyHtml = '''
<!doctype html>
<html><head><title>Tillagning</title></head>
<body>
<h1>Hur man gör</h1>
<h2>Gör så här</h2>
<ol>
  <li>Vispa ihop ägg och mjölk i en stor bunke tills det är slätt.</li>
  <li>Tillsätt vetemjöl under omrörning och låt smeten vila i tio minuter.</li>
  <li>Hetta upp smör i en stekpanna och stek pannkakorna på medelvärme.</li>
</ol>
</body>
</html>
''';

      final strategy = _strategyWith(
        (req) async => _htmlResponse(instructionsOnlyHtml),
      );

      final result = await strategy.import('http://8.8.8.8/instructions');

      expect(
        result.isSuccess,
        isTrue,
        reason:
            'instructions present → the AND gate must NOT fall through; '
            'an instructions-only page is a usable (if partial) recipe',
      );
      expect(result.needsAssistance, isFalse);
      expect(result.metadata?['extraction_method'], 'html_text_parse');
      expect(result.metadata?['tier'], 5);
      expect(
        result.recipe!.core.ingredients,
        isEmpty,
        reason:
            'this page has no ingredient list — the gate passed on '
            'instructions alone, proving the AND (not OR) semantics',
      );
      expect(result.recipe!.core.instructions, isNotEmpty);
    });

    /// Body too small for the >100-char bestHtml guard → none of Tiers 5-7
    /// run. The strategy must surface a hard failure with diagnostic
    /// metadata (`html_fetched`, `html_length`) so the UI can explain
    /// "we fetched but found nothing."
    test('tiny HTML body (<100 chars) → hard failure carrying html_length '
        'metadata', () async {
      // 19 chars — under the > 100 guard. Note: passes the
      // "if (httpHtml != null)" Tier 2 check (which has no length guard)
      // but extractRecipeFromHtml returns null on this body, so Tier 2
      // misses too. Then Tiers 5/6/7 are gated by `bestHtml.length > 100`.
      const body = '<html><b>x</b></html>';
      final strategy = _strategyWith((req) async => _htmlResponse(body));

      final result = await strategy.import('http://8.8.8.8/empty');

      expect(result.isSuccess, isFalse);
      expect(
        result.needsAssistance,
        isFalse,
        reason: 'body too small for the assistance threshold',
      );
      expect(result.errorMessage, isNotNull);
      expect(
        result.metadata?['html_fetched'],
        isTrue,
        reason: 'we DID fetch (status 200) — the page was just empty',
      );
      expect(result.metadata?['html_length'], body.length);
      expect(result.metadata?['strategy'], 'URL Import');
    });

    /// HTTP 5xx: `fetchHtmlWithTimeout` only returns the body on 200, so
    /// it returns null. All HTML-dependent tiers are then skipped and the
    /// strategy must record `html_fetched=false`.
    test('HTTP 500 → failure with html_fetched=false metadata', () async {
      final strategy = _strategyWith(
        (req) async => http.Response('upstream boom', 500),
      );

      final result = await strategy.import('http://8.8.8.8/down');

      expect(result.isSuccess, isFalse);
      expect(result.needsAssistance, isFalse);
      expect(
        result.metadata?['html_fetched'],
        isFalse,
        reason: 'a non-200 response must NOT be reported as html_fetched=true',
      );
      expect(result.metadata?['html_length'], 0);
    });

    /// HTTP 404: same contract as 500. Pin both so a future refactor that
    /// special-cases 404 has to update the test.
    test('HTTP 404 → failure with html_fetched=false metadata', () async {
      final strategy = _strategyWith(
        (req) async => http.Response('not found', 404),
      );

      final result = await strategy.import('http://8.8.8.8/missing');

      expect(result.isSuccess, isFalse);
      expect(result.metadata?['html_fetched'], isFalse);
    });

    /// HTTP 429 (rate limited): documented as no-special-case — same
    /// failure path as any other non-200. Pinning this explicitly because
    /// a "smart retry on 429" patch would silently change behaviour.
    test(
      'HTTP 429 is treated the same as any other non-200 (no retry logic)',
      () async {
        var requestCount = 0;
        final strategy = _strategyWith((req) async {
          requestCount++;
          return http.Response('rate limited', 429);
        });

        final result = await strategy.import('http://8.8.8.8/throttle');

        expect(result.isSuccess, isFalse);
        expect(result.metadata?['html_fetched'], isFalse);
        // The strategy makes at most 2 HTTP attempts (Tier 2 fetch + Tier 3
        // headless scraper). The scraper would normally also call out, but
        // it's not exercised here — we only assert that no SILENT retry
        // happens on 429. A "smart retry" patch would push this >= 3.
        expect(
          requestCount,
          lessThanOrEqualTo(2),
          reason: '429 must not trigger an in-strategy retry loop',
        );
      },
    );

    /// A non-http(s) scheme that somehow reaches `import` (e.g. caller
    /// bypassed `canHandle`) must be handled gracefully: the inner
    /// `HttpContentFetcher` blocks the request, all tiers fail, we get a
    /// failure result. NOT a thrown exception.
    test('file:// scheme reaching import is rejected pre-send', () async {
      var sendCount = 0;
      final strategy = _strategyWith((req) async {
        sendCount++;
        return _htmlResponse('should never be called');
      });

      final result = await strategy.import('file:///etc/passwd');

      expect(
        result.isSuccess,
        isFalse,
        reason: 'non-http schemes must never succeed an import',
      );
      expect(sendCount, 0, reason: 'scheme rejection must happen pre-send');
    });

    /// `javascript:` URL reaching `import` — same contract as file://.
    /// Belt-and-braces because XSS payloads in shared text are common.
    test('javascript: scheme reaching import is rejected pre-send', () async {
      var sendCount = 0;
      final strategy = _strategyWith((req) async {
        sendCount++;
        return _htmlResponse('nope');
      });

      final result = await strategy.import('javascript:alert(1)');

      expect(result.isSuccess, isFalse);
      expect(sendCount, 0);
    });

    /// Whitespace around the URL must be trimmed by `import()` — otherwise
    /// `Uri.parse` would carry the spaces into the path. End-to-end pin
    /// on the trim.
    test('trims leading/trailing whitespace before fetching', () async {
      Uri? capturedUri;
      final strategy = _strategyWith((req) async {
        capturedUri = req.url;
        return _htmlResponse(_jsonLdRecipeHtml());
      });

      final result = await strategy.import('  http://8.8.8.8/recipe   ');

      expect(result.isSuccess, isTrue);
      expect(
        capturedUri.toString(),
        'http://8.8.8.8/recipe',
        reason: 'whitespace must be stripped before constructing the URI',
      );
    });

    /// If the JSON-LD has @type=Recipe but no `recipeIngredient`, the
    /// schema.org extractor produces a Recipe with empty ingredients.
    /// The strategy must trust that — NOT crash trying to validate.
    test('JSON-LD with missing recipeIngredient still succeeds with empty '
        'ingredients list', () async {
      const html = '''
<!doctype html>
<html><head><script type="application/ld+json">
{"@context":"https://schema.org","@type":"Recipe","name":"Sparse"}
</script></head><body></body></html>
''';

      final strategy = _strategyWith((req) async => _htmlResponse(html));

      final result = await strategy.import('http://8.8.8.8/sparse');

      expect(
        result.isSuccess,
        isTrue,
        reason:
            'schema.org tier accepts any object whose @type is Recipe — '
            'the strategy must trust that and not second-guess content',
      );
      expect(result.recipe!.core.title, 'Sparse');
      expect(
        result.recipe!.core.ingredients,
        isEmpty,
        reason: 'empty list is the documented degradation',
      );
    });

    /// JSON-LD that ISN'T a Recipe (e.g. @type=Article) must NOT trigger
    /// the schema.org tier — the extractor returns null and we fall
    /// through.
    ///
    /// This is the key invariant: a non-Recipe JSON-LD type must not be
    /// claimed as a structured-data extraction. Otherwise we'd present
    /// news articles as recipes with high confidence.
    test('JSON-LD @type=Article does NOT trigger Tier 2; pure prose page '
        'fails as noRecipeContent — never claims schema.org', () async {
      const html = '''
<!doctype html>
<html><head><script type="application/ld+json">
{"@context":"https://schema.org","@type":"Article","headline":"Not a recipe"}
</script></head><body>
<p>This is a long news article about cooking but it does not contain
any recipe structured data. The body is long enough to reach the
fallback tier but not the structured extractor.</p>
<p>Lorem ipsum dolor sit amet consectetur adipiscing elit sed do eiusmod
tempor incididunt ut labore et dolore magna aliqua.</p>
</body></html>
''';

      final strategy = _strategyWith((req) async => _htmlResponse(html));

      final result = await strategy.import('http://8.8.8.8/article');

      // Core invariant: schema.org tier must never claim a non-Recipe type.
      expect(
        result.metadata?['extraction_method'],
        isNot(equals('schema.org')),
        reason:
            '@type=Article must not be claimed as a schema.org Recipe — '
            'doing so would mark news articles as high-confidence recipes',
      );

      // BUT-1077 / BUT-2237: pure prose → no tier claims it, and the
      // failure names the cause.
      expect(result.isSuccess, isFalse);
      expect(result.errorCode, ImportErrorCode.noRecipeContent);
    });

    /// BUT-1070 companion: when Tier 5 DOES fire on a page with non-Recipe
    /// JSON-LD (because there ARE detectable ingredients), the warning
    /// must mention "nyhetsartikel" to flag the suspicious context.
    test('BUT-1070: Tier 5 with non-Recipe JSON-LD fires nyhetsartikel warning '
        'when ingredients ARE present', () async {
      // This page has @type=Article JSON-LD (non-Recipe) but also contains
      // Swedish ingredient lines that will pass Tier 5's quality gate.
      const html = '''
<!doctype html>
<html><head><script type="application/ld+json">
{"@context":"https://schema.org","@type":"Article","headline":"Cooking tips"}
</script></head><body>
<h1>Cooking tips</h1>
<h2>Ingredienser</h2>
<ul>
  <li>3 dl vetemjöl</li>
  <li>2 msk smör</li>
  <li>1 tsk bakpulver</li>
  <li>5 dl mjölk</li>
</ul>
<h2>Gör så här</h2>
<ol>
  <li>Blanda vetemjöl och bakpulver i en bunke.</li>
  <li>Tillsätt smält smör och mjölk under omrörning.</li>
</ol>
</body></html>
''';

      final strategy = _strategyWith((req) async => _htmlResponse(html));

      final result = await strategy.import('http://8.8.8.8/cooking-article');

      // Schema.org tier must still not fire for @type=Article.
      expect(
        result.metadata?['extraction_method'],
        isNot(equals('schema.org')),
      );

      // Tier 5 fires because ingredients were found (quality gate passes).
      expect(result.isSuccess, isTrue);
      expect(result.metadata?['extraction_method'], 'html_text_parse');

      // BUT-1070 warning must be present when non-Recipe JSON-LD was found.
      expect(
        result.warnings?.any((w) => w.contains('nyhetsartikel')),
        isTrue,
        reason:
            'BUT-1070: Tier 5 on a non-Recipe JSON-LD page must warn '
            '"nyhetsartikel" so the user knows the context is suspect',
      );
    });

    /// Verifies that the inner try/catch in `import()` swallows unexpected
    /// exceptions. We make the http.Client throw synchronously — the
    /// strategy must NOT rethrow.
    test(
      'http.Client throws during send → returns failure, never rethrows',
      () async {
        final boomClient = MockClient((req) async {
          throw StateError('synthetic boom');
        });
        final strategy = UrlImportStrategy(httpClient: boomClient);

        // No expect(throwsA(...)) — the contract is "swallow and return failure."
        final result = await strategy.import('http://8.8.8.8/x');

        expect(result.isSuccess, isFalse);
        expect(result.errorMessage, isNotNull);
        expect(result.metadata?['strategy'], 'URL Import');
        // HttpContentFetcher catches client-side exceptions and returns null,
        // so we land in the "no html, no assist" failure path — html_fetched
        // is false there.
        expect(result.metadata?['html_fetched'], isFalse);
      },
    );
  });

  // -----------------------------------------------------------------------
  // Correction-capture wiring (BUT-1469 / BUT-1614)
  //
  // The URL strategy's text-fallback tiers (Tier 4 web-scraper, Tier 5
  // html-text-parse) delegate to a REAL inner TextImportStrategy, which stores
  // its own `text`-tagged snapshot; the URL tier then re-captures the same
  // recipe id as `url` + domain (last write wins) so URL corrections never
  // pollute the pasted-text bucket and keep their domain attribution. These
  // tests wire a real ParsedRecipeCache into the production ServiceLocator
  // (the other groups leave it uninitialized, so Tier 1 stays null) and read
  // the final snapshot back through the whole import.
  // -----------------------------------------------------------------------
  group('UrlImportStrategy correction-capture (BUT-1469 / BUT-1614)', () {
    late ParsedRecipeCache cache;

    setUp(() {
      cache = ParsedRecipeCache();
      app_provider.ServiceLocator.reset();
      app_provider.ServiceLocator.initialize(DIContainer());
      final getIt = GetIt.instance;
      if (getIt.isRegistered<ParsedRecipeCache>()) {
        getIt.unregister<ParsedRecipeCache>();
      }
      _linkedCache = cache;
      // The inner text strategy still stores through the locator, so it holds
      // the same cache; the witness test below pulls them apart.
      getIt.registerSingleton<ParsedRecipeCache>(cache);
    });

    tearDown(() {
      _linkedCache = null;
      final getIt = GetIt.instance;
      if (getIt.isRegistered<ParsedRecipeCache>()) {
        getIt.unregister<ParsedRecipeCache>();
      }
      app_provider.ServiceLocator.reset();
    });

    /// Registering only ParsedRecipeCache (not RecipeParserService) must not
    /// accidentally enable Tier 1 — the html-text page must still land on
    /// Tier 5 exactly as it does with an uninitialized ServiceLocator.
    const recipeHtml = '''
<!doctype html>
<html><head><title>Pannkakor</title></head>
<body>
<h1>Pannkakor</h1>
<h2>Ingredienser</h2>
<ul>
  <li>3 ägg</li>
  <li>5 dl mjölk</li>
  <li>3 dl vetemjöl</li>
  <li>1 krm salt</li>
  <li>2 msk smör</li>
</ul>
<h2>Gör så här</h2>
<ol>
  <li>Vispa ihop ägg och mjölk i en bunke.</li>
  <li>Tillsätt vetemjöl och salt under omrörning tills smeten är slät.</li>
  <li>Hetta upp smör i en stekpanna och stek pannkakor på medelvärme.</li>
</ol>
</body>
</html>
''';

    test(
      'Tier 5 html-text-parse stores a snapshot tagged ImportSource.url with '
      'the source domain, overriding the inner text snapshot (last write wins)',
      () async {
        final strategy = _strategyWith(
          (req) async => _htmlResponse(recipeHtml),
        );

        final result = await strategy.import('http://8.8.8.8/pannkakor');

        expect(result.isSuccess, isTrue);
        expect(result.metadata?['extraction_method'], 'html_text_parse');

        final snapshot = cache.retrieve(result.recipe!.id);
        expect(
          snapshot,
          isNotNull,
          reason: 'a URL text-fallback import must anchor the feedback loop',
        );
        expect(
          snapshot!.metadata.source,
          ImportSource.url,
          reason:
              'the inner TextImportStrategy stored `text` first; the URL tier '
              're-captures the same id as `url` and must win',
        );
        expect(
          snapshot.metadata.domain,
          '8.8.8.8',
          reason: 'URL captures keep domain attribution for alias-learning',
        );
        expect(
          snapshot.metadata.parserVersion,
          ImportCorrectionSnapshot.snapshotParserVersion,
        );
      },
    );

    test('a recipe from the page\'s own data is kept for the review', () async {
      final result = await _strategyWith(
        (req) async =>
            _htmlResponse(_jsonLdRecipeHtml(title: 'Pannkakor &amp; sylt')),
      ).import(' http://8.8.8.8/recipe');

      expect(result.metadata?['successfulTier'], 'StructuredExtraction');
      final snapshot = cache.retrieve(result.recipe!.id);
      expect(snapshot!.metadata.source, ImportSource.url);
      expect(snapshot.metadata.domain, '8.8.8.8');
      expect(
        snapshot.ingredients.value,
        hasLength(result.recipe!.core.ingredients.length),
      );
      expect(snapshot.title.value, result.recipe!.core.title);
      expect(snapshot.instructions.value, result.recipe!.core.instructions);
    });

    test('a recipe the AI read is kept for the review', () async {
      _linkedLlm = _AnsweringLlm();
      addTearDown(() => _linkedLlm = null);

      final result = await _strategyWith(
        (req) async => _htmlResponse(_unstructuredHtml()),
      ).import('http://8.8.8.8/blog');

      expect(result.metadata?['successfulTier'], 'LLM');
      expect(cache.retrieve(result.recipe!.id), isNotNull);
    });

    /// Positive/negative pairing: a prose page produces no recipe, so there
    /// is no `url`-tagged anchor to retrieve. Pins that the capture rides on
    /// a produced recipe, not on every import attempt.
    test(
      'prose page without a recipe produces no url-tagged snapshot',
      () async {
        final strategy = _strategyWith(
          (req) async => _htmlResponse(_unstructuredHtml()),
        );

        final result = await strategy.import('http://8.8.8.8/blog');

        expect(result.isSuccess, isFalse);
        expect(result.recipe, isNull);
      },
    );
  });

  // -----------------------------------------------------------------------
  // DNS-rebinding gate, driven end-to-end via the injected dnsLookup seam
  // (BUT-1078). A hostname that passes the literal-IP SSRF check at
  // canHandle() but RESOLVES to a private/loopback IP must be blocked before
  // any HTTP send.
  // -----------------------------------------------------------------------
  group('UrlImportStrategy DNS-rebinding gate (dnsLookup seam — BUT-1078)', () {
    /// A public-looking host that DNS-resolves to 127.0.0.1 is the classic
    /// DNS-rebinding SSRF. canHandle() can't catch it (the host is not a
    /// literal private IP), so the only defence is the post-resolution check
    /// in HttpContentFetcher. This pins that the resolved-IP block fires and
    /// no HTTP request is ever sent.
    test('host resolving to 127.0.0.1 is blocked pre-send → failure', () async {
      var sendCount = 0;
      final client = MockClient((req) async {
        sendCount++;
        return _htmlResponse(_jsonLdRecipeHtml());
      });
      final strategy = UrlImportStrategy(
        httpClient: client,
        dnsLookup: (host) async => [InternetAddress('127.0.0.1')],
      );

      final result = await strategy.import('http://rebind.example.com/recipe');

      expect(
        result.isSuccess,
        isFalse,
        reason: 'a host resolving to loopback must never import',
      );
      expect(
        sendCount,
        0,
        reason: 'the DNS-rebinding block must fire before any HTTP send',
      );
      expect(result.metadata?['html_fetched'], isFalse);
    });

    /// Mirror case: a host resolving to a cloud-metadata link-local address
    /// (169.254.169.254) — the highest-value SSRF target — must also be
    /// blocked through the same seam.
    test(
      'host resolving to 169.254.169.254 (cloud metadata) is blocked',
      () async {
        var sendCount = 0;
        final client = MockClient((req) async {
          sendCount++;
          return _htmlResponse(_jsonLdRecipeHtml());
        });
        final strategy = UrlImportStrategy(
          httpClient: client,
          dnsLookup: (host) async => [InternetAddress('169.254.169.254')],
        );

        final result = await strategy.import('http://metadata.example.com/x');

        expect(result.isSuccess, isFalse);
        expect(sendCount, 0);
      },
    );

    /// Positive control: when the same host resolves to a PUBLIC IP, the
    /// gate must let it through and the import succeeds. This proves the
    /// block above is the resolution check firing, not the seam swallowing
    /// every request.
    test('host resolving to a public IP passes the gate and imports', () async {
      final client = MockClient(
        (req) async => _htmlResponse(
          _jsonLdRecipeHtml(
            title: 'Våfflor',
          ),
        ),
      );
      final strategy = UrlImportStrategy(
        httpClient: client,
        dnsLookup: (host) async => [InternetAddress('93.184.216.34')],
      );

      final result = await strategy.import('http://good.example.com/recipe');

      expect(
        result.isSuccess,
        isTrue,
        reason: 'a public-resolving host must import normally',
      );
      expect(result.recipe!.core.title, 'Våfflor');
    });
  });

  // -----------------------------------------------------------------------
  // Strategy metadata (contract of the ImportStrategy interface)
  // -----------------------------------------------------------------------
  group('UrlImportStrategy strategy metadata', () {
    late UrlImportStrategy strategy;

    setUp(() {
      strategy = UrlImportStrategy();
    });

    /// strategyName is referenced verbatim in every ImportResult.metadata —
    /// renaming it breaks any code that filters by strategy.
    test('strategyName is stable ("URL Import")', () {
      expect(strategy.strategyName, 'URL Import');
    });

    /// inputExample must itself pass `canHandle` — otherwise the UI hint
    /// is showing the user a URL the strategy would reject.
    test('inputExample is itself a URL that canHandle accepts', () {
      expect(
        strategy.canHandle(strategy.inputExample),
        isTrue,
        reason: "the example URL must pass the strategy's own gate",
      );
    });

    /// description is shown in the importer chooser — pin "non-empty"
    /// so a future blank string fails CI.
    test('description is non-empty', () {
      expect(strategy.description.trim(), isNotEmpty);
    });
  });

  // -----------------------------------------------------------------------
  // HttpContentFetcher.isBlockedHost — the SSRF gate UrlImportStrategy
  // delegates to. If this breaks, every UrlImportStrategy protection breaks.
  // -----------------------------------------------------------------------
  group('HttpContentFetcher.isBlockedHost (delegated SSRF gate)', () {
    test('blocks loopback variations', () {
      expect(HttpContentFetcher.isBlockedHost('localhost'), isTrue);
      expect(HttpContentFetcher.isBlockedHost('127.0.0.1'), isTrue);
      expect(HttpContentFetcher.isBlockedHost('127.0.0.2'), isTrue);
    });

    test('blocks RFC1918 private ranges', () {
      expect(HttpContentFetcher.isBlockedHost('10.0.0.1'), isTrue);
      expect(HttpContentFetcher.isBlockedHost('10.255.255.255'), isTrue);
      expect(HttpContentFetcher.isBlockedHost('172.16.0.1'), isTrue);
      expect(HttpContentFetcher.isBlockedHost('172.31.255.255'), isTrue);
      expect(HttpContentFetcher.isBlockedHost('192.168.0.1'), isTrue);
    });

    /// 172.15.x.x and 172.32.x.x are PUBLIC — only 172.16-31 is private.
    /// A naive `bytes[0] == 172 && bytes[1] >= 16` (missing the `<= 31`
    /// upper bound) would block legitimate hosts.
    test('does NOT over-block 172.x outside the 16-31 private range', () {
      expect(
        HttpContentFetcher.isBlockedHost('172.15.0.1'),
        isFalse,
        reason: '172.15 is public, must not be blocked',
      );
      expect(
        HttpContentFetcher.isBlockedHost('172.32.0.1'),
        isFalse,
        reason: '172.32 is public, must not be blocked',
      );
    });

    test('blocks link-local 169.254.x.x and 0.0.0.0', () {
      expect(
        HttpContentFetcher.isBlockedHost('169.254.169.254'),
        isTrue,
        reason: 'cloud metadata endpoint — must always be blocked',
      );
      expect(HttpContentFetcher.isBlockedHost('0.0.0.0'), isTrue);
    });

    /// IPv6 SSRF surface — pin loopback, link-local, ULA, and the
    /// IPv4-mapped-IPv6 trick (::ffff:127.0.0.1) which is the classic
    /// bypass.
    test('blocks IPv6 loopback / link-local / ULA / IPv4-mapped-loopback', () {
      expect(HttpContentFetcher.isBlockedHost('::1'), isTrue);
      expect(
        HttpContentFetcher.isBlockedHost('fe80::1'),
        isTrue,
        reason: 'link-local must be blocked',
      );
      expect(
        HttpContentFetcher.isBlockedHost('fc00::1'),
        isTrue,
        reason: 'unique-local must be blocked',
      );
      expect(
        HttpContentFetcher.isBlockedHost('::ffff:127.0.0.1'),
        isTrue,
        reason:
            'IPv4-mapped IPv6 wrapping loopback must be unwrapped + blocked',
      );
    });

    /// Allow-list anchors so we don't accidentally block the whole internet.
    test('allows public hostnames and public IPs', () {
      expect(HttpContentFetcher.isBlockedHost('example.com'), isFalse);
      expect(HttpContentFetcher.isBlockedHost('www.ica.se'), isFalse);
      expect(HttpContentFetcher.isBlockedHost('8.8.8.8'), isFalse);
      expect(HttpContentFetcher.isBlockedHost('1.1.1.1'), isFalse);
    });
  });

  // -----------------------------------------------------------------------
  // ImportValidationMixin — used by UrlImportStrategy and siblings.
  // -----------------------------------------------------------------------
  group('ImportValidationMixin', () {
    late _ValidationHelper v;

    setUp(() {
      v = _ValidationHelper();
    });

    test('isValidRecipeName: requires 2+ trimmed chars', () {
      expect(v.isValidRecipeName('AB'), isTrue);
      expect(v.isValidRecipeName('Pannkakor'), isTrue);
      expect(v.isValidRecipeName(''), isFalse);
      expect(v.isValidRecipeName(' '), isFalse);
      expect(v.isValidRecipeName('A'), isFalse);
    });

    test('isValidIngredients: rejects empty and all-blank lists', () {
      expect(v.isValidIngredients(['2 dl mjöl']), isTrue);
      expect(v.isValidIngredients([]), isFalse);
      expect(v.isValidIngredients(['', '  ']), isFalse);
    });

    test('isValidInstructions: rejects empty and all-blank lists', () {
      expect(v.isValidInstructions(['Blanda allt']), isTrue);
      expect(v.isValidInstructions([]), isFalse);
      expect(v.isValidInstructions(['', '  ']), isFalse);
    });

    test('normalizeText: collapses spaces, trims, preserves newlines', () {
      expect(v.normalizeText('hello   world'), 'hello world');
      expect(v.normalizeText('  hello  '), 'hello');
      expect(v.normalizeText('line1  x\n  line2  y'), 'line1 x\nline2 y');
    });

    /// Emoji-stripping is documented behaviour (lots of social-media
    /// recipes arrive saturated with emojis). Pin one to catch regression.
    test('normalizeText: strips emojis from social-media copy', () {
      expect(v.normalizeText('Pannkakor 🥞 är goda'), 'Pannkakor är goda');
    });

    test('extractNumber: first integer wins', () {
      expect(v.extractNumber('4 portioner'), 4);
      expect(v.extractNumber('ca 6 bitar'), 6);
      expect(v.extractNumber('no numbers'), isNull);
    });

    test('extractRating: 1-5 range gate, multiple formats', () {
      expect(v.extractRating('4.5 av 5'), 4.5);
      expect(v.extractRating('3/5'), 3.0);
      expect(
        v.extractRating('0.5 av 5'),
        isNull,
        reason: 'ratings under 1.0 must be rejected',
      );
      expect(
        v.extractRating('6 av 5'),
        isNull,
        reason: 'ratings over 5.0 must be rejected',
      );
      expect(v.extractRating('no rating'), isNull);
    });
  });

  // -----------------------------------------------------------------------
  // ImportResult factory contract — used by every tier's return value.
  // -----------------------------------------------------------------------
  group('ImportResult factories', () {
    Recipe makeRecipe() => Recipe(
      core: RecipeCore(
        id: 'test-id',
        title: 'T',
        description: '',
        ingredients: ['a'],
        instructions: ['b'],
        mealType: 'Middag',
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
        createdBy: 'u1',
      ),
      type: RecipeType.personal,
    );

    test(
      'success: isSuccess=true, recipe set, no error, not needing assist',
      () {
        final r = ImportResult.success(makeRecipe(), metadata: {'k': 'v'});

        expect(r.isSuccess, isTrue);
        expect(r.recipe, isNotNull);
        expect(r.errorMessage, isNull);
        expect(r.needsAssistance, isFalse);
        expect(r.hasMetadata, isTrue);
        expect(r.metadata?['k'], 'v');
      },
    );

    test('failure: isSuccess=false, no recipe, errorMessage carried', () {
      final r = ImportResult.failure('something went wrong');

      expect(r.isSuccess, isFalse);
      expect(r.recipe, isNull);
      expect(r.errorMessage, 'something went wrong');
      expect(r.needsAssistance, isFalse);
    });

    test('assistance: needsAssistance=true, extractedText carried', () {
      final r = ImportResult.assistance(
        extractedText: 'some text',
        suggestedTitle: 'Maybe Pancakes',
        likelyIngredientLines: [0, 2, 4],
      );

      expect(r.isSuccess, isFalse);
      expect(r.needsAssistance, isTrue);
      expect(r.extractedText, 'some text');
      expect(r.suggestedTitle, 'Maybe Pancakes');
      expect(r.likelyIngredientLines, [0, 2, 4]);
    });

    test('hasWarnings reflects presence of non-empty warnings list', () {
      expect(ImportResult.failure('e').hasWarnings, isFalse);
      expect(ImportResult.failure('e', warnings: []).hasWarnings, isFalse);
      expect(
        ImportResult.failure('e', warnings: ['quality may vary']).hasWarnings,
        isTrue,
      );
    });
  });

  // -----------------------------------------------------------------------
  // Tier 1 enhanced-parser escalation contract (BUT-1476 single escalation
  // owner + BUT-1650 below-threshold fall-through).
  //
  // These wire a MOCK RecipeParserService into the production ServiceLocator so
  // Tier 1 (`_tryEnhancedParser`) actually fires — the other groups leave the
  // locator uninitialized, which forces Tier 1 to null. The mock lets us drive
  // the parser's quality/outcome deterministically and observe how `import()`
  // routes it.
  // -----------------------------------------------------------------------
  group('Tier 1 enhanced-parser escalation (BUT-1476 / BUT-1650)', () {
    late _MockRecipeParserService parser;

    setUp(() {
      parser = _MockRecipeParserService();
      app_provider.ServiceLocator.reset();
      app_provider.ServiceLocator.initialize(DIContainer());
      final getIt = GetIt.instance;
      if (getIt.isRegistered<RecipeParserService>()) {
        getIt.unregister<RecipeParserService>();
      }
      _linkedParser = parser;
      getIt.registerSingleton<RecipeParserService>(_MockRecipeParserService());
    });

    tearDown(() {
      _linkedParser = null;
      final getIt = GetIt.instance;
      if (getIt.isRegistered<RecipeParserService>()) {
        getIt.unregister<RecipeParserService>();
      }
      app_provider.ServiceLocator.reset();
    });

    ParseResult parseWithQuality({required bool aboveThreshold}) {
      final meta = ParseMetadata(
        source: ImportSource.url,
        tierResults: const [],
        totalParseTime: Duration.zero,
        parserVersion: 'test',
        timestamp: DateTime(2026, 1, 1),
      );
      final recipe = ParsedRecipe(
        // Weights: title .15, ingredients .40, instructions .30. Title +
        // ingredients alone = 0.55 (< 0.65 threshold); adding instructions
        // lifts it to 0.85 (>= threshold).
        title: FieldResult.success('Rough Dish'),
        prepTime: FieldResult.success(const Duration(minutes: 10)),
        cookTime: FieldResult.success(const Duration(minutes: 25)),
        cuisine: FieldResult.success('Thai'),
        difficulty: FieldResult.success('easy'),
        nutrition: FieldResult.success(const NutritionInfo(calories: 320)),
        portions: FieldResult.failed('no'),
        ingredients: FieldResult.success(<ParsedIngredient>[
          const ParsedIngredient(
            name: 'mjöl',
            originalLine: '2 dl mjöl',
            quantity: '2',
            unit: 'dl',
            confidence: ParseConfidence.high,
          ),
        ]),
        instructions: aboveThreshold
            ? FieldResult.success(<String>['Blanda och grädda.'])
            : FieldResult.failed('no'),
        totalTime: FieldResult.failed('no'),
        metadata: meta,
      );
      return ParseResult.success(recipe, totalTime: Duration.zero);
    }

    void stubParse(ParseResult Function() build) {
      when(
        () => parser.parseFromUrl(
          url: any(named: 'url'),
          htmlContent: any(named: 'htmlContent'),
          qualityThreshold: any(named: 'qualityThreshold'),
          useCache: any(named: 'useCache'),
          useLlm: any(named: 'useLlm'),
        ),
      ).thenAnswer((_) async => build());
    }

    test('a refreshed page reuses only a matching local parse', () async {
      stubParse(() => parseWithQuality(aboveThreshold: true));

      await _strategyWith(
        (req) async => _htmlResponse(_jsonLdRecipeHtml()),
      ).import('http://8.8.8.8/recipe');

      verify(
        () => parser.parseFromUrl(
          url: any(named: 'url'),
          htmlContent: any(named: 'htmlContent'),
          useLlm: false,
          useCache: true,
        ),
      ).called(greaterThan(0));
    });

    test('a recipe the parser reads at once gets the page\'s photo', () async {
      stubParse(() => parseWithQuality(aboveThreshold: true));

      final result = await _strategyWith(
        (req) async => _htmlResponse(
          '<html><body><div class="entry-content">'
          '<img src="https://cdn.example.se/gryta.jpg">'
          '<p>${'En gryta på linser. ' * 10}</p></div></body></html>',
        ),
      ).import('http://8.8.8.8/recipe');

      expect(result.metadata?['extraction_method'], 'enhanced_parser');
      expect(result.recipe!.imageUrls, ['https://cdn.example.se/gryta.jpg']);
      expect(result.recipe!.prepTimeMinutes, 10);
      expect(result.recipe!.cookTimeMinutes, 25);
      expect(result.recipe!.cuisine, 'Thai');
      expect(result.recipe!.difficulty, 'easy');
      expect(result.recipe!.nutritionInfo?.calories, 320);
    });

    test('what the page says the recipe makes reaches the recipe', () async {
      final good = parseWithQuality(aboveThreshold: true);
      stubParse(
        () => ParseResult.success(
          good.recipe!.copyWith(yieldText: '20 bullar'),
          totalTime: Duration.zero,
        ),
      );
      final result = await _strategyWith(
        (req) async => _htmlResponse(_unstructuredHtml()),
      ).import('http://8.8.8.8/recipe');
      expect(result.recipe!.core.yieldText, '20 bullar');
      expect(result.recipe!.portions, isNull);
    });

    /// BUT-2238: the import's one parse event reads Tier 1's detail off the
    /// result, so the strategy must carry it there.
    test(
      'a Tier 1 recipe carries its tier, attempts and parser version',
      () async {
        final good = parseWithQuality(aboveThreshold: true);
        stubParse(
          () => ParseResult.success(
            good.recipe!,
            totalTime: Duration.zero,
            unknownDomain: true,
            tierResults: [
              TierResult.failure(
                tierName: 'SchemaOrg',
                duration: Duration.zero,
                reason: TierFailureReason.noData,
              ),
              const TierResult(
                tierName: 'SiteConfig',
                success: true,
                quality: 0.4,
                duration: Duration.zero,
              ),
              TierResult(
                tierName: 'RuleBased',
                success: true,
                quality: 0.85,
                duration: const Duration(milliseconds: 7),
              ),
            ],
          ),
        );

        final strategy = _strategyWith(
          (req) async => _htmlResponse(_unstructuredHtml()),
        );
        final result = await strategy.import('http://8.8.8.8/recipe');

        expect(result.metadata?['extraction_method'], 'enhanced_parser');
        expect(result.metadata?['successfulTier'], 'RuleBased');
        expect(result.metadata?['parserVersion'], parserVersion);
        expect(result.metadata?['unknownDomain'], isTrue);
        expect(result.metadata?['tierAttempts'], [
          {
            'tier': 'SchemaOrg',
            'success': false,
            'quality': 0.0,
            'durationMs': 0,
          },
          {
            'tier': 'SiteConfig',
            'success': true,
            'quality': 0.4,
            'durationMs': 0,
          },
          {
            'tier': 'RuleBased',
            'success': true,
            'quality': 0.85,
            'durationMs': 7,
          },
        ]);
      },
    );

    /// BUT-1476: the enhanced parser must ALWAYS be invoked with `useLlm:false`
    /// so it can never fire its own Gemini tier — the Tier 6 LlmExtractionFallback
    /// is the single escalation owner. If a refactor flips this back to true (the
    /// up-to-3-LLM-calls-per-import regression), the captured args go non-false.
    test('enhanced parser is always called with useLlm:false (single '
        'escalation owner)', () async {
      stubParse(() => ParseResult.failure('nope', totalTime: Duration.zero));

      final strategy = _strategyWith(
        (req) async => _htmlResponse(_unstructuredHtml()),
      );
      await strategy.import('http://8.8.8.8/recipe');

      final captured = verify(
        () => parser.parseFromUrl(
          url: any(named: 'url'),
          htmlContent: any(named: 'htmlContent'),
          qualityThreshold: any(named: 'qualityThreshold'),
          useCache: any(named: 'useCache'),
          useLlm: captureAny(named: 'useLlm'),
        ),
      ).captured;

      expect(
        captured,
        isNotEmpty,
        reason: 'Tier 1 must actually run when the parser is registered',
      );
      expect(
        captured,
        everyElement(isFalse),
        reason: 'every enhanced-parse pass must disable the parser LLM tier',
      );
    });

    /// BUT-1650 regression: a below-threshold enhanced parse must NOT
    /// short-circuit at Tier 1. Here the page carries valid Recipe JSON-LD, so
    /// once the weak Tier 1 result is HELD (not shipped), Tier 2 structured
    /// extraction fires and wins — `extraction_method` proves the fall-through.
    /// Before the fix, the weak parse returned immediately as `enhanced_parser`.
    test('below-threshold enhanced parse falls through — Tier 2 schema.org '
        'supersedes it', () async {
      stubParse(() => parseWithQuality(aboveThreshold: false));

      final strategy = _strategyWith(
        (req) async =>
            _htmlResponse(_jsonLdRecipeHtml(title: 'Riktig maträtt')),
      );
      final result = await strategy.import('http://8.8.8.8/recipe');

      expect(result.isSuccess, isTrue);
      expect(
        result.metadata?['extraction_method'],
        'schema.org',
        reason:
            'BUT-1650: the weak Tier 1 parse must be held so a better tier '
            '(structured schema.org) can supersede it — not shipped outright',
      );
      expect(result.recipe!.core.title, 'Riktig maträtt');
    });

    /// BUT-1650 floor: when NOTHING beats the below-threshold parse (prose page
    /// with no JSON-LD, Tier 5 fails its own quality gate, the LLM not allowed
    /// to read), the held parse is returned as the floor — never dropped to
    /// user-assist or hard failure. It carries the real parsed structure.
    test('below-threshold enhanced parse is the floor when no other tier '
        'produces a recipe', () async {
      stubParse(() => parseWithQuality(aboveThreshold: false));

      final strategy = _strategyWith(
        (req) async => _htmlResponse(_unstructuredHtml()),
      );
      _linkedLlm = _ConsentMissingLlm();
      addTearDown(() => _linkedLlm = null);
      final result = await strategy.import('http://8.8.8.8/prose');

      expect(
        result.isSuccess,
        isTrue,
        reason: 'the held rough parse must be returned rather than lost',
      );
      expect(AiNotRead.of(result.metadata), isNull);
      expect(result.needsAssistance, isFalse);
      expect(
        result.metadata?['extraction_method'],
        'enhanced_parser',
        reason: 'the floor result is the Tier 1 parse itself',
      );
      expect(result.recipe!.core.title, 'Rough Dish');
      final pageText = result.metadata?['pageText'] as String;
      expect(pageText.trim(), isNotEmpty);
      expect(pageText, isNot(contains('<')));
      expect(result.recipe!.core.sourceText, contains('An afternoon'));
    });

    /// Control: an ABOVE-threshold enhanced parse must still short-circuit at
    /// Tier 1 (no wasted cascade). Even though the page has JSON-LD that Tier 2
    /// could parse, the good Tier 1 result wins first — `enhanced_parser`.
    test('above-threshold enhanced parse short-circuits at Tier 1', () async {
      stubParse(() => parseWithQuality(aboveThreshold: true));

      final strategy = _strategyWith(
        (req) async => _htmlResponse(_jsonLdRecipeHtml()),
      );
      final result = await strategy.import('http://8.8.8.8/recipe');

      expect(result.isSuccess, isTrue);
      expect(
        result.metadata?['extraction_method'],
        'enhanced_parser',
        reason: 'a good Tier 1 parse must win immediately, before Tier 2',
      );
      expect(result.recipe!.core.title, 'Rough Dish');
      expect(result.metadata?['pageText'], contains('Pannkakor'));
      expect(result.recipe!.core.sourceText, contains('Pannkakor'));
    });

    test('a Tier 1 recipe is stored for correction in the cache the strategy '
        'is linked to, not the locator one', () async {
      final linked = ParsedRecipeCache();
      _linkedCache = linked;
      addTearDown(() => _linkedCache = null);
      final decoy = ParsedRecipeCache();
      GetIt.instance.registerSingleton<ParsedRecipeCache>(decoy);
      addTearDown(() => GetIt.instance.unregister<ParsedRecipeCache>());
      stubParse(() => parseWithQuality(aboveThreshold: true));

      final result = await _strategyWith(
        (req) async => _htmlResponse(_jsonLdRecipeHtml()),
      ).import('http://8.8.8.8/recipe');

      // Its own parse, not the lighter snapshot of the other tiers.
      expect(
        linked.retrieve(result.recipe!.id)!.metadata.parserVersion,
        'test',
      );
      expect(decoy.retrieve(result.recipe!.id), isNull);
    });

    test('the import manager hands its parser and cache links on to the URL '
        'strategy', () async {
      final linked = ParsedRecipeCache();
      stubParse(() => parseWithQuality(aboveThreshold: true));
      final client = MockClient(
        (req) async => _htmlResponse(_jsonLdRecipeHtml()),
      );

      final result = await ImportManager(
        _MockPersonalRecipeOperations(),
        eventLogger: _SpyParseEventLogger(),
        links: ImportLinks(
          httpClient: () => client,
          recipeParser: () => parser,
          parsedRecipeCache: () => linked,
        ),
      ).autoImport('http://8.8.8.8/recipe');

      expect(result.recipe, isNotNull);
      expect(
        result.metadata?['extraction_method'],
        'enhanced_parser',
        reason: 'the parser link reached the URL strategy',
      );
      expect(linked.retrieve(result.recipe!.id), isNotNull);
    });
  });

  // -----------------------------------------------------------------------
  // BUT-2239: Tier 6 reads the page text, at most once, and reports its cost
  // -----------------------------------------------------------------------
  group('Tier 6 AI fallback (BUT-2239)', () {
    late _CountingLlm llm;

    setUp(() {
      llm = _CountingLlm();
      app_provider.ServiceLocator.reset();
      app_provider.ServiceLocator.initialize(DIContainer());
      final getIt = GetIt.instance;
      if (getIt.isRegistered<LlmEnhancementService>()) {
        getIt.unregister<LlmEnhancementService>();
      }
      _linkedLlm = llm;
      getIt.registerSingleton<LlmEnhancementService>(_CountingLlm());
    });

    tearDown(() {
      _linkedLlm = null;
      final getIt = GetIt.instance;
      if (getIt.isRegistered<LlmEnhancementService>()) {
        getIt.unregister<LlmEnhancementService>();
      }
      app_provider.ServiceLocator.reset();
    });

    test('reads the stripped text, cut to what the server accepts', () async {
      final prose = 'Det var en vacker dag i parken. ' * 8000;
      final page = _unstructuredHtml().replaceFirst(
        '</article>',
        '<p>$prose</p></article>',
      );
      expect(page.length, greaterThan(245000), reason: 'the premise');

      final strategy = _strategyWith((req) async => _htmlResponse(page));
      await strategy.import('http://8.8.8.8/blog');

      expect(llm.seen, hasLength(1));
      expect(llm.asPost, isEmpty);
      expect(llm.seen.single.length, LlmExtractionFallback.maxInputChars);
      expect(llm.seen.single, isNot(contains('<')));
    });

    test('a page the AI was not allowed to read says why', () async {
      _linkedLlm = _ConsentMissingLlm();

      final result = await _strategyWith(
        (req) async => _htmlResponse(_unstructuredHtml()),
      ).import('http://8.8.8.8/blog');

      expect(AiNotRead.of(result.metadata), AiNotRead.consentMissing);
    });

    test('a recipe the AI read keeps the page text it was read from', () async {
      final answering = _AnsweringLlm();
      _linkedLlm = answering;
      final strategy = _strategyWith(
        (req) async => _htmlResponse(_unstructuredHtml()),
      );
      final result = await strategy.import('http://8.8.8.8/blog');

      expect(answering.seen, hasLength(1), reason: 'the premise');
      expect(result.metadata?['successfulTier'], 'LLM');
      expect(result.recipe!.core.title, 'AI-rätt');
      final sourceText = result.recipe!.core.sourceText!;
      expect(sourceText, contains('An afternoon at the park'));
      expect(sourceText, isNot(contains('<')));
    });

    test('BUT-2501: a recipe the AI read takes the page\'s og:image', () async {
      _linkedLlm = _AnsweringLlm();
      final page = _unstructuredHtml().replaceFirst(
        '</title>',
        '</title><meta property="og:image" '
            'content="https://cdn.example.se/ai.jpg">',
      );

      final result = await _strategyWith(
        (req) async => _htmlResponse(page),
      ).import('http://8.8.8.8/blog');

      expect(result.metadata?['successfulTier'], 'LLM');
      expect(result.recipe!.imageUrls, ['https://cdn.example.se/ai.jpg']);
    });

    test('BUT-2501: a recipe read from the browser\'s text takes the page\'s '
        'og:image', () async {
      registerFallbackValue(SourcePlatform.unknown);
      final page = _unstructuredHtml().replaceFirst(
        '</title>',
        '</title><meta property="og:image" '
            'content="https://cdn.example.se/web.jpg">',
      );
      final scraper = _MockScraper();
      when(() => scraper.fetchPage(any(), any())).thenAnswer(
        (_) async => (
          html: page,
          text:
              'Pannkakor\n\nIngredienser\n3 ägg\n5 dl mjölk\n'
              '3 dl vetemjöl\n1 krm salt\n2 msk smör\n\nGör så här\n'
              '1. Vispa ihop ägg och mjölk i en bunke.\n'
              '2. Tillsätt vetemjöl och salt under omrörning.\n'
              '3. Stek pannkakor på medelvärme i smör.',
        ),
      );
      when(scraper.dispose).thenReturn(null);
      final result = await UrlImportStrategy(
        httpClient: MockClient((_) async => _htmlResponse(page)),
        webScraperFactory: () => scraper,
      ).import('http://8.8.8.8/blog', options: {'skipLlm': true});

      expect(result.metadata?['successfulTier'], 'WebScraper');
      expect(result.recipe!.imageUrls, ['https://cdn.example.se/web.jpg']);
    });

    test('"utan AI" makes no call', () async {
      final strategy = _strategyWith(
        (req) async => _htmlResponse(_unstructuredHtml()),
      );
      await strategy.import('http://8.8.8.8/blog', options: {'skipLlm': true});

      expect(llm.seen, isEmpty);
    });

    // The server refuses text under 20 characters, so such a page stays home.
    Future<void> importBodyText(String text) async {
      final page =
          '<html><body><div data-filler="${'x' * 200}">$text</div></body></html>';
      final strategy = _strategyWith((req) async => _htmlResponse(page));
      await strategy.import('http://8.8.8.8/tom');
    }

    test('a page that strips to 19 characters is not sent', () async {
      await importBodyText('a' * 19);

      expect(llm.seen, isEmpty);
    });

    test('a page that strips to 20 characters is sent', () async {
      await importBodyText('a' * 20);

      expect(llm.seen, ['a' * 20]);
    });

    test('a call that found nothing still reports its cost', () async {
      final strategy = _strategyWith(
        (req) async => _htmlResponse(_unstructuredHtml()),
      );
      final result = await strategy.import('http://8.8.8.8/blog');

      expect(llm.seen, hasLength(1), reason: 'the premise: the call ran');
      expect(result.isSuccess, isFalse);
      expect(result.metadata?['usedLlm'], isTrue);
      expect(result.metadata?['llmCost'], 0.0012);
    });

    test(
      'the held rough parse carries the cost of the call before it',
      () async {
        final parser = _MockRecipeParserService();
        _linkedParser = parser;
        addTearDown(() => _linkedParser = null);
        when(
          () => parser.parseFromUrl(
            url: any(named: 'url'),
            htmlContent: any(named: 'htmlContent'),
            qualityThreshold: any(named: 'qualityThreshold'),
            useCache: any(named: 'useCache'),
            useLlm: any(named: 'useLlm'),
          ),
        ).thenAnswer(
          (_) async => ParseResult.success(
            ParsedRecipe(
              title: FieldResult.success('Rough Dish'),
              portions: FieldResult.failed('no'),
              ingredients: FieldResult.success(<ParsedIngredient>[
                const ParsedIngredient(
                  name: 'mjöl',
                  originalLine: '2 dl mjöl',
                  quantity: '2',
                  unit: 'dl',
                  confidence: ParseConfidence.high,
                ),
              ]),
              instructions: FieldResult.failed('no'),
              totalTime: FieldResult.failed('no'),
              metadata: ParseMetadata(
                source: ImportSource.url,
                tierResults: const [],
                totalParseTime: Duration.zero,
                parserVersion: 'test',
                timestamp: DateTime(2026, 1, 1),
              ),
            ),
            totalTime: Duration.zero,
          ),
        );
        final strategy = _strategyWith(
          (req) async => _htmlResponse(_unstructuredHtml()),
        );

        final result = await strategy.import('http://8.8.8.8/blog');

        expect(result.isSuccess, isTrue, reason: 'the premise: the floor');
        expect(llm.seen, hasLength(1), reason: 'the premise: the call ran');
        expect(result.metadata?['usedLlm'], isTrue);
        expect(result.metadata?['llmCost'], 0.0012);
      },
    );

    test("a link import makes one call with the app's strategy list", () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      final client = MockClient(
        (req) async => _htmlResponse(_unstructuredHtml()),
      );

      final spy = _SpyParseEventLogger();
      await ImportManager(
        _MockPersonalRecipeOperations(),
        eventLogger: spy,
        links: ImportLinks(httpClient: () => client, llmEnhancement: () => llm),
      ).autoImport('http://8.8.8.8/blog');

      expect(llm.seen, hasLength(1));
      expect(spy.events, hasLength(1));
      expect(spy.events.single.usedLlm, isTrue);
      expect(spy.events.single.estimatedCostUsd, 0.0012);
    });

    test('a TikTok caption that needs a screenshot is still one call, and '
        'the import keeps its cost', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      final getIt = GetIt.instance;
      final client = MockClient(
        (req) async => req.url.host == 'www.tiktok.com'
            ? http.Response(
                '<script id="__UNIVERSAL_DATA_FOR_REHYDRATION__">'
                '{"__DEFAULT_SCOPE__":{"v":{"itemInfo":{"itemStruct":'
                '{"desc":"Kvallsmat med 2 dl gradde till alla!"}}}}}</script>',
                200,
                headers: {'content-type': 'text/html; charset=utf-8'},
              )
            : _htmlResponse(_unstructuredHtml()),
      );
      if (getIt.isRegistered<http.Client>()) getIt.unregister<http.Client>();
      getIt.registerSingleton<http.Client>(client);
      final tiktok = TikTokPipeline(
        llmService: llm,
        pages: HttpContentFetcher(
          httpClient: client,
          dnsLookup: (_) async => [InternetAddress('93.184.216.34')],
        ),
        importPage: (_) async => ImportResult.failure('nej'),
      );
      addTearDown(() {
        if (getIt.isRegistered<http.Client>()) getIt.unregister<http.Client>();
      });

      final spy = _SpyParseEventLogger();
      await ImportManager(
        _MockPersonalRecipeOperations(),
        eventLogger: spy,
        links: ImportLinks(
          tiktok: () => tiktok,
          httpClient: () => client,
          llmEnhancement: () => llm,
        ),
      ).autoImport('https://www.tiktok.com/@kock/video/123');

      expect(
        llm.seen,
        ['Kvallsmat med 2 dl gradde till alla!'],
        reason: 'TikTok asked, and the link fallback asks no second time',
      );
      expect(spy.events.single.usedLlm, isTrue);
      expect(spy.events.single.estimatedCostUsd, 0.0012);
    });
  });

  group('a page already on the screen (BUT-2484)', () {
    late int fetched;
    late UrlImportStrategy strategy;

    setUp(() {
      fetched = 0;
      strategy = _strategyWith((_) async {
        fetched++;
        return _htmlResponse(_unstructuredHtml());
      });
    });

    test(
      'its recipe is read from the markup handed over, with no request',
      () async {
        final result = await strategy.import(
          'http://8.8.8.8/lax',
          options: {
            ImportStrategy.pageHtmlOption: _jsonLdRecipeHtml(
              title: 'Laxpudding',
            ),
            'skipLlm': true,
          },
        );

        expect(fetched, 0);
        expect(result.recipe!.core.title, 'Laxpudding');
        expect(result.recipe!.core.sourceUrl, 'http://8.8.8.8/lax');
      },
    );

    test(
      'skipLlm keeps AI away from a page it would otherwise be asked about',
      () async {
        final llm = _CountingLlm();
        _linkedLlm = llm;
        addTearDown(() => _linkedLlm = null);
        Future<void> read(Map<String, dynamic> more) => strategy.import(
          'http://8.8.8.8/blogg',
          options: {
            ImportStrategy.pageHtmlOption: _unstructuredHtml(),
            ...more,
          },
        );

        await read({'skipLlm': true});
        expect(llm.seen, isEmpty);
        await read({});
        expect(llm.seen, hasLength(1));
        expect(fetched, 0);
      },
    );
  });
}

/// Answers every page with a paid failure and records what it was sent.
class _CountingLlm extends Fake implements LlmEnhancementService {
  final List<String> seen = [];

  /// The texts read as a post, which may lack steps. A web page never is.
  final List<String> asPost = [];

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<ImportResultV2> extractFromPageText(
    String pageText,
    String url, {
    int currentTier = 3,
  }) async {
    seen.add(pageText);
    return const ImportFailure(
      message: 'nej',
      errorCode: ImportErrorCode.parsingFailed,
      llmCost: 0.0012,
    );
  }

  @override
  Future<ImportResultV2> extractFromPostText(String text, String url) {
    asPost.add(text);
    return extractFromPageText(text, url);
  }
}

class _ConsentMissingLlm extends _CountingLlm {
  @override
  Future<ImportResultV2> extractFromPageText(
    String pageText,
    String url, {
    int currentTier = 3,
  }) async {
    seen.add(pageText);
    return const ImportFailure(
      message: 'nej',
      errorCode: ImportErrorCode.parsingFailed,
      aiNotRead: AiNotRead.consentMissing,
    );
  }
}

class _MockScraper extends Mock implements WebScraper {}

class _AnsweringLlm extends _CountingLlm {
  @override
  Future<ImportResultV2> extractFromPageText(
    String pageText,
    String url, {
    int currentTier = 3,
  }) async {
    seen.add(pageText);
    return ImportSuccess(
      recipe: Recipe(
        core: RecipeCore(
          title: 'AI-rätt',
          description: '',
          ingredients: const ['2 dl mjöl'],
          instructions: const ['Rör ihop.'],
          mealType: 'Middag',
          sourceUrl: url,
        ),
        type: RecipeType.personal,
      ),
      confidence: 0.8,
      pipeline: 'website',
      tier: 3,
      method: 'llm',
      usedLlm: true,
    );
  }
}

class _SpyParseEventLogger extends ParseEventLogger {
  final List<ImportEvent> events = [];

  @override
  void log(ImportEvent event) => events.add(event);
}

class _MockPersonalRecipeOperations extends Mock
    implements PersonalRecipeOperations {}
