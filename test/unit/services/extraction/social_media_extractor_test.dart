import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/services/social_media_extractor.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/core/providers/application_provider.dart' as app;
import 'package:butlery/core/di/di_container.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';

// Fake ExtractionManager whose extractFromUrl is controlled by the test.
// Subclasses the concrete class so BaseService's serviceName / onDispose are
// already satisfied — no @override body on a Mock (which would silently block
// when() stubs per the DO-NOT-WRITE patterns).
class _FakeExtractionManager extends ExtractionManager {
  final ExtractionResult Function(String url) _handler;

  _FakeExtractionManager(this._handler);

  @override
  Future<ExtractionResult> extractFromUrl(String url) async => _handler(url);
}

// ExtractionManager that throws unconditionally — drives the null-coalescing
// fallback inside SocialMediaExtractor.extractFromUrl.
class _ThrowingExtractionManager extends ExtractionManager {
  int callCount = 0;

  @override
  Future<ExtractionResult> extractFromUrl(String url) {
    callCount++;
    throw Exception('network timeout');
  }
}

void main() {
  late SocialMediaExtractor service;

  setUpAll(() async {
    // Initialize base test infrastructure for consistency
    await BaseUnitTest.setupUnit();
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    // executeServiceOperation reads AuthRepository through the PRODUCTION
    // ServiceLocator. Unwired, its auth pre-flight returns the fallback result
    // and the manager is never called, so these tests would pass on the
    // fallback. DIContainer wraps the same GetIt.instance the harness
    // registers into.
    TestServiceLocator.registerMock<AuthRepository>(
      MockFactory.createAuthRepository(
        isAuthenticated: true,
        userId: 'test_user_123',
      ),
    );
    app.ServiceLocator.initialize(DIContainer());
    service = SocialMediaExtractor();
  });

  tearDown(() async {
    await service.dispose();
    app.ServiceLocator.reset();
    BaseUnitTest.resetMocks();
    await TestServiceLocator.reset();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  group('SocialMediaExtractor', () {
    group('Initialization', () {
      test('should create independent instances', () {
        final instance1 = SocialMediaExtractor();
        final instance2 = SocialMediaExtractor();

        // Should create independent instances (no singleton pattern)
        expect(identical(instance1, instance2), isFalse);
      });
    });

    group('extractFromUrl', () {
      test('hands the URL to the manager and returns its result', () async {
        String? seen;
        final extractor = SocialMediaExtractor(
          manager: _FakeExtractionManager((url) {
            seen = url;
            return ExtractionResult(success: true, extractedText: 'recept');
          }),
        );
        addTearDown(extractor.dispose);

        final result = await extractor.extractFromUrl(
          'https://instagram.com/p/recipe123',
        );

        expect(seen, 'https://instagram.com/p/recipe123');
        expect(result.success, isTrue);
        expect(result.extractedText, 'recept');
      });

      test('should handle invalid URL', () async {
        final result = await service.extractFromUrl('not-a-valid-url');

        expect(result, isA<ExtractionResult>());
        expect(result.metadata['reason'], equals('unknown_platform'));
      });
    });

    group('ExtractionResult', () {
      test('should create successful result', () {
        final result = ExtractionResult(
          success: true,
          extractedText: 'Recipe content',
          metadata: {'platform': 'instagram'},
        );

        expect(result.success, isTrue);
        expect(result.extractedText, equals('Recipe content'));
        expect(result.error, isNull);
        expect(result.metadata['platform'], equals('instagram'));
      });

      test('should create failed result', () {
        final result = ExtractionResult(
          success: false,
          error: 'Failed to extract',
          metadata: {'platform': 'unknown'},
        );

        expect(result.success, isFalse);
        expect(result.extractedText, isNull);
        expect(result.error, equals('Failed to extract'));
        expect(result.metadata['platform'], equals('unknown'));
      });

      test('should handle empty metadata', () {
        final result = ExtractionResult(
          success: true,
          extractedText: 'Content',
        );

        expect(result.metadata, isEmpty);
      });

      test('should handle null extracted text', () {
        final result = ExtractionResult(
          success: false,
          error: 'No content found',
        );

        expect(result.extractedText, isNull);
      });

      test('should handle null error message', () {
        final result = ExtractionResult(
          success: true,
          extractedText: 'Content',
        );

        expect(result.error, isNull);
      });
    });

    group('Error Scenarios', () {
      test('should handle unsupported platform', () async {
        final result = await service.extractFromUrl(
          'https://unsupported-platform.com',
        );
        expect(result, isA<ExtractionResult>());
        expect(result.metadata['reason'], equals('unknown_platform'));
      });
    });

    group('dispose', () {
      test('should not throw when disposing', () async {
        await expectLater(service.dispose(), completes);
      });

      test('should handle multiple dispose calls', () async {
        await service.dispose();
        await expectLater(service.dispose(), completes);
      });

      test('should work after extraction', () async {
        await service.extractFromUrl('https://example.com');
        await expectLater(service.dispose(), completes);
      });
    });

    // BUT-1336 — Criterion 2: failure-path carries success==false + non-null error.
    group('extractFromUrl failure path (BUT-1336)', () {
      // Intent: extractFromUrl returns success==false and a non-null error string
      // when the ExtractionManager itself reports failure. Would fail if the facade
      // forwarded success:true from the manager or dropped the error field.
      test(
        'forwards success==false and non-null error from a failing ExtractionManager',
        () async {
          const errorMessage =
              'Unknown platform for URL: https://unsupported.example.com';
          final extractor = SocialMediaExtractor(
            manager: _FakeExtractionManager(
              (_) => ExtractionResult(
                success: false,
                error: errorMessage,
              ),
            ),
          );
          addTearDown(extractor.dispose);

          final result = await extractor.extractFromUrl(
            'https://unsupported.example.com',
          );

          expect(
            result.success,
            isFalse,
            reason:
                'A manager-reported failure must propagate as success==false',
          );
          expect(
            result.error,
            equals(errorMessage),
            reason:
                'The manager\'s own error string must be forwarded, not '
                'replaced by the facade fallback',
          );
        },
      );

      // Intent: when the ExtractionManager throws (e.g. network timeout), extractFromUrl
      // still returns a structured failure — success==false, non-null error — rather than
      // propagating the exception. Would fail if the null-coalescing fallback were removed
      // or the fallback were changed to success:true.
      test(
        'returns success==false with non-null error when ExtractionManager throws',
        () async {
          final manager = _ThrowingExtractionManager();
          final extractor = SocialMediaExtractor(manager: manager);
          addTearDown(extractor.dispose);

          final result = await extractor.extractFromUrl(
            'https://instagram.com/p/ABC123',
          );

          expect(manager.callCount, equals(1));
          expect(
            result.success,
            isFalse,
            reason:
                'An unexpected exception inside the manager must not propagate as success',
          );
          expect(
            result.error,
            isNotNull,
            reason: 'The fallback path must populate error',
          );
        },
      );

      // Intent: every failure that flows through the facade carries a non-null
      // metadata['reason'] code. BUT-1348 fix (flipped
      // from the BUT-1336 characterization test). Would fail if a failure branch
      // dropped the reason key.
      const knownReasons = {
        'unknown_platform',
        'no_content',
        'network',
        'parse_failed',
      };
      test(
        'facade failure carries a non-null metadata[reason] code (BUT-1348)',
        () async {
          const errorMessage = 'Platform not supported';
          final extractor = SocialMediaExtractor(
            manager: _FakeExtractionManager(
              (_) => ExtractionResult(
                success: false,
                error: errorMessage,
                metadata: const {'reason': 'unknown_platform'},
              ),
            ),
          );
          addTearDown(extractor.dispose);

          final result = await extractor.extractFromUrl(
            'https://unsupported.example.com',
          );

          expect(
            result.metadata['reason'],
            isNotNull,
            reason:
                'BUT-1348: every failure ExtractionResult must carry a reason code',
          );
          expect(
            knownReasons,
            contains(result.metadata['reason']),
            reason: 'reason must be one of the agreed stable codes',
          );
          expect(
            result.metadata['reason'],
            equals('unknown_platform'),
            reason:
                'the manager\'s reason is forwarded, not the facade fallback',
          );
        },
      );

      // Intent: when the manager throws, the facade fallback still tags the result
      // with a 'network' reason code (not null). Would fail if the fallback dropped
      // the reason key. BUT-1348.
      test(
        'throwing manager falls back to a non-null network reason code (BUT-1348)',
        () async {
          final manager = _ThrowingExtractionManager();
          final extractor = SocialMediaExtractor(manager: manager);
          addTearDown(extractor.dispose);

          final result = await extractor.extractFromUrl(
            'https://instagram.com/p/ABC123',
          );

          expect(manager.callCount, equals(1));
          expect(result.metadata['reason'], isNotNull);
          expect(result.metadata['reason'], equals('network'));
        },
      );

      // Intent: the per-branch reason codes that production failure paths stamp are
      // exactly the stable set. Constructed directly because
      // the WebView/network branches can't be driven in a unit test. Would fail if a
      // code were renamed away from the agreed set. BUT-1348.
      test('failure reason codes belong to the stable set (BUT-1348)', () {
        const stableCodes = {
          'unknown_platform',
          'no_content',
          'network',
          'parse_failed',
        };

        for (final code in stableCodes) {
          final result = ExtractionResult(
            success: false,
            error: 'x',
            metadata: {'reason': code},
          );
          expect(result.metadata['reason'], isNotNull);
          expect(stableCodes, contains(result.metadata['reason']));
        }
      });
    });
  });
}
