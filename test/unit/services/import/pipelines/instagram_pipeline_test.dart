/// Intent tests for [InstagramPipeline]: the post's page is fetched, and its
/// caption is read by the rules, then the AI, and last handed to the user
/// (text to mark up, or a screenshot). Links in the text are not followed.
library;

import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/models/recipe/source_artefact.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/llm/llm_enhancement_service.dart';
import 'package:butlery/services/import/models/ai_not_read.dart';
import 'package:butlery/services/import/models/import_result_v2.dart';
import 'package:butlery/services/import/pipelines/instagram_pipeline.dart';
import 'package:flutter_test/flutter_test.dart';

/// Records every call to [extractFromPostText] and returns a queued answer.
/// A call to any other method, the transcript one among them, throws.
class _FakeLlmEnhancement extends Fake implements LlmEnhancementService {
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

const _post = 'https://www.instagram.com/p/ABC123/';
const _shared = 'https://www.instagram.com/p/ABC123/?igsh=someone';

String _page(String? caption) {
  const head = '12 likes, 3 comments - someuser December 20, 2026';
  final content = caption == null
      ? head
      : '$head: &quot;${caption.replaceAll('"', '&quot;')}&quot;. ';
  return '<meta property="og:description" content="$content">';
}

Recipe _recipe({List<String>? ingredients}) => Recipe.personal(
  title: 'Pannkakor',
  description: 'Pannkakor',
  mealType: 'breakfast',
  ingredients: ingredients ?? const ['3 ägg', '5 dl mjölk', '3 dl mjöl'],
  instructions: const ['Vispa.', 'Stek.'],
);

ImportSuccess _llmSuccess({Recipe? recipe}) => ImportSuccess(
  recipe: recipe ?? _recipe(),
  confidence: 0.75,
  pipeline: 'page',
  tier: 5,
  method: 'llm',
  usedLlm: true,
  requiresReview: true,
);

const _recipeCaption = '''Krämig pasta

Ingredienser:
300 g pasta
2 dl grädde
1 vitlöksklyfta

Gör så här:
Koka pastan enligt paketet.
Fräs vitlöken och häll i grädden, låt puttra.''';

/// Long enough to mark up, and nothing the rules can read.
const _prose =
    'En lång och fin beskrivning av mina bästa pannkakor, rörda med ägg, '
    'mjölk och mjöl i en stor bunke.';

void main() {
  late _FakeLlmEnhancement llm;
  late List<String> fetched;

  setUp(() {
    llm = _FakeLlmEnhancement();
    fetched = [];
  });

  InstagramPipeline pipelineFor(String? html, {bool enabled = true}) =>
      InstagramPipeline(
        llmService: llm,
        fetchPage: (url) async {
          fetched.add(url);
          return html;
        },
        enabled: () => enabled,
      );

  group('which links it takes', () {
    test('a post, a reel and its own example', () {
      final pipeline = pipelineFor(null);
      for (final url in [_post, 'https://instagr.am/p/ABC', _shared]) {
        expect(pipeline.canHandle(url), isTrue, reason: url);
        expect(pipeline.validateInput(url), isTrue, reason: url);
      }
      expect(pipeline.canHandle(pipeline.inputExample), isTrue);
    });

    test('not a profile or another site', () {
      final pipeline = pipelineFor(null);
      for (final url in [
        'https://www.instagram.com/someuser/',
        'https://www.tiktok.com/@a/video/7',
        '',
      ]) {
        expect(pipeline.canHandle(url), isFalse, reason: url);
        expect(pipeline.validateInput(url), isFalse, reason: url);
      }
    });

    test('is known to the import manager as instagram', () {
      final pipeline = pipelineFor(null);
      expect(pipeline.strategyName, 'instagram');
      expect(pipeline.description, contains('Instagram'));
    });
  });

  group('a caption the rules can read', () {
    test('becomes a recipe without an AI call, and keeps the post\'s address '
        'without the query, and the caption', () async {
      final result = await pipelineFor(_page(_recipeCaption)).importV2(_shared);

      final success = result as ImportSuccess;
      expect(fetched, [_post]);
      expect(llm.seenTexts, isEmpty);
      expect(success.usedLlm, isFalse);
      expect(success.requiresReview, isTrue);
      expect(success.recipe.title, 'Krämig pasta');
      expect(success.recipe.sourceUrl, _post);
      expect(success.metadata?['postUrl'], _post);
      expect(
        success.recipe.core.sourceArtefact?.type,
        SourceArtefactType.instagramCaption,
      );
      expect(success.recipe.core.sourceArtefact?.payload, _recipeCaption);
    });
  });

  test('a share link is replaced by the address the page gives itself, since '
      'its code is the sharer\'s own', () async {
    final page =
        '${_page(_recipeCaption)}'
        '<meta property="og:url" '
        'content="https://www.instagram.com/someuser/p/ABC123/">';

    final result = await pipelineFor(
      page,
    ).importV2('https://www.instagram.com/share/p/SHARER/');

    expect(fetched, ['https://www.instagram.com/share/p/SHARER/']);
    final success = result as ImportSuccess;
    expect(success.recipe.sourceUrl, _post);
    expect(success.metadata.toString(), isNot(contains('SHARER')));
  });

  group('the AI', () {
    test('reads the caption as page text, and its recipe keeps the post\'s '
        'address and the caption', () async {
      llm.responses.add(_llmSuccess());

      final result = await pipelineFor(_page(_prose)).importV2(_shared);

      final success = result as ImportSuccess;
      expect(llm.seenTexts, [_prose]);
      expect(llm.seenUrls, [_post]);
      expect(success.method, 'caption-llm');
      expect(success.usedLlm, isTrue);
      expect(success.recipe.sourceUrl, _post);
      expect(success.metadata?['postUrl'], _post);
      expect(
        success.recipe.core.sourceArtefact?.type,
        SourceArtefactType.instagramCaption,
      );
      expect(success.recipe.core.sourceArtefact?.payload, _prose);
    });

    test('an answer with one ingredient is not a recipe', () async {
      llm.responses.add(
        _llmSuccess(recipe: _recipe(ingredients: const ['ägg', ' '])),
      );

      final result = await pipelineFor(_page(_prose)).importV2(_post);

      final assist = result as ImportNeedsAssistance;
      expect(assist.extractedText, _prose);
      expect(assist.partialData?['postUrl'], _post);
      expect(assist.partialData?['usedLlm'], isTrue);
    });

    test('is not asked when the caller says so', () async {
      final result = await pipelineFor(
        _page(_prose),
      ).importV2(_post, options: {'skipLlm': true});

      expect(llm.seenTexts, isEmpty);
      expect((result as ImportNeedsAssistance).extractedText, _prose);
    });

    for (final length in [18, 19, 20]) {
      test('a caption of $length characters is '
          '${length < 20 ? 'not sent' : 'sent'}', () async {
        final caption = 'Ägg, mjöl och mjölk!'.substring(0, length);

        final result = await pipelineFor(_page(caption)).importV2(_post);

        expect(llm.seenTexts, length < 20 ? isEmpty : [caption]);
        expect(result, isA<ImportNeedsScreenshot>());
      });
    }

    test('out of quota, the caption goes to the user to mark up', () async {
      llm.responses.add(
        const ImportFailure(
          message: 'rate limited',
          errorCode: ImportErrorCode.rateLimited,
        ),
      );

      final result = await pipelineFor(_page(_prose)).importV2(_shared);

      final assist = result as ImportNeedsAssistance;
      expect(assist.extractedText, _prose);
      expect(assist.message, AppLocale.current.importErrorAiQuotaExhausted);
      expect(assist.partialData?['postUrl'], _post);
    });
  });

  group('the title offered with the caption', () {
    Future<String?> titleFor(String caption) async {
      final result = await pipelineFor(_page(caption)).importV2(_post);
      return (result as ImportNeedsAssistance).suggestedTitle;
    }

    test('is a short first line', () async {
      expect(await titleFor('Mormors paj\n$_prose'), 'Mormors paj');
    });

    test('is left out when the first line is long', () async {
      expect(await titleFor('$_prose $_prose'), isNull);
    });
  });

  group('a recipe that is somewhere else', () {
    for (final caption in [
      'Krämig pasta med 300 g pasta och 2 dl grädde. Receptet i bio',
      'Snabb pasta! Hela receptet: https://exempel.se/recept/pasta',
    ]) {
      test('"$caption" asks for a screenshot without an AI call', () async {
        llm.responses.add(_llmSuccess());

        final result = await pipelineFor(_page(caption)).importV2(_shared);

        final screenshot = result as ImportNeedsScreenshot;
        expect(screenshot.url, _post);
        expect(screenshot.message, AppLocale.current.importErrorNoRecipeFound);
        expect(llm.seenTexts, isEmpty);
      });
    }

    test('a link in the caption is not followed', () async {
      llm.responses.add(_llmSuccess());

      await pipelineFor(
        _page(
          'Snabb favorit med 2 dl grädde. Recept på pastan '
          'https://exempel.se/recept/x',
        ),
      ).importV2(_post);

      expect(fetched, [_post]);
      expect(llm.seenTexts, hasLength(1));
    });
  });

  group('a post that cannot be read', () {
    for (final entry in {
      'no page': null,
      'a page without a caption': _page(null),
    }.entries) {
      test('${entry.key} asks for a screenshot without an AI call', () async {
        final result = await pipelineFor(entry.value).importV2(_shared);

        final screenshot = result as ImportNeedsScreenshot;
        expect(screenshot.platform, 'Instagram');
        expect(screenshot.url, _post);
        expect(
          screenshot.message,
          AppLocale.current.importErrorCouldNotReachPage,
        );
        expect(llm.seenTexts, isEmpty);
      });
    }

    test('the older import() marks it for the screenshot prompt', () async {
      final legacy = await pipelineFor(null).import(_shared);

      expect(legacy.isSuccess, isFalse);
      expect(legacy.needsAssistance, isFalse);
      expect(legacy.metadata?['needsScreenshot'], isTrue);
      expect(legacy.metadata?['platform'], 'Instagram');
      expect(legacy.metadata?['url'], _post);
    });

    test('switched off, no page is fetched', () async {
      final result = await pipelineFor(
        _page(_recipeCaption),
        enabled: false,
      ).importV2(_shared);

      expect(fetched, isEmpty);
      expect(llm.seenTexts, isEmpty);
      expect((result as ImportNeedsScreenshot).url, _post);
    });
  });

  group('BUT-2609: the text\'s own recipe', () {
    const listed =
        'Lax med ris\n\nIngredienser:\n600 g lax\n3 dl ris\n2 msk smör\n'
        '1 tsk salt\n\nGör så här:\nKoka riset.\nStek laxen.';
    const unsure = 'Pannkakor\n\n3 dl mjöl\n6 dl mjölk\n3 ägg\n\nTid: 45 min';
    const nothing = 'En mysig kväll hos oss, tack för idag';

    Future<ImportResultV2> imported(String caption) =>
        pipelineFor(_page(caption)).importV2(_post);

    test('is used also when it says the recipe is on a site', () async {
      final result = await imported(
        '$listed\n\nHela receptet finns på bloggen',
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
