/// BUT-2238: an import writes exactly ONE parse event, from [ImportManager],
/// whatever route it took and however many strategies it tried, and every
/// attempt counts against the import quota.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:butlery/services/import/youtube/youtube_import_strategy.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart'
    as app_provider;
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/services/tagging/tagging_service.dart';
import 'package:butlery/services/import/import_event.dart';
import 'package:butlery/services/import/import_links.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/import/import_rate_limiter.dart';
import 'package:butlery/services/import/import_strategy.dart';
import 'package:butlery/services/import/models/import_result_v2.dart';
import 'package:butlery/services/import/models/photo_ai_recipes.dart';
import 'package:butlery/services/import/models/rate_limit_models.dart';
import 'package:butlery/services/import/text_import_strategy.dart';
import 'package:butlery/services/import/url_import_strategy.dart';
import 'package:butlery/models/recipe/source_artefact.dart';
import 'package:butlery/services/parsing/parse_event_logger.dart';

import '../../../test_support/base_unit_test.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../infrastructure/di/test_service_locator.dart';

class _YouTube extends Mock implements YouTubeImportStrategy {}

class _SpyParseEventLogger extends ParseEventLogger {
  final List<ImportEvent> events = [];

  @override
  void log(ImportEvent event) => events.add(event);
}

class _RecordingRateLimiter extends Fake implements ImportRateLimiter {
  _RecordingRateLimiter({this.deny = false});
  final bool deny;
  final List<ImportOperation> recorded = [];

  @override
  Future<RateLimitResult> checkLimit(ImportOperation operation) async => deny
      ? const RateLimitDenied(
          message: 'nej',
          retryAfter: Duration(minutes: 1),
          limitType: LimitType.perMinute,
          suggestedAction: FallbackAction.retryLater,
        )
      : const RateLimitAllowed(
          remainingInWindow: 5,
          limitType: LimitType.perMinute,
        );

  @override
  Future<void> recordUsage(ImportOperation operation) async {
    recorded.add(operation);
  }
}

/// A URL strategy answering from a canned result, without network I/O.
class _CannedUrlStrategy extends UrlImportStrategy {
  _CannedUrlStrategy(this._result) : super();
  final ImportResult _result;

  @override
  Future<ImportResult> import(
    String input, {
    Map<String, dynamic>? options,
  }) async => _result;
}

/// A text strategy answering from a canned result, recording what it read.
class _CannedTextStrategy extends TextImportStrategy {
  _CannedTextStrategy(this._result);
  final ImportResult _result;
  final List<String> inputs = [];
  final List<Map<String, dynamic>?> options = [];

  @override
  Future<ImportResult> import(
    String input, {
    Map<String, dynamic>? options,
  }) async {
    inputs.add(input);
    this.options.add(options);
    return _result;
  }
}

class _FailingStrategy extends ImportStrategy {
  _FailingStrategy(this.strategyName, this.code);

  @override
  final String strategyName;
  final ImportErrorCode? code;
  int calls = 0;

  @override
  bool canHandle(String input) => true;
  @override
  bool validateInput(String input) => true;
  @override
  String get inputExample => '';
  @override
  String get description => '';

  @override
  Future<ImportResult> import(
    String input, {
    Map<String, dynamic>? options,
  }) async {
    calls++;
    return ImportResult.failure('$strategyName failed', errorCode: code);
  }
}

/// Stands in for the AI re-read, recording what it was asked to read.
class _RecordingAiReread extends _FailingStrategy {
  _RecordingAiReread(this.recipe) : super('spoken_text_reimport', null);
  final Recipe recipe;
  final List<Map<String, dynamic>?> options = [];

  @override
  Future<ImportResult> import(
    String input, {
    Map<String, dynamic>? options,
  }) async {
    calls++;
    this.options.add(options);
    return ImportResult.success(recipe);
  }
}

class _SucceedingStrategy extends _FailingStrategy {
  _SucceedingStrategy(this.recipe) : super('Text Import', null);
  final Recipe recipe;

  @override
  Future<ImportResult> import(
    String input, {
    Map<String, dynamic>? options,
  }) async => ImportResult.success(recipe);
}

class _SucceedingAiStrategy extends _FailingStrategy {
  _SucceedingAiStrategy(this.ai) : super('Text Import', null);
  final PhotoAiRecipes ai;

  @override
  Future<ImportResult> import(
    String input, {
    Map<String, dynamic>? options,
  }) async => ImportResult.success(ai.recipes.first, aiRecipes: ai);
}

class _PreviewTagging extends Fake implements TaggingService {
  _PreviewTagging(this._preview);
  final TagResult? _preview;
  int calls = 0;

  @override
  Future<TagResult?> generatePhase1Preview(Recipe recipe) async {
    calls++;
    return _preview;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockPersonalRecipeOperations ops;
  late MockImportStrategy mockStrategy;
  late _SpyParseEventLogger spy;
  late Recipe recipe;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    SharedPreferences.setMockInitialValues({});
    registerFallbackValue(RecipeFactory.build());
  });

  setUp(() {
    ops = MockPersonalRecipeOperations();
    mockStrategy = MockImportStrategy();
    spy = _SpyParseEventLogger();
    recipe = RecipeFactory.build(id: 'r1', title: 'Test');
  });

  tearDown(() async {
    BaseUnitTest.resetMocks();
    await TestServiceLocator.reset();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  ImportRateLimiter? linkedLimiter;

  ImportManager managerWith(List<ImportStrategy> strategies) =>
      ImportManager.withStrategies(
        ops,
        strategies,
        eventLogger: spy,
        links: ImportLinks(rateLimiter: () => linkedLimiter),
      );

  _RecordingRateLimiter installLimiter({bool deny = false}) {
    final limiter = _RecordingRateLimiter(deny: deny);
    linkedLimiter = limiter;
    // A different limiter in the locator: a manager that looks there instead
    // of using its link writes to this one and the test sees nothing.
    final getIt = GetIt.instance;
    if (getIt.isRegistered<ImportRateLimiter>()) {
      getIt.unregister<ImportRateLimiter>();
    }
    getIt.registerSingleton<ImportRateLimiter>(_RecordingRateLimiter());
    app_provider.ServiceLocator.reset();
    app_provider.ServiceLocator.initialize(DIContainer());
    addTearDown(() {
      linkedLimiter = null;
      if (getIt.isRegistered<ImportRateLimiter>()) {
        getIt.unregister<ImportRateLimiter>();
      }
      app_provider.ServiceLocator.reset();
    });
    return limiter;
  }

  group('one event per import', () {
    test('a pasted text that two strategies fail on writes ONE event with '
        'the cause that was kept', () async {
      final first = _FailingStrategy('Text Import', null);
      final second = _FailingStrategy(
        'Archive Import',
        ImportErrorCode.noRecipeContent,
      );

      await managerWith([first, second]).autoImport('någonting');

      expect(first.calls + second.calls, 2, reason: 'both were tried');
      expect(spy.events, hasLength(1));
      final e = spy.events.single;
      expect(e.channel, ImportChannel.text);
      expect(e.outcome, 'failure');
      expect(e.errorCode, 'noRecipeContent');
      expect(e.url, isNull);
    });

    test(
      'a link import carries tier, AI use, cost and parser detail',
      () async {
        final url = _CannedUrlStrategy(
          ImportResult.success(
            recipe,
            metadata: {
              'successfulTier': 'LLM',
              'usedLlm': true,
              'llmCost': 0.0012,
              'overallQuality': 0.8,
              'unknownDomain': true,
              'tierAttempts': [
                {'tier': 'SchemaOrg', 'success': false},
              ],
            },
          ),
        );

        await managerWith([url]).autoImport('https://www.ica.se/recept/x/');

        expect(spy.events, hasLength(1));
        final e = spy.events.single;
        expect(e.channel, ImportChannel.link);
        expect(e.strategy, 'url');
        expect(e.outcome, 'recipe');
        expect(e.url, 'https://www.ica.se/recept/x/');
        expect(e.successfulTier, 'LLM');
        expect(e.usedLlm, isTrue);
        expect(e.estimatedCostUsd, 0.0012);
        expect(e.finalQuality, 0.8);
        expect(e.unknownDomain, isTrue);
        expect(e.tierAttempts, hasLength(1));
        expect(e.errorCode, isNull);
      },
    );

    test('a tier that is not a string is dropped, not thrown', () async {
      final url = _CannedUrlStrategy(
        ImportResult.success(recipe, metadata: {'successfulTier': 6}),
      );

      final r = await managerWith([url]).autoImport('https://ica.se/x');

      expect(r.isSuccess, isTrue, reason: 'telemetry never fails an import');
      expect(spy.events.single.successfulTier, isNull);
    });

    test('a link carries the parser version', () async {
      final url = _CannedUrlStrategy(
        ImportResult.success(recipe, metadata: {'parserVersion': '2.0.0'}),
      );

      await managerWith([url]).autoImport('https://ica.se/x');

      expect(spy.events.single.parserVersion, '2.0.0');
    });

    test('a link typed without a scheme is still a link', () async {
      final url = _CannedUrlStrategy(ImportResult.success(recipe));

      await managerWith([url]).autoImport('ica.se/recept/pasta');

      expect(spy.events.single.channel, ImportChannel.link);
    });

    test('a re-parse of an import already measured writes nothing', () async {
      final limiter = installLimiter();

      await managerWith([
        _SucceedingStrategy(recipe),
      ]).autoParseMulti('Pannkakor\n\n3 ägg', channel: null);

      expect(spy.events, isEmpty);
      expect(limiter.recorded, isEmpty);
    });

    test('an assisted outcome is neither a recipe nor a failure', () async {
      mockStrategy.setStrategyState(strategyName: 'Text Import');
      when(
        () => mockStrategy.import(any(), options: any(named: 'options')),
      ).thenAnswer(
        (_) async => ImportResult.assistance(extractedText: 'partial'),
      );

      await managerWith([mockStrategy]).importWithStrategy('Text Import', 'x');

      expect(spy.events.single.outcome, 'assistance');
      expect(spy.events.single.success, isFalse);
      expect(spy.events.single.errorCode, isNull);
    });

    test('a strategy that throws still writes one failure event', () async {
      mockStrategy.setStrategyState(strategyName: 'Text Import');
      when(
        () => mockStrategy.import(any(), options: any(named: 'options')),
      ).thenThrow(Exception('parser exploded'));

      final r = await managerWith([
        mockStrategy,
      ]).importWithStrategy('Text Import', 'text');

      expect(r.errorMessage, contains('Parse execution error'));
      expect(spy.events, hasLength(1));
      expect(spy.events.single.outcome, 'failure');
    });

    test('a photo page is one event under the photo channel', () async {
      await managerWith([_SucceedingStrategy(recipe)]).autoParseMulti(
        'Pannkakor\n\n3 ägg\n6 dl mjölk',
        channel: ImportChannel.photo,
      );

      expect(spy.events, hasLength(1));
      expect(spy.events.single.channel, ImportChannel.photo);
      expect(spy.events.single.outcome, 'recipe');
    });

    test('text no strategy can parse is not counted as a photo attempt, '
        "with the app's own strategy list", () async {
      final manager = ImportManager(ops, eventLogger: spy);

      await manager.autoImport('kladdkaka');

      expect(spy.events, hasLength(1));
      expect(spy.events.single.channel, ImportChannel.text);
      expect(spy.events.single.strategy, isNot('photo'));
    });
  });

  group('preview tags', () {
    test('a parsed recipe gets the tags of the tagging service the manager '
        'is linked to', () async {
      final preview = TagResult(
        tags: const {'pasta'},
        allergenStatus: const {},
        dietaryStatus: const {},
        coverage: 1.0,
        generatedAt: DateTime(2026, 1, 1),
        generatorVersion: kTagGeneratorVersion,
        hasCoverageAnomaly: false,
      );
      final linked = _PreviewTagging(preview);
      final decoy = _PreviewTagging(null);
      final getIt = GetIt.instance;
      if (getIt.isRegistered<TaggingService>()) {
        getIt.unregister<TaggingService>();
      }
      getIt.registerSingleton<TaggingService>(decoy);
      addTearDown(() {
        if (getIt.isRegistered<TaggingService>()) {
          getIt.unregister<TaggingService>();
        }
      });

      final r = await ImportManager.withStrategies(
        ops,
        [_SucceedingStrategy(recipe)],
        eventLogger: spy,
        links: ImportLinks(tagging: () => linked),
      ).importWithStrategy('Text Import', 'text');

      expect(r.recipe!.core.tagResult?.tags, {'pasta'});
      expect(linked.calls, 1);
      expect(decoy.calls, 0);
    });

    test('every recipe an AI reading found gets preview tags, and the first '
        'stays the result recipe', () async {
      final preview = TagResult(
        tags: const {'pasta'},
        allergenStatus: const {},
        dietaryStatus: const {},
        coverage: 1.0,
        generatedAt: DateTime(2026, 1, 1),
        generatorVersion: kTagGeneratorVersion,
        hasCoverageAnomaly: false,
      );
      final linked = _PreviewTagging(preview);
      final second = RecipeFactory.build(title: 'Andra');

      final r = await ImportManager.withStrategies(
        ops,
        [
          _SucceedingAiStrategy(
            PhotoAiRecipes(
              [recipe, second],
              firstContinuesFromPreviousPage: true,
              droppedRecipeCount: 1,
            ),
          ),
        ],
        eventLogger: spy,
        links: ImportLinks(tagging: () => linked),
      ).importWithStrategy('Text Import', 'text');

      final ai = r.aiRecipes!;
      expect(ai.recipes.map((x) => x.title), [recipe.title, 'Andra']);
      expect(ai.recipes.map((x) => x.core.tagResult?.tags), [
        {'pasta'},
        {'pasta'},
      ]);
      expect(identical(ai.recipes.first, r.recipe), isTrue);
      expect(ai.firstContinuesFromPreviousPage, isTrue);
      expect(ai.droppedRecipeCount, 1);
      expect(linked.calls, 2);
    });
  });

  group('the import quota', () {
    test('a failed import is counted once, under its channel', () async {
      final limiter = installLimiter();

      await managerWith([
        _FailingStrategy('Text Import', ImportErrorCode.noRecipeContent),
      ]).autoImport('någonting');

      expect(limiter.recorded, hasLength(1));
      expect(limiter.recorded.single.sourceType, 'text');
    });

    test('a successful link import is counted once, not twice', () async {
      final limiter = installLimiter();

      await managerWith([
        _CannedUrlStrategy(ImportResult.success(recipe)),
      ]).autoImport('https://www.ica.se/recept/x/');

      expect(limiter.recorded, hasLength(1));
      expect(limiter.recorded.single.sourceType, 'link');
    });

    test('a refused import is neither measured nor counted', () async {
      final limiter = installLimiter(deny: true);

      final r = await managerWith([
        _FailingStrategy('Text Import', null),
      ]).autoImport('någonting');

      expect(r.rateLimitDenied, isNotNull);
      expect(spy.events, isEmpty);
      expect(limiter.recorded, isEmpty);
    });
  });

  group('BUT-2279: re-extracting a saved recipe from its source', () {
    SourceArtefact artefact(SourceArtefactType type, String payload) =>
        SourceArtefact(
          type: type,
          payload: payload,
          fetchedAt: DateTime(2026, 10, 1),
        );

    test('a link is fetched again by the URL strategy and counted as a '
        'link import', () async {
      final limiter = installLimiter();
      final text = _CannedTextStrategy(ImportResult.failure('fel väg'));

      final r =
          await managerWith([
            text,
            _CannedUrlStrategy(ImportResult.success(recipe)),
          ]).reimportFromArtefact(
            artefact(SourceArtefactType.url, 'https://www.ica.se/recept/x/'),
          );

      expect(r.isSuccess, isTrue);
      expect(text.inputs, isEmpty);
      expect(spy.events.single.channel, ImportChannel.link);
      expect(limiter.recorded.single.sourceType, 'link');
    });

    test(
      'a YouTube link is asked for again, never fetched as a page',
      () async {
        installLimiter();
        const video = 'https://www.youtube.com/watch?v=dQw4w9WgXcQ';
        final youtube = _YouTube();
        when(
          () => youtube.strategyName,
        ).thenReturn('youtube');
        when(
          () => youtube.import(any(), options: any(named: 'options')),
        ).thenAnswer((_) async => ImportResult.success(recipe));

        final r = await ImportManager.withStrategies(
          ops,
          [_CannedUrlStrategy(ImportResult.failure('fel väg'))],
          eventLogger: spy,
          links: ImportLinks(
            rateLimiter: () => linkedLimiter,
            youtube: () => youtube,
          ),
        ).reimportFromArtefact(artefact(SourceArtefactType.url, video));

        expect(r.isSuccess, isTrue);
        verify(
          () => youtube.import(video, options: any(named: 'options')),
        ).called(1);
        expect(spy.events.single.channel, ImportChannel.link);
      },
    );

    test('every other capture is parsed as text and counted as a text '
        'import', () async {
      for (final type in SourceArtefactType.values.where(
        (t) => t != SourceArtefactType.url,
      )) {
        final limiter = installLimiter();
        spy.events.clear();
        final text = _CannedTextStrategy(ImportResult.success(recipe));

        final r =
            await managerWith([
              _CannedUrlStrategy(ImportResult.failure('fel väg')),
              text,
            ]).reimportFromArtefact(
              artefact(type, 'Pannkakor\n3 ägg\n6 dl mjölk\nVispa.'),
            );

        expect(r.isSuccess, isTrue, reason: '$type');
        expect(text.inputs, [
          'Pannkakor\n3 ägg\n6 dl mjölk\nVispa.',
        ], reason: '$type');
        // A post's text is cleaned, as it was the first time it was read;
        // other text is read as it stands.
        expect(
          text.options.single?[TextImportStrategy.postTextOption] == true,
          const {
            SourceArtefactType.youtubeTranscript,
            SourceArtefactType.tiktokCaption,
            SourceArtefactType.instagramCaption,
          }.contains(type),
          reason: '$type',
        );
        expect(spy.events.single.channel, ImportChannel.text, reason: '$type');
        expect(limiter.recorded.single.sourceType, 'text', reason: '$type');
      }
    });

    test('a refused re-extract reads nothing and is not counted', () async {
      final limiter = installLimiter(deny: true);
      final text = _CannedTextStrategy(ImportResult.success(recipe));

      final r = await managerWith([text]).reimportFromArtefact(
        artefact(SourceArtefactType.textPaste, 'Pannkakor'),
      );

      expect(r.rateLimitDenied, isNotNull);
      expect(text.inputs, isEmpty);
      expect(spy.events, isEmpty);
      expect(limiter.recorded, isEmpty);
    });

    test('a caption or transcript the rules cannot read is read with AI, '
        'with the post it came from', () async {
      for (final type in [
        SourceArtefactType.youtubeTranscript,
        SourceArtefactType.tiktokCaption,
        SourceArtefactType.instagramCaption,
      ]) {
        installLimiter();
        final text = _CannedTextStrategy(ImportResult.failure('ingen recept'));
        final ai = _RecordingAiReread(recipe);

        final r =
            await ImportManager.withStrategies(
              ops,
              [text],
              eventLogger: spy,
              spokenTextReimport: ai,
              links: ImportLinks(rateLimiter: () => linkedLimiter),
            ).reimportFromArtefact(
              artefact(type, 'gör en god pasta med lite grädde'),
              sourceUrl: 'https://www.tiktok.com/@a/video/1',
            );

        expect(r.isSuccess, isTrue, reason: '$type');
        expect(text.inputs, hasLength(1), reason: 'rules first: $type');
        expect(ai.calls, 1, reason: '$type');
        expect(
          ai.options.single?['sourceUrl'],
          'https://www.tiktok.com/@a/video/1',
        );
      }
    });

    test('a caption the rules read with one ingredient and no step still '
        'reaches AI', () async {
      installLimiter();
      final ai = _RecordingAiReread(recipe);
      final empty = Recipe.personal(
        title: 'Bästa pastan',
        description: '',
        mealType: 'dinner',
        ingredients: const ['300 g pasta'],
        instructions: const [],
      );

      final r =
          await ImportManager.withStrategies(
            ops,
            [_CannedTextStrategy(ImportResult.success(empty))],
            eventLogger: spy,
            spokenTextReimport: ai,
            links: ImportLinks(rateLimiter: () => linkedLimiter),
          ).reimportFromArtefact(
            artefact(SourceArtefactType.tiktokCaption, 'Bästa pastan #pasta'),
          );

      expect(ai.calls, 1);
      expect(r.recipe?.id, recipe.id);
    });

    test('a stored caption whose rows have run together is read with AI, '
        'even when the rules report a recipe', () async {
      installLimiter();
      final ai = _RecordingAiReread(recipe);
      final dropped = Recipe.personal(
        title: 'Donuts',
        description: '',
        mealType: 'dinner',
        ingredients: const ['3 dl mjöl', '1 dl socker'],
        instructions: const ['Grädda.'],
      );

      final r =
          await ImportManager.withStrategies(
            ops,
            [_CannedTextStrategy(ImportResult.success(dropped))],
            eventLogger: spy,
            spokenTextReimport: ai,
            links: ImportLinks(rateLimiter: () => linkedLimiter),
          ).reimportFromArtefact(
            artefact(
              SourceArtefactType.tiktokCaption,
              'Donuts 3 dl mjöl 1 dl socker 1 uppvispat ägg 1 msk smör',
            ),
          );

      expect(ai.calls, 1);
      expect(r.recipe?.id, recipe.id);
    });

    test('a caption the rules can read never reaches AI', () async {
      installLimiter();
      final ai = _RecordingAiReread(recipe);

      final r =
          await ImportManager.withStrategies(
            ops,
            [_CannedTextStrategy(ImportResult.success(recipe))],
            eventLogger: spy,
            spokenTextReimport: ai,
            links: ImportLinks(rateLimiter: () => linkedLimiter),
          ).reimportFromArtefact(
            artefact(
              SourceArtefactType.instagramCaption,
              'Pannkakor\n3 ägg\n6 dl mjölk\nVispa.',
            ),
          );

      expect(r.isSuccess, isTrue);
      expect(ai.calls, 0);
    });

    test('without an AI re-read wired in, a caption the rules found no '
        'recipe in fails rather than returning the empty read', () async {
      installLimiter();
      final empty = Recipe.personal(
        title: 'Bästa pastan',
        description: '',
        mealType: 'dinner',
        ingredients: const ['300 g pasta'],
        instructions: const [],
      );

      final r =
          await ImportManager.withStrategies(
            ops,
            [_CannedTextStrategy(ImportResult.success(empty))],
            eventLogger: spy,
          ).reimportFromArtefact(
            artefact(SourceArtefactType.tiktokCaption, 'Bästa pastan #pasta'),
          );

      expect(r.isSuccess, isFalse);
      expect(r.recipe, isNull);
    });

    test('a link, a pasted text, a photo or a dictation is never read with '
        'AI, even when the rules fail', () async {
      for (final type in [
        SourceArtefactType.url,
        SourceArtefactType.textPaste,
        SourceArtefactType.photoOcr,
        SourceArtefactType.voiceDictation,
      ]) {
        installLimiter();
        final ai = _RecordingAiReread(recipe);

        final r = await ImportManager.withStrategies(
          ops,
          [
            _CannedUrlStrategy(ImportResult.failure('nej')),
            _CannedTextStrategy(ImportResult.failure('nej')),
          ],
          eventLogger: spy,
          spokenTextReimport: ai,
          links: ImportLinks(rateLimiter: () => linkedLimiter),
        ).reimportFromArtefact(artefact(type, 'https://a.se/x'));

        expect(r.isSuccess, isFalse, reason: '$type');
        expect(ai.calls, 0, reason: '$type');
      }
    });

    test('a refused re-extract of a caption reaches neither the rules nor '
        'AI', () async {
      installLimiter(deny: true);
      final text = _CannedTextStrategy(ImportResult.failure('nej'));
      final ai = _RecordingAiReread(recipe);

      final r =
          await ImportManager.withStrategies(
            ops,
            [text],
            eventLogger: spy,
            spokenTextReimport: ai,
            links: ImportLinks(rateLimiter: () => linkedLimiter),
          ).reimportFromArtefact(
            artefact(SourceArtefactType.tiktokCaption, 'pasta'),
          );

      expect(r.rateLimitDenied, isNotNull);
      expect(text.inputs, isEmpty);
      expect(ai.calls, 0);
    });

    test('importWithStrategy is refused the same way', () async {
      installLimiter(deny: true);
      final text = _CannedTextStrategy(ImportResult.success(recipe));

      final r = await managerWith([
        text,
      ]).importWithStrategy(text.strategyName, 'Pannkakor');

      expect(r.rateLimitDenied, isNotNull);
      expect(text.inputs, isEmpty);
    });
  });

  group('ImportEvent.toPayload', () {
    test('sends the fields the Cloud Function reads, and drops nulls', () {
      const event = ImportEvent(
        channel: ImportChannel.text,
        strategy: 'text',
        outcome: 'failure',
        parseTimeMs: 12,
        errorCode: 'noRecipeContent',
      );
      expect(event.toPayload(), {
        'channel': 'text',
        'strategy': 'text',
        'outcome': 'failure',
        'success': false,
        'fromCache': false,
        'parseTimeMs': 12,
        'usedLlm': false,
        'errorCode': 'noRecipeContent',
      });
    });

    test('says whether the page had recipe data of its own, when it was '
        'looked at', () {
      Map<String, dynamic> payload(Map<String, dynamic> metadata) =>
          ImportEvent.fromResult(
            ImportManagerResult.success(
              RecipeFactory.build(),
              strategy: 'URL Import',
              metadata: metadata,
            ),
            channel: ImportChannel.link,
            input: 'https://a.example/r',
            elapsed: Duration.zero,
          ).toPayload();

      final read = payload({
        'noRecipeData': true,
        'successfulTier': 'PageLines',
        'pageText': 'Sidans text',
      });
      expect(read['noRecipeData'], isTrue);
      expect(read['successfulTier'], 'PageLines');
      expect(read.values, isNot(contains('Sidans text')));
      expect(payload({'noRecipeData': false})['noRecipeData'], isFalse);
      expect(payload({}).containsKey('noRecipeData'), isFalse);
    });

    test('a recipe with no ingredients is not counted as read', () {
      ImportEvent eventFor(List<String> ingredients) => ImportEvent.fromResult(
        ImportManagerResult.success(
          RecipeFactory.build(ingredients: ingredients),
          strategy: 'Text Import',
        ),
        channel: ImportChannel.text,
        input: 'Pannkakor',
        elapsed: Duration.zero,
      );

      final empty = eventFor(const []);
      expect(empty.outcome, 'assistance');
      expect(empty.success, isFalse);

      expect(eventFor(const ['2 ägg']).success, isTrue);
    });

    test('a link typed without a scheme still names its site', () {
      final e = ImportEvent.fromResult(
        ImportManagerResult.failure('nej'),
        channel: ImportChannel.link,
        input: ' ica.se/recept/x ',
        elapsed: Duration.zero,
      );
      expect(e.url, 'https://ica.se/recept/x');
      final shared = ImportEvent.fromResult(
        ImportManagerResult.failure('nej'),
        channel: ImportChannel.link,
        input: 'ica.se/x?ref=https://a.se',
        elapsed: Duration.zero,
      );
      expect(shared.url, 'https://ica.se/x?ref=https://a.se');
    });

    test('strategy ids: a name outside the list is unknown', () {
      expect(ImportEvent.strategyId('Voice Import'), 'unknown');
      expect(ImportEvent.strategyId('Text Import'), 'text');
      expect(ImportEvent.strategyId('URL Import'), 'url');
      expect(ImportEvent.strategyId('Photo Import (LLM Vision)'), 'photo');
      expect(ImportEvent.strategyId(null), 'unknown');
    });
  });
}
