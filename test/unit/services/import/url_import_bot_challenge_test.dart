import 'dart:io';

import 'package:butlery/services/extraction/platform_detector.dart' as pd;
import 'package:butlery/services/extraction/web_scraper.dart';
import 'package:butlery/services/import/fetchers/http_content_fetcher.dart';
import 'package:butlery/services/import/models/import_result_v2.dart';
import 'package:butlery/services/import/url_import_strategy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';

class _Scraper extends Mock implements WebScraper {}

const _challenge =
    '<!DOCTYPE html><html><head><title>Just a moment...</title></head>'
    '<body><script>window._cf_chl_opt={cvId:"3"};</script>'
    '<script src="https://challenges.cloudflare.com/turnstile/v0/api.js">'
    '</script></body></html>';

// A check page's shown text that would read as a recipe.
const _challengeText =
    'Pannkakor\n\nIngredienser\n3 ägg\n5 dl mjölk\n3 dl vetemjöl\n\n'
    'Gör så här\n1. Vispa ihop allt.\n2. Stek i smör.';

void main() {
  setUpAll(() => registerFallbackValue(pd.SourcePlatform.recipesite));

  test('a robot check ends the import with its own error and never '
      'reaches the text tiers', () async {
    final scraper = _Scraper();
    when(
      () => scraper.fetchPage(any(), any()),
    ).thenAnswer((_) async => (html: _challenge, text: _challengeText));
    when(() => scraper.dispose()).thenReturn(null);

    final strategy = UrlImportStrategy(
      httpClient: MockClient(
        (_) async => http.Response(_challenge, 403),
      ),
      webScraperFactory: () => scraper,
      dnsLookup: (_) async => [InternetAddress('8.8.8.8')],
    );

    final result = await strategy.import('https://example.com/recept');

    expect(result.recipe, isNull);
    expect(result.errorCode, ImportErrorCode.botCheck);
  });

  test('failureCodeFor names a check page even without a status', () {
    expect(
      UrlImportStrategy.failureCodeFor(_challenge, const HtmlFetch.status(403)),
      ImportErrorCode.botCheck,
    );
  });
}
