/// Intent tests for [TikTokPipeline]: the video's public page is fetched, and
/// its caption is read by the rules, then the linked recipe page, then the AI,
/// and last handed to the user (text to mark up, or a screenshot).
///
/// The page is served by a `MockClient` behind the real `HttpContentFetcher`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:butlery/models/recipe/source_artefact.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/fetchers/http_content_fetcher.dart';
import 'package:butlery/services/import/import_strategy.dart';
import 'package:butlery/services/import/llm/llm_enhancement_service.dart';
import 'package:butlery/services/import/models/ai_not_read.dart';
import 'package:butlery/services/import/models/import_result_v2.dart';
import 'package:butlery/services/import/pipelines/tiktok_pipeline.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'tiktok_page_fixture.dart';

// ---------------------------------------------------------------------------
// Fakes
// ---------------------------------------------------------------------------

/// Records every call to [extractFromPostText] and returns a queued
/// `ImportResultV2`.
class _FakeLlmEnhancement extends Fake implements LlmEnhancementService {
  /// FIFO queue of canned responses. If empty, returns a generic failure.
  final List<ImportResultV2> responses = [];

  final List<String> seenTexts = [];
  final List<String> seenUrls = [];

  @override
  Future<ImportResultV2> extractFromPostText(
    String pageText,
    String url,
  ) async {
    seenTexts.add(pageText);
    seenUrls.add(url);
    if (responses.isEmpty) {
      return const ImportFailure(
        message: 'no canned response',
        errorCode: ImportErrorCode.unknown,
      );
    }
    return responses.removeAt(0);
  }
}

// ---------------------------------------------------------------------------
// Builders
// ---------------------------------------------------------------------------

http.Response _html(String body, {int status = 200}) => http.Response.bytes(
  utf8.encode(body),
  status,
  headers: {'content-type': 'text/html; charset=utf-8'},
);

/// The page of a video whose caption is [caption].
http.Response _videoPage(
  String? caption, {
  String? authorName = 'Testkocken',
  String? coverUrl = 'https://cdn.example/cover.jpg',
}) => _html(
  tikTokPage(
    caption == null
        ? null
        : tikTokItem(desc: caption, nickname: authorName, cover: coverUrl),
  ),
);

TikTokPipeline _pipelineWith({
  required Future<http.Response> Function(http.Request) responder,
  required _FakeLlmEnhancement llm,
  Future<ImportResult> Function(String url)? importPage,
  bool Function()? enabled,
}) => TikTokPipeline(
  llmService: llm,
  pages: HttpContentFetcher(
    httpClient: MockClient(responder),
    dnsLookup: (_) async => [InternetAddress('93.184.216.34')],
  ),
  importPage: importPage ?? (_) async => ImportResult.failure('ingen sida'),
  enabled: enabled ?? () => true,
);

/// Build a Recipe (used by tests that need the pipeline to copyWith on it).
Recipe _recipe({
  String title = 'Pannkakor',
  String? sourceUrl,
  SourceArtefact? sourceArtefact,
}) {
  final r = Recipe.personal(
    title: title,
    description: 'Klassiska svenska pannkakor',
    mealType: 'breakfast',
    ingredients: const ['3 ägg', '5 dl mjölk', '3 dl mjöl'],
    instructions: const ['Vispa.', 'Stek.'],
  );
  if (sourceUrl != null || sourceArtefact != null) {
    return r.copyWith(
      sourceUrl: sourceUrl,
      sourceArtefact: sourceArtefact,
    );
  }
  return r;
}

ImportSuccess _llmSuccess({Recipe? recipe}) {
  return ImportSuccess(
    recipe: recipe ?? _recipe(),
    confidence: 0.75,
    pipeline: 'video',
    tier: 5,
    method: 'llm-transcript',
    usedLlm: true,
    requiresReview: true,
  );
}

const _recipeCaption = '''Krämig pasta

Ingredienser:
300 g pasta
2 dl grädde
1 vitlöksklyfta

Gör så här:
Koka pastan enligt paketet.
Fräs vitlöken och häll i grädden, låt puttra.''';

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  late _FakeLlmEnhancement llm;

  setUp(() {
    llm = _FakeLlmEnhancement();
  });

  // =========================================================================
  // URL detection
  // =========================================================================
  group('canHandle / validateInput', () {
    late TikTokPipeline pipeline;

    setUp(() {
      pipeline = _pipelineWith(llm: llm, responder: (_) async => _html(''));
    });

    test('accepts the standard tiktok.com/@user/video/ID format', () {
      const url =
          'https://www.tiktok.com/@testkocken/video/7123456789012345678';
      expect(pipeline.canHandle(url), isTrue);
      expect(pipeline.validateInput(url), isTrue);
    });

    test('accepts vm.tiktok.com short links', () {
      const url = 'https://vm.tiktok.com/ZIeR8a2bC/';
      expect(pipeline.canHandle(url), isTrue);
      expect(pipeline.validateInput(url), isTrue);
    });

    test('accepts m.tiktok.com mobile links', () {
      const url = 'https://m.tiktok.com/v/7123456789012345678.html';
      expect(pipeline.canHandle(url), isTrue);
      expect(pipeline.validateInput(url), isTrue);
    });

    test('accepts tiktok.com/embed/ID web-player URLs', () {
      const url = 'https://www.tiktok.com/embed/7123456789012345678';
      expect(pipeline.canHandle(url), isTrue);
    });

    test('BUT-1092: a mixed-case host is accepted', () {
      const url =
          'https://www.TikTok.com/@testkocken/video/7123456789012345678';
      expect(
        pipeline.canHandle(url),
        isTrue,
        reason: 'BUT-1092: case-insensitive host must be accepted',
      );
    });

    test('rejects non-tiktok hosts even if URL is well-formed', () {
      expect(
        pipeline.canHandle('https://www.youtube.com/watch?v=abc123'),
        isFalse,
      );
      expect(
        pipeline.canHandle('https://www.instagram.com/p/ABC/'),
        isFalse,
      );
      expect(pipeline.canHandle('https://example.com/recipe'), isFalse);
    });

    test('rejects empty, whitespace, and obvious garbage', () {
      expect(pipeline.canHandle(''), isFalse);
      expect(pipeline.canHandle('   '), isFalse);
      expect(pipeline.canHandle('not a url'), isFalse);
    });

    test('rejects tiktok.com without a video/short-link path '
        '(profile URLs, search pages)', () {
      // Bug class: profile URL passes the substring check but has no video id —
      // must fail pattern match.
      expect(
        pipeline.canHandle('https://www.tiktok.com/@testkocken'),
        isFalse,
      );
      expect(
        pipeline.canHandle('https://www.tiktok.com/search?q=recept'),
        isFalse,
      );
    });

    test('canHandle and validateInput agree (same predicate)', () {
      // Pin: if anyone divergently weakens one, the strategy router and the
      // input-validation path go out of sync.
      const samples = [
        'https://www.tiktok.com/@a/video/7123456789012345678',
        'https://vm.tiktok.com/ZIeR8a2bC/',
        'https://www.youtube.com/watch?v=abc',
        '',
        'random',
      ];
      for (final s in samples) {
        expect(
          pipeline.canHandle(s),
          equals(pipeline.validateInput(s)),
          reason: 'mismatch on "$s"',
        );
      }
    });
  });

  group('fetching the page', () {
    const input =
        'https://www.tiktok.com/@testkocken/video/7123456789012345678';

    test('asks for the video page over https and without the query', () async {
      final asked = <Uri>[];
      final pipeline = _pipelineWith(
        llm: llm,
        responder: (req) async {
          asked.add(req.url);
          return _videoPage('');
        },
      );

      await pipeline.importV2(
        'http://www.tiktok.com/@testkocken/video/71?_t=8abc&u=456',
      );

      expect(asked, [
        Uri.parse('https://www.tiktok.com/@testkocken/video/71'),
      ]);
    });

    test('the recipe does not keep who shared the link', () async {
      final result = await _pipelineWith(
        llm: llm,
        responder: (_) async => _videoPage(_recipeCaption),
      ).importV2('https://www.tiktok.com/@testkocken/video/71?_t=8abc&u=456');

      expect(
        (result as ImportSuccess).recipe.sourceUrl,
        'https://www.tiktok.com/@testkocken/video/71',
      );
      expect('${result.metadata}', isNot(contains('u=456')));
    });

    test('a short link is followed to the video page', () async {
      final asked = <String>[];
      final pipeline = _pipelineWith(
        llm: llm,
        responder: (req) async {
          asked.add('${req.url}');
          return req.url.host == 'vm.tiktok.com'
              ? http.Response('', 301, headers: {'location': input})
              : _videoPage(_recipeCaption);
        },
      );

      final result = await pipeline.importV2('https://vm.tiktok.com/ZAbc12/');

      expect(asked, ['https://vm.tiktok.com/ZAbc12/', input]);
      expect((result as ImportSuccess).recipe.title, 'Krämig pasta');
    });

    test('switched off, no request is made and a screenshot is asked '
        'for', () async {
      var requests = 0;
      final pipeline = _pipelineWith(
        llm: llm,
        responder: (_) async {
          requests++;
          return _videoPage(_recipeCaption);
        },
        enabled: () => false,
      );

      final result = await pipeline.importV2(input);

      expect(requests, 0);
      expect(llm.seenTexts, isEmpty);
      expect((result as ImportNeedsScreenshot).url, input);
    });

    final unreadable = <String, Future<http.Response> Function(http.Request)>{
      'a refusing answer': (_) async => http.Response('blocked', 403),
      'a lost connection': (_) async =>
          throw http.ClientException('connection reset'),
      'a page without the video': (_) async => _videoPage(null),
      'a page over 5 MB': (_) async => _html('x' * (5 * 1024 * 1024 + 1)),
    };

    for (final entry in unreadable.entries) {
      test('${entry.key} asks for a screenshot without throwing', () async {
        final pipeline = _pipelineWith(llm: llm, responder: entry.value);

        final result = await pipeline.importV2(input);

        final ns = result as ImportNeedsScreenshot;
        expect(ns.platform, 'TikTok');
        expect(ns.url, input);
        expect(ns.thumbnailUrl, isNull);
        expect(llm.seenTexts, isEmpty);
      });
    }

    test('a video without text asks for a screenshot and keeps the cover, '
        'without an AI call', () async {
      final pipeline = _pipelineWith(
        llm: llm,
        responder: (_) async => _videoPage(''),
      );

      final result = await pipeline.importV2(input);

      final ns = result as ImportNeedsScreenshot;
      expect(ns.thumbnailUrl, 'https://cdn.example/cover.jpg');
      expect(ns.message, isNotEmpty);
      expect(llm.seenTexts, isEmpty);
    });
  });

  group('the linked recipe page', () {
    const input = 'https://www.tiktok.com/@testkocken/video/71';
    const linked = 'https://exempel.se/recept/pasta';
    const whole = 'Snabb pasta! Hela receptet: $linked';
    const mentioned =
        'Snabb favorit med 3 dl pasta och 1 dl grädde. Recept på pastan $linked';

    TikTokPipeline pipelineFor(
      String caption,
      Future<ImportResult> Function(String url) importPage,
    ) => _pipelineWith(
      llm: llm,
      responder: (_) async => _videoPage(caption),
      importPage: importPage,
    );

    test('is read before the AI, and wins', () async {
      final asked = <String>[];
      final pipeline = pipelineFor(whole, (url) async {
        asked.add(url);
        return ImportResult.success(_recipe(title: 'Sidans pasta'));
      });

      final result = await pipeline.importV2(input) as ImportSuccess;

      expect(asked, [linked]);
      expect(result.recipe.title, 'Sidans pasta');
      expect(result.method, 'caption-link');
      expect(result.usedLlm, isFalse);
      expect(result.requiresReview, isTrue);
      expect(llm.seenTexts, isEmpty);
    });

    final failing = <String, Future<ImportResult> Function(String)>{
      'fails': (_) async => ImportResult.failure('nej'),
      'throws': (_) async => throw StateError('nej'),
      'holds no steps': (_) async => ImportResult.success(
        _recipe().copyWith(instructions: const []),
      ),
    };

    for (final entry in failing.entries) {
      test('that ${entry.key} leaves the caption to the AI', () async {
        llm.responses.add(_llmSuccess());
        final pipeline = pipelineFor(mentioned, entry.value);

        final result = await pipeline.importV2(input) as ImportSuccess;

        expect(result.method, 'caption-llm');
        expect(llm.seenTexts, [mentioned]);
      });
    }

    test('that fails, when the caption says the whole recipe is there, asks '
        'for a screenshot without an AI call', () async {
      llm.responses.add(_llmSuccess());
      final pipeline = pipelineFor(
        whole,
        (_) async => ImportResult.failure('nej'),
      );

      final result = await pipeline.importV2(input);

      expect(result, isA<ImportNeedsScreenshot>());
      expect(llm.seenTexts, isEmpty);
    });
  });

  group('what counts as a recipe', () {
    const input = 'https://www.tiktok.com/@testkocken/video/71';
    const caption =
        'En lång och fin beskrivning av mina bästa pannkakor, rörda med ägg, '
        'mjölk och mjöl i en stor bunke.';

    TikTokPipeline pipelineFor(String text) => _pipelineWith(
      llm: llm,
      responder: (_) async => _videoPage(text),
    );

    test('a caption that says the whole recipe is in the bio asks for a '
        'screenshot without an AI call', () async {
      for (final place in [
        'Hela receptet finns i min bio',
        'Hela receptet: länk i bio',
        'Hela receptet? Länk i bio',
        'Full recipe: link in bio',
      ]) {
        llm.responses.add(_llmSuccess());

        final result = await pipelineFor(
          'Krämig pasta med 300 g pasta och 2 dl grädde. $place',
        ).importV2(input);

        expect(result, isA<ImportNeedsScreenshot>(), reason: place);
        expect(llm.seenTexts, isEmpty, reason: place);
      }
    });

    test('a whole list of ingredients is read although the rest is in the '
        'bio', () async {
      llm.responses.add(_llmSuccess());

      final result = await pipelineFor(
        'Ingredienser: 300 g pasta 2 dl grädde 1 msk smör 50 g ost. '
        'Hela receptet finns i min bio',
      ).importV2(input);

      expect(result, isA<ImportSuccess>());
      expect(llm.seenTexts, hasLength(1));
    });

    test('a link to something else after the recipe does not send the user '
        'away from it', () async {
      llm.responses.add(_llmSuccess());

      final result = await pipelineFor(
        'Recept: 3 dl mjöl 1 dl socker 2 ägg Vispa. '
        'Förklädet https://exempel.se/forklade',
      ).importV2(input);

      expect(result, isA<ImportSuccess>());
      expect(llm.seenTexts, hasLength(1));
    });

    test('an AI answer with one ingredient is not a recipe, and its cost is '
        'kept', () async {
      llm.responses.add(
        ImportSuccess(
          recipe: _recipe().copyWith(ingredients: const ['ägg', ' ']),
          confidence: 0.7,
          pipeline: 'video',
          tier: 5,
          method: 'llm',
          usedLlm: true,
          metadata: const {'llmCost': 0.0012},
        ),
      );

      final result = await pipelineFor(caption).importV2(input);

      final assist = result as ImportNeedsAssistance;
      expect(assist.extractedText, caption);
      expect(assist.partialData?['usedLlm'], isTrue);
      expect(assist.partialData?['llmCost'], 0.0012);
    });

    test('an AI answer with ingredients and no steps is a recipe', () async {
      llm.responses.add(
        _llmSuccess(
          recipe: _recipe().copyWith(
            title: '🍩 Donuts',
            instructions: const [],
          ),
        ),
      );

      final result = await pipelineFor(caption).importV2(input);

      expect((result as ImportSuccess).recipe.ingredients, hasLength(3));
      expect(result.recipe.title, 'Donuts');
    });

    test('a caption whose ingredient rows have run together is left to the '
        'AI, egg and all', () async {
      const runTogether =
          'Snabba donuts i ugn Du behöver: 3 dl mjöl 1 dl socker 1,5 dl mjölk '
          '2 tsk bakpulver 1 uppvispat ägg 1 msk smält smör Vispa ihop alla '
          'ingredienser. Grädda mitt i ugnen i ca 10 min.';
      llm.responses.add(_llmSuccess());

      final result = await pipelineFor(runTogether).importV2(input);

      expect((result as ImportSuccess).method, 'caption-llm');
      expect(llm.seenTexts.single, contains('1 uppvispat ägg'));
    });
  });

  // =========================================================================
  // Emoji-parsed tier-2 success
  // =========================================================================
  group('emoji-parsed tier-2 success', () {
    const input =
        'https://www.tiktok.com/@testkocken/video/7123456789012345678';

    /// Caption with 3 emoji-prefixed measurement lines + 1 emoji instruction.
    // Valid emojis from `_cookingEmojis`: 🥚 egg, 🥛 milk, 🧈 butter,
    // 🧀 cheese, 🧂 salt. Each line below has a numeric measurement so
    // `_looksLikeMeasurement` matches.
    const emojiCaption = '''
Pannkakor receptet jag lovat! ✨
🥚 3 st ägg
🥛 5 dl mjölk
🧈 50 g smör
🧂 1 krm salt
Tid: 20 min
#recept #pannkakor''';

    test(
      'the original caption supplies the yield after an AI reading',
      () async {
        llm.responses.add(
          _llmSuccess(recipe: _recipe().copyWith(portions: 20)),
        );
        final pipeline = _pipelineWith(
          llm: llm,
          responder: (_) async => _videoPage(
            '$emojiCaption\nGer 20 bullar',
            coverUrl: 'javascript:invalid',
          ),
        );
        final result = await pipeline.importV2(input) as ImportSuccess;
        expect(result.usedLlm, isTrue);
        expect(result.recipe.core.yieldText, '20 bullar');
        expect(result.recipe.portions, isNull);
        expect(result.recipe.imageUrls, isEmpty);
      },
    );

    test('returns ImportSuccess with tier=2 / method=emoji-llm / '
        'confidence=0.7 and propagates metadata', () async {
      llm.responses.add(_llmSuccess(recipe: _recipe(title: 'Pannkakor')));
      final pipeline = _pipelineWith(
        llm: llm,
        responder: (_) async => _videoPage(
          emojiCaption,
          authorName: 'testkocken',
          coverUrl: 'https://cdn.tt/thumb.jpg',
        ),
      );

      final result = await pipeline.importV2(input);

      expect(result, isA<ImportSuccess>());
      final s = result as ImportSuccess;
      expect(s.pipeline, 'tiktok');
      expect(s.tier, 2);
      expect(s.method, 'emoji-llm');
      expect(s.confidence, 0.7);
      expect(s.usedLlm, isTrue);
      expect(
        s.requiresReview,
        isTrue,
        reason: 'LLM extractions always need user review',
      );
      expect(s.metadata?['videoUrl'], input);
      expect(s.metadata?['authorName'], 'testkocken');
      expect(s.metadata?['thumbnailUrl'], 'https://cdn.tt/thumb.jpg');
      expect(s.recipe.imageUrls, ['https://cdn.tt/thumb.jpg']);
      expect(s.recipe.copyWith(imageUrls: const []).imageUrls, isEmpty);
      expect(
        s.metadata?['emojiIngredientCount'],
        greaterThanOrEqualTo(3),
        reason:
            'pin the tier-2 entry condition — drift breaks the '
            'analytics that distinguish emoji-vs-prose recipes',
      );
    });

    test('passes formatted emoji block to LLM '
        '(not the raw caption)', () async {
      llm.responses.add(_llmSuccess());
      final pipeline = _pipelineWith(
        llm: llm,
        responder: (_) async => _videoPage(emojiCaption),
      );

      await pipeline.importV2(input);

      expect(llm.seenTexts.length, 1);
      final sent = llm.seenTexts.first;
      // The Swedish formatter header is the smoking gun that we routed
      // through _formatEmojiParsedForLlm, not just the raw caption.
      expect(sent, contains('Identifierade ingredienser:'));
      expect(sent, contains('Originaltext från TikTok:'));
      // Original caption is also embedded so LLM has full context.
      expect(sent, contains('50 g smör'));
      expect(llm.seenUrls.first, input);
    });
  });

  // =========================================================================
  // BUT-980 / BUT-1045 invariants
  // =========================================================================
  group('BUT-980 sourceUrl + BUT-1045 sourceArtefact wiring', () {
    const input =
        'https://www.tiktok.com/@testkocken/video/7123456789012345678';

    test('tier-2 success: LLM recipe gets sourceUrl=input and a tiktokCaption '
        'SourceArtefact whose payload equals the raw caption', () async {
      const caption = '''
🥚 3 st ägg
🥛 5 dl mjölk
🧈 50 g smör
🧂 1 krm salt
Tid: 20 min''';
      // LLM intentionally returns a recipe with NO source data — pipeline
      // must wire it in.
      llm.responses.add(_llmSuccess(recipe: _recipe(title: 'Pannkakor')));

      final pipeline = _pipelineWith(
        llm: llm,
        responder: (_) async => _videoPage(caption),
      );

      final result = await pipeline.importV2(input) as ImportSuccess;

      expect(result.tier, 2);
      expect(
        result.recipe.sourceUrl,
        input,
        reason: 'BUT-980: lost source-URL = lost "Open on TikTok" link',
      );
      final artefact = result.recipe.core.sourceArtefact;
      expect(
        artefact,
        isNotNull,
        reason: 'BUT-1045: lost artefact = no offline re-extract',
      );
      expect(artefact!.type, SourceArtefactType.tiktokCaption);
      expect(
        artefact.payload,
        caption,
        reason:
            'artefact payload MUST be the raw caption, not the '
            'formatted emoji block we sent to the LLM (we want to be able '
            'to re-extract from the original)',
      );
    });

    test('tier-3 (caption-LLM): LLM recipe gets sourceUrl + SourceArtefact '
        'wired through the second code path too', () async {
      // Prose caption (no emoji structure) → skip tier 2, hit tier 3 directly.
      const caption =
          'Här är mitt favoritrecept på pannkakor. Du behöver bara tre saker: '
          'ägg, mjölk och mjöl. Vispa ihop till en jämn smet och stek små '
          'pannkakor i smör på medelvärme.';
      llm.responses.add(_llmSuccess(recipe: _recipe(title: 'Pannkakor')));
      final pipeline = _pipelineWith(
        llm: llm,
        responder: (_) async => _videoPage(caption),
      );

      final result = await pipeline.importV2(input) as ImportSuccess;

      expect(result.tier, 3, reason: 'no emoji measurements ⇒ skip tier 2');
      expect(result.method, 'caption-llm');
      expect(result.recipe.sourceUrl, input);
      expect(
        result.recipe.core.sourceArtefact?.type,
        SourceArtefactType.tiktokCaption,
      );
      expect(result.recipe.core.sourceArtefact?.payload, caption);
    });
  });

  // =========================================================================
  // Emoji parsing succeeded but LLM failed
  // =========================================================================
  group('emoji-parsed but emoji-LLM failed', () {
    const input =
        'https://www.tiktok.com/@testkocken/video/7123456789012345678';

    const emojiCaption = '''
🥚 3 st ägg
🥛 5 dl mjölk
🧈 50 g smör
Tid: 20 min''';

    test('the emoji-structured caption is the only model call: a failure '
        'is not followed by a second (BUT-2239)', () async {
      llm.responses.add(
        const ImportFailure(
          message: 'no recipe',
          errorCode: ImportErrorCode.parsingFailed,
          llmCost: 0.0012,
        ),
      );
      llm.responses.add(_llmSuccess());

      final pipeline = _pipelineWith(
        llm: llm,
        responder: (_) async => _videoPage(emojiCaption),
      );

      final result = await pipeline.importV2(input);

      expect(result, isNot(isA<ImportSuccess>()));
      expect(llm.seenTexts, hasLength(1));
      expect(
        llm.seenTexts.single,
        contains('Identifierade ingredienser:'),
      );
    });
  });

  // =========================================================================
  // Rate-limit short-circuit → ImportNeedsAssistance
  // =========================================================================
  group('rate-limit handling', () {
    const input =
        'https://www.tiktok.com/@testkocken/video/7123456789012345678';
    const caption =
        'En lång och fin beskrivning av mitt favoritrecept på pannkakor med '
        '3 dl mjöl, längre än femtio tecken så vi hamnar i lång-caption-grenen.';

    test('a caption AI did not read says why, also when it is too short to '
        'mark up', () async {
      for (final (text, reason) in [
        (caption, AiNotRead.consentMissing),
        ('Pasta med 2 dl grädde och lök', AiNotRead.unavailable),
      ]) {
        llm.responses.add(
          ImportFailure(
            message: 'nej',
            errorCode: ImportErrorCode.parsingFailed,
            aiNotRead: reason,
          ),
        );
        final result = await _pipelineWith(
          llm: llm,
          responder: (_) async => _videoPage(text),
        ).importV2(input);

        expect(AiNotRead.of(result.toLegacyResult().metadata), reason);
      }
    });

    test('LLM returns rateLimited ⇒ ImportNeedsAssistance with caption + '
        'partial data (NOT ImportFailure)', () async {
      llm.responses.add(
        const ImportFailure(
          message: 'rate limited',
          errorCode: ImportErrorCode.rateLimited,
          retryAfter: Duration(minutes: 5),
          aiNotRead: AiNotRead.quotaUsed,
        ),
      );

      final pipeline = _pipelineWith(
        llm: llm,
        responder: (_) async => _videoPage(
          caption,
          authorName: 'testkocken',
          coverUrl: 'https://cdn.tt/thumb.jpg',
        ),
      );

      final result = await pipeline.importV2(input);

      expect(
        result,
        isA<ImportNeedsAssistance>(),
        reason:
            'Quota-cost contract: rate-limit denial ≠ error toast. The '
            'user has already paid the import attempt with a long-press; '
            'we owe them a manual path.',
      );
      final a = result as ImportNeedsAssistance;
      expect(a.extractedText, caption);
      expect(a.thumbnailUrl, 'https://cdn.tt/thumb.jpg');
      expect(a.partialData?['videoUrl'], input);
      expect(a.partialData?['authorName'], 'testkocken');
      expect(a.suggestedTitle, isNotNull);
      expect(
        AiNotRead.of(result.toLegacyResult().metadata),
        AiNotRead.quotaUsed,
      );
    });
  });

  // =========================================================================
  // Length-boundary fallbacks
  // =========================================================================
  group('no-recipe fallback boundary', () {
    const input =
        'https://www.tiktok.com/@testkocken/video/7123456789012345678';

    test('long caption (>50 chars) with no LLM recipe ⇒ '
        'ImportNeedsAssistance (paste path)', () async {
      const caption =
          'En lång prosa-beskrivning med 3 dl mjöl utan recept-struktur men '
          'över femtio tecken så användaren får ändå en chans att markera.';
      // Verify the test premise.
      expect(caption.length, greaterThan(50));

      llm.responses.add(
        ImportNeedsAssistance(
          extractedText: caption,
          message: 'AI kunde inte extrahera',
        ),
      );

      final pipeline = _pipelineWith(
        llm: llm,
        responder: (_) async => _videoPage(
          caption,
          authorName: 'someone',
        ),
      );

      final result = await pipeline.importV2(input);

      expect(result, isA<ImportNeedsAssistance>());
      final a = result as ImportNeedsAssistance;
      // Pipeline wraps a fresh NeedsAssistance — it must carry our caption,
      // not be a silently dropped passthrough of the LLM's variant.
      expect(a.extractedText, caption);
      expect(a.partialData?['videoUrl'], input);
      expect(llm.seenTexts, hasLength(1));
    });

    test('a post that only counts what a dish holds asks for a screenshot '
        'without asking the AI', () async {
      final pipeline = _pipelineWith(
        llm: llm,
        responder: (_) async => _videoPage(
          'Bästa lunchlådan! Den innehåller 59g protein per portion och räcker '
          'hela veckan #lunch #mealprep #protein',
        ),
      );
      final result = await pipeline.importV2(input) as ImportNeedsScreenshot;
      expect(result.usedLlm, isFalse);
      expect(llm.seenTexts, isEmpty);
    });

    test('a caption the AI read and found nothing in asks for a screenshot '
        'when it holds no rows to mark up', () async {
      llm.responses.add(
        ImportFailure(
          message: 'inget recept',
          errorCode: ImportErrorCode.parsingFailed,
          llmCost: 0.0001,
        ),
      );
      final pipeline = _pipelineWith(
        llm: llm,
        responder: (_) async => _videoPage(
          'En saftig lasagne som alla i familjen verkligen älskar, och som vi '
          'gärna gör om och om igen när det är mörkt ute och man vill ha det '
          'mysigt hemma med dem man tycker om allra mest en sådan kväll, så '
          'spara den här och prova själv någon gång i helgen '
          '#lasagne #ost #smör #mjölk #recept',
        ),
      );
      final result = await pipeline.importV2(input) as ImportNeedsScreenshot;
      expect(result.usedLlm, isTrue);
    });

    test('short caption (≤50 chars) with no LLM recipe ⇒ '
        'ImportNeedsScreenshot (off-by-one boundary)', () async {
      const caption = 'Mums!'; // 5 chars, well under 50
      expect(caption.length, lessThanOrEqualTo(50));

      llm.responses.add(
        ImportNeedsAssistance(
          extractedText: caption,
          message: 'AI kunde inte extrahera',
        ),
      );

      final pipeline = _pipelineWith(
        llm: llm,
        responder: (_) async => _videoPage(caption),
      );

      final result = await pipeline.importV2(input);

      expect(
        result,
        isA<ImportNeedsScreenshot>(),
        reason:
            'Short captions have no useful text to paste, so we ask '
            'for a screenshot. Flipping the >/<= boundary would route '
            'every short caption into the assist UI with nothing to '
            'select.',
      );
    });
  });

  // =========================================================================
  // Legacy import() adapter
  // =========================================================================
  group('legacy import() adapter (V2 → ImportResult)', () {
    const input =
        'https://www.tiktok.com/@testkocken/video/7123456789012345678';

    test('ImportNeedsScreenshot is converted to a failure carrying '
        'needsScreenshot=true in metadata', () async {
      final pipeline = _pipelineWith(
        llm: llm,
        responder: (_) async =>
            _videoPage('', coverUrl: 'https://cdn.tt/thumb.jpg'),
      );

      final legacy = await pipeline.import(input);

      expect(legacy.isSuccess, isFalse);
      expect(
        legacy.needsAssistance,
        isFalse,
        reason:
            'screenshot is not assistance — it is a request for an '
            'image, the UI handles them in different branches',
      );
      expect(legacy.metadata?['needsScreenshot'], isTrue);
      expect(legacy.metadata?['platform'], 'TikTok');
      expect(legacy.metadata?['url'], input);
      expect(legacy.metadata?['thumbnailUrl'], 'https://cdn.tt/thumb.jpg');
    });

    test('ImportSuccess (tier 3) flows through with pipeline/tier/method '
        'metadata preserved + recipe present', () async {
      const caption =
          'Pannkakor recept idag! Du behöver ägg, mjölk och mjöl. '
          'Vispa till en jämn smet och stek små pannkakor i smör.';
      llm.responses.add(_llmSuccess(recipe: _recipe(title: 'Pannkakor')));

      final pipeline = _pipelineWith(
        llm: llm,
        responder: (_) async => _videoPage(caption),
      );

      final legacy = await pipeline.import(input);

      expect(legacy.isSuccess, isTrue);
      expect(legacy.recipe, isNotNull);
      expect(legacy.recipe!.title, 'Pannkakor');
      expect(
        legacy.recipe!.sourceUrl,
        input,
        reason: 'BUT-980 invariant must survive the V2→legacy adapter',
      );
      expect(legacy.metadata?['pipeline'], 'tiktok');
      expect(legacy.metadata?['tier'], 3);
      expect(legacy.metadata?['method'], 'caption-llm');
      expect(legacy.metadata?['usedLlm'], isTrue);
    });

    test('ImportNeedsAssistance flows through with extractedText preserved '
        '(needsAssistance=true)', () async {
      const caption =
          'En lång prosa-beskrivning med 3 dl mjöl utan recept-struktur men '
          'över femtio tecken så användaren får ändå chans att markera.';
      llm.responses.add(
        ImportNeedsAssistance(
          extractedText: caption,
          message: 'AI kunde inte extrahera',
        ),
      );

      final pipeline = _pipelineWith(
        llm: llm,
        responder: (_) async => _videoPage(caption),
      );

      final legacy = await pipeline.import(input);

      expect(legacy.isSuccess, isFalse);
      expect(legacy.needsAssistance, isTrue);
      expect(legacy.extractedText, caption);
      expect(legacy.metadata?['videoUrl'], input);
      expect(llm.seenTexts, hasLength(1));
    });
  });

  group('BUT-2239: the model call', () {
    const input =
        'https://www.tiktok.com/@testkocken/video/7123456789012345678';
    const caption =
        'En lång och fin beskrivning av mitt favoritrecept på pannkakor med '
        '3 dl mjöl, längre än femtio tecken så vi hamnar i lång-caption-grenen.';

    test('"utan AI" hands the caption to the user without a call', () async {
      final pipeline = _pipelineWith(
        llm: llm,
        responder: (_) async => _videoPage(caption),
      );

      final result = await pipeline.importV2(
        input,
        options: {'skipLlm': true},
      );

      expect(llm.seenTexts, isEmpty);
      expect(result, isA<ImportNeedsAssistance>());
      expect((result as ImportNeedsAssistance).extractedText, caption);
    });

    for (final (short, asked) in [
      ('Ägg, mjöl och ost!', false), // 18
      ('Ägg, mjöl och ost!!', false), // 19
      ('Ägg, mjöl och mjölk!', true), // 20
    ]) {
      test(
        'a caption of ${short.length} characters is '
        '${asked ? 'read by the AI' : 'refused by the server, so not sent'}',
        () async {
          final pipeline = _pipelineWith(
            llm: llm,
            responder: (_) async => _videoPage(short),
          );

          final result = await pipeline.importV2(input);

          expect(llm.seenTexts, asked ? [short] : isEmpty);
          expect(result, isA<ImportNeedsScreenshot>());
        },
      );
    }

    test('a call that found nothing still reports its cost', () async {
      llm.responses.add(
        const ImportNeedsAssistance(
          extractedText: 'Tre ägg',
          message: 'nej',
          partialData: {'usedLlm': true, 'llmCost': 0.0012},
        ),
      );
      final pipeline = _pipelineWith(
        llm: llm,
        responder: (_) async => _videoPage('$caption 2 dl grädde'),
      );

      final result = await pipeline.import(input);

      expect(result.needsAssistance, isTrue);
      expect(result.metadata?['usedLlm'], isTrue);
      expect(result.metadata?['llmCost'], 0.0012);
    });

    test('a successful call keeps its cost', () async {
      llm.responses.add(
        ImportSuccess(
          recipe: _recipe(),
          confidence: 0.75,
          pipeline: 'video',
          tier: 5,
          method: 'llm-transcript',
          usedLlm: true,
          requiresReview: true,
          metadata: const {'llmCost': 0.0012},
        ),
      );
      final pipeline = _pipelineWith(
        llm: llm,
        responder: (_) async => _videoPage(caption),
      );

      final result = await pipeline.import(input);

      expect(result.isSuccess, isTrue);
      expect(result.metadata?['usedLlm'], isTrue);
      expect(result.metadata?['llmCost'], 0.0012);
    });
  });

  group('rules first', () {
    const input =
        'https://www.tiktok.com/@testkocken/video/7123456789012345678';

    test('a caption laid out as a recipe is read by the rules and never '
        'reaches AI', () async {
      final pipeline = _pipelineWith(
        llm: llm,
        responder: (_) async => _videoPage(_recipeCaption),
      );

      final result = await pipeline.importV2(input);

      expect(llm.seenTexts, isEmpty);
      final s = result as ImportSuccess;
      expect(s.method, 'caption-rules');
      expect(s.usedLlm, isFalse);
      expect(s.requiresReview, isTrue);
      expect(s.metadata?['successfulTier'], 'RuleBased');
      expect(s.metadata?.containsKey('usedLlm'), isFalse);
      expect(s.recipe.title, 'Krämig pasta');
      expect(s.recipe.sourceUrl, input);
      expect(
        s.recipe.core.sourceArtefact?.type,
        SourceArtefactType.tiktokCaption,
      );
      expect(s.recipe.core.sourceArtefact?.payload, _recipeCaption);
    });

    test('a caption the rules cannot read still goes to AI', () async {
      llm.responses.add(_llmSuccess());
      final pipeline = _pipelineWith(
        llm: llm,
        responder: (_) async => _videoPage(
          'Krämig pasta på 15 min, koka pastan och häll i grädde!',
        ),
      );

      final result = await pipeline.importV2(input);

      expect(llm.seenTexts, hasLength(1));
      expect(
        (result as ImportSuccess).metadata?['successfulTier'],
        'LLM',
      );
    });

    test('the rules read the caption even when the user chose to go on '
        'without AI', () async {
      final pipeline = _pipelineWith(
        llm: llm,
        responder: (_) async => _videoPage(_recipeCaption),
      );

      final result = await pipeline.importV2(
        input,
        options: {'skipLlm': true},
      );

      expect((result as ImportSuccess).method, 'caption-rules');
    });
  });

  group('BUT-2609: the text\'s own recipe', () {
    const listed =
        'Lax med ris\n\nIngredienser:\n600 g lax\n3 dl ris\n2 msk smör\n'
        '1 tsk salt\n\nGör så här:\nKoka riset.\nStek laxen.';
    const unsure = 'Pannkakor\n\n3 dl mjöl\n6 dl mjölk\n3 ägg\n\nTid: 45 min';
    const nothing = 'En mysig kväll hos oss, tack för idag';

    const input =
        'https://www.tiktok.com/@testkocken/video/7123456789012345678';

    Future<ImportResultV2> imported(String caption) => _pipelineWith(
      llm: llm,
      responder: (_) async => _videoPage(caption),
    ).importV2(input);

    test('is used when the page it points to cannot be read', () async {
      final result = await imported(
        '$listed\n\nHela receptet: https://testkocken.example.com/lax',
      );

      expect((result as ImportSuccess).recipe.ingredients, hasLength(4));
      expect(llm.seenTexts, isEmpty);
    });

    for (final reason in [AiNotRead.quotaUsed, AiNotRead.unavailable]) {
      test('gives its ingredients when the AI is $reason', () async {
        llm.responses.add(
          ImportFailure(
            message: 'nej',
            errorCode: ImportErrorCode.parsingFailed,
            aiNotRead: reason,
          ),
        );

        final result = await imported(unsure) as ImportSuccess;

        expect(llm.seenTexts, hasLength(1));
        expect(result.recipe.ingredients, hasLength(3));
        expect(AiNotRead.of(result.metadata), reason);
      });
    }

    test('that holds no amount or food is never sent to the AI', () async {
      expect(await imported(nothing), isA<ImportNeedsScreenshot>());
      expect(llm.seenTexts, isEmpty);
    });
  });
}
