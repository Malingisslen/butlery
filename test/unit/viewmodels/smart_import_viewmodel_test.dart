/// Intent-driven tests for SmartImportViewModel.
///
/// Behaviours covered:
/// - Clipboard URL detection + re-prompt suppression + error swallowing
/// - State machine: idle → fetching → (success | needsHelp | rate-limited | error)
/// - currentStep / progressMessage / isImporting derived from phase
/// - startImport guards: empty input, in-flight, offline+URL → saved for later
/// - startImport happy path: returns ImportSucceeded,
///   delegates to ImportManager.autoImport with trimmed input + progress callback
/// - startImport assistance result → ImportNeedsUserHelp (carries sourceUrl,
///   extractedText, ingredient hints from ImportManagerResult.assistance)
/// - startImport failure: rate-limit branch (Swedish "kvot"/"gräns"/"rate limit"),
///   network branch (link waits in Väntar), generic failure → localized message
/// - handleAssistedRecipe: save success/failure paths, exception path
/// - retryWithoutLlm: passes options: {skipLlm: true}, surfaces error
/// - triggerManualImport: needsHelp result with sourceUrl only when URL detected
/// - clearInput: resets every public field including phase + lastResult
/// - updateInput: detection refreshed; non-idle phase reset
/// - Väntar: offline save, full list, refused save, removal on completion
/// - dispose: in-flight startImport completes without notifying / no crash
///
/// Bugs hunt focus (per sprint brief BUT-1092/1113/1114/1116/1117):
/// - rate-limit string detection (legacy fallback): the VM used to swallow
///   manager's RateLimit-typed denial and re-fabricate a RateLimitDenied with
///   HARD-CODED 1h retryAfter. BUT-1144 fixed this by adding
///   ImportManagerResult.rateLimit(RateLimitDenied) — when the manager
///   surfaces structured details the VM MUST use them verbatim. The
///   string-match path remains as a back-compat fallback. Pinned both ways.
/// - triggerManualImport bypasses _setPhase's lastStepBeforeError sync — the
///   currentStep getter reads stale _lastStepBeforeError. Pinned.

library;

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/import_cancel.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/import/input_detector.dart';
import 'package:butlery/services/import/models/ai_not_read.dart';
import 'package:butlery/services/import/models/import_result_v2.dart';
import 'package:butlery/services/import/models/rate_limit_models.dart';
import 'package:butlery/services/import/post_text/social_site.dart';
import 'package:butlery/services/import/waiting_links_store.dart';
import 'package:butlery/services/connectivity_monitoring_service.dart';
import 'package:butlery/viewmodels/import_progress_tracker.dart';
import 'package:butlery/viewmodels/smart_import_viewmodel.dart';

import '../../infrastructure/factories/recipe_factory.dart';

class MockImportManager extends Mock implements ImportManager {}

const _uid = 'u1';

WaitingLinksStore _store() => WaitingLinksStore(currentUserId: () => _uid);

Future<List<String>> _waiting() async => [
  for (final link in await _store().load()) link.url,
];

class _Connectivity extends ChangeNotifier
    implements ConnectivityMonitoringService {
  bool online = true;

  @override
  bool get isConnectedToInternet => online;

  void flip() => notifyListeners();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SmartImportViewModel viewModel;
  late MockImportManager mockImportManager;

  setUpAll(() {
    registerFallbackValue(RecipeFactory.build());
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    mockImportManager = MockImportManager();
    viewModel = SmartImportViewModel(
      importManager: mockImportManager,
      waitingLinks: _store(),
    );
  });

  tearDown(() {
    if (!viewModel.isDisposed) {
      viewModel.dispose();
    }
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  void setClipboardContent(String? text) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (
          MethodCall methodCall,
        ) async {
          if (methodCall.method == 'Clipboard.hasStrings') {
            return <String, dynamic>{'value': text != null && text.isNotEmpty};
          }
          if (methodCall.method == 'Clipboard.getData') {
            if (text == null) return null;
            return <String, dynamic>{'text': text};
          }
          return null;
        });
  }

  void setClipboardError() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (
          MethodCall methodCall,
        ) async {
          if (methodCall.method == 'Clipboard.hasStrings') {
            return <String, dynamic>{'value': true};
          }
          if (methodCall.method == 'Clipboard.getData') {
            throw PlatformException(
              code: 'ERROR',
              message: 'Clipboard unavailable',
            );
          }
          return null;
        });
  }

  group('checkClipboardForUrl', () {
    /// Proves a URL on the clipboard is surfaced via the public getter
    /// so the view can render the "import from clipboard" prompt.
    test('sets clipboardUrl when clipboard contains a URL', () async {
      setClipboardContent('https://www.ica.se/recept/pasta-carbonara/');

      await viewModel.checkClipboardForUrl();

      expect(
        viewModel.clipboardUrl,
        'https://www.ica.se/recept/pasta-carbonara/',
      );
    });

    /// Plain text must not be auto-suggested — only URLs trigger the prompt.
    test('does not set clipboardUrl for plain text', () async {
      setClipboardContent('Just some plain text about cooking');

      await viewModel.checkClipboardForUrl();

      expect(viewModel.clipboardUrl, isNull);
    });

    test('does not set clipboardUrl for empty clipboard', () async {
      setClipboardContent(null);

      await viewModel.checkClipboardForUrl();

      expect(viewModel.clipboardUrl, isNull);
    });

    test('does not set clipboardUrl for empty string', () async {
      setClipboardContent('');

      await viewModel.checkClipboardForUrl();

      expect(viewModel.clipboardUrl, isNull);
    });

    /// Clipboard read errors must not surface to the user (iOS permission
    /// banner story) — silent fallthrough is required by the doc comment.
    test('handles clipboard error gracefully', () async {
      setClipboardError();

      await viewModel.checkClipboardForUrl();

      expect(viewModel.clipboardUrl, isNull);
    });

    /// Prevents nagging the user about the same URL twice in one session.
    test('does not re-prompt for same URL on second call', () async {
      setClipboardContent('https://www.ica.se/recept/pasta/');

      await viewModel.checkClipboardForUrl();
      expect(viewModel.clipboardUrl, 'https://www.ica.se/recept/pasta/');

      viewModel.clearClipboardSuggestion();
      await viewModel.checkClipboardForUrl();

      expect(viewModel.clipboardUrl, isNull);
    });

    test('notifies listeners when URL is found', () async {
      setClipboardContent('https://www.recept.se/test');

      var notified = false;
      viewModel.addListener(() => notified = true);

      await viewModel.checkClipboardForUrl();

      expect(notified, isTrue);
    });

    test('does not notify listeners when no URL found', () async {
      setClipboardContent('plain text');

      var notified = false;
      viewModel.addListener(() => notified = true);

      await viewModel.checkClipboardForUrl();

      expect(notified, isFalse);
    });
  });

  group('clearClipboardSuggestion', () {
    test('resets clipboardUrl to null', () async {
      setClipboardContent('https://www.ica.se/recept/test/');

      await viewModel.checkClipboardForUrl();
      expect(viewModel.clipboardUrl, isNotNull);

      viewModel.clearClipboardSuggestion();

      expect(viewModel.clipboardUrl, isNull);
    });

    test('notifies listeners', () async {
      setClipboardContent('https://www.ica.se/recept/test/');
      await viewModel.checkClipboardForUrl();

      var notified = false;
      viewModel.addListener(() => notified = true);

      viewModel.clearClipboardSuggestion();

      expect(notified, isTrue);
    });
  });

  group('updateInput', () {
    /// updateInput must refresh the detection result so the UI's platform
    /// chip ("YouTube"/"Pasted text"/etc.) tracks user typing.
    test('refreshes detection result for new input', () {
      viewModel.updateInput('https://www.youtube.com/watch?v=abc');
      expect(viewModel.detection?.isUrl, isTrue);
      expect(viewModel.detection?.isYouTube, isTrue);

      viewModel.updateInput('just plain text');
      expect(viewModel.detection?.isText, isTrue);
      expect(viewModel.detection?.platform, Platform.unknown);
    });

    /// If the user types after an error, the error state and stale result
    /// must clear — otherwise the error banner persists over fresh input.
    test(
      'resets phase, lastResult and error when typing after a non-idle state',
      () async {
        // Force an error state.
        when(
          () => mockImportManager.autoImport(
            any(),
            onProgress: any(named: 'onProgress'),
          ),
        ).thenThrow(Exception('boom'));
        viewModel.updateInput('https://example.com');
        await viewModel.startImport();
        expect(viewModel.phase, ImportPhase.error);
        expect(viewModel.lastResult, isA<ImportFailed>());
        expect(viewModel.hasError, isTrue);

        viewModel.updateInput('https://other.com/recipe');

        expect(viewModel.phase, ImportPhase.idle);
        expect(viewModel.lastResult, isNull);
        expect(viewModel.hasError, isFalse);
      },
    );

    test(
      'a recipe link inside pasted text never reaches the importer',
      () async {
        viewModel.updateInput(
          'Pasta\n2 dl mjöl\nVispa ihop och stek.\nhttps://butlery.se/r/abcdefghijklmnopqrstuv',
        );
        await viewModel.startImport();

        final sent =
            verify(
                  () => mockImportManager.autoImport(
                    captureAny(),
                    onProgress: any(named: 'onProgress'),
                    aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
                    options: any(named: 'options'),
                  ),
                ).captured.single
                as String;
        expect(sent, contains('2 dl mjöl'));
        expect(sent, isNot(contains('abcdefghijklmnopqrstuv')));
      },
    );

    test('canImport flips with non-empty input', () {
      expect(viewModel.canImport, isFalse);
      viewModel.updateInput('  ');
      expect(
        viewModel.canImport,
        isFalse,
        reason: 'whitespace-only must not count',
      );
      viewModel.updateInput('something');
      expect(viewModel.canImport, isTrue);
    });
  });

  group('clearInput', () {
    /// Full reset must wipe input, detection, phase, lastResult, imported
    /// recipe, and any error — leaving the VM identical to a freshly-built one.
    test('returns VM to a pristine state', () async {
      when(
        () => mockImportManager.autoImport(
          any(),
          onProgress: any(named: 'onProgress'),
        ),
      ).thenAnswer(
        (_) async => ImportManagerResult.success(
          RecipeFactory.build(title: 'X'),
          strategy: 'url',
        ),
      );
      viewModel.updateInput('https://example.com/recipe');
      await viewModel.startImport();
      expect(viewModel.importedRecipe, isNotNull);
      expect(viewModel.phase, ImportPhase.complete);

      viewModel.clearInput();

      expect(viewModel.input, isEmpty);
      expect(viewModel.detection, isNull);
      expect(viewModel.phase, ImportPhase.idle);
      expect(viewModel.lastResult, isNull);
      expect(viewModel.importedRecipe, isNull);
      expect(viewModel.hasError, isFalse);
    });
  });

  group('startImport — guards', () {
    /// Empty/whitespace input must short-circuit to a localized failure
    /// without ever touching the ImportManager.
    test(
      'returns ImportFailed without invoking ImportManager when input empty',
      () async {
        final r = await viewModel.startImport();

        expect(r, isA<ImportFailed>());
        expect((r as ImportFailed).message, 'Importvillkor inte uppfyllda');
        verifyNever(
          () => mockImportManager.autoImport(
            any(),
            onProgress: any(named: 'onProgress'),
          ),
        );
      },
    );

    /// If a previous startImport is still in-flight, calling again must NOT
    /// kick off a second one (avoid double-billing the LLM rate limiter).
    test('refuses to start a second import while one is in flight', () async {
      viewModel.updateInput('https://example.com/r');
      // Manager future is pinned open via a Completer so phase stays in
      // `fetching` while we attempt a second startImport.
      final hang = Completer<ImportManagerResult>();
      when(
        () => mockImportManager.autoImport(
          any(),
          onProgress: any(named: 'onProgress'),
        ),
      ).thenAnswer((_) => hang.future);

      // ignore: unawaited_futures
      viewModel.startImport(); // do not await — phase should latch to fetching
      // startImport is async: synchronous body runs before returning the
      // Future, so _setPhase(fetching) has executed by now.
      expect(viewModel.isImporting, isTrue);

      final second = await viewModel.startImport();
      expect(second, isA<ImportFailed>());
      verify(
        () => mockImportManager.autoImport(
          any(),
          onProgress: any(named: 'onProgress'),
        ),
      ).called(1);

      // Allow the first call to drain so tearDown is clean.
      hang.complete(
        ImportManagerResult.success(RecipeFactory.build(), strategy: 'url'),
      );
    });
  });

  group('startImport — a page already on the screen (BUT-2484)', () {
    setUp(() {
      when(
        () => mockImportManager.autoImport(
          any(),
          onProgress: any(named: 'onProgress'),
          options: any(named: 'options'),
        ),
      ).thenAnswer((_) async => ImportManagerResult.failure('nej'));
      viewModel.updateInput('https://example.com/lax');
    });

    Object? sentOptions() => verify(
      () => mockImportManager.autoImport(
        any(),
        onProgress: any(named: 'onProgress'),
        options: captureAny(named: 'options'),
      ),
    ).captured.single;

    test('its markup goes along and AI is left out', () async {
      await viewModel.startImport(pageHtml: '<html>lax</html>');

      expect(sentOptions(), {'pageHtml': '<html>lax</html>', 'skipLlm': true});
    });

    test('a link alone is imported with no options', () async {
      await viewModel.startImport();

      expect(sentOptions(), isNull);
    });
  });

  group('cancelImport', () {
    test(
      'goes back to idle, keeps the input and drops the late answer',
      () async {
        viewModel.updateInput('https://example.com/r');
        final hang = Completer<ImportManagerResult>();
        when(
          () => mockImportManager.autoImport(
            any(),
            onProgress: any(named: 'onProgress'),
          ),
        ).thenAnswer((_) => hang.future);

        final running = viewModel.startImport();
        expect(viewModel.isImporting, isTrue);

        viewModel.cancelImport();
        expect(viewModel.isImporting, isFalse);
        expect(viewModel.phase, ImportPhase.idle);
        expect(viewModel.input, 'https://example.com/r');

        hang.complete(
          ImportManagerResult.success(RecipeFactory.build(), strategy: 'url'),
        );
        final result = await running;

        expect(result, isA<ImportFailed>());
        expect(viewModel.phase, ImportPhase.idle);
        expect(viewModel.importedRecipe, isNull);
      },
    );

    test('does nothing when no import is running', () {
      viewModel.updateInput('https://example.com/r');
      viewModel.cancelImport();
      expect(viewModel.phase, ImportPhase.idle);
    });
  });

  group('overall time limit (BUT-2603)', () {
    test('gives up, says so and drops the late answer', () {
      fakeAsync((async) {
        viewModel.updateInput('https://example.com/r');
        final hang = Completer<ImportManagerResult>();
        void Function(String)? progress;
        when(
          () => mockImportManager.autoImport(
            any(),
            onProgress: any(named: 'onProgress'),
          ),
        ).thenAnswer((call) {
          progress = call.namedArguments[#onProgress] as void Function(String)?;
          return hang.future;
        });

        SmartImportResult? result;
        viewModel.startImport().then((r) => result = r);

        async.elapse(
          SmartImportViewModel.linkTimeLimit - const Duration(seconds: 1),
        );
        expect(viewModel.isImporting, isTrue);

        async.elapse(const Duration(seconds: 2));
        expect(viewModel.phase, ImportPhase.error);
        expect(viewModel.error, AppLocale.current.errorImportTimeout);
        expect(result, isA<ImportFailed>());
        expect(viewModel.input, 'https://example.com/r');
        expect(async.periodicTimerCount, 0);

        progress!('analyzing');
        hang.complete(
          ImportManagerResult.success(RecipeFactory.build(), strategy: 'url'),
        );
        async.flushMicrotasks();
        expect(viewModel.phase, ImportPhase.error);
        expect(viewModel.importedRecipe, isNull);
      });
    });

    test('leaving the page stops the time limit', () {
      fakeAsync((async) {
        when(
          () => mockImportManager.autoImport(
            any(),
            options: any(named: 'options'),
            onProgress: any(named: 'onProgress'),
            aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
          ),
        ).thenAnswer((_) => Completer<ImportManagerResult>().future);
        final leaving = SmartImportViewModel(
          importManager: mockImportManager,
          inputDetector: InputDetector(),
        );
        leaving.updateInput('https://example.com/r');
        leaving.startImport();
        async.flushMicrotasks();

        leaving.dispose();

        expect(async.pendingTimers, isEmpty);
      });
    });

    test(
      'an import that fails before the limit is reported as itself',
      () async {
        when(
          () => mockImportManager.autoImport(
            any(),
            onProgress: any(named: 'onProgress'),
            aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
          ),
        ).thenAnswer((_) => Future.error(Exception('network timeout')));
        viewModel.updateInput('https://example.com/r');

        final result = await viewModel.startImport();

        expect(result, isA<ImportFailed>());
        expect(viewModel.phase, ImportPhase.error);
        expect(viewModel.error, AppLocale.current.importErrorNotImported);
      },
    );

    test('the retry without AI and several pasted recipes give up too', () {
      fakeAsync((async) {
        when(
          () => mockImportManager.autoImport(
            any(),
            options: any(named: 'options'),
            onProgress: any(named: 'onProgress'),
          ),
        ).thenAnswer((_) => Completer<ImportManagerResult>().future);

        viewModel.updateInput('https://example.com/r');
        viewModel.retryWithoutLlm();
        async.elapse(SmartImportViewModel.importTimeLimit);
        expect(viewModel.error, AppLocale.current.errorImportTimeout);

        when(
          () => mockImportManager.autoParseMulti(any()),
        ).thenAnswer((_) => Completer<BatchImportResult>().future);
        viewModel.updateInput(
          'Pannkakor\nIngredienser:\n3 ägg\n2 dl mjöl\n'
          'Gör så här:\nStek dem.\n\n'
          'Våfflor\nIngredienser:\n2 ägg\n3 dl mjöl\n'
          'Gör så här:\nGrädda dem.',
        );
        viewModel.startImport();
        async.elapse(SmartImportViewModel.importTimeLimit);
        expect(viewModel.error, AppLocale.current.errorImportTimeout);
        verify(() => mockImportManager.autoParseMulti(any())).called(1);
      });
    });
    test(
      'a paid answer that arrives after the limit is not paid for twice',
      () {
        fakeAsync((async) {
          final late = Completer<ImportManagerResult>();
          when(
            () => mockImportManager.autoImport(
              any(),
              onProgress: any(named: 'onProgress'),
              aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
            ),
          ).thenAnswer((_) => late.future);
          viewModel.updateInput('Räksallad med dill');

          viewModel.startImport();
          async.elapse(SmartImportViewModel.importTimeLimit);
          late.complete(
            ImportManagerResult.success(
              RecipeFactory.build(title: 'Räksallad'),
              strategy: 'text',
              metadata: {'usedLlm': true},
            ),
          );
          async.flushMicrotasks();

          SmartImportResult? again;
          viewModel.startImport().then((r) => again = r);
          async.flushMicrotasks();

          expect(again, isA<ImportSucceeded>());
          verify(
            () => mockImportManager.autoImport(
              any(),
              onProgress: any(named: 'onProgress'),
              aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
            ),
          ).called(1);
        });
      },
    );

    test('Avbryt during the retry without AI drops the late answer', () async {
      final hang = Completer<ImportManagerResult>();
      void Function(String)? progress;
      when(
        () => mockImportManager.autoImport(
          any(),
          options: any(named: 'options'),
          onProgress: any(named: 'onProgress'),
        ),
      ).thenAnswer((call) {
        progress = call.namedArguments[#onProgress] as void Function(String)?;
        return hang.future;
      });
      viewModel.updateInput('https://example.com/r');

      final running = viewModel.retryWithoutLlm();
      viewModel.cancelImport();
      progress!('analyzing');
      hang.complete(
        ImportManagerResult.success(RecipeFactory.build(), strategy: 'url'),
      );

      expect(await running, isA<ImportFailed>());
      expect(viewModel.phase, ImportPhase.idle);
      expect(viewModel.importedRecipe, isNull);
    });
  });

  group('how long the wait is, and what giving up stops (BUT-2484)', () {
    /// Starts an import that never answers and hands out its cancel switch.
    ImportCancel? Function() hangingImport() {
      ImportCancel? seen;
      when(
        () => mockImportManager.autoImport(
          any(),
          onProgress: any(named: 'onProgress'),
          aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
        ),
      ).thenAnswer((_) {
        seen = ImportCancel.current;
        return Completer<ImportManagerResult>().future;
      });
      return () => seen;
    }

    test(
      'a web link gives a 60-second response time to arrive and cancels at 75 seconds',
      () {
        fakeAsync((async) {
          final switchOf = hangingImport();
          viewModel.updateInput('https://www.ica.se/recept/pannkakor-123');

          viewModel.startImport();
          async.elapse(const Duration(seconds: 60));
          expect(viewModel.isImporting, isTrue);
          expect(switchOf()!.isCancelled, isFalse);
          async.elapse(const Duration(seconds: 14));
          expect(viewModel.isImporting, isTrue);
          expect(switchOf()!.isCancelled, isFalse);

          async.elapse(const Duration(seconds: 1));
          expect(viewModel.error, AppLocale.current.errorImportTimeout);
          expect(switchOf()!.isCancelled, isTrue);
        });
      },
    );

    for (final (what, input) in [
      ('a TikTok link', 'https://www.tiktok.com/@a/video/123'),
      ('an Instagram link', 'https://www.instagram.com/p/abc/'),
      ('a YouTube link', 'https://youtu.be/dQw4w9WgXcQ'),
      ('pasted text', 'Räksallad med dill'),
    ]) {
      test('$what keeps the 150 second limit', () {
        fakeAsync((async) {
          final switchOf = hangingImport();
          viewModel.updateInput(input);

          viewModel.startImport();
          async.elapse(const Duration(seconds: 149));
          expect(viewModel.isImporting, isTrue);
          expect(switchOf()!.isCancelled, isFalse);

          async.elapse(const Duration(seconds: 1));
          expect(viewModel.error, AppLocale.current.errorImportTimeout);
        });
      });
    }

    test('Avbryt cancels the running work', () {
      fakeAsync((async) {
        final switchOf = hangingImport();
        viewModel.updateInput('https://www.ica.se/recept/pannkakor-123');
        viewModel.startImport();
        async.flushMicrotasks();
        expect(switchOf()!.isCancelled, isFalse);

        viewModel.cancelImport();

        expect(switchOf()!.isCancelled, isTrue);
      });
    });

    test('leaving the page cancels the running work', () {
      fakeAsync((async) {
        final switchOf = hangingImport();
        viewModel.updateInput('https://www.ica.se/recept/pannkakor-123');
        viewModel.startImport();
        async.flushMicrotasks();

        viewModel.dispose();

        expect(switchOf()!.isCancelled, isTrue);
      });
    });
  });

  group('a text AI did not read (BUT-2609)', () {
    const link = 'https://www.tiktok.com/@kock/video/7123456789012345678';
    late AiNotRead? reason;
    late int imports;
    late List<String> consent;
    var saves = true;

    setUp(() {
      reason = AiNotRead.consentMissing;
      imports = 0;
      consent = [];
      saves = true;
      when(
        () => mockImportManager.autoImport(
          any(),
          onProgress: any(named: 'onProgress'),
          aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
        ),
      ).thenAnswer((_) async {
        imports++;
        final r = reason;
        return r == null
            ? ImportManagerResult.success(RecipeFactory.build(title: 'Pasta'))
            : ImportManagerResult.assistance(
                extractedText: 'bildtexten',
                metadata: r.asMetadata,
              );
      });
      viewModel
        ..hasAiConsentOverride = (() async => false)
        ..grantAiConsentOverride = () async {
          consent.add('saved after $imports imports');
          return saves;
        }
        ..updateInput(link);
    });

    test('asks first, and records the yes before it reads again', () async {
      final asked = await viewModel.startImport();
      expect((asked as ImportAiNotRead).reason, AiNotRead.consentMissing);
      expect(consent, isEmpty);

      reason = null;
      expect(await viewModel.readWithAi(), isA<ImportSucceeded>());
      expect(consent, ['saved after 1 imports']);
      expect(imports, 2);
    });

    test('reads nothing when the yes could not be saved', () async {
      await viewModel.startImport();
      saves = false;

      expect(await viewModel.readWithAi(), isA<ImportFailed>());

      expect(imports, 1);
      expect(viewModel.error, contains('skickades inte'));
      expect(viewModel.input, link);
    });

    test('a no goes on with what the import gave, without asking again or '
        'recording anything', () async {
      await viewModel.startImport();

      final r = await viewModel.goOnWithoutAi();

      expect((r as ImportNeedsUserHelp).extractedText, 'bildtexten');
      expect(imports, 1);
      expect(consent, isEmpty);
    });

    for (final (mark, kept) in [
      ('noRecipeData', 1),
      // What a later strategy's answer still carries.
      ('aiCouldRead', 1),
      (null, 0),
    ]) {
      test(
        'a no is ${kept == 1 ? '' : 'not '}kept when the question came '
        '${mark == null ? 'another way' : 'with a page marked $mark'}',
        () async {
          var no = 0;
          viewModel.keepAiNoOverride = () async => no++;
          when(
            () => mockImportManager.autoImport(
              any(),
              onProgress: any(named: 'onProgress'),
              aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
            ),
          ).thenAnswer(
            (_) async => ImportManagerResult.success(
              RecipeFactory.build(title: 'Soppa'),
              metadata: {
                ?mark: true,
                ...AiNotRead.consentMissing.asMetadata,
              },
            ).withAiNotRead(AiNotRead.consentMissing),
          );
          viewModel.updateInput('https://blogg.example/soppa');

          expect(await viewModel.startImport(), isA<ImportAiNotRead>());
          expect(no, 0);
          final read = await viewModel.goOnWithoutAi();

          expect((read as ImportSucceeded).recipe.title, 'Soppa');
          expect(no, kept);
        },
      );
    }

    group('"Läs med AI" (BUT-2808)', () {
      const page = 'https://blogg.example/soppa';
      late ImportManagerResult answer;

      ImportManagerResult readBy(
        String tier, {
        Map<String, dynamic> more = const {},
      }) => ImportManagerResult.success(
        RecipeFactory.build(title: 'Soppa'),
        metadata: {'successfulTier': tier, ...more},
      );

      setUp(() {
        when(
          () => mockImportManager.autoImport(
            any(),
            onProgress: any(named: 'onProgress'),
            aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
          ),
        ).thenAnswer((_) async => answer);
        viewModel
          ..keepAiNoOverride = (() async {})
          ..updateInput(page);
      });

      test('a no, now or earlier, leaves the page marked until the next '
          'link', () async {
        answer = readBy('HtmlTextParse', more: const {'aiCouldRead': true});
        expect(await viewModel.startImport(), isA<ImportSucceeded>());
        expect(viewModel.aiCouldRead, isTrue);

        viewModel.updateInput('$page-2');
        expect(viewModel.aiCouldRead, isFalse);

        answer = answer.withAiNotRead(AiNotRead.consentMissing);
        expect(await viewModel.startImport(), isA<ImportAiNotRead>());
        expect(await viewModel.goOnWithoutAi(), isA<ImportSucceeded>());
        expect(viewModel.aiCouldRead, isTrue);
      });

      test('an import nobody asked AI for says nothing of AI', () async {
        answer = readBy('HtmlTextParse');
        final read = await viewModel.startImport() as ImportSucceeded;
        expect(read.aiDidNotRead, isFalse);

        viewModel.updateInput('$page-2');
        answer = ImportManagerResult.assistance(extractedText: 'text');
        expect(await viewModel.startImport(), isA<ImportNeedsUserHelp>());
      });

      for (final (tier, byAi) in [
        ('PageLines', true),
        ('LLM', true),
        ('HtmlTextParse', false),
      ]) {
        test('asked for, a recipe from $tier is '
            '${byAi ? '' : 'not '}AI\'s', () async {
          answer = readBy(tier);
          final read =
              await viewModel.startImport(askedForAi: true) as ImportSucceeded;
          expect(read.aiDidNotRead, !byAi);
        });
      }

      test('asked for, a page without a recipe is told as that, without the '
          'help the page gave before', () async {
        for (final none in [
          ImportManagerResult.assistance(extractedText: 'text'),
          ImportManagerResult.failure('x'),
          ImportManagerResult.failure(
            'x',
            errorCode: ImportErrorCode.noRecipeContent,
          ),
        ]) {
          answer = none;
          viewModel.updateInput(page);
          final read =
              await viewModel.startImport(askedForAi: true) as ImportFailed;
          expect(read.message, 'AI kunde inte läsa ut receptet från sidan.');
          expect(read.errorCode, ImportErrorCode.noRecipeContent);
        }
      });

      test('asked for, a page out of reach keeps its own cause', () async {
        answer = ImportManagerResult.failure(
          'x',
          errorCode: ImportErrorCode.urlNotAccessible,
        );
        final read =
            await viewModel.startImport(askedForAi: true) as ImportFailed;
        expect(read.errorCode, ImportErrorCode.urlNotAccessible);
        expect(read.message, isNot(contains('AI kunde inte')));
      });
    });

    test('a new try after an AI that was away asks for no consent', () async {
      reason = AiNotRead.unavailable;
      await viewModel.startImport();
      reason = null;

      expect(await viewModel.readWithAi(), isA<ImportSucceeded>());
      expect(consent, isEmpty);
    });

    test('a new try after an answer that took too long asks the AI again, '
        'and importing the same text does not', () async {
      final slow = ImportManagerResult.failure(
        'nej',
      ).withLlmUse({'usedLlm': true}).withAiNotRead(AiNotRead.unavailable);
      when(
        () => mockImportManager.autoImport(
          any(),
          onProgress: any(named: 'onProgress'),
          aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
        ),
      ).thenAnswer((_) async {
        imports++;
        return slow;
      });
      viewModel.updateInput('Räksallad som mormor gjorde den');

      await viewModel.startImport();
      await viewModel.startImport();
      expect(imports, 1);

      await viewModel.readWithAi();
      expect(imports, 2);
    });

    test('a changed link forgets the earlier answer', () async {
      await viewModel.startImport();
      viewModel.updateInput('https://example.com/r');

      expect(await viewModel.goOnWithoutAi(), isA<ImportFailed>());
      expect(viewModel.phase, ImportPhase.idle);
    });
  });

  group('startImport — AI reading of a paste (BUT-2625)', () {
    late List<(String, bool)> asked;

    void answer({required bool usedLlm, Future<void>? after}) {
      asked = [];
      when(
        () => mockImportManager.autoImport(
          any(),
          onProgress: any(named: 'onProgress'),
          aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
        ),
      ).thenAnswer((call) async {
        asked.add((
          call.positionalArguments.single as String,
          call.namedArguments[#aiWhenFewIngredients] as bool,
        ));
        await after;
        return ImportManagerResult.success(
          RecipeFactory.build(title: 'Räksallad'),
          strategy: 'text',
          metadata: {'usedLlm': usedLlm},
        );
      });
    }

    test('pasted text may go to AI, a link on its own may not', () async {
      answer(usedLlm: false);

      viewModel.updateInput('Räksallad med dill');
      await viewModel.startImport();
      viewModel.updateInput('https://example.com/r');
      await viewModel.startImport();

      expect(asked, [
        ('Räksallad med dill', true),
        ('https://example.com/r', false),
      ]);
    });

    test('the same text is not sent to AI twice, a changed text is', () async {
      answer(usedLlm: true);

      viewModel.updateInput('Räksallad med dill');
      await viewModel.startImport();
      expect(await viewModel.startImport(), isA<ImportSucceeded>());
      expect(asked, hasLength(1));

      viewModel.updateInput('Räksallad med dill och majonnäs');
      await viewModel.startImport();
      expect(asked, hasLength(2));
    });

    test(
      'an answer that arrives after Avbryt is kept for the next try',
      () async {
        final arrives = Completer<void>();
        answer(usedLlm: true, after: arrives.future);

        viewModel.updateInput('Räksallad med dill');
        final cancelled = viewModel.startImport();
        viewModel.cancelImport();
        arrives.complete();
        expect(await cancelled, isA<ImportFailed>());

        expect(await viewModel.startImport(), isA<ImportSucceeded>());
        expect(asked, hasLength(1));
      },
    );

    test('a link is fetched again even when AI read it', () async {
      answer(usedLlm: true);

      viewModel.updateInput('https://example.com/r');
      await viewModel.startImport();
      await viewModel.startImport();

      expect(asked, hasLength(2));
    });
  });

  group('startImport — several pasted recipes', () {
    const twoRecipes = '''
Kycklinggryta
Ingredienser:
500 g kycklingfilé
2 dl grädde
Gör så här:
Bryn kycklingen och låt puttra i grädden.

Chokladbollar
Ingredienser:
100 g smör
3 dl havregryn
Gör så här:
Blanda allt och rulla till bollar.''';

    /// Resa 11: the link box used to send this through autoImport, which
    /// merged both into one recipe. It must take the text import's
    /// multi-recipe path and hand back both recipes.
    test('two recipes become two, through autoParseMulti', () async {
      final gryta = RecipeFactory.build(title: 'Kycklinggryta');
      final bollar = RecipeFactory.build(title: 'Chokladbollar');
      when(() => mockImportManager.autoParseMulti(any())).thenAnswer(
        (_) async => BatchImportResult(
          results: [
            ImportManagerResult.success(gryta, strategy: 'text'),
            ImportManagerResult.success(bollar, strategy: 'text'),
          ],
          successfulRecipes: [gryta, bollar],
          errors: const [],
          totalProcessed: 2,
          successCount: 2,
          failureCount: 0,
        ),
      );

      viewModel.updateInput(twoRecipes);
      final r = await viewModel.startImport();

      expect(r, isA<ImportSucceededMultiple>());
      expect((r as ImportSucceededMultiple).recipes, [gryta, bollar]);
      expect(viewModel.phase, ImportPhase.complete);
      verifyNever(
        () => mockImportManager.autoImport(
          any(),
          onProgress: any(named: 'onProgress'),
          aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
        ),
      );
    });

    test('a refused limit on two recipes is ImportRateLimited', () async {
      const denied = RateLimitDenied(
        message: 'limit',
        retryAfter: Duration(minutes: 5),
        limitType: LimitType.perHour,
        suggestedAction: FallbackAction.retryLater,
      );
      when(() => mockImportManager.autoParseMulti(any())).thenAnswer(
        (_) async => BatchImportResult(
          results: [ImportManagerResult.rateLimit(denied)],
          successfulRecipes: const [],
          errors: const ['limit'],
          totalProcessed: 0,
          successCount: 0,
          failureCount: 1,
        ),
      );

      viewModel.updateInput(twoRecipes);
      final r = await viewModel.startImport();

      expect(r, isA<ImportRateLimited>());
      expect((r as ImportRateLimited).rateLimitResult, same(denied));
    });

    test('the sides the import named travel with the success', () async {
      final recipe = RecipeFactory.build(title: 'Köttbullar');
      when(
        () => mockImportManager.autoImport(
          any(),
          onProgress: any(named: 'onProgress'),
          aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
        ),
      ).thenAnswer(
        (_) async => ImportManagerResult.success(
          recipe,
          strategy: 'text',
          metadata: {
            'relatedRecipeNames': ['Pressgurka'],
            'commentsOmitted': true,
          },
        ),
      );

      viewModel.updateInput(
        'Köttbullar\nIngredienser:\n3 dl vetemjöl\n2 ägg\n'
        'Gör så här:\nVispa ihop och stek.',
      );
      final r = await viewModel.startImport();

      expect((r as ImportSucceeded).relatedNames, ['Pressgurka']);
      expect(r.commentsOmitted, isTrue);
    });

    test('one recipe still goes through autoImport', () async {
      final recipe = RecipeFactory.build(title: 'Pannkakor');
      when(
        () => mockImportManager.autoImport(
          any(),
          onProgress: any(named: 'onProgress'),
          aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
        ),
      ).thenAnswer(
        (_) async => ImportManagerResult.success(recipe, strategy: 'text'),
      );

      viewModel.updateInput(
        'Pannkakor\nIngredienser:\n3 dl vetemjöl\n2 ägg\n'
        'Gör så här:\nVispa ihop och stek.',
      );
      final r = await viewModel.startImport();

      expect(r, isA<ImportSucceeded>());
      verifyNever(() => mockImportManager.autoParseMulti(any()));
    });

    test('saveSelectedRecipes saves the amounts as fractions', () async {
      final saved = <Recipe>[];
      when(() => mockImportManager.saveImportedRecipe(any())).thenAnswer((
        inv,
      ) async {
        final r = inv.positionalArguments.first as Recipe;
        saved.add(r);
        return ImportManagerResult.success(r, strategy: 'photo');
      });

      await viewModel.saveSelectedRecipes([
        RecipeFactory.build(title: 'A').copyWith(
          ingredients: const ['1,5 dl mjölk', '2 ägg'],
        ),
      ]);

      expect(saved.single.ingredients, ['1 ½ dl mjölk', '2 ägg']);
    });

    test('saveSelectedRecipes saves each and stops on a refusal', () async {
      final a = RecipeFactory.build(title: 'A');
      final b = RecipeFactory.build(title: 'B');
      when(() => mockImportManager.saveImportedRecipe(a)).thenAnswer(
        (_) async => ImportManagerResult.success(a, strategy: 'text'),
      );
      when(
        () => mockImportManager.saveImportedRecipe(b),
      ).thenAnswer((_) async => ImportManagerResult.failure('nope'));

      expect(await viewModel.saveSelectedRecipes([a]), isTrue);
      expect(await viewModel.saveSelectedRecipes([a, b]), isFalse);
      expect(viewModel.hasError, isTrue);
    });
  });

  group('startImport — happy path', () {
    /// Pins the dispatch contract: input is trimmed and passed to autoImport
    /// with a progress callback, and a Recipe success becomes ImportSucceeded
    /// with the same recipe instance (no copy/reconstruction).
    test(
      'trims input, passes onProgress, returns ImportSucceeded(recipe)',
      () async {
        final recipe = RecipeFactory.build(title: 'Pannkakor');
        when(
          () => mockImportManager.autoImport(
            any(),
            onProgress: any(named: 'onProgress'),
            aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
          ),
        ).thenAnswer(
          (_) async => ImportManagerResult.success(recipe, strategy: 'url'),
        );

        viewModel.updateInput('  https://example.com/recipe  ');
        final r = await viewModel.startImport();

        expect(r, isA<ImportSucceeded>());
        expect((r as ImportSucceeded).recipe, same(recipe));
        expect(viewModel.importedRecipe, same(recipe));
        expect(viewModel.phase, ImportPhase.complete);
        expect(viewModel.lastResult, same(r));

        final captured = verify(
          () => mockImportManager.autoImport(
            captureAny(),
            onProgress: captureAny(named: 'onProgress'),
          ),
        ).captured;
        expect(
          captured[0],
          'https://example.com/recipe',
          reason: 'whitespace must be trimmed before dispatch',
        );
        expect(captured[1], isA<Function>());
      },
    );

    /// onProgress callback wires through to _setPhase: the VM should mirror
    /// the manager-driven phases without any one-shot edge case missing.
    test('progress callback drives phase transitions in order', () async {
      void Function(String)? progress;
      final completer = Completer<ImportManagerResult>();
      when(
        () => mockImportManager.autoImport(
          any(),
          onProgress: any(named: 'onProgress'),
          aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
        ),
      ).thenAnswer((inv) {
        progress = inv.namedArguments[#onProgress] as void Function(String);
        return completer.future;
      });

      final phases = <ImportPhase>[];
      viewModel.addListener(() => phases.add(viewModel.phase));
      viewModel.updateInput('https://example.com');
      final f = viewModel.startImport();

      // Phase was set synchronously to fetching by startImport.
      await Future<void>.delayed(Duration.zero);
      expect(viewModel.phase, ImportPhase.fetching);

      progress!('analyzing');
      expect(viewModel.phase, ImportPhase.analyzing);
      progress!('creating');
      expect(viewModel.phase, ImportPhase.creating);

      completer.complete(
        ImportManagerResult.success(RecipeFactory.build(), strategy: 'url'),
      );
      await f;
      expect(viewModel.phase, ImportPhase.complete);
      expect(phases, contains(ImportPhase.analyzing));
      expect(phases, contains(ImportPhase.creating));
    });
  });

  group('startImport — assistance result', () {
    /// When the manager bails to user-assistance, the VM must propagate the
    /// extracted text + sourceUrl + ingredient-line hints so AssistedImportDialog
    /// can pre-fill correctly. BUT-1114 was the analogous Instagram bug.
    test(
      'propagates extractedText/sourceUrl/ingredient hints to NeedsUserHelp',
      () async {
        when(
          () => mockImportManager.autoImport(
            any(),
            onProgress: any(named: 'onProgress'),
            aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
          ),
        ).thenAnswer(
          (_) async => ImportManagerResult.assistance(
            extractedText: 'long extracted text...',
            suggestedTitle: 'Maybe a title',
            thumbnailUrl: 'https://cdn/thumb.jpg',
            sourceUrl: 'https://www.instagram.com/p/abc/',
            likelyIngredientLines: const [2, 5, 9],
          ),
        );

        viewModel.updateInput('https://www.instagram.com/p/abc/');
        final r = await viewModel.startImport();

        expect(r, isA<ImportNeedsUserHelp>());
        final help = r as ImportNeedsUserHelp;
        expect(help.extractedText, 'long extracted text...');
        expect(help.suggestedTitle, 'Maybe a title');
        expect(help.thumbnailUrl, 'https://cdn/thumb.jpg');
        expect(help.sourceUrl, 'https://www.instagram.com/p/abc/');
        expect(help.likelyIngredientLines, [2, 5, 9]);
        expect(viewModel.phase, ImportPhase.needsHelp);
      },
    );

    /// Even if the manager omits the optional hints, the helper result must
    /// carry sane defaults rather than crashing on a null deref downstream.
    test(
      'defaults missing assistance fields to empty list / empty string',
      () async {
        when(
          () => mockImportManager.autoImport(
            any(),
            onProgress: any(named: 'onProgress'),
            aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
          ),
        ).thenAnswer(
          (_) async => ImportManagerResult.assistance(
            extractedText: null,
          ),
        );
        viewModel.updateInput('https://example.com');
        final r = await viewModel.startImport();
        final help = r as ImportNeedsUserHelp;
        expect(help.extractedText, '');
        expect(help.likelyIngredientLines, isEmpty);
      },
    );
  });

  group('postWithoutRecipe (BUT-2484)', () {
    const instagram = 'https://www.instagram.com/p/abc/';
    const tiktok = 'https://www.tiktok.com/@a/video/1';
    const facebook = 'https://www.facebook.com/a/posts/1';

    Future<void> importing(String link, ImportManagerResult answer) async {
      when(
        () => mockImportManager.autoImport(
          any(),
          onProgress: any(named: 'onProgress'),
          aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
        ),
      ).thenAnswer((_) async => answer);
      viewModel.updateInput(link);
      await viewModel.startImport();
    }

    ImportManagerResult help(String text, String link, {bool shot = false}) =>
        ImportManagerResult.assistance(
          extractedText: text,
          sourceUrl: link,
          metadata: {if (shot) 'needsScreenshot': true},
        );

    test('a post with nothing to read names the post and its site', () async {
      await importing(instagram, help('  ', instagram));

      expect(viewModel.postWithoutRecipe, (
        url: instagram,
        given: instagram,
        site: SocialSite.instagram,
      ));
    });

    test(
      'the link as given is kept beside the address the import read',
      () async {
        await importing('$instagram?igsh=x', help('', instagram));

        expect(viewModel.postWithoutRecipe?.url, instagram);
        expect(viewModel.postWithoutRecipe?.given, '$instagram?igsh=x');
      },
    );

    test('a post that asks for a screenshot counts, caption or not', () async {
      await importing(tiktok, help('#mat', tiktok, shot: true));

      expect(viewModel.postWithoutRecipe?.site, SocialSite.tiktok);
    });

    test('a TikTok caption with text to mark up does not', () async {
      await importing(tiktok, help('Pasta\n2 dl grädde', tiktok));

      expect(viewModel.postWithoutRecipe, isNull);
    });

    test('a YouTube video has its own page', () async {
      const video = 'https://www.youtube.com/watch?v=dQw4w9WgXcQ';
      await importing(video, help('', video, shot: true));

      expect(viewModel.postWithoutRecipe, isNull);
    });

    test('an ordinary web page does not', () async {
      await importing('https://a.se/1', help('', 'https://a.se/1'));

      expect(viewModel.postWithoutRecipe, isNull);
    });

    test('Facebook counts whatever text it gave', () async {
      await importing(facebook, help('Logga in på Facebook', facebook));

      expect(viewModel.postWithoutRecipe?.site, SocialSite.facebook);
    });

    test('a failed Facebook link counts, until the input changes', () async {
      await importing(
        facebook,
        ImportManagerResult.failure(
          'x',
          errorCode: ImportErrorCode.platformBlocked,
        ),
      );
      expect(viewModel.postWithoutRecipe?.url, facebook);

      viewModel.updateInput('$facebook?x');
      expect(viewModel.postWithoutRecipe, isNull);
    });

    for (final code in [ImportErrorCode.network, null]) {
      test('a Facebook failure that says nothing about the post '
          '(${code?.name ?? 'no cause'}) keeps the error in the box', () async {
        await importing(
          facebook,
          ImportManagerResult.failure('x', errorCode: code),
        );

        expect(viewModel.phase, ImportPhase.error);
        expect(viewModel.postWithoutRecipe, isNull);
      });
    }

    test('a Facebook link that timed out keeps the error in the box', () {
      fakeAsync((async) {
        when(
          () => mockImportManager.autoImport(
            any(),
            onProgress: any(named: 'onProgress'),
            aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
          ),
        ).thenAnswer((_) => Completer<ImportManagerResult>().future);
        viewModel.updateInput(facebook);
        unawaited(viewModel.startImport());

        async.elapse(SmartImportViewModel.importTimeLimit);

        expect(viewModel.error, AppLocale.current.errorImportTimeout);
        expect(viewModel.postWithoutRecipe, isNull);
      });
    });

    test('a failed Instagram link keeps the error in the box', () async {
      await importing(
        instagram,
        ImportManagerResult.failure(
          'x',
          errorCode: ImportErrorCode.platformBlocked,
        ),
      );

      expect(viewModel.postWithoutRecipe, isNull);
    });
  });

  group('startImport — rate-limit branch', () {
    /// BUT-1148: the legacy string-match fallback (which scanned errorMessage
    /// for "rate limit"/"kvot"/"gräns" and synthesised hardcoded perDay/1h
    /// defaults) was deleted — the ImportManager routes every denial through
    /// the structured ImportManagerResult.rateLimit() path. A bare
    /// errorMessage with a rate-limit phrase but no structured details now
    /// falls through to the generic localized-failure path, NOT a rate-limit
    /// dialog with fabricated values.
    test('rate-limit phrase in a plain failure (no structured denial) → '
        'generic ImportFailed, not ImportRateLimited', () async {
      when(
        () => mockImportManager.autoImport(
          any(),
          onProgress: any(named: 'onProgress'),
          aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
        ),
      ).thenAnswer(
        (_) async => ImportManagerResult.failure('rate limit exceeded'),
      );
      viewModel.updateInput('https://example.com');

      final r = await viewModel.startImport();

      expect(
        r,
        isA<ImportFailed>(),
        reason: 'no structured denial → no fabricated rate-limit result',
      );
      expect(r, isNot(isA<ImportRateLimited>()));
    });

    /// BUT-1144: when the manager returns a structured
    /// `ImportManagerResult.rateLimit(RateLimitDenied(...))`, the VM MUST
    /// pass those exact values through to `ImportRateLimited.rateLimitResult`.
    /// Previously the VM ignored structure and synthesised
    /// `(perDay, 1h, useUserAssisted)` from a string match — silently
    /// throwing away the limiter's real window.
    test(
      'BUT-1144: structured rateLimit result passes retryAfter / limitType / '
      'suggestedAction through verbatim (no synth override)',
      () async {
        const denied = RateLimitDenied(
          limitType: LimitType.perHour,
          message: 'Per-hour limit reached, try again in 5 minutes',
          retryAfter: Duration(minutes: 5),
          suggestedAction: FallbackAction.skipLlm,
        );
        when(
          () => mockImportManager.autoImport(
            any(),
            onProgress: any(named: 'onProgress'),
            aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
          ),
        ).thenAnswer((_) async => ImportManagerResult.rateLimit(denied));
        viewModel.updateInput('https://example.com');

        final r = (await viewModel.startImport()) as ImportRateLimited;

        expect(
          r.rateLimitResult.retryAfter,
          const Duration(minutes: 5),
          reason: 'real window must reach the UI, not the legacy 1h default',
        );
        expect(
          r.rateLimitResult.limitType,
          LimitType.perHour,
          reason: 'real limit type must reach the UI, not perDay default',
        );
        expect(
          r.rateLimitResult.suggestedAction,
          FallbackAction.skipLlm,
          reason:
              'real fallback must reach the UI, not useUserAssisted default',
        );
        expect(
          r.rateLimitResult.message,
          'Per-hour limit reached, try again in 5 minutes',
        );
      },
    );
  });

  group('startImport — error localization', () {
    /// BUT-2237: the screen's text is chosen by the cause CODE the import
    /// reported, never by words in the English message.
    final cases = <ImportErrorCode, String>{
      ImportErrorCode.urlNotAccessible: 'Länken kunde inte läsas',
      ImportErrorCode.platformBlocked: 'Sidan kräver inloggning',
      ImportErrorCode.noRecipeContent: 'Vi hittade inget recept på sidan',
      ImportErrorCode.parsingFailed: 'Kunde inte tolka receptet',
      ImportErrorCode.invalidUrl: 'Ogiltig URL',
      ImportErrorCode.ocrFailed: 'Kunde inte läsa texten i bilden',
      ImportErrorCode.saveFailed: 'Kunde inte spara receptet',
      ImportErrorCode.cancelled: 'Importen avbröts',
      ImportErrorCode.network: 'Ingen internetanslutning',
    };
    cases.forEach((code, swedish) {
      test('${code.name} → "$swedish"', () async {
        when(
          () => mockImportManager.autoImport(
            any(),
            onProgress: any(named: 'onProgress'),
            aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
          ),
        ).thenAnswer(
          (_) async =>
              ImportManagerResult.failure('any English text', errorCode: code),
        );
        viewModel.updateInput('https://example.com');

        final r = (await viewModel.startImport()) as ImportFailed;

        expect(r.message, swedish);
        expect(r.errorCode, code);
        expect(
          viewModel.error,
          swedish,
          reason: 'setError should mirror the localized message',
        );
      });
    });

    /// The words that USED to pick the text pick nothing now: a failure with
    /// no code says what did not happen (P5-U06), whatever its message says.
    for (final english in ['login required', 'no recipe found', 'OCR failed']) {
      test('uncoded "$english" → "Receptet kunde inte importeras."', () async {
        when(
          () => mockImportManager.autoImport(
            any(),
            onProgress: any(named: 'onProgress'),
            aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
          ),
        ).thenAnswer((_) async => ImportManagerResult.failure(english));
        viewModel.updateInput('https://example.com');

        final r = (await viewModel.startImport()) as ImportFailed;
        expect(r.message, 'Receptet kunde inte importeras.');
        expect(r.errorCode, isNull);
      });
    }

    /// Null errorMessage (manager returned isSuccess=false with no detail)
    /// must still say what did not happen: never "Okänt fel" alone (P5-U06).
    test('null error message → "Receptet kunde inte importeras."', () async {
      when(
        () => mockImportManager.autoImport(
          any(),
          onProgress: any(named: 'onProgress'),
          aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
        ),
      ).thenAnswer((_) async => ImportManagerResult.failure(null));
      viewModel.updateInput('https://example.com');

      final r = (await viewModel.startImport()) as ImportFailed;
      expect(r.message, 'Receptet kunde inte importeras.');
    });
  });

  // P5-U06 (import-av-recept ERROR): a failure is three-part
  // (content-style-guide.md:87-97) and draws the other routes it carries
  group('startImport — the three-part failure', () {
    void failWith(List<String>? strategies) {
      when(
        () => mockImportManager.autoImport(
          any(),
          onProgress: any(named: 'onProgress'),
          aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
        ),
      ).thenAnswer(
        (_) async => ImportManagerResult.failure(
          'no recipe found',
          availableStrategies: strategies,
        ),
      );
    }

    test('a link that failed keeps the link and offers photo, paste and '
        'manual', () async {
      failWith(const ['URL Import', 'Text Import', 'Photo Import']);
      viewModel.updateInput('https://example.com/recept');

      final r = (await viewModel.startImport()) as ImportFailed;

      expect(r.routes, [
        ImportRoute.photo,
        ImportRoute.pasteText,
        ImportRoute.manual,
      ]);
      expect(viewModel.failureRoutes, r.routes);
      expect(viewModel.failurePreserved, 'Länken står kvar i fältet.');
    });

    test('pasted text is not offered pasting again', () async {
      failWith(const ['Text Import', 'Photo Import']);
      viewModel.updateInput('Pannkakor, 3 dl mjöl och 6 dl mjölk');

      final r = (await viewModel.startImport()) as ImportFailed;

      expect(r.routes, [ImportRoute.photo, ImportRoute.manual]);
      expect(viewModel.failurePreserved, 'Texten står kvar i fältet.');
    });

    test('only the strategies the manager reported are drawn', () async {
      failWith(const ['URL Import']);
      viewModel.updateInput('https://example.com/recept');

      final r = (await viewModel.startImport()) as ImportFailed;

      expect(r.routes, [ImportRoute.manual]);
    });

    test('changing the input clears the routes and the kept line', () async {
      failWith(const ['Photo Import']);
      viewModel.updateInput('https://example.com/recept');
      await viewModel.startImport();

      viewModel.updateInput('https://example.com/annat');

      expect(viewModel.failureRoutes, isEmpty);
      expect(viewModel.failurePreserved, isNull);
    });
  });

  // BUT-2168: the most helpful route stands first, by cause
  // (flow 03 `hämtar`).
  group('startImport — the first route follows the cause', () {
    const allStrategies = ['URL Import', 'Text Import', 'Photo Import'];
    final cases = <ImportErrorCode?, List<ImportRoute>>{
      ImportErrorCode.urlNotAccessible: [
        ImportRoute.pasteText,
        ImportRoute.photo,
        ImportRoute.manual,
      ],
      ImportErrorCode.platformBlocked: [
        ImportRoute.pasteText,
        ImportRoute.photo,
        ImportRoute.manual,
      ],
      ImportErrorCode.noRecipeContent: [
        ImportRoute.manual,
        ImportRoute.photo,
        ImportRoute.pasteText,
      ],
      ImportErrorCode.parsingFailed: [
        ImportRoute.photo,
        ImportRoute.pasteText,
        ImportRoute.manual,
      ],
      ImportErrorCode.unknown: [
        ImportRoute.photo,
        ImportRoute.pasteText,
        ImportRoute.manual,
      ],
      null: [ImportRoute.photo, ImportRoute.pasteText, ImportRoute.manual],
    };
    cases.forEach((code, routes) {
      test(
        '${code?.name ?? 'no cause'} → ${routes.map((r) => r.name)}',
        () async {
          when(
            () => mockImportManager.autoImport(
              any(),
              onProgress: any(named: 'onProgress'),
              aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
            ),
          ).thenAnswer(
            (_) async => ImportManagerResult.failure(
              'any English text',
              errorCode: code,
              availableStrategies: allStrategies,
            ),
          );
          viewModel.updateInput('https://example.com/recept');

          final r = (await viewModel.startImport()) as ImportFailed;

          expect(r.routes, routes);
        },
      );
    });

    test('a cause whose first route is not offered keeps the rest in '
        'order', () async {
      when(
        () => mockImportManager.autoImport(
          any(),
          onProgress: any(named: 'onProgress'),
          aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
        ),
      ).thenAnswer(
        (_) async => ImportManagerResult.failure(
          'any English text',
          errorCode: ImportErrorCode.platformBlocked,
          availableStrategies: const ['Text Import', 'Photo Import'],
        ),
      );
      viewModel.updateInput('Pannkakor, 3 dl mjöl och 6 dl mjölk');

      final r = (await viewModel.startImport()) as ImportFailed;

      expect(r.routes, [ImportRoute.photo, ImportRoute.manual]);
    });
  });

  group('startImport — exception path', () {
    /// Unexpected throws must not propagate; they must land in error phase
    /// with a localized error and an ImportFailed return. Otherwise a thrown
    /// strategy crashes the import screen.
    test('catches exception and returns ImportFailed', () async {
      when(
        () => mockImportManager.autoImport(
          any(),
          onProgress: any(named: 'onProgress'),
          aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
        ),
      ).thenThrow(Exception('strategy blew up'));
      viewModel.updateInput('https://example.com');

      final r = await viewModel.startImport();

      expect(r, isA<ImportFailed>());
      expect(viewModel.phase, ImportPhase.error);
      // P5-U06: what happened, never the exception or a causeless line.
      expect(viewModel.error, 'Receptet kunde inte importeras.');
      expect((r as ImportFailed).message, 'Receptet kunde inte importeras.');
      expect(viewModel.failureRoutes, contains(ImportRoute.manual));
    });

    /// A link that hit a network error waits in "Väntar".
    test('network exception keeps the link in Väntar', () async {
      when(
        () => mockImportManager.autoImport(
          any(),
          onProgress: any(named: 'onProgress'),
          aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
        ),
      ).thenThrow(Exception('network timeout'));
      viewModel.updateInput('https://example.com/recipe');

      await viewModel.startImport();

      expect(await _waiting(), ['https://example.com/recipe']);
    });

    /// Otherwise a parse failure would be fetched again by itself.
    test('non-network exception does NOT save the link', () async {
      when(
        () => mockImportManager.autoImport(
          any(),
          onProgress: any(named: 'onProgress'),
          aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
        ),
      ).thenThrow(Exception('parse error'));
      viewModel.updateInput('https://example.com/recipe');

      await viewModel.startImport();

      expect(await _waiting(), isEmpty);
    });

    test('a network exception on pasted text saves nothing', () async {
      when(
        () => mockImportManager.autoParseMulti(
          any(),
          aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
        ),
      ).thenThrow(Exception('network timeout'));
      when(
        () => mockImportManager.autoImport(
          any(),
          onProgress: any(named: 'onProgress'),
          aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
        ),
      ).thenThrow(Exception('network timeout'));
      viewModel.updateInput('Pannkakor med mjölk och ägg');

      await viewModel.startImport();

      expect(await _waiting(), isEmpty);
    });
  });

  group('handleAssistedRecipe', () {
    /// Happy path: forwards the recipe to saveImportedRecipe and surfaces
    /// the saved instance (manager may have assigned an id).
    test(
      'forwards to saveImportedRecipe and returns ImportSucceeded',
      () async {
        final draft = RecipeFactory.build(title: 'Draft');
        final saved = RecipeFactory.build(title: 'Draft', id: 'saved-id');
        when(
          () => mockImportManager.saveImportedRecipe(any()),
        ).thenAnswer((_) async => ImportManagerResult.success(saved));

        final r = await viewModel.handleAssistedRecipe(draft);

        expect(r, isA<ImportSucceeded>());
        expect((r as ImportSucceeded).recipe, same(saved));
        expect(viewModel.phase, ImportPhase.complete);
        verify(() => mockImportManager.saveImportedRecipe(draft)).called(1);
      },
    );

    /// If manager.saveImportedRecipe returns failure (without throwing) the
    /// VM must convert it to ImportFailed and not pretend the save worked.
    /// P5-U06: the manager's English never reaches the user, and the view
    /// shows the failure as one snackbar with Försök igen, so no error line
    /// is set as well.
    test('returns ImportFailed when save returns isSuccess=false', () async {
      when(
        () => mockImportManager.saveImportedRecipe(any()),
      ).thenAnswer((_) async => ImportManagerResult.failure('disk full'));

      final r = await viewModel.handleAssistedRecipe(RecipeFactory.build());

      expect(r, isA<ImportFailed>());
      expect((r as ImportFailed).message, 'Receptet kunde inte sparas.');
      expect(viewModel.phase, ImportPhase.error);
      expect(viewModel.error, isNull);
    });

    /// Thrown exceptions during save must localize the error (not leak
    /// raw stack-trace strings to users) and still return ImportFailed.
    test('catches thrown exception and localizes the error', () async {
      when(
        () => mockImportManager.saveImportedRecipe(any()),
      ).thenThrow(Exception('FirebaseException'));

      final r = await viewModel.handleAssistedRecipe(RecipeFactory.build());

      expect(r, isA<ImportFailed>());
      expect((r as ImportFailed).message, 'Receptet kunde inte sparas.');
      expect(r.message, isNot(contains('Firebase')));
    });
  });

  group('retryWithoutLlm', () {
    /// The whole point of this method is to forward {skipLlm: true} so the
    /// strategies route around the LLM. Pin this contract: without it the
    /// retry would just re-hit the same rate limit.
    test('passes options: {skipLlm: true} to autoImport', () async {
      when(
        () => mockImportManager.autoImport(
          any(),
          options: any(named: 'options'),
          onProgress: any(named: 'onProgress'),
        ),
      ).thenAnswer(
        (_) async =>
            ImportManagerResult.success(RecipeFactory.build(), strategy: 'url'),
      );
      viewModel.updateInput('https://example.com/recipe');

      await viewModel.retryWithoutLlm();

      final captured = verify(
        () => mockImportManager.autoImport(
          any(),
          options: captureAny(named: 'options'),
          onProgress: any(named: 'onProgress'),
        ),
      ).captured;
      expect(captured.single, {'skipLlm': true});
    });

    // BUT-681: the retry without AI strips a recipe link as the first try does.
    test('a recipe link in pasted text is not sent on the retry', () async {
      viewModel.updateInput(
        'Gryta\n1 kg kött\nhttps://app.butlery.se/s/abcdefghijklmnopqrstuv',
      );

      await viewModel.retryWithoutLlm();

      final sent = verify(
        () => mockImportManager.autoImport(
          captureAny(),
          options: any(named: 'options'),
          onProgress: any(named: 'onProgress'),
        ),
      ).captured.single;
      expect(sent, 'Gryta\n1 kg kött');
    });

    test('refuses to retry with empty input', () async {
      final r = await viewModel.retryWithoutLlm();
      expect(r, isA<ImportFailed>());
      verifyNever(
        () => mockImportManager.autoImport(
          any(),
          options: any(named: 'options'),
          onProgress: any(named: 'onProgress'),
        ),
      );
    });

    test('catches exception and returns ImportFailed', () async {
      when(
        () => mockImportManager.autoImport(
          any(),
          options: any(named: 'options'),
          onProgress: any(named: 'onProgress'),
        ),
      ).thenThrow(Exception('retry blew up'));
      viewModel.updateInput('https://example.com');

      final r = await viewModel.retryWithoutLlm();

      expect(r, isA<ImportFailed>());
      expect(viewModel.phase, ImportPhase.error);
    });
  });

  group('triggerManualImport', () {
    /// For a URL input, the manual-import escape hatch carries the URL as
    /// sourceUrl so AssistedImportDialog can show the link.
    test('URL input → ImportNeedsUserHelp with sourceUrl set', () {
      viewModel.updateInput('https://www.example.com/r');
      viewModel.triggerManualImport();

      expect(viewModel.lastResult, isA<ImportNeedsUserHelp>());
      final help = viewModel.lastResult as ImportNeedsUserHelp;
      expect(help.sourceUrl, 'https://www.example.com/r');
      expect(help.extractedText, 'https://www.example.com/r');
      expect(viewModel.phase, ImportPhase.needsHelp);
    });

    /// For plain text input, sourceUrl must be null (we don't have one).
    test('text input → ImportNeedsUserHelp with sourceUrl null', () {
      viewModel.updateInput('  3 ägg\n2 dl mjölk\n  ');
      viewModel.triggerManualImport();

      final help = viewModel.lastResult as ImportNeedsUserHelp;
      expect(help.sourceUrl, isNull);
      expect(help.extractedText, '3 ägg\n2 dl mjölk');
    });

    // BUT-681: the code in a recipe link opens the owner's recipe.
    test('a recipe link in pasted text is not carried into manual import', () {
      viewModel.updateInput(
        'Gryta\n1 kg kött\nhttps://butlery.se/r/abcdefghijklmnopqrstuv',
      );
      viewModel.triggerManualImport();

      final help = viewModel.lastResult as ImportNeedsUserHelp;
      expect(help.extractedText, 'Gryta\n1 kg kött');
      expect(help.sourceUrl, isNull);
    });

    /// Empty input must short-circuit — no state change.
    test('empty input → no-op (lastResult stays null, phase stays idle)', () {
      viewModel.triggerManualImport();
      expect(viewModel.lastResult, isNull);
      expect(viewModel.phase, ImportPhase.idle);
    });
  });

  group('phase-derived getters', () {
    test('isImporting only during fetching/analyzing/creating', () async {
      expect(viewModel.isImporting, isFalse);

      // Pin in fetching via a hanging future.
      final completer = Completer<ImportManagerResult>();
      when(
        () => mockImportManager.autoImport(
          any(),
          onProgress: any(named: 'onProgress'),
          aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
        ),
      ).thenAnswer((_) => completer.future);
      viewModel.updateInput('https://example.com');
      final f = viewModel.startImport();
      await Future<void>.delayed(Duration.zero);
      expect(viewModel.isImporting, isTrue);

      completer.complete(
        ImportManagerResult.success(RecipeFactory.build(), strategy: 'url'),
      );
      await f;
      expect(viewModel.isImporting, isFalse);
    });

    test(
      'currentStep tracks phase: idle=0, fetching=1, analyzing=2, creating=3',
      () async {
        // Manually walk the phases via the manager's progress callback.
        void Function(String)? progress;
        final completer = Completer<ImportManagerResult>();
        when(
          () => mockImportManager.autoImport(
            any(),
            onProgress: any(named: 'onProgress'),
            aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
          ),
        ).thenAnswer((inv) {
          progress = inv.namedArguments[#onProgress] as void Function(String);
          return completer.future;
        });
        viewModel.updateInput('https://example.com');
        expect(viewModel.currentStep, 0);

        final f = viewModel.startImport();
        await Future<void>.delayed(Duration.zero);
        expect(viewModel.currentStep, 1);
        progress!('analyzing');
        expect(viewModel.currentStep, 2);
        progress!('creating');
        expect(viewModel.currentStep, 3);

        completer.complete(
          ImportManagerResult.success(RecipeFactory.build(), strategy: 'url'),
        );
        await f;
        expect(viewModel.currentStep, 3, reason: 'complete stays on step 3');
      },
    );

    test(
      'progressMessage maps each phase to a non-empty Swedish string',
      () async {
        // idle
        expect(viewModel.progressMessage, isEmpty);

        // Walk through phases via progress callback.
        void Function(String)? progress;
        final completer = Completer<ImportManagerResult>();
        when(
          () => mockImportManager.autoImport(
            any(),
            onProgress: any(named: 'onProgress'),
            aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
          ),
        ).thenAnswer((inv) {
          progress = inv.namedArguments[#onProgress] as void Function(String);
          return completer.future;
        });
        viewModel.updateInput('https://example.com');
        final f = viewModel.startImport();
        await Future<void>.delayed(Duration.zero);
        expect(viewModel.progressMessage, 'Hämtar innehåll …');
        progress!('analyzing');
        expect(viewModel.progressMessage, 'Analyserar recept …');
        progress!('creating');
        expect(viewModel.progressMessage, 'Skapar recept …');
        completer.complete(
          ImportManagerResult.success(RecipeFactory.build(), strategy: 'url'),
        );
        await f;
        expect(viewModel.progressMessage, 'Klar.');
      },
    );
  });

  group('the Väntar list (BUT-2484)', () {
    const url = 'https://example.com/saved';
    late _Connectivity connectivity;
    late SmartImportViewModel vm;

    SmartImportViewModel build({WaitingLinksStore? store}) {
      connectivity = _Connectivity();
      GetIt.instance.registerSingleton<ConnectivityMonitoringService>(
        connectivity,
      );
      prod.ServiceLocator.initialize(DIContainer());
      addTearDown(() async {
        await GetIt.instance.reset();
        prod.ServiceLocator.reset();
      });
      return vm = SmartImportViewModel(
        importManager: mockImportManager,
        waitingLinks: store ?? _store(),
      );
    }

    void answer(ImportManagerResult result) {
      when(
        () => mockImportManager.autoImport(
          any(),
          onProgress: any(named: 'onProgress'),
          aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
        ),
      ).thenAnswer((_) async => result);
    }

    test('a waiting link does not prefill a new view model', () async {
      await _store().add(url);
      build();
      await pumpEventQueue();

      expect(vm.input, isEmpty);
    });

    test('an offline link is saved for later without a fetch', () async {
      build();
      connectivity.online = false;
      vm.updateInput(url);

      final result = await vm.startImport();

      expect(result, isA<ImportSavedForLater>());
      expect(vm.input, isEmpty);
      expect(vm.phase, ImportPhase.idle);
      expect(await _waiting(), [url]);
      verifyNever(
        () => mockImportManager.autoImport(
          any(),
          onProgress: any(named: 'onProgress'),
        ),
      );
    });

    test('a link already waiting is still saved for later', () async {
      await _store().add(url);
      build();
      connectivity.online = false;
      vm.updateInput(url);

      expect(await vm.startImport(), isA<ImportSavedForLater>());
      expect(await _waiting(), [url]);
    });

    test('a full list says so and keeps the link in the field', () async {
      for (var i = 0; i < WaitingLinksStore.maxLinks; i++) {
        await _store().add('https://example.com/$i');
      }
      build();
      connectivity.online = false;
      vm.updateInput(url);

      final result = await vm.startImport();

      expect(result, isA<ImportFailed>());
      expect(vm.error, AppLocale.current.importWaitingFull);
      expect(vm.input, url);
      expect(await _waiting(), isNot(contains(url)));
    });

    test('a link that could not be saved is not said to be', () async {
      build(store: WaitingLinksStore(currentUserId: () => null));
      connectivity.online = false;
      vm.updateInput(url);

      final result = await vm.startImport();

      expect(result, isA<ImportFailed>());
      expect(vm.error, AppLocale.current.importErrorNoInternet);
      expect(vm.input, url);
    });

    test('a completed link import takes the link off the list', () async {
      await _store().add(url);
      await _store().add('https://example.com/other');
      build();
      answer(
        ImportManagerResult.success(RecipeFactory.build(), strategy: 'url'),
      );
      vm.updateInput(url);

      await vm.startImport();

      expect(await _waiting(), ['https://example.com/other']);
    });

    group('a waiting link leaves only when a recipe came of it', () {
      setUp(() async {
        await _store().add(url);
        build();
        vm
          ..hasAiConsentOverride = (() async => false)
          ..updateInput(url);
      });

      final needsHelp = ImportManagerResult.assistance(extractedText: 'text');

      test('it stays when the user has to help', () async {
        answer(needsHelp);

        expect(await vm.startImport(), isA<ImportNeedsUserHelp>());
        expect(await _waiting(), [url]);
      });

      test('it stays when AI did not read, and after a no', () async {
        answer(
          ImportManagerResult.assistance(
            extractedText: 'text',
            metadata: AiNotRead.consentMissing.asMetadata,
          ),
        );

        expect(await vm.startImport(), isA<ImportAiNotRead>());
        expect(await _waiting(), [url]);
        expect(await vm.goOnWithoutAi(), isA<ImportNeedsUserHelp>());
        expect(await _waiting(), [url]);
      });

      test('it leaves when a no to AI still gives a recipe', () async {
        answer(
          ImportManagerResult.success(
            RecipeFactory.build(),
          ).withAiNotRead(AiNotRead.consentMissing),
        );

        expect(await vm.startImport(), isA<ImportAiNotRead>());
        expect(await _waiting(), [url]);
        expect(await vm.goOnWithoutAi(), isA<ImportSucceeded>());
        expect(await _waiting(), isEmpty);
      });

      test('it leaves when the recipe finished by hand is saved', () async {
        answer(needsHelp);
        await vm.startImport();
        when(() => mockImportManager.saveImportedRecipe(any())).thenAnswer(
          (_) async => ImportManagerResult.success(RecipeFactory.build()),
        );

        await vm.handleAssistedRecipe(RecipeFactory.build());

        expect(await _waiting(), isEmpty);
      });

      test('it leaves when a retry without AI succeeds', () async {
        when(
          () => mockImportManager.autoImport(
            any(),
            options: any(named: 'options'),
            onProgress: any(named: 'onProgress'),
          ),
        ).thenAnswer(
          (_) async => ImportManagerResult.success(RecipeFactory.build()),
        );

        expect(await vm.retryWithoutLlm(), isA<ImportSucceeded>());
        expect(await _waiting(), isEmpty);
      });
    });

    test('a change of network is told to the view', () {
      build();
      var notified = 0;
      vm.addListener(() => notified++);

      connectivity.flip();

      expect(notified, 1);
    });
  });

  group('dispose safety', () {
    /// Calling dispose while an import future is still pending must not
    /// crash and must not flip _phase after disposal (BaseViewModel
    /// notifyListeners guard).
    test(
      'dispose during in-flight import does not crash on completion',
      () async {
        final completer = Completer<ImportManagerResult>();
        when(
          () => mockImportManager.autoImport(
            any(),
            onProgress: any(named: 'onProgress'),
            aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
          ),
        ).thenAnswer((_) => completer.future);
        viewModel.updateInput('https://example.com/r');
        final f = viewModel.startImport();
        await Future<void>.delayed(Duration.zero);
        expect(viewModel.phase, ImportPhase.fetching);

        viewModel.dispose();

        // Now complete the manager future. The VM must swallow it.
        completer.complete(
          ImportManagerResult.success(RecipeFactory.build(), strategy: 'url'),
        );
        // We don't await `f` because BaseViewModel may not propagate on
        // disposed; just verify no zone error escapes:
        await expectLater(f, completes);
        // After dispose, attempting to call setters via the public API is
        // a no-op (phase stays at fetching because _setPhase early-returns).
        expect(viewModel.isDisposed, isTrue);
      },
    );

    /// Methods that touch state after dispose must early-return — verifying
    /// the disposed-guards on updateInput / clearInput / clearClipboardSuggestion.
    test('post-dispose mutators are no-ops', () {
      viewModel.dispose();
      viewModel.updateInput('whatever'); // must not throw
      viewModel.clearInput();
      viewModel.clearClipboardSuggestion();
      expect(viewModel.isDisposed, isTrue);
    });
  });

  group('elapsed timer', () {
    test('elapsed is Duration.zero before import', () {
      expect(viewModel.elapsed, Duration.zero);
    });

    test('elapsed getter is available on viewModel', () {
      expect(viewModel.elapsed, isA<Duration>());
    });
  });

  group('ImportProgressTracker', () {
    late ImportProgressTracker tracker;
    late int notifyCount;
    late List<ImportPhase> phaseChanges;

    setUp(() {
      notifyCount = 0;
      phaseChanges = [];
      tracker = ImportProgressTracker(
        notifyListeners: () => notifyCount++,
        setPhase: (phase) => phaseChanges.add(phase),
        isDisposed: () => false,
      );
    });

    tearDown(() {
      tracker.dispose();
    });

    test('elapsed is Duration.zero before start', () {
      expect(tracker.elapsed, Duration.zero);
      expect(tracker.isRunning, isFalse);
    });

    test('start begins tracking', () {
      tracker.start();
      expect(tracker.isRunning, isTrue);
    });

    test('stop ends tracking', () {
      tracker.start();
      tracker.stop();
      expect(tracker.isRunning, isFalse);
    });

    test('reset clears elapsed and stops', () {
      tracker.start();
      tracker.reset();
      expect(tracker.isRunning, isFalse);
      expect(tracker.elapsed, Duration.zero);
    });

    test('onProgress maps fetching to ImportPhase.fetching', () {
      tracker.onProgress('fetching');
      expect(phaseChanges, [ImportPhase.fetching]);
    });

    test('onProgress maps analyzing to ImportPhase.analyzing', () {
      tracker.onProgress('analyzing');
      expect(phaseChanges, [ImportPhase.analyzing]);
    });

    test('onProgress maps creating to ImportPhase.creating', () {
      tracker.onProgress('creating');
      expect(phaseChanges, [ImportPhase.creating]);
    });

    test('onProgress maps unknown string to ImportPhase.analyzing', () {
      tracker.onProgress('unknown_phase');
      expect(phaseChanges, [ImportPhase.analyzing]);
    });

    test('onProgress skips when disposed', () {
      final disposedTracker = ImportProgressTracker(
        notifyListeners: () {},
        setPhase: (phase) => phaseChanges.add(phase),
        isDisposed: () => true,
      );
      disposedTracker.onProgress('fetching');
      expect(phaseChanges, isEmpty);
      disposedTracker.dispose();
    });

    test('dispose cancels timer without error', () {
      tracker.start();
      expect(tracker.isRunning, isTrue);
      tracker.dispose();
    });
  });

  group('triggerManualImport — _lastStepBeforeError reset — BUT-1146', () {
    /// BUT-1146: triggerManualImport switches to needsHelp, which is a
    /// user-initiated state — there's no "step that failed". Previously
    /// _lastStepBeforeError leaked from the previous in-flight import (e.g.
    /// 3 if the user had reached the creating phase), and the currentStep
    /// getter — which reads _lastStepBeforeError when phase=needsHelp —
    /// surfaced that stale number to the progress strip. Manual import
    /// must reset the step counter to 0.
    test('after import reaches creating phase, triggerManualImport resets '
        'currentStep to 0', () async {
      // Drive an import up to the creating phase via the progress callback so
      // _lastStepBeforeError = 3 (per _setPhase).
      void Function(String)? progress;
      final completer = Completer<ImportManagerResult>();
      when(
        () => mockImportManager.autoImport(
          any(),
          onProgress: any(named: 'onProgress'),
          aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
        ),
      ).thenAnswer((inv) {
        progress = inv.namedArguments[#onProgress] as void Function(String);
        return completer.future;
      });
      viewModel.updateInput('https://example.com/recipe');
      // ignore: unawaited_futures
      viewModel.startImport();
      await Future<void>.delayed(Duration.zero);
      progress!('creating');
      expect(
        viewModel.currentStep,
        3,
        reason: 'sanity: creating phase = step 3',
      );

      // Let the import complete cleanly (we just need the phase to leave
      // creating; needsHelp transitions through the existing tests too).
      completer.complete(
        ImportManagerResult.success(RecipeFactory.build(), strategy: 'url'),
      );
      await Future<void>.delayed(Duration.zero);

      // Now trigger manual import: the stale "3" must not leak into the
      // needsHelp step display.
      viewModel.triggerManualImport();

      expect(viewModel.phase, ImportPhase.needsHelp);
      expect(
        viewModel.currentStep,
        0,
        reason:
            'needsHelp is a user-initiated state — no prior step should leak',
      );
    });
  });
}
