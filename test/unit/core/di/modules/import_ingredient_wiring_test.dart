/// BUT-1508: the text parser is built in many places (text, photo, URL
/// and the three caption pipelines). A place that is not handed the shared
/// ingredient reader quietly drops back to the regex deriver, so every place
/// has its own witness here: the reader registered in the container must be
/// the one that parses that route's text.
library;

import 'dart:typed_data';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/modules/content_module.dart';
import 'package:butlery/core/di/modules/import_registrations.dart';
import 'package:butlery/models/parsing/field_result.dart';
import 'package:butlery/models/parsing/parsed_ingredient.dart';
import 'package:butlery/models/recipe/source_artefact.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/import/import_links.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/import/llm/llm_enhancement_service.dart';
import 'package:butlery/services/import/models/import_result_v2.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/import/photo_import_strategy.dart';
import 'package:butlery/services/import/pipelines/instagram_pipeline.dart';
import 'package:butlery/services/import/pipelines/tiktok_pipeline.dart';
import 'package:butlery/services/import/text_import_strategy.dart';
import 'package:butlery/services/import/url_import_strategy.dart';
import 'package:butlery/services/import/youtube/youtube_import_strategy.dart';
import 'package:butlery/services/parsing/ingredient_parsing_strategy.dart';
import 'package:butlery/services/unified/operations/personal_recipe_operations.dart';
import 'package:http/http.dart' as http;
import '../../../../test_support/fake_headless_webview.dart';

class _CountingReader extends IngredientParsingStrategy {
  int calls = 0;

  @override
  Future<FieldResult<List<ParsedIngredient>>> parseLines(
    List<String> lines, {
    bool ocrCorrection = false,
  }) {
    calls++;
    return super.parseLines(lines, ocrCorrection: ocrCorrection);
  }
}

class _Personal extends Mock implements PersonalRecipeOperations {}

class _Llm extends Mock implements LlmEnhancementService {}

class _Auth extends Mock implements AuthRepository {}

class _Flags extends Mock implements FeatureFlagService {}

class _Client extends Mock implements http.Client {}

const _recipeText =
    'Pannkakor\n'
    'Ingredienser:\n'
    '3 ägg\n'
    '5 dl mjölk\n'
    '2 dl vetemjöl\n'
    'Gör så här:\n'
    'Vispa ihop och stek i smör.';

Future<void> _expectParsedBy(
  _CountingReader reader,
  TextImportStrategy? text,
  String route,
) async {
  expect(text, isNotNull, reason: '$route has no text parser handed in');
  final before = reader.calls;
  await text!.import(_recipeText);
  expect(
    reader.calls,
    greaterThan(before),
    reason: '$route parsed its ingredients without the shared reader',
  );
}

void main() {
  late _CountingReader reader;
  late GetIt userScope;

  setUpAll(() => registerFallbackValue(Uint8List(0)));

  setUp(() async {
    reader = _CountingReader();
    userScope = GetIt.asNewInstance()
      ..registerSingleton<IngredientParsingStrategy>(reader);
  });

  tearDown(() async {
    await userScope.reset();
    await GetIt.instance.reset();
  });

  test('the link reaches the reader of the signed-in container, or null', () {
    expect(
      ImportRegistrations.links(userScope).ingredientStrategy(),
      same(reader),
    );
    final bare = GetIt.asNewInstance();
    addTearDown(bare.reset);
    expect(ImportRegistrations.links(bare).ingredientStrategy(), isNull);
  });

  group('the import manager hands the reader to', () {
    late ImportManager manager;

    setUp(() {
      manager = ImportManager(
        _Personal(),
        links: ImportLinks(ingredientStrategy: () => reader),
      );
    });

    test('text import', () async {
      await _expectParsedBy(reader, manager.getTextImportStrategy(), 'text');
    });

    test('photo import, which shares the manager text parser', () async {
      final photo = manager.availableStrategies
          .whereType<PhotoImportStrategy>()
          .single;
      expect(photo.textStrategy, same(manager.getTextImportStrategy()));
      await _expectParsedBy(reader, photo.textStrategy, 'photo');
    });

    test('photo AI vision, through the same links', () async {
      final llm = _Llm();
      when(
        () => llm.extractFromImage(
          any(),
          context: any(named: 'context'),
          isHandwritten: any(named: 'isHandwritten'),
        ),
      ).thenAnswer(
        (_) async => ImportFailure(
          message: 'vision failed',
          errorCode: ImportErrorCode.ocrFailed,
          pipeline: 'photo',
          tier: 4,
        ),
      );
      final withLlm = ImportManager(
        _Personal(),
        links: ImportLinks(llmEnhancement: () => llm),
      );
      final photo = withLlm.availableStrategies
          .whereType<PhotoImportStrategy>()
          .single;

      await photo.import(
        'photo',
        options: {
          'imageBytes': Uint8List.fromList([1, 2, 3]),
          'visionOnly': true,
        },
      );

      verify(
        () => llm.extractFromImage(
          any(),
          context: any(named: 'context'),
          isHandwritten: any(named: 'isHandwritten'),
        ),
      ).called(1);
    });

    test('URL import, which builds a text parser per use', () async {
      final url = manager.availableStrategies
          .whereType<UrlImportStrategy>()
          .single;
      await _expectParsedBy(reader, url.newTextStrategy(), 'url');
    });
  });

  test('a manager without the link still parses (regex fallback)', () async {
    final manager = ImportManager(_Personal());
    final result = await manager.getTextImportStrategy().import(_recipeText);
    expect(result.isSuccess, isTrue);
    expect(reader.calls, 0);
  });

  test('the caption reader built by the registrations uses it', () async {
    final rules = ImportRegistrations.captionRules(userScope);
    await _expectParsedBy(reader, rules.text, 'caption rules');
  });

  test(
    'YouTube, TikTok and Instagram are each built with that caption reader',
    () async {
      final app = GetIt.instance
        ..registerSingleton<AuthRepository>(_Auth())
        ..registerSingleton<http.Client>(_Client());
      final scope = GetIt.asNewInstance();
      addTearDown(scope.reset);
      await ContentModule().configureUserScope(scope);
      if (scope.isRegistered<LlmEnhancementService>()) {
        scope.unregister<LlmEnhancementService>();
      }
      scope.registerSingleton<LlmEnhancementService>(_Llm());
      if (scope.isRegistered<IngredientParsingStrategy>()) {
        scope.unregister<IngredientParsingStrategy>();
      }
      scope.registerSingleton<IngredientParsingStrategy>(reader);
      expect(app.isRegistered<http.Client>(), isTrue);

      await _expectParsedBy(
        reader,
        scope<YouTubeImportStrategy>().rules.text,
        'YouTube',
      );
      await _expectParsedBy(
        reader,
        scope<TikTokPipeline>().rules.text,
        'TikTok',
      );
      await _expectParsedBy(
        reader,
        scope<InstagramPipeline>().rules.text,
        'Instagram',
      );
    },
  );

  test(
    'the switch enable_tiktok_caption stops the TikTok page fetch',
    () async {
      final client = _Client();
      final flags = _Flags();
      when(
        () => flags.isEnabled(FeatureFlags.enableTikTokCaption),
      ).thenReturn(false);
      GetIt.instance
        ..registerSingleton<AuthRepository>(_Auth())
        ..registerSingleton<http.Client>(client);
      final scope = GetIt.asNewInstance();
      addTearDown(scope.reset);
      await ContentModule().configureUserScope(scope);
      if (scope.isRegistered<LlmEnhancementService>()) {
        scope.unregister<LlmEnhancementService>();
      }
      scope
        ..registerSingleton<LlmEnhancementService>(_Llm())
        ..registerSingleton<FeatureFlagService>(flags);

      final result = await scope<TikTokPipeline>().importV2(
        'https://www.tiktok.com/@a/video/71',
      );

      expect(result, isA<ImportNeedsScreenshot>());
      verify(() => flags.isEnabled(FeatureFlags.enableTikTokCaption)).called(1);
      verifyZeroInteractions(client);
    },
  );

  for (final on in [false, true]) {
    test(
      'the switch enable_instagram_caption ${on ? 'on' : 'off'} '
      '${on ? 'loads' : 'does not load'} the Instagram page',
      () async {
        // A platform without a browser: asking for one is counted, and the
        // load ends at once.
        final browser = FakeWebViewPlatform(unavailable: true);
        InAppWebViewPlatform.instance = browser;
        final flags = _Flags();
        when(
          () => flags.isEnabled(FeatureFlags.enableInstagramCaption),
        ).thenReturn(on);
        GetIt.instance
          ..registerSingleton<AuthRepository>(_Auth())
          ..registerSingleton<http.Client>(_Client());
        final scope = GetIt.asNewInstance();
        addTearDown(scope.reset);
        await ContentModule().configureUserScope(scope);
        if (scope.isRegistered<LlmEnhancementService>()) {
          scope.unregister<LlmEnhancementService>();
        }
        scope
          ..registerSingleton<LlmEnhancementService>(_Llm())
          ..registerSingleton<FeatureFlagService>(flags);

        final result = await scope<InstagramPipeline>().importV2(
          'https://www.instagram.com/p/ABC/',
        );

        expect(result, isA<ImportNeedsScreenshot>());
        expect(browser.attempts, on ? 1 : 0);
      },
    );
  }

  test('enable_ai_page_lines decides whether a link is pointed at, and '
      'without flags it is not', () {
    final links = ImportRegistrations.links(userScope);
    expect(links.pageLines(), isNull);

    final flags = _Flags();
    userScope.registerSingleton<FeatureFlagService>(flags);
    for (final on in [false, true]) {
      when(() => flags.isEnabled(any())).thenReturn(!on);
      when(
        () => flags.isEnabled(FeatureFlags.enableAiPageLines),
      ).thenReturn(on);
      expect(links.pageLines(), on ? isNotNull : isNull);
    }
  });

  for (final on in [false, true]) {
    test('the switch enable_own_text_split ${on ? 'on' : 'off'} '
        '${on ? 'splits' : 'does not split'} a run-together caption', () async {
      final flags = _Flags();
      when(
        () => flags.isEnabled(FeatureFlags.enableOwnTextSplit),
      ).thenReturn(on);
      userScope.registerSingleton<FeatureFlagService>(flags);

      final recipe = await ImportRegistrations.captionRules(userScope).read(
        'Gryta Ingredienser: 500 g köttfärs 1 gul lök 2 dl grädde 1 tsk salt '
        'Gör så här: Hacka löken fint. Bryn färsen i en stor panna.',
        artefactType: SourceArtefactType.tiktokCaption,
        sourceUrl: 'https://www.tiktok.com/@a/video/1',
      );

      expect(recipe, on ? isNotNull : isNull);
    });
  }
}
