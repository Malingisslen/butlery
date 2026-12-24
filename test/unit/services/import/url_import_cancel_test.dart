/// BUT-2484: a cancelled import starts no further network step, an HTTP
/// request on its way is aborted, and the headless browser loads a page once.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/services/extraction/platform_detector.dart'
    show SourcePlatform;
import 'package:butlery/services/extraction/web_scraper.dart';
import 'package:butlery/services/import/fetchers/http_content_fetcher.dart';
import 'package:butlery/services/import/import_cancel.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/import/import_strategy.dart';
import 'package:butlery/services/import/llm/llm_enhancement_service.dart';
import 'package:butlery/services/import/url_import_strategy.dart';
import 'package:butlery/services/security/pinned_http_client.dart';

import '../../../infrastructure/mocks/production_mocks.dart';

class _Scraper extends Mock implements WebScraper {}

class _Llm extends Mock implements LlmEnhancementService {}

/// Answers only when the request is aborted, as a server that never replies.
class _SilentClient extends http.BaseClient {
  final sent = <http.BaseRequest>[];
  bool aborted = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    sent.add(request);
    await (request as http.Abortable).abortTrigger;
    aborted = true;
    throw http.RequestAbortedException(request.url);
  }
}

class _Strategy extends ImportStrategy {
  _Strategy(this.onImport);

  final void Function() onImport;
  int calls = 0;

  @override
  String get strategyName => 'fake';
  @override
  String get description => '';
  @override
  String get inputExample => '';
  @override
  bool canHandle(String input) => true;
  @override
  bool validateInput(String input) => true;

  @override
  Future<ImportResult> import(
    String input, {
    Map<String, dynamic>? options,
  }) async {
    calls++;
    onImport();
    return ImportResult.failure('nothing here');
  }
}

const _url = 'https://recept.example/pannkakor';

const _shownText =
    'Pannkakor\n\nIngredienser\n3 ägg\n5 dl mjölk\n3 dl vetemjöl\n'
    '1 krm salt\n2 msk smör\n\nGör så här\n'
    '1. Vispa ihop ägg och mjölk i en bunke.\n'
    '2. Tillsätt vetemjöl och salt under omrörning.\n'
    '3. Stek pannkakor på medelvärme i smör.';

/// No recipe in the markup, so every tier up to the browser declines.
final _page =
    '<html><head><title>Om oss</title></head><body>'
    '${'<p>Vi skriver om resor och böcker.</p>' * 10}</body></html>';

Future<List<InternetAddress>> _dns(String host) async => [
  InternetAddress('93.184.216.34'),
];

void main() {
  late _Scraper scraper;
  late _Llm llm;
  late List<Uri> requested;
  late int browsers;

  setUpAll(() => registerFallbackValue(SourcePlatform.unknown));

  setUp(() {
    scraper = _Scraper();
    llm = _Llm();
    requested = [];
    browsers = 0;
    when(() => scraper.dispose()).thenReturn(null);
    when(
      () => scraper.fetchPage(any(), any()),
    ).thenAnswer((_) async => (html: _page, text: _shownText));
    when(() => llm.isAvailable()).thenAnswer((_) async => true);
  });

  http.Client serving({void Function()? onRequest}) => MockClient((r) async {
    requested.add(r.url);
    onRequest?.call();
    return http.Response(
      _page,
      200,
      headers: {'content-type': 'text/html; charset=utf-8'},
    );
  });

  UrlImportStrategy strategy(http.Client client) => UrlImportStrategy(
    httpClient: client,
    llmEnhancement: () => llm,
    webScraperFactory: () {
      browsers++;
      return scraper;
    },
    dnsLookup: _dns,
  );

  test(
    'the browser loads the page once and the text tier reads that load',
    () async {
      final result = await strategy(serving()).import(_url);

      expect(result.metadata?['successfulTier'], 'WebScraper');
      expect(result.recipe!.ingredients, hasLength(5));
      expect(browsers, 1);
      verify(() => scraper.fetchPage(_url, any())).called(1);
      verify(() => scraper.dispose()).called(1);
      verifyNoMoreInteractions(scraper);
    },
  );

  group('a cancelled import', () {
    test('sends no request and opens no browser', () async {
      final cancel = ImportCancel()..cancel();
      final fetcher = HttpContentFetcher(
        httpClient: serving(),
        webScraperFactory: () {
          browsers++;
          return scraper;
        },
        dnsLookup: _dns,
      );

      await cancel.run(() async {
        expect((await fetcher.fetchHtml(_url)).html, isNull);
        expect(await fetcher.tryWebPage(_url), isNull);
      });

      expect(requested, isEmpty);
      expect(browsers, 0);
    });

    test('aborts the request already on its way', () async {
      final silent = _SilentClient();
      final cancel = ImportCancel();
      // Through the pinned wrapper, which is what production sends with.
      final fetcher = HttpContentFetcher(
        httpClient: PinnedHttpClient(inner: silent),
        dnsLookup: _dns,
      );

      final fetch = cancel.run(() => fetcher.fetchHtml(_url));
      await pumpEventQueue();
      expect(silent.sent, hasLength(1));
      expect(silent.aborted, isFalse);

      cancel.cancel();
      await pumpEventQueue();

      expect(silent.aborted, isTrue);
      expect((await fetch).html, isNull);
    });

    test('does not follow the next redirect', () async {
      final cancel = ImportCancel();
      final fetcher = HttpContentFetcher(
        httpClient: MockClient((r) async {
          requested.add(r.url);
          cancel.cancel();
          return http.Response('', 302, headers: {'location': '/nasta'});
        }),
        dnsLookup: _dns,
      );

      await cancel.run(() => fetcher.fetchHtml(_url));

      expect(requested, [Uri.parse(_url)]);
    });

    test('during the fetch starts no browser and no AI call', () async {
      final cancel = ImportCancel();
      final client = serving(onRequest: cancel.cancel);

      final result = await cancel.run(() => strategy(client).import(_url));

      expect(result.isSuccess, isFalse);
      expect(browsers, 0);
      verifyZeroInteractions(llm);
    });

    test('during the browser load reads no text and asks no AI', () async {
      final cancel = ImportCancel();
      when(() => scraper.fetchPage(any(), any())).thenAnswer((_) async {
        cancel.cancel();
        return (html: _page, text: _shownText);
      });

      final result = await cancel.run(
        () => strategy(serving()).import(_url),
      );

      expect(result.recipe, isNull);
      expect(result.isSuccess, isFalse);
      verifyZeroInteractions(llm);
    });

    test('starts no further strategy in the manager', () async {
      final cancel = ImportCancel();
      final first = _Strategy(cancel.cancel);
      final second = _Strategy(() {});
      final manager = ImportManager.withStrategies(
        MockPersonalRecipeOperations(),
        [first, second],
      );

      await cancel.run(() => manager.autoImport('Pannkakor'));

      expect(first.calls, 1);
      expect(second.calls, 0);
    });
  });
}
