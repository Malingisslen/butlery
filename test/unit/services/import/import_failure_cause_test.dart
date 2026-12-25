/// BUT-2237: a failed link import carries its cause from the strategy, through
/// the [ImportManager], to the text the smart-import screen shows.
///
/// Each case runs the real [UrlImportStrategy] (pages served by a
/// [MockClient], no parser service, no LLM), the real [ImportManager] and the
/// real [SmartImportViewModel]; only the HTTP answer differs between them.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/core/providers/application_provider.dart'
    as app_provider;
import 'package:butlery/services/extraction/web_scraper.dart';
import 'package:butlery/services/import/fetchers/http_content_fetcher.dart';
import 'package:butlery/services/import/import_links.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/import/import_strategy.dart';
import 'package:butlery/services/import/models/import_result_v2.dart';
import 'package:butlery/services/import/pipelines/instagram_pipeline.dart';
import 'package:butlery/services/import/pipelines/tiktok_pipeline.dart';
import 'package:butlery/services/import/url_import_strategy.dart';
import 'package:butlery/services/import/youtube/youtube_import_strategy.dart';
import 'package:butlery/services/parsing/parse_event_logger.dart';
import 'package:butlery/viewmodels/smart_import_viewmodel.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';

class _NoWebScraper extends Mock implements WebScraper {}

class _SilentEventLogger extends Mock implements ParseEventLogger {}

class _FakeYouTube extends Mock implements YouTubeImportStrategy {}

class _FakeTikTok extends Mock implements TikTokPipeline {}

class _FakeInstagram extends Mock implements InstagramPipeline {}

class _FailingStrategy extends ImportStrategy {
  _FailingStrategy(this.strategyName, this.code);

  @override
  final String strategyName;
  final ImportErrorCode? code;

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
  }) async => ImportResult.failure(
    '$strategyName failed',
    errorCode: code,
    metadata: {'from': strategyName},
  );
}

class _SucceedingStrategy extends ImportStrategy {
  _SucceedingStrategy(this.strategyName, this.recipe);

  @override
  final String strategyName;
  final Recipe recipe;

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
  }) async => ImportResult.success(recipe);
}

const _url = 'https://8.8.8.8/recept/kladdkaka';

/// A readable page with no recipe on it: long enough for every text tier to
/// look at, and with nothing they can call an ingredient or a step.
final _pageWithoutRecipe =
    '<html><head><title>Om oss</title></head><body>'
    '${'<p>Vi är ett litet företag som skriver om resor och böcker.</p>' * 12}'
    '</body></html>';

final _loginPage =
    '<html><head><title>Logga in</title></head><body>'
    '<form action="/login"><input type="email" name="user">'
    '<input type="password" name="pass"><button>Logga in</button></form>'
    '${'<p>Logga in för att läsa vidare.</p>' * 8}'
    '</body></html>';

/// A login wall with one line that starts with a number: the text parser
/// finds nothing on it, but the assisted import (Tier 7) would read the line
/// as an ingredient and offer help if it did not look for the login form.
final _loginPageWithAQuantityLine =
    '<html><head><title>Logga in</title></head><body>'
    '<form action="/login"><input type="email" name="user">'
    '<input type="password" name="pass"><button>Logga in</button></form>'
    '${'<p>Logga in för att läsa vidare. Vi har många recept.</p>' * 6}'
    '<p>12 nya recept i veckan</p>'
    '</body></html>';

Future<ImportFailed> _importWith(http.Response response) async {
  final strategy = UrlImportStrategy(
    httpClient: MockClient((_) async => response),
    webScraperFactory: _NoWebScraper.new,
    dnsLookup: (_) async => [InternetAddress('8.8.8.8')],
  );
  final manager = ImportManager.withStrategies(
    MockPersonalRecipeOperations(),
    [strategy],
    eventLogger: _SilentEventLogger(),
  );
  final viewModel = SmartImportViewModel(importManager: manager)
    ..updateInput(_url);
  final result = await viewModel.startImport();
  viewModel.dispose();
  return result as ImportFailed;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  test('a broken link (404) says the link could not be read', () async {
    final r = await _importWith(http.Response('', 404));
    expect(r.errorCode, ImportErrorCode.urlNotAccessible);
    expect(r.message, 'Länken kunde inte läsas');
  });

  test('a 403 says the link could not be read, not that it needs a login: '
      'sites that turn the app away answer it too', () async {
    final r = await _importWith(http.Response('', 403));
    expect(r.errorCode, ImportErrorCode.urlNotAccessible);
    expect(r.message, 'Länken kunde inte läsas');
  });

  test('a page that is only a login form says it requires login', () async {
    final r = await _importWith(
      http.Response(
        _loginPage,
        200,
        headers: {'content-type': 'text/html; charset=utf-8'},
      ),
    );
    expect(r.errorCode, ImportErrorCode.platformBlocked);
    expect(r.message, 'Sidan kräver inloggning');
  });

  test('a readable page without a recipe says no recipe was found', () async {
    final r = await _importWith(
      http.Response(
        _pageWithoutRecipe,
        200,
        headers: {'content-type': 'text/html; charset=utf-8'},
      ),
    );
    expect(r.errorCode, ImportErrorCode.noRecipeContent);
    expect(r.message, 'Vi hittade inget recept på sidan');
  });

  test(
    'a login wall with a quantity line fails as a login wall, not as help',
    () async {
      final r = await _importWith(
        http.Response(
          _loginPageWithAQuantityLine,
          200,
          headers: {'content-type': 'text/html; charset=utf-8'},
        ),
      );
      expect(r.errorCode, ImportErrorCode.platformBlocked);
      expect(r.message, 'Sidan kräver inloggning');
    },
  );

  group('the app\'s own strategy list', () {
    // A missing image is a routing miss, not a failed OCR: plain text that no
    // strategy can parse must not be told the photo could not be read.
    for (final input in [
      'kladdkaka',
      'Mormors bästa efterrätt, minns ni den?',
    ]) {
      test('"$input" is not reported as an unreadable photo', () async {
        final manager = ImportManager(
          MockPersonalRecipeOperations(),
          eventLogger: _SilentEventLogger(),
        );
        final viewModel = SmartImportViewModel(importManager: manager)
          ..updateInput(input);
        final result = await viewModel.startImport();
        viewModel.dispose();
        expect(result, isA<ImportFailed>());
        expect(
          (result as ImportFailed).errorCode,
          isNot(ImportErrorCode.ocrFailed),
        );
        expect(result.message, isNot('Kunde inte läsa texten i bilden'));
      });
    }
  });

  group('a YouTube video without a recipe in its text', () {
    late _FakeYouTube youtube;
    const video = 'https://www.youtube.com/watch?v=abc123';

    setUp(() async {
      app_provider.ServiceLocator.reset();
      app_provider.ServiceLocator.initialize(DIContainer());
      await GetIt.instance.reset();
      youtube = _FakeYouTube();
      when(() => youtube.canHandle(any())).thenReturn(true);
      when(() => youtube.strategyName).thenReturn('YouTube Import');
      when(
        () => youtube.import(any(), options: any(named: 'options')),
      ).thenAnswer(
        (_) async => ImportResult.failure(
          'Videon saknar undertexter',
          metadata: {'needsScreenshot': true, 'url': video},
        ),
      );
    });

    tearDown(() async {
      await GetIt.instance.reset();
      app_provider.ServiceLocator.reset();
    });

    test(
      'stops at the screenshot request instead of scraping the page',
      () async {
        final r = await ImportManager.withStrategies(
          MockPersonalRecipeOperations(),
          [_FailingStrategy('URL Import', ImportErrorCode.noRecipeContent)],
          eventLogger: _SilentEventLogger(),
          links: ImportLinks(youtube: () => youtube),
        ).autoImport(video);
        expect(r.needsAssistance, isTrue);
        // The platform's message is not recipe text to split into lines.
        expect(r.extractedText, isEmpty);
        expect(r.needsScreenshot, isTrue);
      },
    );

    for (final code in [
      ImportErrorCode.urlNotAccessible,
      ImportErrorCode.rateLimited,
      ImportErrorCode.network,
      ImportErrorCode.invalidUrl,
      ImportErrorCode.videoNotFound,
      ImportErrorCode.youtubeUnavailable,
      null,
    ]) {
      test('a YouTube failure (${code?.name}) is final', () async {
        when(
          () => youtube.import(any(), options: any(named: 'options')),
        ).thenAnswer(
          (_) async => ImportResult.failure('Nej', errorCode: code),
        );
        final other = _SucceedingStrategy('URL Import', RecipeFactory.build());
        final r = await ImportManager.withStrategies(
          MockPersonalRecipeOperations(),
          [other],
          eventLogger: _SilentEventLogger(),
          links: ImportLinks(youtube: () => youtube),
        ).autoImport(video, preferredStrategy: other);
        expect(r.isSuccess, isFalse);
        expect(r.errorCode, code);
        expect(r.errorMessage, 'Nej');
      });
    }

    test('without its strategy no other one gets the link', () async {
      final r = await ImportManager.withStrategies(
        MockPersonalRecipeOperations(),
        [_SucceedingStrategy('URL Import', RecipeFactory.build())],
        eventLogger: _SilentEventLogger(),
      ).autoImport(video);
      expect(r.isSuccess, isFalse);
      expect(r.errorCode, ImportErrorCode.urlNotAccessible);
    });
  });

  group('a parse with neither ingredients nor steps', () {
    test('is a miss, so the next strategy gets the input', () async {
      final empty = _SucceedingStrategy(
        'Text Import',
        RecipeFactory.build(
          title: 'Bara en rubrik',
          ingredients: [],
          instructions: [],
        ),
      );
      final real = _SucceedingStrategy('URL Import', RecipeFactory.build());
      final r = await ImportManager.withStrategies(
        MockPersonalRecipeOperations(),
        [empty, real],
        eventLogger: _SilentEventLogger(),
      ).autoImport('Bara en rubrik och lite text');

      expect(r.isSuccess, isTrue);
      expect(r.strategy, 'URL Import');
    });

    test('alone, it fails as no recipe content', () async {
      final r = await ImportManager.withStrategies(
        MockPersonalRecipeOperations(),
        [
          _SucceedingStrategy(
            'Text Import',
            RecipeFactory.build(ingredients: [], instructions: []),
          ),
        ],
        eventLogger: _SilentEventLogger(),
      ).autoImport('Bara en rubrik och lite text');

      expect(r.isSuccess, isFalse);
      expect(r.errorCode, ImportErrorCode.noRecipeContent);
    });
  });

  group('a TikTok or Instagram post without a caption', () {
    tearDown(() async {
      await GetIt.instance.reset();
      app_provider.ServiceLocator.reset();
    });

    ImportLinks links = ImportLinks.none;

    Future<void> register<T extends ImportStrategy>(T pipeline) async {
      app_provider.ServiceLocator.reset();
      app_provider.ServiceLocator.initialize(DIContainer());
      await GetIt.instance.reset();
      when(() => pipeline.canHandle(any())).thenReturn(true);
      when(() => pipeline.strategyName).thenReturn('Social');
      when(
        () => pipeline.import(any(), options: any(named: 'options')),
      ).thenAnswer(
        (_) async => ImportResult.failure(
          'Ingen bildtext',
          metadata: {'needsScreenshot': true, 'url': 'https://x/p/1'},
        ),
      );
      final Object linked = pipeline;
      links = linked is TikTokPipeline
          ? ImportLinks(tiktok: () => linked)
          : ImportLinks(instagram: () => linked as InstagramPipeline);
    }

    for (final (name, make) in [
      ('TikTok', () => register<TikTokPipeline>(_FakeTikTok())),
      ('Instagram', () => register<InstagramPipeline>(_FakeInstagram())),
    ]) {
      test(
        '$name asks for a screenshot instead of scraping the post',
        () async {
          await make();
          final scraper = _FailingStrategy(
            'URL Import',
            ImportErrorCode.noRecipeContent,
          );
          final r = await ImportManager.withStrategies(
            MockPersonalRecipeOperations(),
            [scraper],
            eventLogger: _SilentEventLogger(),
            links: links,
          ).autoImport('https://x/p/1');

          expect(r.needsAssistance, isTrue);
          expect(r.needsScreenshot, isTrue);
          expect(r.extractedText, isEmpty);
          expect(r.metadata?['from'], isNull, reason: 'the scraper never ran');
        },
      );
    }
  });

  group('UrlImportStrategy.failureCodeFor', () {
    test('no page and no status → the page could not be reached', () {
      expect(
        UrlImportStrategy.failureCodeFor(null, const HtmlFetch.unreached()),
        ImportErrorCode.urlNotAccessible,
      );
    });

    test('a 401 is a login wall, a 500 is an unreachable page', () {
      expect(
        UrlImportStrategy.failureCodeFor(null, const HtmlFetch.status(401)),
        ImportErrorCode.platformBlocked,
      );
      expect(
        UrlImportStrategy.failureCodeFor(null, const HtmlFetch.status(500)),
        ImportErrorCode.urlNotAccessible,
      );
    });
  });

  group('ImportManager keeps the failure that knows its cause', () {
    Future<ImportManagerResult> run(List<ImportStrategy> strategies) =>
        ImportManager.withStrategies(
          MockPersonalRecipeOperations(),
          strategies,
          eventLogger: _SilentEventLogger(),
        ).autoImport('någonting');

    test('a coded failure beats an earlier uncoded one', () async {
      final r = await run([
        _FailingStrategy('Text Import', null),
        _FailingStrategy('URL Import', ImportErrorCode.noRecipeContent),
      ]);
      expect(r.errorCode, ImportErrorCode.noRecipeContent);
      expect(r.errorMessage, 'URL Import failed');
      expect(r.metadata, {'from': 'URL Import'});
      expect(r.availableStrategies, ['Text Import', 'URL Import']);
    });

    test('a coded "unknown" does not beat a later specific cause', () async {
      final r = await run([
        _FailingStrategy('Text Import', ImportErrorCode.unknown),
        _FailingStrategy('URL Import', ImportErrorCode.noRecipeContent),
      ]);
      expect(r.errorCode, ImportErrorCode.noRecipeContent);
    });

    test('of two coded failures the first one stays', () async {
      final r = await run([
        _FailingStrategy('URL Import', ImportErrorCode.urlNotAccessible),
        _FailingStrategy('Text Import', ImportErrorCode.noRecipeContent),
      ]);
      expect(r.errorCode, ImportErrorCode.urlNotAccessible);
    });
  });
}
