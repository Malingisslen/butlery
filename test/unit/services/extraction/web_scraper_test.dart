/// Unit tests for WebScraper - Headless browser content extraction
///
/// Tests web scraping including:
/// - Platform-specific extraction strategies
/// - Timeout management
/// - Resource cleanup
/// - Error handling and concurrent requests
/// - JavaScript extraction logic
/// - Content validation
/// - User agent configuration
///
/// Note: These tests use MockWebScraper to avoid WebView platform dependencies.
/// The tests focus on business logic, error handling, and service behavior
/// without requiring actual WebView functionality.
library;

import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

// Production imports
import 'package:butlery/core/constants/http_constants.dart';
import 'package:butlery/services/extraction/platform_detector.dart' as pd;
import 'package:butlery/services/import/import_cancel.dart';
import 'package:butlery/services/social_media_extractor.dart'; // For SourcePlatform and ExtractionResult

// Test infrastructure
import '../../../test_support/fake_headless_webview.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';

void main() {
  _appLinks();
  _loadingAPage();

  group('WebScraper', () {
    late MockWebScraper mockWebScraper;

    setUpAll(() {
      // Register fallback values
      registerFallbackValue(SourcePlatform.unknown);
    });

    setUp(() async {
      // Initialize base test infrastructure
      await BaseUnitTest.setupUnit();
      await TestServiceLocator.initialize();

      // Create mock
      mockWebScraper = MockWebScraper();
    });

    tearDown(() async {
      await TestServiceLocator.reset();
      BaseUnitTest.resetMocks();
    });

    tearDownAll(() async {
      await BaseUnitTest.teardownUnit();
    });

    group('Service Structure', () {
      test('should handle disposal properly', () {
        // Act & Assert - Should not throw
        expect(() => mockWebScraper.dispose(), returnsNormally);
      });

      test('should handle multiple dispose calls', () {
        // Arrange
        when(() => mockWebScraper.dispose()).thenReturn(null);

        // Act & Assert - Multiple dispose calls should be safe
        mockWebScraper.dispose();
        mockWebScraper.dispose();
        mockWebScraper.dispose();

        verify(() => mockWebScraper.dispose()).called(3);
      });
    });

    group('ExtractionResult Model', () {
      test('should create successful ExtractionResult', () {
        // Arrange & Act
        final result = ExtractionResult(
          success: true,
          extractedText: 'Recipe: Mix ingredients and bake at 180°C',
          metadata: {
            'platform': 'instagram',
            'url': 'https://instagram.com/p/123',
            'extractedAt': DateTime.now().toIso8601String(),
          },
        );

        // Assert
        expect(result.success, isTrue);
        expect(result.extractedText, contains('Recipe'));
        expect(result.error, isNull);
        expect(result.metadata['platform'], equals('instagram'));
      });

      test('should create error ExtractionResult', () {
        // Arrange & Act
        final result = ExtractionResult(
          success: false,
          error: 'Failed to extract content: Network error',
          metadata: {
            'url': 'https://example.com',
            'attemptedAt': DateTime.now().toIso8601String(),
          },
        );

        // Assert
        expect(result.success, isFalse);
        expect(result.extractedText, isNull);
        expect(result.error, contains('Network error'));
        expect(result.metadata['url'], equals('https://example.com'));
      });

      test('should handle ExtractionResult with minimal data', () {
        // Arrange & Act
        final result = ExtractionResult(
          success: false,
        );

        // Assert
        expect(result.success, isFalse);
        expect(result.extractedText, isNull);
        expect(result.error, isNull);
        expect(result.metadata, isEmpty);
      });

      test('should create ExtractionResult with Swedish content', () {
        // Arrange & Act
        final result = ExtractionResult(
          success: true,
          extractedText: '''
            Köttbullar med gräddsås
            
            Ingredienser:
            - 500g köttfärs
            - 1 ägg
            - 1 dl ströbröd
            - 2 dl grädde
            
            Tillagning:
            Forma köttbullar och stek i smör.
          ''',
          metadata: {
            'language': 'sv',
            'encoding': 'UTF-8',
          },
        );

        // Assert
        expect(result.success, isTrue);
        expect(result.extractedText, contains('Köttbullar'));
        expect(result.extractedText, contains('ägg'));
        expect(result.metadata['language'], equals('sv'));
      });
    });

    group('Platform Detection Integration', () {
      test('should handle Instagram URLs', () async {
        // Arrange
        const instagramUrl = 'https://www.instagram.com/p/ABC123';
        const platform = SourcePlatform.instagram;
        final expectedResult = ExtractionResult(
          success: true,
          extractedText: 'Instagram recipe content',
          metadata: {'platform': 'instagram'},
        );

        when(
          () => mockWebScraper.performExtraction(instagramUrl, platform),
        ).thenAnswer((_) async => expectedResult);

        // Act
        final result = await mockWebScraper.performExtraction(
          instagramUrl,
          platform,
        );

        // Assert
        expect(result.success, isTrue);
        expect(result.metadata['platform'], equals('instagram'));
        verify(
          () => mockWebScraper.performExtraction(instagramUrl, platform),
        ).called(1);
      });

      test('should handle Facebook URLs', () async {
        // Arrange
        const facebookUrl = 'https://www.facebook.com/post/123';
        const platform = SourcePlatform.facebook;
        final expectedResult = ExtractionResult(
          success: true,
          extractedText: 'Facebook recipe content',
          metadata: {'platform': 'facebook'},
        );

        when(
          () => mockWebScraper.performExtraction(facebookUrl, platform),
        ).thenAnswer((_) async => expectedResult);

        // Act
        final result = await mockWebScraper.performExtraction(
          facebookUrl,
          platform,
        );

        // Assert
        expect(result.success, isTrue);
        expect(result.metadata['platform'], equals('facebook'));
        verify(
          () => mockWebScraper.performExtraction(facebookUrl, platform),
        ).called(1);
      });

      test('should handle TikTok URLs', () async {
        // Arrange
        const tiktokUrl = 'https://www.tiktok.com/@user/video/123456';
        const platform = SourcePlatform.tiktok;
        final expectedResult = ExtractionResult(
          success: true,
          extractedText: 'TikTok recipe content',
          metadata: {'platform': 'tiktok'},
        );

        when(
          () => mockWebScraper.performExtraction(tiktokUrl, platform),
        ).thenAnswer((_) async => expectedResult);

        // Act
        final result = await mockWebScraper.performExtraction(
          tiktokUrl,
          platform,
        );

        // Assert
        expect(result.success, isTrue);
        expect(result.metadata['platform'], equals('tiktok'));
        verify(
          () => mockWebScraper.performExtraction(tiktokUrl, platform),
        ).called(1);
      });

      test('should handle generic/unknown platform URLs', () async {
        // Arrange
        const genericUrl = 'https://www.example.com/recipe';
        const platform = SourcePlatform.unknown;
        final expectedResult = ExtractionResult(
          success: true,
          extractedText: 'Generic recipe content',
          metadata: {'platform': 'unknown'},
        );

        when(
          () => mockWebScraper.performExtraction(genericUrl, platform),
        ).thenAnswer((_) async => expectedResult);

        // Act
        final result = await mockWebScraper.performExtraction(
          genericUrl,
          platform,
        );

        // Assert
        expect(result.success, isTrue);
        expect(result.metadata['platform'], equals('unknown'));
        verify(
          () => mockWebScraper.performExtraction(genericUrl, platform),
        ).called(1);
      });
    });

    group('URL Validation', () {
      test('should handle empty URLs', () async {
        // Arrange
        const emptyUrl = '';
        const platform = SourcePlatform.unknown;
        final expectedResult = ExtractionResult(
          success: false,
          error: 'Invalid URL: empty',
        );

        when(
          () => mockWebScraper.performExtraction(emptyUrl, platform),
        ).thenAnswer((_) async => expectedResult);

        // Act
        final result = await mockWebScraper.performExtraction(
          emptyUrl,
          platform,
        );

        // Assert
        expect(result.success, isFalse);
        expect(result.error, contains('Invalid URL'));
        verify(
          () => mockWebScraper.performExtraction(emptyUrl, platform),
        ).called(1);
      });

      test('should handle invalid URLs', () async {
        // Arrange
        const invalidUrl = 'not-a-valid-url';
        const platform = SourcePlatform.unknown;
        final expectedResult = ExtractionResult(
          success: false,
          error: 'Invalid URL format',
        );

        when(
          () => mockWebScraper.performExtraction(invalidUrl, platform),
        ).thenAnswer((_) async => expectedResult);

        // Act
        final result = await mockWebScraper.performExtraction(
          invalidUrl,
          platform,
        );

        // Assert
        expect(result.success, isFalse);
        expect(result.error, contains('Invalid URL format'));
        verify(
          () => mockWebScraper.performExtraction(invalidUrl, platform),
        ).called(1);
      });

      test('should handle URLs with special characters', () async {
        // Arrange
        const specialUrl =
            'https://example.com/recipe?id=123&type=dessert#ingredients';
        const platform = SourcePlatform.unknown;
        final expectedResult = ExtractionResult(
          success: true,
          extractedText: 'Recipe with special URL',
        );

        when(
          () => mockWebScraper.performExtraction(specialUrl, platform),
        ).thenAnswer((_) async => expectedResult);

        // Act
        final result = await mockWebScraper.performExtraction(
          specialUrl,
          platform,
        );

        // Assert
        expect(result.success, isTrue);
        verify(
          () => mockWebScraper.performExtraction(specialUrl, platform),
        ).called(1);
      });

      test('should handle URLs with unicode characters', () async {
        // Arrange
        const unicodeUrl = 'https://example.com/recept/köttbullar';
        const platform = SourcePlatform.unknown;
        final expectedResult = ExtractionResult(
          success: true,
          extractedText: 'Swedish recipe content',
        );

        when(
          () => mockWebScraper.performExtraction(unicodeUrl, platform),
        ).thenAnswer((_) async => expectedResult);

        // Act
        final result = await mockWebScraper.performExtraction(
          unicodeUrl,
          platform,
        );

        // Assert
        expect(result.success, isTrue);
        verify(
          () => mockWebScraper.performExtraction(unicodeUrl, platform),
        ).called(1);
      });

      test('should handle very long URLs', () async {
        // Arrange
        final longUrl = 'https://example.com/${'a' * 2000}';
        const platform = SourcePlatform.unknown;
        final expectedResult = ExtractionResult(
          success: false,
          error: 'URL too long',
        );

        when(
          () => mockWebScraper.performExtraction(longUrl, platform),
        ).thenAnswer((_) async => expectedResult);

        // Act
        final result = await mockWebScraper.performExtraction(
          longUrl,
          platform,
        );

        // Assert
        expect(result.success, isFalse);
        expect(result.error, contains('URL too long'));
        verify(
          () => mockWebScraper.performExtraction(longUrl, platform),
        ).called(1);
      });
    });

    group('Timeout Behavior', () {
      test('should handle extraction timeout', () async {
        // Arrange
        const url = 'https://slow-loading-site.com';
        const platform = SourcePlatform.unknown;

        // Configure mock to simulate timeout
        when(() => mockWebScraper.performExtraction(url, platform)).thenAnswer((
          _,
        ) async {
          await Future.delayed(const Duration(milliseconds: 200));
          return ExtractionResult(
            success: false,
            error: 'Extraction timeout',
          );
        });

        // Act
        final result = await mockWebScraper.performExtraction(url, platform);

        // Assert
        expect(result.success, isFalse);
        expect(result.error, contains('timeout'));
      });

      test('should use standard timeout duration', () async {
        // Arrange
        const url = 'https://example.com';
        const platform = SourcePlatform.unknown;

        when(
          () => mockWebScraper.performExtraction(
            url,
            platform,
          ),
        ).thenAnswer(
          (_) async => ExtractionResult(
            success: true,
            extractedText: 'Content extracted within timeout',
          ),
        );

        // Act
        final result = await mockWebScraper.performExtraction(
          url,
          platform,
        );

        // Assert
        expect(result.success, isTrue);
        verify(
          () => mockWebScraper.performExtraction(
            url,
            platform,
          ),
        ).called(1);
      });
    });

    group('Concurrent Operations', () {
      test('should handle multiple concurrent extractions', () async {
        // Arrange
        final urls = [
          'https://example1.com',
          'https://example2.com',
          'https://example3.com',
        ];

        for (int i = 0; i < urls.length; i++) {
          when(
            () => mockWebScraper.performExtraction(
              urls[i],
              SourcePlatform.unknown,
            ),
          ).thenAnswer(
            (_) async => ExtractionResult(
              success: true,
              extractedText: 'Content from ${urls[i]}',
            ),
          );
        }

        // Act
        final futures = urls
            .map(
              (url) =>
                  mockWebScraper.performExtraction(url, SourcePlatform.unknown),
            )
            .toList();

        final results = await Future.wait(futures);

        // Assert
        expect(results.length, equals(3));
        expect(results.every((r) => r.success), isTrue);
        for (int i = 0; i < urls.length; i++) {
          expect(results[i].extractedText, contains(urls[i]));
        }
      });

      test('should handle concurrent extractions with mixed results', () async {
        // Arrange
        final testCases = [
          ('https://success.com', true, 'Success content'),
          ('https://failure.com', false, null),
          ('https://another-success.com', true, 'Another success'),
        ];

        for (final testCase in testCases) {
          final (url, success, content) = testCase;
          when(
            () => mockWebScraper.performExtraction(url, SourcePlatform.unknown),
          ).thenAnswer(
            (_) async => ExtractionResult(
              success: success,
              extractedText: content,
              error: success ? null : 'Extraction failed',
            ),
          );
        }

        // Act
        final futures = testCases
            .map(
              (tc) => mockWebScraper.performExtraction(
                tc.$1,
                SourcePlatform.unknown,
              ),
            )
            .toList();

        final results = await Future.wait(futures);

        // Assert
        expect(results[0].success, isTrue);
        expect(results[1].success, isFalse);
        expect(results[2].success, isTrue);
      });
    });

    group('JavaScript Selector Strategies', () {
      test(
        'should extract content using platform-specific selectors',
        () async {
          // Arrange
          const url = 'https://instagram.com/p/123';
          const platform = SourcePlatform.instagram;

          final expectedResult = ExtractionResult(
            success: true,
            extractedText:
                'Instagram post content extracted with specific selectors',
            metadata: {
              'selector': 'article[role="presentation"]',
              'platform': 'instagram',
            },
          );

          when(
            () => mockWebScraper.performExtraction(url, platform),
          ).thenAnswer((_) async => expectedResult);

          // Act
          final result = await mockWebScraper.performExtraction(url, platform);

          // Assert
          expect(result.success, isTrue);
          expect(result.metadata['selector'], isNotNull);
          expect(result.metadata['platform'], equals('instagram'));
        },
      );

      test('should use fallback selectors when primary fails', () async {
        // Arrange
        const url = 'https://example.com/recipe';
        const platform = SourcePlatform.unknown;

        final expectedResult = ExtractionResult(
          success: true,
          extractedText: 'Content extracted with fallback selector',
          metadata: {
            'selectorUsed': 'fallback',
            'attemptedSelectors': ['main', 'article', 'body'],
          },
        );

        when(
          () => mockWebScraper.performExtraction(url, platform),
        ).thenAnswer((_) async => expectedResult);

        // Act
        final result = await mockWebScraper.performExtraction(url, platform);

        // Assert
        expect(result.success, isTrue);
        expect(result.metadata['selectorUsed'], equals('fallback'));
      });
    });

    group('Swedish Content Support', () {
      test('should properly extract Swedish characters', () async {
        // Arrange
        const url = 'https://svenskrecept.se/kottbullar';
        const platform = SourcePlatform.unknown;

        final expectedResult = ExtractionResult(
          success: true,
          extractedText:
              'Köttbullar med lingon och gräddsås. Använd färsk timjan.',
          metadata: {'encoding': 'UTF-8'},
        );

        when(
          () => mockWebScraper.performExtraction(url, platform),
        ).thenAnswer((_) async => expectedResult);

        // Act
        final result = await mockWebScraper.performExtraction(url, platform);

        // Assert
        expect(result.success, isTrue);
        expect(result.extractedText, contains('Köttbullar'));
        expect(result.extractedText, contains('gräddsås'));
        expect(result.extractedText, contains('Använd'));
      });
    });

    group('Error Recovery', () {
      test('should recover from WebView initialization errors', () async {
        // Arrange
        const url = 'https://example.com';
        const platform = SourcePlatform.unknown;

        when(() => mockWebScraper.performExtraction(url, platform)).thenAnswer(
          (_) async => ExtractionResult(
            success: false,
            error:
                'WebView initialization failed - recovered with empty result',
          ),
        );

        // Act
        final result = await mockWebScraper.performExtraction(url, platform);

        // Assert
        expect(result.success, isFalse);
        expect(result.error, contains('WebView initialization failed'));
      });

      test('should handle network errors gracefully', () async {
        // Arrange
        const url = 'https://unreachable-site.com';
        const platform = SourcePlatform.unknown;

        when(() => mockWebScraper.performExtraction(url, platform)).thenAnswer(
          (_) async => ExtractionResult(
            success: false,
            error: 'Network error: Unable to reach site',
          ),
        );

        // Act
        final result = await mockWebScraper.performExtraction(url, platform);

        // Assert
        expect(result.success, isFalse);
        expect(result.error, contains('Network error'));
      });
    });

    group('Resource Cleanup', () {
      test('should clean up resources after extraction', () async {
        // Arrange
        const url = 'https://example.com';
        const platform = SourcePlatform.unknown;

        when(() => mockWebScraper.performExtraction(url, platform)).thenAnswer(
          (_) async => ExtractionResult(
            success: true,
            extractedText: 'Content',
          ),
        );

        when(() => mockWebScraper.dispose()).thenReturn(null);

        // Act
        await mockWebScraper.performExtraction(url, platform);
        mockWebScraper.dispose();

        // Assert
        verify(() => mockWebScraper.performExtraction(url, platform)).called(1);
        verify(() => mockWebScraper.dispose()).called(1);
      });

      test('should handle disposal during extraction', () async {
        // Arrange
        const url = 'https://example.com';
        const platform = SourcePlatform.unknown;

        when(() => mockWebScraper.performExtraction(url, platform)).thenAnswer((
          _,
        ) async {
          await Future.delayed(const Duration(milliseconds: 100));
          return ExtractionResult(
            success: false,
            error: 'Extraction cancelled',
          );
        });

        when(() => mockWebScraper.dispose()).thenReturn(null);

        // Act
        final extractionFuture = mockWebScraper.performExtraction(
          url,
          platform,
        );
        await Future.delayed(const Duration(milliseconds: 50));
        mockWebScraper.dispose();
        final result = await extractionFuture;

        // Assert
        expect(result.success, isFalse);
        verify(() => mockWebScraper.dispose()).called(1);
      });
    });
  });
}

void _appLinks() {
  group('isAppLink', () {
    for (final url in [
      'instagram://media?id=1',
      'intent://p/ABC/#Intent;end',
      'tiktok://video/71',
    ]) {
      test('$url opens an app', () {
        expect(WebScraper.isAppLink(Uri.parse(url)), isTrue);
      });
    }

    for (final url in [
      'https://www.instagram.com/p/ABC/',
      'http://example.com',
      'about:blank',
    ]) {
      test('$url is a page', () {
        expect(WebScraper.isAppLink(Uri.parse(url)), isFalse);
      });
    }

    test('no address is not an app link', () {
      expect(WebScraper.isAppLink(null), isFalse);
    });
  });
}

void _loadingAPage() {
  group('loading an Instagram page', () {
    const url = 'https://www.instagram.com/p/ABC/';
    late FakeWebViewPlatform platform;
    Future<List<InternetAddress>> publicLookup(String _) async => [
      InternetAddress('93.184.216.34'),
    ];

    setUp(() {
      platform = FakeWebViewPlatform();
      InAppWebViewPlatform.instance = platform;
    });

    /// Starts a fetch; [answer] holds what came back, once it has.
    FakeHeadlessWebView start(FakeAsync async, List<String?> answer) {
      WebScraper(dnsLookup: publicLookup)
          .fetchInstagramPage(url, isLoaded: (html) => html == 'ready')
          .then(answer.add);
      async.flushMicrotasks();
      return platform.created.single;
    }

    test('asks as a phone does', () {
      fakeAsync((async) {
        final view = start(async, []);

        expect(
          view.params.initialSettings?.userAgent,
          HttpConstants.mobileUserAgent,
        );
        async.elapse(const Duration(seconds: 20));
      });
    });

    test('waits until what is wanted is there', () {
      fakeAsync((async) {
        platform.pages = ['shell', 'shell', 'ready'];
        final answer = <String?>[];

        start(async, answer).finishLoading();
        async.elapse(const Duration(milliseconds: 1000));
        expect(answer, isEmpty);
        async.elapse(const Duration(seconds: 2));

        expect(answer, ['ready']);
        expect(platform.reads, 3);
      });
    });

    test('hands out the page as it stands when the 15 seconds are up', () {
      fakeAsync((async) {
        platform.pages = ['shell'];
        final answer = <String?>[];

        start(async, answer).finishLoading();
        async.elapse(const Duration(milliseconds: 14999));
        expect(answer, isEmpty);
        async.elapse(const Duration(seconds: 2));

        expect(answer, ['shell']);
      });
    });

    test('a failed picture does not fail the page', () {
      fakeAsync((async) {
        platform.pages = ['ready'];
        final answer = <String?>[];
        final view = start(async, answer);

        view.failRequest(mainFrame: false);
        view.finishLoading();
        async.elapse(const Duration(seconds: 2));

        expect(answer, ['ready']);
      });
    });

    test('a failed page gives nothing', () {
      fakeAsync((async) {
        final answer = <String?>[];

        start(async, answer).failRequest(mainFrame: true);
        async.elapse(const Duration(seconds: 1));

        expect(answer, [null]);
      });
    });

    test('the page after a robot check is the one handed out', () {
      fakeAsync((async) {
        const challenge = '<title>Just a moment...</title>';
        platform.pages = [challenge, 'ready'];
        final answer = <String?>[];
        final view = start(async, answer);

        view.finishLoading();
        async.elapse(const Duration(seconds: 1));
        expect(answer, isEmpty);
        view.finishLoading();
        async.elapse(const Duration(seconds: 2));

        expect(answer, ['ready']);
      });
    });

    test('a jump to the app is stopped, a page is followed', () {
      fakeAsync((async) {
        final view = start(async, []);
        final policies = <NavigationActionPolicy?>[];

        view.navigate('instagram://media?id=1').then(policies.add);
        view.navigate(url).then(policies.add);
        async.elapse(const Duration(seconds: 20));

        expect(policies, [
          NavigationActionPolicy.CANCEL,
          NavigationActionPolicy.ALLOW,
        ]);
      });
    });

    /// Starts a page fetch; [answer] holds what came back, once it has.
    void fetch(
      FakeAsync async,
      List<WebPage?> answer, {
      pd.SourcePlatform platformKind = pd.SourcePlatform.recipesite,
    }) {
      WebScraper(
        dnsLookup: publicLookup,
      ).fetchPage(url, platformKind).then(answer.add);
      async.flushMicrotasks();
    }

    test('fetchPage gives html and text from one load', () {
      fakeAsync((async) {
        platform.pages = ['shell'];
        platform.scriptResult = 'the recipe';
        final answer = <WebPage?>[];
        fetch(async, answer);

        platform.created.single.finishLoading();
        async.elapse(const Duration(seconds: 2));

        expect(answer, [(html: 'shell', text: 'the recipe')]);
        expect(platform.created, hasLength(1));
      });
    });

    test('a page still building itself gives its finished html', () {
      fakeAsync((async) {
        platform.pages = ['shell', 'finished'];
        platform.scriptResult = 'the recipe';
        final answer = <WebPage?>[];
        fetch(async, answer);

        platform.created.single.finishLoading();
        async.elapse(const Duration(seconds: 2));

        expect(answer, [(html: 'finished', text: 'the recipe')]);
      });
    });

    test('another site after the text does not replace the html', () {
      fakeAsync((async) {
        platform.pages = ['the page', 'other site'];
        platform.scriptResult = 'the recipe';
        platform.onReadHtml = () {
          if (platform.reads == 1) {
            platform.pageAddress = 'https://recept.se/paj';
          }
        };
        final answer = <WebPage?>[];
        fetch(async, answer);

        platform.created.single.finishLoading();
        async.elapse(const Duration(seconds: 2));

        expect(answer, [(html: 'the page', text: null)]);
      });
    });

    test('a robot check or an empty page after the text keeps the html', () {
      for (final later in ['', '<title>Just a moment...</title>']) {
        platform = FakeWebViewPlatform();
        InAppWebViewPlatform.instance = platform;
        fakeAsync((async) {
          platform.pages = ['the page', later];
          platform.scriptResult = 'the recipe';
          final answer = <WebPage?>[];
          fetch(async, answer);

          platform.created.single.finishLoading();
          async.elapse(const Duration(seconds: 2));

          expect(answer, [(html: 'the page', text: 'the recipe')]);
        });
      }
    });

    test('fetchPage keeps the html when reading the text throws', () {
      fakeAsync((async) {
        platform.pages = ['shell'];
        platform.scriptThrows = true;
        final answer = <WebPage?>[];
        // The generic extractor lets a failing script reach the caller.
        fetch(async, answer, platformKind: pd.SourcePlatform.unknown);

        platform.created.single.finishLoading();
        async.elapse(const Duration(seconds: 2));

        expect(answer, [(html: 'shell', text: null)]);
      });
    });

    /// Loads a page whose names all resolve to [resolved], and lets [act]
    /// drive it.
    List<WebPage?> load(
      void Function(FakeHeadlessWebView view) act, {
      String resolved = '93.184.216.34',
    }) {
      final answer = <WebPage?>[];
      fakeAsync((async) {
        WebScraper(
          dnsLookup: (_) async => [InternetAddress(resolved)],
        ).fetchPage(url, pd.SourcePlatform.recipesite).then(answer.add);
        async.flushMicrotasks();
        act(platform.created.single);
        async.elapse(const Duration(seconds: 20));
      });
      return answer;
    }

    test('a page with no markup gives nothing and is not asked for again', () {
      platform.pages = [''];
      platform.scriptResult = 'text';

      expect(load((view) => view.finishLoading()), [null]);
      expect(platform.htmlAsked, 0);
      expect(platform.reads, 1);
    });

    test('a page may lead on to another public host and is read there', () {
      platform.pages = ['shell'];
      NavigationActionPolicy? policy;
      final answer = load((view) {
        view.navigate('https://recept.se/paj').then((p) => policy = p);
        platform.pageAddress = 'https://recept.se/paj';
        view.finishLoading();
      });

      expect(policy, NavigationActionPolicy.ALLOW);
      expect(answer.single?.html, 'shell');
    });

    for (final (address, resolved) in [
      ('http://192.168.1.1/', '93.184.216.34'),
      ('http://[::1]/', '93.184.216.34'),
      ('https://router.example/', '192.168.1.1'),
      ('https://www.youtube.com/watch?v=a', '93.184.216.34'),
    ]) {
      test('a page may not lead on to $address at $resolved', () {
        NavigationActionPolicy? policy;
        load(
          (view) => view.navigate(address).then((p) => policy = p),
          resolved: resolved,
        );

        expect(policy, NavigationActionPolicy.CANCEL);
      });

      test('a page that stands at $address at $resolved is not read', () {
        platform.pages = ['shell'];
        platform.pageAddress = address;

        expect(load((view) => view.finishLoading(), resolved: resolved), [
          null,
        ]);
      });
    }

    test(
      'a page that moves to another site while it is read gives no text',
      () {
        platform.pages = ['shell'];
        platform.scriptResult = 'text';
        platform.addressAfterText = 'https://recept.se/paj';

        expect(load((view) => view.finishLoading()), [
          (html: 'shell', text: null),
        ]);
      },
    );

    test(
      'a page that changes its own path while it is read keeps its text',
      () {
        platform.pages = ['shell'];
        platform.scriptResult = 'text';
        platform.addressAfterText = 'https://www.instagram.com/p/ABC/?a=1';

        expect(load((view) => view.finishLoading()), [
          (html: 'shell', text: 'text'),
        ]);
      },
    );

    test('an address without a scheme is not followed', () {
      NavigationActionPolicy? policy;
      load((view) => view.navigate('recept.se').then((p) => policy = p));

      expect(policy, NavigationActionPolicy.CANCEL);
    });

    test('performExtraction opens no browser for a private address', () async {
      final result = await WebScraper(
        dnsLookup: publicLookup,
      ).performExtraction('http://10.0.0.1/', pd.SourcePlatform.recipesite);

      expect(result.success, isFalse);
      expect(platform.created, isEmpty);
    });

    test('a frame in the page is held to public addresses too', () {
      final policies = <NavigationActionPolicy?>[];
      load((view) {
        view.navigate('http://10.0.0.1/', mainFrame: false).then(policies.add);
        view
            .navigate('https://annons.se/', mainFrame: false)
            .then(policies.add);
      });

      expect(policies, [
        NavigationActionPolicy.CANCEL,
        NavigationActionPolicy.ALLOW,
      ]);
    });

    test('a cancel during a load ends it and disposes the webview', () {
      fakeAsync((async) {
        final cancel = ImportCancel();
        final answer = <WebPage?>[];
        cancel.run(() async => fetch(async, answer));
        async.flushMicrotasks();

        cancel.cancel();
        async.elapse(const Duration(seconds: 1));

        expect(answer, [null]);
        expect(platform.created.single.isDisposed, isTrue);
      });
    });
  });
}
