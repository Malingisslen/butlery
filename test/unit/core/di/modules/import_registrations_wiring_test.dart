/// BUT-1508: the import manager, the URL import and the AI fallback get their
/// services from `ContentModule`, as lookups on the container the user signed
/// in under. Every service sits only in that container (never in
/// `GetIt.instance`), so a link that reaches for the global locator or for a
/// different service finds nothing, or the wrong object.
library;

import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/modules/content_module.dart';
import 'package:butlery/core/di/modules/import_registrations.dart';
import 'package:butlery/services/extraction/platform_detector.dart' as pd;
import 'package:butlery/services/import/models/import_result_v2.dart';
import 'package:butlery/services/social_media_extractor.dart';
import 'package:butlery/services/account/ai_reading_no_store.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/guest/guest_import_session.dart';
import 'package:butlery/models/parsing/parse_metadata.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/import/archive_import_strategy.dart';
import 'package:butlery/models/recipe/source_artefact.dart';
import 'package:butlery/services/import/text_import_strategy.dart';
import 'package:butlery/services/import/url_import_strategy.dart';
import 'package:butlery/services/import/import_rate_limiter.dart';
import 'package:butlery/services/import/llm/llm_enhancement_service.dart';
import 'package:butlery/services/import/pipelines/instagram_pipeline.dart';
import 'package:butlery/services/import/pipelines/tiktok_pipeline.dart';
import 'package:butlery/services/import/youtube/youtube_import_strategy.dart';
import 'package:butlery/services/parsing/cache/parsed_recipe_cache.dart';
import 'package:butlery/services/parsing/recipe_parser_service.dart';
import 'package:butlery/services/tagging/tagging_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/unified/operations/personal_recipe_operations.dart';
import 'package:butlery/services/import/parser_shadow_sampler.dart';

class _Auth extends Mock implements AuthService {}

class _User extends Mock implements User {}

class _YouTube extends Mock implements YouTubeImportStrategy {}

class _TikTok extends Mock implements TikTokPipeline {}

class _Instagram extends Mock implements InstagramPipeline {}

class _Limiter extends Mock implements ImportRateLimiter {}

class _Tagging extends Mock implements TaggingService {}

class _Analytics extends Mock implements AnalyticsService {}

class _Client extends Mock implements http.Client {}

class _Parser extends Mock implements RecipeParserService {}

class _Llm extends Mock implements LlmEnhancementService {}

class _Recipes extends Mock implements UnifiedRecipeService {}

class _Personal extends Mock implements PersonalRecipeOperations {}

class _Browser extends Mock implements WebScraper {}

class _Sampler extends Mock implements ParserShadowSampler {}

void main() {
  late GetIt userScope;
  late _YouTube youtube;
  late _TikTok tiktok;
  late _Instagram instagram;
  late _Limiter limiter;
  late _Tagging tagging;
  late _Analytics analytics;
  late _Client client;
  late _Parser parser;
  late ParsedRecipeCache cache;
  late _Llm llm;
  late AiReadingNoStore no;

  setUpAll(() {
    registerFallbackValue(http.Request('GET', Uri()));
    registerFallbackValue(pd.SourcePlatform.unknown);
  });

  setUp(() {
    userScope = GetIt.asNewInstance();
    youtube = _YouTube();
    tiktok = _TikTok();
    instagram = _Instagram();
    limiter = _Limiter();
    tagging = _Tagging();
    analytics = _Analytics();
    client = _Client();
    parser = _Parser();
    cache = ParsedRecipeCache();
    llm = _Llm();
    no = AiReadingNoStore(currentUserId: () => 'alice');
    userScope
      ..registerSingleton<YouTubeImportStrategy>(youtube)
      ..registerSingleton<TikTokPipeline>(tiktok)
      ..registerSingleton<InstagramPipeline>(instagram)
      ..registerSingleton<ImportRateLimiter>(limiter)
      ..registerSingleton<TaggingService>(tagging)
      ..registerSingleton<AnalyticsService>(analytics)
      ..registerSingleton<http.Client>(client)
      ..registerSingleton<RecipeParserService>(parser)
      ..registerSingleton<ParsedRecipeCache>(cache)
      ..registerSingleton<LlmEnhancementService>(llm)
      ..registerSingleton<AiReadingNoStore>(no);
  });

  tearDown(() async {
    await userScope.reset();
    await GetIt.instance.reset();
  });

  test('each link reaches the service of the signed-in container', () {
    final links = ImportRegistrations.links(userScope);

    expect(links.youtube(), same(youtube));
    expect(links.tiktok(), same(tiktok));
    expect(links.instagram(), same(instagram));
    expect(links.rateLimiter(), same(limiter));
    expect(links.tagging(), same(tagging));
    expect(links.analytics(), same(analytics));
    expect(links.httpClient(), same(client));
    expect(links.recipeParser(), same(parser));
    expect(links.parsedRecipeCache(), same(cache));
    expect(links.llmEnhancement(), same(llm));
    expect(links.aiReadingNo(), same(no));
  });

  test(
    'the optional services are null until registered, never a throw',
    () async {
      final bare = GetIt.asNewInstance();
      addTearDown(bare.reset);
      final links = ImportRegistrations.links(bare);

      expect(links.analytics(), isNull);
      expect(links.httpClient(), isNull);
      expect(links.parsedRecipeCache(), isNull);
      expect(links.aiReadingNo(), isNull);
    },
  );

  group('the page a YouTube text links to', () {
    late _Browser browser;

    setUp(() {
      browser = _Browser();
      when(
        () => browser.fetchPage(any(), any()),
      ).thenAnswer((_) async => null);
      when(() => browser.dispose()).thenReturn(null);
      // Enough text to be worth sending to an AI, and no recipe in it.
      final body = 'Ingen mat här, bara prat om vädret. ' * 5;
      when(() => client.send(any())).thenAnswer(
        (_) async => http.StreamedResponse(
          Stream.value(utf8.encode('<html><body>$body</body></html>')),
          200,
        ),
      );
      when(
        () => parser.parseFromUrl(
          url: any(named: 'url'),
          htmlContent: any(named: 'htmlContent'),
          useLlm: any(named: 'useLlm'),
        ),
      ).thenAnswer(
        (_) async =>
            const ParseResult(success: false, totalTime: Duration.zero),
      );
      when(() => llm.isAvailable()).thenAnswer((_) async => true);
      when(
        () => llm.extractFromPageText(
          any(),
          any(),
          currentTier: any(named: 'currentTier'),
        ),
      ).thenAnswer(
        (_) async => const ImportFailure(
          message: 'x',
          errorCode: ImportErrorCode.noRecipeContent,
        ),
      );
    });

    const url = 'http://8.8.8.8/recept';

    test('goes through the web import with its address check', () async {
      final page = ImportRegistrations.linkedPage(userScope);
      for (final url in [
        'http://127.0.0.1/recept',
        'http://169.254.169.254/latest',
        'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      ]) {
        final result = await page(url);
        expect(result.isSuccess, isFalse, reason: url);
      }
      verifyNever(() => client.send(any()));
    });

    test(
      'never opens the headless browser, which a pasted page does',
      () async {
        await ImportRegistrations.linkedPage(
          userScope,
          webScraperFactory: () => browser,
        )(url);
        verify(() => client.send(any())).called(1);
        verifyZeroInteractions(browser);

        await UrlImportStrategy(
          httpClient: client,
          webScraperFactory: () => browser,
        ).import(url);
        verify(() => browser.fetchPage(any(), any())).called(1);
      },
    );

    test('is never sent to the AI, which a pasted page is', () async {
      await ImportRegistrations.linkedPage(
        userScope,
        webScraperFactory: () => browser,
      )(url);
      verify(() => client.send(any())).called(1);
      verifyZeroInteractions(llm);

      await UrlImportStrategy(
        httpClient: client,
        llmEnhancement: () => llm,
        webScraperFactory: () => browser,
      ).import(url);
      verify(
        () => llm.extractFromPageText(
          any(),
          any(),
          currentTier: any(named: 'currentTier'),
        ),
      ).called(1);
    });
  });

  group('the page of an Instagram post', () {
    const url = 'https://www.instagram.com/p/ABC/';
    late List<_Browser> browsers;

    Future<String?> Function(String) pages({bool failing = false}) =>
        ImportRegistrations.instagramPage(
          webScraperFactory: () {
            final browser = _Browser();
            when(
              () => browser.fetchInstagramPage(
                any(),
                isLoaded: any(named: 'isLoaded'),
              ),
            ).thenAnswer((_) async {
              if (failing) throw StateError('no page');
              return 'html';
            });
            when(() => browser.dispose()).thenReturn(null);
            browsers.add(browser);
            return browser;
          },
        );

    setUp(() => browsers = []);

    test('comes from a browser of its own each time, disposed after', () async {
      final page = pages();

      expect(await page(url), 'html');
      expect(await page(url), 'html');

      expect(browsers, hasLength(2));
      for (final browser in browsers) {
        verify(() => browser.dispose()).called(1);
      }
    });

    test('is waited for until the post\'s description is there', () async {
      await pages()(url);

      final isLoaded =
          verify(
                () => browsers.single.fetchInstagramPage(
                  url,
                  isLoaded: captureAny(named: 'isLoaded'),
                ),
              ).captured.single
              as bool Function(String);
      expect(isLoaded('<html><head></head></html>'), isFalse);
      expect(
        isLoaded('<meta property="og:description" content="x">'),
        isTrue,
      );
    });

    test('disposes the browser when the load throws', () async {
      await expectLater(pages(failing: true)(url), throwsStateError);

      verify(() => browsers.single.dispose()).called(1);
    });
  });

  test('only a guest has a session on the YouTube import', () {
    final auth = _Auth();
    final session = GuestImportSession(uid: () => 'u');
    userScope
      ..registerSingleton<AuthService>(auth)
      ..registerSingleton<GuestImportSession>(session);
    when(() => auth.currentUser).thenReturn(null);
    expect(ImportRegistrations.guestSession(userScope), isNull);

    final guest = _User();
    when(() => guest.isAnonymous).thenReturn(true);
    when(() => auth.currentUser).thenReturn(guest);
    expect(ImportRegistrations.guestSession(userScope), same(session));
  });

  test('ContentModule builds the import manager with those links', () async {
    final scope = GetIt.asNewInstance();
    addTearDown(scope.reset);
    await ContentModule().configureUserScope(scope);
    // The module registered its own versions of some of these lazily; the
    // fakes replace them before anything resolves.
    void swap<T extends Object>(T fake) {
      if (scope.isRegistered<T>()) scope.unregister<T>();
      scope.registerSingleton<T>(fake);
    }

    swap<UnifiedRecipeService>(_stubRecipes());
    swap<ParserShadowSampler>(_Sampler());
    swap<YouTubeImportStrategy>(youtube);
    swap<TikTokPipeline>(tiktok);
    swap<InstagramPipeline>(instagram);
    swap<ImportRateLimiter>(limiter);
    swap<TaggingService>(tagging);
    swap<AnalyticsService>(analytics);
    swap<http.Client>(client);
    swap<RecipeParserService>(parser);
    swap<ParsedRecipeCache>(cache);
    swap<LlmEnhancementService>(llm);

    final manager = scope<ImportManager>();

    expect(manager.links.youtube(), same(youtube));
    expect(manager.links.tiktok(), same(tiktok));
    expect(manager.links.instagram(), same(instagram));
    expect(manager.links.rateLimiter(), same(limiter));
    expect(manager.links.tagging(), same(tagging));
    expect(manager.links.analytics(), same(analytics));
    expect(manager.links.httpClient(), same(client));
    expect(manager.links.recipeParser(), same(parser));
    expect(manager.links.parsedRecipeCache(), same(cache));
    expect(manager.links.llmEnhancement(), same(llm));
  });

  test(
    'the text, archive, link and caption routes store their correction snapshots in the '
    'container\'s parse cache',
    () async {
      final scope = GetIt.asNewInstance();
      addTearDown(scope.reset);
      await ContentModule().configureUserScope(scope);
      void swap<T extends Object>(T fake) {
        if (scope.isRegistered<T>()) scope.unregister<T>();
        scope.registerSingleton<T>(fake);
      }

      swap<UnifiedRecipeService>(_stubRecipes());
      swap<ParserShadowSampler>(_Sampler());
      swap<YouTubeImportStrategy>(youtube);
      swap<TikTokPipeline>(tiktok);
      swap<InstagramPipeline>(instagram);
      swap<ImportRateLimiter>(limiter);
      swap<TaggingService>(tagging);
      swap<AnalyticsService>(analytics);
      swap<http.Client>(client);
      swap<RecipeParserService>(parser);
      swap<ParsedRecipeCache>(cache);
      swap<LlmEnhancementService>(llm);
      const dictated =
          'Pannkakor\n'
          'Ingredienser:\n'
          '3 dl vetemjöl\n'
          '2 ägg\n'
          'Gör så här:\n'
          'Vispa ihop och stek i smör.';
      final manager = scope<ImportManager>();

      final text = manager.availableStrategies
          .whereType<TextImportStrategy>()
          .single;
      final textResult = await text.import(dictated);
      expect(
        cache.retrieve(textResult.recipe!.id)!.metadata.source,
        ImportSource.text,
      );

      final archive = manager.availableStrategies
          .whereType<ArchiveImportStrategy>()
          .single;
      final archiveResult = await archive.import(
        'archive:${archive.getAvailableRecipes().first.title}',
      );
      expect(
        cache.retrieve(archiveResult.recipe!.id)!.metadata.source,
        ImportSource.archive,
      );

      final url = manager.availableStrategies
          .whereType<UrlImportStrategy>()
          .single;
      final urlText = await url.newTextStrategy().import(dictated);
      expect(
        cache.retrieve(urlText.recipe!.id)!.metadata.source,
        ImportSource.text,
      );

      final caption = await ImportRegistrations.captionRules(scope).read(
        dictated,
        artefactType: SourceArtefactType.youtubeTranscript,
        sourceUrl: 'https://youtu.be/x',
      );
      expect(cache.contains(caption!.id), isTrue);
    },
  );
}

UnifiedRecipeService _stubRecipes() {
  final recipes = _Recipes();
  when(() => recipes.personal).thenReturn(_Personal());
  return recipes;
}
