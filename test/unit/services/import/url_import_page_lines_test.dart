/// The link import with the page-line question (BUT-2609): only a page without
/// a whole recipe in its data is asked about, at most the page-line questions
/// are paid for, and with the flag off nothing changes.
library;

import 'package:cloud_functions/cloud_functions.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/account/user_consent.dart';
import 'package:butlery/repositories/site_config_repository.dart';
import 'package:butlery/services/account/ai_reading_no_store.dart';
import 'package:butlery/services/account/consent_service.dart';
import 'package:butlery/services/import/import_strategy.dart';
import 'package:butlery/services/import/import_cancel.dart';
import 'package:butlery/services/import/import_links.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/import/import_rate_limiter.dart';
import 'package:butlery/services/import/llm/llm_enhancement_service.dart';
import 'package:butlery/services/import/models/ai_not_read.dart';
import 'package:butlery/services/import/models/import_result_v2.dart';
import 'package:butlery/services/import/models/rate_limit_models.dart';
import 'package:butlery/services/import/page_lines/left_out_food.dart';
import 'package:butlery/services/import/page_lines/page_lines_reading.dart';
import 'package:butlery/services/import/url_import_strategy.dart';
import 'package:butlery/services/llm/llm_models.dart';
import 'package:butlery/services/llm/llm_service.dart';
import 'package:butlery/services/parsing/ingredient_parsing_strategy.dart';
import 'package:butlery/services/parsing/recipe_parser_service.dart';
import 'package:butlery/services/unified/operations/personal_recipe_operations.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../parsing/_fake_local_recipe_cache.dart';
import 'page_lines/registry_allergens.dart';

class _Llm extends Mock implements LlmEnhancementService {
  PageLinesResponse Function(PageLinesRequest)? answer;
  final asked = <PageLinesRequest>[];

  /// Calls to the older AI reading of the whole text.
  int older = 0;

  /// What the older reading answers; without one it fails.
  ImportResultV2? olderAnswer;

  @override
  bool get isSwitchedOff => false;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<PageLinesResponse> askAboutPageLines(PageLinesRequest request) async {
    asked.add(request);
    return answer?.call(request) ??
        (throw const LlmException('nere', code: 'unavailable'));
  }

  @override
  Future<ImportResultV2> extractFromPageText(
    String pageText,
    String url, {
    int currentTier = 3,
  }) async {
    older++;
    return olderAnswer ?? (throw StateError('nere'));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.isMethod) older++;
    return super.noSuchMethod(invocation);
  }
}

class _Recipes extends Mock implements PersonalRecipeOperations {}

class _No extends Fake implements AiReadingNoStore {
  _No(this.said);

  final bool said;

  @override
  Future<bool> saidNo() async => said;
}

class _Limiter extends Fake implements ImportRateLimiter {
  @override
  Future<bool> isLlmAvailable() async => true;

  @override
  Future<RateLimitResult> checkLimit(ImportOperation operation) async =>
      const RateLimitAllowed(
        remainingInWindow: 9,
        limitType: LimitType.perMinute,
      );
}

class _Consent extends Fake implements ConsentService {
  bool given = false;

  @override
  Future<bool> hasConsent(ConsentPurpose purpose) async => given;
}

/// The server, which only counts what is sent to it.
class _Server extends Fake implements FirebaseFunctions {
  int asked = 0;

  @override
  HttpsCallable httpsCallable(String name, {HttpsCallableOptions? options}) {
    asked++;
    throw StateError('no server in this test');
  }
}

/// Points at the lines by their words, as the AI does by their numbers.
PageLinesResponse Function(PageLinesRequest) _pointing(
  List<String> rows,
  List<String> steps,
) => (request) {
  if (request.isSecondQuestion) {
    return PageLinesResponse(
      success: true,
      estimatedCost: 0.001,
      skipped: {for (final i in request.asked!) i: SkippedKind.other},
    );
  }
  PointedRow at(String text) => PointedRow([request.lines.indexOf(text)]);
  return PageLinesResponse(
    success: true,
    estimatedCost: 0.002,
    recipe: PointedRecipe(
      title: [request.lines.indexOf('Mormors plättar')],
      groups: [PointedGroup(null, rows.map(at).toList())],
      steps: steps.map(at).toList(),
    ),
  );
};

const _rows = ['3 ägg', '6 dl mjölk', '3 dl vetemjöl', '1 krm salt'];
const _steps = ['Vispa ihop smeten.', 'Stek plättarna i smör.'];

String _page({List<String>? data}) =>
    '''
<html><head><title>Mormors plättar</title>
${data == null ? '' : '''<script type="application/ld+json">{"@context":"https://schema.org","@type":"Recipe","name":"Mormors plättar","recipeIngredient":[${data.map((r) => '"$r"').join(',')}],"recipeInstructions":[${_steps.map((s) => '{"@type":"HowToStep","text":"$s"}').join(',')}]}</script>'''}
</head><body><h1>Mormors plättar</h1>
<p>Vi åt plättar hos mormor varje sommar, och nu lagar jag dem själv.</p>
<h2>Ingredienser</h2><ul>${_rows.map((r) => '<li>$r</li>').join()}</ul>
<h2>Gör så här</h2>${_steps.map((s) => '<p>$s</p>').join()}
<footer>Om bloggen</footer></body></html>''';

/// A page the rules make nothing of.
const _noRecipe =
    '<html><head><title>Resor</title></head><body><p>Vi skriver om resor och '
    'böcker och allt vi ser på vägen när vi är ute och far.</p></body></html>';

void main() {
  late RecipeParserService parser;
  late AllergenReader allergensOf;
  late _Llm llm;
  AiNotRead? whyNoAi;
  var saidNo = false;

  /// A guest whose readings are used up.
  var usedUp = false;

  setUpAll(() async {
    await TestServiceLocator.initialize();
    parser = RecipeParserService(
      getCurrentUserId: () => 'u1',
      siteConfigRepository: SiteConfigRepository(
        firestore: FakeFirebaseFirestore(),
      ),
      ingredientStrategy: IngredientParsingStrategy(),
      cache: FakeLocalRecipeCache(),
    );
    await parser.init();
    allergensOf = (await registryAllergens()).allergensOf;
  });
  tearDownAll(TestServiceLocator.reset);

  setUp(() {
    llm = _Llm()..answer = _pointing(_rows, _steps);
    whyNoAi = null;
    saidNo = false;
    usedUp = false;
  });

  Future<ImportResult> import(
    String html, {
    bool flag = true,
    LlmEnhancementService? service,
    Map<String, dynamic> options = const {},
  }) =>
      UrlImportStrategy(
        recipeParser: () => parser,
        llmEnhancement: () => service ?? llm,
        pageLines: () => flag
            ? PageLinesReading(
                llmEnhancement: () => llm,
                whyNoAi: () async => usedUp ? AiNotRead.quotaUsed : whyNoAi,
                saidNo: () async => saidNo,
                allergensOf: allergensOf,
              )
            : null,
        aiReadingNo: () => _No(saidNo),
        whyNoAi: () async => usedUp ? AiNotRead.quotaUsed : whyNoAi,
      ).import(
        'https://plattar.example/recept',
        options: {
          ImportStrategy.pageHtmlOption: html,
          UrlImportStrategy.plainHttpOnlyOption: true,
          ...options,
        },
      );

  /// What an import hands on, without the clock readings.
  Object seen(ImportResult r) => [
    r.recipe?.title,
    r.recipe?.ingredients,
    r.recipe?.instructions,
    r.recipe?.portions,
    r.recipe?.sourceText,
    r.errorCode,
    r.metadata?['successfulTier'],
    r.metadata?['extraction_method'],
    r.metadata?[AiNotRead.metadataKey],
    r.metadata?['usedLlm'],
  ];

  test('a page with a whole recipe in its data is read without AI', () async {
    final result = await import(_page(data: _rows));

    expect(llm.asked, isEmpty);
    expect(result.recipe!.ingredients, hasLength(4));
    expect(result.metadata!['noRecipeData'], isFalse);
    expect(seen(result), seen(await import(_page(data: _rows), flag: false)));
  });

  test(
    'data that leaves out a food of the page\'s list is not enough',
    () async {
      final result = await import(_page(data: ['3 ägg', '3 dl vetemjöl']));

      expect(llm.asked, hasLength(1));
      expect(result.recipe!.ingredients, _rows);
      expect(result.metadata!['noRecipeData'], isTrue);
    },
  );

  test('a page without data is pointed at, kept for review and named in the '
      'log', () async {
    final result = await import(_page());

    expect(result.recipe!.ingredients, _rows);
    expect(result.recipe!.instructions, _steps);
    expect(result.recipe!.title, 'Mormors plättar');
    expect(result.recipe!.sourceText, contains('Vispa ihop smeten.'));
    expect(result.metadata!['successfulTier'], 'PageLines');
    expect(result.metadata!['noRecipeData'], isTrue);
    expect(result.metadata!['usedLlm'], isTrue);
    expect(result.metadata!['llmCost'], 0.002);
    expect(result.metadata!['requiresReview'], isTrue);
    expect(llm.older, 0);
  });

  test('the server can report a skipped discussion too', () async {
    llm.answer = (request) {
      final reply = _pointing(_rows, _steps)(request);
      return PageLinesResponse(
        success: reply.success,
        estimatedCost: reply.estimatedCost,
        recipe: reply.recipe,
        skipped: reply.skipped,
        commentsOmitted: true,
      );
    };
    final result = await import(_page());
    expect(result.metadata!['commentsOmitted'], isTrue);
  });

  test('reader comments do not crowd out the recipe or later food', () async {
    final long = '<p>${'En läsares kommentar. ' * 220}</p>' * 11;
    final result = await import(
      _page().replaceFirst(
        '<footer>',
        '<section id="comments">$long</section><footer>',
      ),
    );
    expect(result.metadata!['commentsOmitted'], isTrue);
    expect(result.metadata!['successfulTier'], 'PageLines');
    expect(llm.asked.first.lines, contains('Om bloggen'));
    expect(llm.asked.first.lines.join(), isNot(contains('En läsares')));
    expect(result.recipe!.ingredients, _rows);
  });

  test(
    'step headings come from the page and stay beside their steps',
    () async {
      final html = _page().replaceFirst('<p>Vispa', '<h3>Smet:</h3><p>Vispa');
      llm.answer = (request) {
        final first = _pointing(_rows, _steps)(request);
        final recipe = first.recipe;
        if (recipe == null) return first;
        return PageLinesResponse(
          success: true,
          estimatedCost: 0,
          recipe: PointedRecipe(
            title: recipe.title,
            groups: recipe.groups,
            steps: [
              for (final step in recipe.steps)
                PointedRow(
                  step.lines,
                  const [],
                  request.lines.indexOf('Smet:'),
                ),
            ],
          ),
        );
      };
      final result = await import(html);
      expect(result.recipe!.instructions, _steps);
      expect(result.recipe!.core.instructionSections, ['Smet', 'Smet']);
    },
  );

  group('with the flag off', () {
    test('no page is asked about, and nothing new is said of it', () async {
      for (final html in [
        _page(),
        _page(data: _rows),
        _page(data: ['3 ägg', '3 dl vetemjöl']),
        _noRecipe,
      ]) {
        final result = await import(html, flag: false);
        expect(result.metadata?.containsKey('noRecipeData') ?? false, isFalse);
      }
      expect(llm.asked, isEmpty);
    });
  });

  group('without an answer', () {
    test('the rules\' reading is what it is with the flag off', () async {
      llm.answer = null;
      final off = seen(await import(_page(), flag: false));
      final on = await import(_page());

      expect(llm.asked, hasLength(1));
      // It may have been paid for, so the older reading is not tried as well.
      expect(on.metadata!['usedLlm'], isTrue);
      expect(on.recipe!.ingredients, (off as List)[1]);
      expect(on.metadata!['successfulTier'], off[6]);
      expect(on.metadata![AiNotRead.metadataKey], isNull);
    });

    test('a page the rules cannot read costs no second reading', () async {
      llm.answer = null;
      final result = await import(_noRecipe);

      expect(result.recipe, isNull);
      expect(llm.older, 0);
    });

    test('a page too long for the question goes the older way', () async {
      final long = '<p>${'Mycket text om en lång resa. ' * 200}</p>' * 9;
      final result = await import(
        _page().replaceFirst('<footer>', '$long<footer>'),
      );

      expect(llm.asked, isEmpty);
      expect(result.recipe!.ingredients, isNotEmpty);
      expect(result.metadata!['successfulTier'], isNot('PageLines'));
      expect(result.metadata!.containsKey('usedLlm'), isFalse);
    });
  });

  group('without consent', () {
    setUp(() => whyNoAi = AiNotRead.consentMissing);

    test('the rules\' recipe comes with the question', () async {
      final result = await import(_page());

      expect(result.recipe!.ingredients, isNotEmpty);
      expect(
        AiNotRead.of(result.metadata),
        AiNotRead.consentMissing,
      );
      expect(llm.asked, isEmpty);
      expect(llm.older, 0);
    });

    test('and without it once the user has said no', () async {
      saidNo = true;
      final result = await import(_page());

      expect(result.recipe!.ingredients, isNotEmpty);
      expect(AiNotRead.of(result.metadata), isNull);
    });

    test('a page with whole data asks nothing', () async {
      final result = await import(_page(data: _rows));
      expect(AiNotRead.of(result.metadata), isNull);
    });

    test('a page AI could have read says so, also after a no and without a '
        'recipe (BUT-2808)', () async {
      for (final no in [false, true]) {
        saidNo = no;
        for (final html in [_page(), _noRecipe]) {
          final result = await import(html);
          expect(result.metadata!['aiCouldRead'], isTrue, reason: 'no: $no');
        }
      }
      expect(llm.asked, isEmpty);
      expect(llm.older, 0);
    });

    test('a page AI would not have been asked about does not', () async {
      saidNo = true;
      final long = '<p>${'Mycket text om en lång resa. ' * 200}</p>' * 9;
      for (final result in [
        await import(_page(data: _rows)),
        await import(_page(), flag: false),
        await import(_page().replaceFirst('<footer>', '$long<footer>')),
        await import(_page(), options: {'skipLlm': true}),
      ]) {
        expect(result.metadata?['aiCouldRead'], isNull);
      }
    });
  });

  test('nor does a page AI read, or was kept from by something else than the '
      'consent', () async {
    expect((await import(_page())).metadata!['aiCouldRead'], isNull);
    whyNoAi = AiNotRead.quotaUsed;
    expect((await import(_page())).metadata!['aiCouldRead'], isNull);
  });

  group('a page in another language', () {
    const german =
        '<p>Diese Pfannkuchen haben wir jeden Sommer bei der Großmutter '
        'gegessen, und nun koche ich sie selbst für meine Kinder. Zuerst die '
        'Eier mit der Milch verrühren, dann das Mehl dazugeben und alles glatt '
        'rühren. Den Teig eine halbe Stunde ruhen lassen und danach in Butter '
        'ausbacken. Sie schmecken am besten mit Zucker und Zitrone, aber auch '
        'Marmelade passt sehr gut dazu. Wer mag, kann die Hälfte der Milch '
        'durch Wasser ersetzen, dann werden sie noch dünner und leichter.</p>';

    test('is read as it is with the flag off', () async {
      final html = _page()
          .replaceFirst('<html>', '<html lang="de">')
          .replaceFirst(RegExp('<p>Vi åt.*</p>'), german);
      final on = await import(html);

      expect(llm.asked, isEmpty);
      expect(seen(on), seen(await import(html, flag: false)));

      whyNoAi = AiNotRead.consentMissing;
      expect((await import(html)).metadata?['aiCouldRead'], isNull);
    });
  });

  group('the older AI reading without consent (BUT-2841)', () {
    final german =
        '<html lang="de"><head><title>Reisen</title></head><body>'
        '<p>${'Wir schreiben über die Reise und das Wetter am Meer. ' * 20}</p>'
        '</body></html>';
    final long =
        '<html><head><title>Resor</title></head><body>'
        '${'<p>${'Mycket text om en lång resa. ' * 200}</p>' * 9}</body></html>';

    setUp(() {
      whyNoAi = AiNotRead.consentMissing;
      llm.olderAnswer = const ImportFailure(
        message: 'nej',
        errorCode: ImportErrorCode.parsingFailed,
        aiNotRead: AiNotRead.consentMissing,
      );
    });

    for (final (name, html, flag) in [
      ('a page in another language', german, true),
      ('a page too long for the page-line question', long, true),
      ('any page with the flag off', _noRecipe, false),
    ]) {
      test('$name asks until the user has said no, and not after', () async {
        final first = await import(html, flag: flag);
        expect(llm.asked, isEmpty);
        expect(llm.older, 1);
        expect(AiNotRead.of(first.metadata), AiNotRead.consentMissing);

        saidNo = true;
        final second = await import(html, flag: flag);
        expect(second.recipe, isNull);
        expect(AiNotRead.of(second.metadata), isNull);
      });

      test('$name is marked for "Läs med AI", also after a no', () async {
        for (final no in [false, true]) {
          saidNo = no;
          final result = await import(html, flag: flag);
          expect(result.metadata!['aiCouldRead'], isTrue, reason: 'no: $no');
        }
      });
    }

    test('a guest with no readings left is neither asked nor offered the '
        'button', () async {
      usedUp = true;
      for (final no in [false, true]) {
        saidNo = no;
        for (final (html, flag) in [
          (german, true),
          (_noRecipe, true),
          (_noRecipe, false),
        ]) {
          final result = await import(html, flag: flag);
          expect(result.metadata!['aiCouldRead'], isNull);
          expect(
            AiNotRead.of(result.metadata),
            no ? isNull : AiNotRead.quotaUsed,
          );
        }
      }
    });

    test('the import manager hands the saved no and the guest limit '
        'on', () async {
      Future<AiNotRead?> asks() async =>
          (await ImportManager(
                _Recipes(),
                links: ImportLinks(
                  llmEnhancement: () => llm,
                  aiReadingNo: () => _No(saidNo),
                  whyNoAi: () async => usedUp ? AiNotRead.quotaUsed : whyNoAi,
                ),
              ).autoImport(
                'https://reisen.example/meer',
                options: {
                  ImportStrategy.pageHtmlOption: german,
                  UrlImportStrategy.plainHttpOnlyOption: true,
                },
              ))
              .aiNotRead;

      expect(await asks(), AiNotRead.consentMissing);
      usedUp = true;
      expect(await asks(), AiNotRead.quotaUsed);
      usedUp = false;
      saidNo = true;
      expect(await asks(), isNull);
    });

    test('nothing is sent without the consent, whatever was said', () async {
      final consent = _Consent();
      final server = _Server();
      final limiter = _Limiter();
      final real = LlmEnhancementService(
        llmService: LlmService(
          rateLimiter: limiter,
          consentService: consent,
          functions: server,
        ),
        rateLimiter: limiter,
      );
      for (final no in [false, true]) {
        saidNo = no;
        for (final (html, flag) in [(german, true), (_noRecipe, false)]) {
          final result = await import(html, flag: flag, service: real);
          expect(result.recipe, isNull);
        }
      }
      expect(server.asked, 0);

      consent.given = true;
      whyNoAi = null;
      await import(german, service: real);
      expect(server.asked, 1, reason: 'the page does reach the older step');
    });

    test('a saved no hides no other reason, and a later yes reads the '
        'page', () async {
      saidNo = true;
      llm.olderAnswer = const ImportFailure(
        message: 'slut',
        errorCode: ImportErrorCode.parsingFailed,
        aiNotRead: AiNotRead.quotaUsed,
      );
      final used = await import(german);
      expect(AiNotRead.of(used.metadata), AiNotRead.quotaUsed);
      expect(used.metadata!['aiCouldRead'], isNull);

      whyNoAi = null;
      llm.olderAnswer = ImportSuccess(
        recipe: RecipeFactory.build(title: 'Pfannkuchen'),
        confidence: 0.8,
        pipeline: 'website',
        tier: 4,
        method: 'llm-extraction',
      );
      final read = await import(german);
      expect(read.recipe!.title, 'Pfannkuchen');
      expect(read.metadata!['successfulTier'], 'LLM');
      expect(read.metadata!['aiCouldRead'], isNull);
    });
  });

  test('no other reason than consent travels with a recipe', () async {
    whyNoAi = AiNotRead.quotaUsed;
    final result = await import(_page());

    expect(result.recipe, isNotNull);
    expect(AiNotRead.of(result.metadata), isNull);
  });

  test('going on without AI asks no question', () async {
    final result = await import(_page(), options: {'skipLlm': true});

    expect(llm.asked, isEmpty);
    expect(result.recipe, isNotNull);
  });

  test('a cancelled import ends there', () async {
    final cancel = ImportCancel();
    llm.answer = (_) {
      cancel.cancel();
      throw const LlmException('avbruten', code: 'unavailable');
    };

    final result = await cancel.run(() => import(_page()));

    expect(result.recipe, isNull);
    expect(llm.older, 0);
  });

  test('a YouTube address is never fetched or asked about', () async {
    final result = await UrlImportStrategy(
      pageLines: () => fail('ska inte frågas'),
    ).import('https://www.youtube.com/watch?v=abcdefghijk');

    expect(result.recipe, isNull);
  });
}
