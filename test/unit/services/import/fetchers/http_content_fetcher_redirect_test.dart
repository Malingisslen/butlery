/// BUT-2609: links in a video's description are written by strangers, so
/// every address a page redirects to is checked before it is requested, and
/// a refused address never reaches the headless browser either.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/services/extraction/platform_detector.dart' as pd;
import 'package:butlery/services/import/fetchers/http_content_fetcher.dart';
import 'package:butlery/services/import/models/import_result_v2.dart';
import 'package:butlery/services/import/url_import_strategy.dart';
import 'package:butlery/services/extraction/web_scraper.dart';

class _MockWebScraper extends Mock implements WebScraper {}

const _hosts = {
  'inside.example': '192.168.0.10',
  'loop.example': '127.0.0.1',
};

void main() {
  late List<String> requested;
  late _MockWebScraper scraper;

  setUpAll(() => registerFallbackValue(pd.SourcePlatform.unknown));

  setUp(() {
    requested = [];
    scraper = _MockWebScraper();
    when(
      () => scraper.fetchPage(any(), any()),
    ).thenAnswer((_) async => null);
    when(() => scraper.dispose()).thenReturn(null);
  });

  Future<List<InternetAddress>> dns(String host) async {
    if (host == 'nowhere.example') throw const SocketException('no such host');
    return [InternetAddress(_hosts[host] ?? '93.184.216.34')];
  }

  http.Client client(Map<String, String> redirects, {int status = 302}) =>
      MockClient((request) async {
        requested.add('${request.url}');
        expect(
          request.followRedirects,
          isFalse,
          reason: 'the client would follow without asking',
        );
        final to = redirects['${request.url}'];
        return to == null
            ? http.Response('<html>the page</html>', 200)
            : http.Response('', status, headers: {'location': to});
      });

  HttpContentFetcher fetcher(
    Map<String, String> redirects, {
    int status = 302,
  }) => HttpContentFetcher(
    httpClient: client(redirects, status: status),
    webScraperFactory: () => scraper,
    dnsLookup: dns,
  );

  group('ordinary redirects still work', () {
    for (final status in [301, 302, 303, 307, 308]) {
      test('$status from http to https and on to www', () async {
        final fetch = await fetcher({
          'http://blogg.se/paj': 'https://blogg.se/paj',
          'https://blogg.se/paj': 'https://www.blogg.se/paj',
        }, status: status).fetchHtml('http://blogg.se/paj');

        expect(fetch.html, contains('the page'));
        expect(requested.last, 'https://www.blogg.se/paj');
      });
    }

    test('a relative address is read from the page that gave it', () async {
      final fetch = await fetcher({
        'https://blogg.se/a/paj': '../b/paj?x=1',
      }).fetchHtml('https://blogg.se/a/paj');

      expect(fetch.html, isNotNull);
      expect(requested.last, 'https://blogg.se/b/paj?x=1');
    });

    test('a redirect without an address keeps its status', () async {
      final fetch = await HttpContentFetcher(
        httpClient: MockClient((_) async => http.Response('', 302)),
        dnsLookup: dns,
      ).fetchHtml('https://blogg.se/paj');

      expect(fetch.statusCode, 302);
      expect(fetch.refused, isFalse);
    });

    test('a loop between checked addresses is left to the browser', () async {
      final fetch = await fetcher({
        'https://blogg.se/a': 'https://blogg.se/b',
        'https://blogg.se/b': 'https://blogg.se/a',
      }).fetchHtml('https://blogg.se/a');

      expect(fetch.html, isNull);
      expect(fetch.refused, isFalse);
      expect(requested, hasLength(2));
    });
  });

  group('a hop that may not be requested is not', () {
    const refused = {
      'a private address': 'http://192.168.1.1/admin',
      'the phone itself': 'http://127.0.0.1:8080/',
      'localhost': 'http://localhost/',
      'a cloud metadata address': 'http://169.254.169.254/latest/',
      'an IPv6 loopback': 'http://[::1]/',
      'a name that resolves to a private address': 'https://inside.example/',
      'a name that resolves to loopback': 'https://loop.example/',
      'a name that does not resolve': 'https://nowhere.example/',
      'a file': 'file:///etc/passwd',
      'a script': 'javascript:alert(1)',
      'a broken address': 'http://[bad',
    };
    for (final MapEntry(key: what, value: target) in refused.entries) {
      test(what, () async {
        final fetch = await fetcher({
          'https://blogg.se/paj': 'https://www.blogg.se/paj',
          'https://www.blogg.se/paj': target,
        }).fetchHtml('https://blogg.se/paj');

        expect(fetch.refused, isTrue);
        expect(fetch.html, isNull);
        expect(requested, ['https://blogg.se/paj', 'https://www.blogg.se/paj']);
      });
    }

    test('more than five redirects', () async {
      final fetch = await fetcher({
        for (var i = 0; i < 20; i++)
          'https://blogg.se/$i': 'https://blogg.se/${i + 1}',
      }).fetchHtml('https://blogg.se/0');

      expect(fetch.refused, isTrue);
      expect(requested, hasLength(6));
    });
  });

  group('the whole link import', () {
    UrlImportStrategy strategy(Map<String, String> redirects) =>
        UrlImportStrategy(
          httpClient: client(redirects),
          webScraperFactory: () => scraper,
          dnsLookup: dns,
        );

    void expectNoBrowser() {
      verifyNever(() => scraper.fetchPage(any(), any()));
    }

    test('a recipe link that redirects to YouTube is refused', () async {
      final result = await strategy({
        'https://kort.example/x': 'https://youtu.be/dQw4w9WgXcQ',
      }).import('https://kort.example/x');

      expect(result.isSuccess, isFalse);
      expect(result.errorCode, ImportErrorCode.platformBlocked);
      expect(requested, ['https://kort.example/x']);
      expectNoBrowser();
    });

    test('a redirect to a private address never reaches the browser', () async {
      final result = await strategy({
        'https://kort.example/x': 'http://192.168.1.1/',
      }).import('https://kort.example/x');

      expect(result.errorCode, ImportErrorCode.urlNotAccessible);
      expectNoBrowser();
    });

    test('a private first address never reaches the browser', () async {
      for (final url in ['https://inside.example/x', 'http://10.0.0.1/x']) {
        final result = await strategy(const {}).import(url);
        expect(result.isSuccess, isFalse, reason: url);
      }
      expect(requested, isEmpty);
      expectNoBrowser();
    });

    test('a page a stranger chose is read over HTTP only', () async {
      await strategy(const {}).import(
        'https://blogg.se/paj',
        options: const {UrlImportStrategy.plainHttpOnlyOption: true},
      );
      expect(requested, ['https://blogg.se/paj']);
      verifyNever(() => scraper.fetchPage(any(), any()));
    });

    test('an ordinary page without a recipe still gets the browser', () async {
      await strategy(const {}).import('https://blogg.se/paj');
      verify(
        () => scraper.fetchPage('https://blogg.se/paj', any()),
      ).called(1);
    });
  });

  // The log goes to Crashlytics, and an address says what the user reads. An
  // error's own text can quote it too.
  test('no log line carries an address or an error text', () {
    final source = File(
      'lib/services/import/fetchers/http_content_fetcher.dart',
    ).readAsStringSync();
    final lines = [
      for (final m in RegExp(
        r'AppLogger\.\w+\((.*?)\);',
        dotAll: true,
      ).allMatches(source))
        m.group(1)!,
    ];
    expect(lines, hasLength(greaterThan(5)));
    final allowed = RegExp(r'\$\{_causeOf\(e\)\}|\$\{uri\.scheme\}');
    for (final line in lines) {
      expect(line.replaceAll(allowed, ''), isNot(contains(r'$')));
    }
    final cause = RegExp(
      r'_causeOf\(Object error\) =>.*?\};',
      dotAll: true,
    ).firstMatch(source)!.group(0)!;
    expect(cause, isNot(contains(RegExp(r'\$error\b|message|address'))));
  });

  // BUT-2609: the app's browser refuses plain http, and an old pin names its
  // source that way.
  for (final (link, opened) in [
    ('http://blogg.se/paj?x=1', 'https://blogg.se/paj?x=1'),
    ('https://blogg.se/paj', 'https://blogg.se/paj'),
    ('http://blogg.se:8080/paj', 'http://blogg.se:8080/paj'),
  ]) {
    test('the browser opens $opened for $link', () async {
      await fetcher(const {}).tryWebPage(link);
      verify(() => scraper.fetchPage(opened, any())).called(1);
    });
  }

  test('the browser entry points refuse on their own', () async {
    final f = fetcher(const {});
    for (final url in [
      'http://192.168.1.1/',
      'https://inside.example/',
      'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
    ]) {
      expect(await f.tryWebPage(url), isNull);
    }
    verifyNever(() => scraper.fetchPage(any(), any()));
  });
}
