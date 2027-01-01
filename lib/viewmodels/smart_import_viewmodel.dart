/// ViewModel for the unified SmartImport view.
///
/// Handles:
/// - Input detection (URL vs text, platform identification)
/// - Import orchestration via ImportManager
/// - State machine for import phases
/// - Result handling for all ImportResultV2 types
library;

import 'dart:async';

import 'package:flutter/services.dart';

import 'package:butlery/services/import/post_text/social_site.dart';
import 'package:butlery/services/import/waiting_links_store.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/bootstrap/handlers/short_link.dart';
import 'package:butlery/core/router/shared_import_route.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/connectivity_monitoring_service.dart';
import 'package:butlery/services/import/import_cancel.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/import/import_strategy.dart';
import 'package:butlery/services/import/input_detector.dart';
import 'package:butlery/services/import/models/ai_not_read.dart';
import 'package:butlery/services/import/models/import_result_v2.dart';
import 'package:butlery/services/import/models/rate_limit_models.dart';
import 'package:butlery/services/import/page_lines/page_lines_reading.dart';
import 'package:butlery/services/import/pinterest_link.dart';
import 'package:butlery/services/import/youtube/youtube_link.dart';
import 'package:butlery/viewmodels/import/ai_consent_mixin.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';
import 'package:butlery/viewmodels/import_progress_tracker.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/utils/text/import_fractions.dart';

/// Import phases for the state machine.
enum ImportPhase {
  /// Waiting for user input
  idle,

  /// Fetching content from URL
  fetching,

  /// Analyzing/parsing recipe content
  analyzing,

  /// Creating recipe in database
  creating,

  /// Import completed successfully
  complete,

  /// Needs user assistance (AssistedImportDialog)
  needsHelp,

  /// Error occurred
  error,
}

/// Result of import attempt for UI handling.
sealed class SmartImportResult {
  const SmartImportResult();
}

/// The side/variant names `ImportManager` left in an import's metadata.
List<String> relatedNamesOf(Map<String, dynamic>? metadata) =>
    ImportManagerResult.relatedNamesIn(metadata);

/// Import succeeded - navigate to recipe editor.
class ImportSucceeded extends SmartImportResult {
  final Recipe recipe;

  /// Names the import found as sides or variants ("Pressgurka"), offered in
  /// the editor as links to the user's own recipes.
  final List<String> relatedNames;
  final bool commentsOmitted;

  /// The user pressed "Läs med AI" and got the app's own reading.
  final bool aiDidNotRead;
  const ImportSucceeded(
    this.recipe, {
    this.relatedNames = const [],
    this.commentsOmitted = false,
    this.aiDidNotRead = false,
  });
}

/// Pasted text held several recipes - let the user pick which to save.
class ImportSucceededMultiple extends SmartImportResult {
  final List<Recipe> recipes;
  const ImportSucceededMultiple(this.recipes);
}

/// The input is a recipe link (BUT-681): its recipe is opened, never imported.
class ImportRecipeLink extends SmartImportResult {
  final String code;
  const ImportRecipeLink(this.code);
}

/// Import needs user assistance - show AssistedImportDialog.
class ImportNeedsUserHelp extends SmartImportResult {
  final String extractedText;
  final String? suggestedTitle;
  final String? thumbnailUrl;
  final String? sourceUrl;
  final List<int> likelyIngredientLines;

  /// The post holds no recipe text to finish by hand; a screenshot is the
  /// way forward.
  final bool needsScreenshot;

  const ImportNeedsUserHelp({
    required this.extractedText,
    this.suggestedTitle,
    this.thumbnailUrl,
    this.sourceUrl,
    this.likelyIngredientLines = const [],
    this.needsScreenshot = false,
  });
}

/// Import hit rate limit - show RateLimitDialog.
class ImportRateLimited extends SmartImportResult {
  final RateLimitDenied rateLimitResult;
  const ImportRateLimited(this.rateLimitResult);
}

/// The text needed AI and AI did not read it. The view tells the user, and
/// goes on with [SmartImportViewModel.readWithAi] or
/// [SmartImportViewModel.goOnWithoutAi].
class ImportAiNotRead extends SmartImportResult {
  final AiNotRead reason;
  const ImportAiNotRead(this.reason);
}

/// The link could not be fetched without a network and now waits in "Väntar".
class ImportSavedForLater extends SmartImportResult {
  const ImportSavedForLater();
}

/// Import failed with error.
class ImportFailed extends SmartImportResult {
  final String message;

  final List<ImportRoute> routes;

  /// The cause the import reported, when it reported one. [message] is the
  /// text chosen from it.
  final ImportErrorCode? errorCode;

  const ImportFailed(this.message, {this.routes = const [], this.errorCode});
}

/// P5-U06: another way to the same recipe after a failed import
enum ImportRoute {
  /// Photograph the screen: the photo import.
  photo,

  /// Paste the recipe's text in place of the link.
  pasteText,

  /// Write the recipe in by hand.
  manual,
}

/// ViewModel for SmartImportView.
class SmartImportViewModel extends BaseViewModel
    with AsyncOperationMixin, AiConsentMixin {
  final ImportManager _importManager;
  final InputDetector _inputDetector;

  /// Current input text (URL or pasted text).
  String _input = '';

  /// Current import phase.
  ImportPhase _phase = ImportPhase.idle;

  /// Detection result for current input.
  InputDetectionResult? _detection;

  /// Last import result for UI handling.
  SmartImportResult? _lastResult;

  /// Successfully imported recipe.
  Recipe? _importedRecipe;

  String? _clipboardUrl;
  String? _lastPromptedUrl;

  ConnectivityMonitoringService? _connectivity;

  late final ImportProgressTracker _progressTracker;

  final WaitingLinksStore _waitingLinks;

  SmartImportViewModel({
    required ImportManager importManager,
    InputDetector? inputDetector,
    WaitingLinksStore? waitingLinks,
  }) : _importManager = importManager,
       _waitingLinks = waitingLinks ?? WaitingLinksStore(),
       _inputDetector = inputDetector ?? InputDetector() {
    _progressTracker = ImportProgressTracker(
      notifyListeners: notifyListeners,
      setPhase: _setPhase,
      isDisposed: () => isDisposed,
    );
    _setupConnectivityListener();
  }

  // Getters

  String get input => _input;
  ImportPhase get phase => _phase;
  InputDetectionResult? get detection => _detection;
  SmartImportResult? get lastResult => _lastResult;
  Recipe? get importedRecipe => _importedRecipe;
  String? get clipboardUrl => _clipboardUrl;

  /// P5-U06: the routes the current import error draws, empty when there is
  /// no error.
  List<ImportRoute> get failureRoutes => _phase == ImportPhase.error
      ? switch (_lastResult) {
          ImportFailed(:final routes) => routes,
          _ => const [],
        }
      : const [];

  /// P5-U06: what the failed import kept, or null (content-style-guide.md:92).
  /// The input stays in the field after a failure, so that is what is said.
  String? get failurePreserved {
    if (_phase != ImportPhase.error) return null;
    return _detection?.isUrl == true
        ? AppLocale.current.importFailurePreservedLink
        : AppLocale.current.importFailurePreservedText;
  }

  /// The cause of the failure on screen, when the import reported one.
  ImportErrorCode? get failureCode => _phase == ImportPhase.error
      ? switch (_lastResult) {
          ImportFailed(:final errorCode) => errorCode,
          _ => null,
        }
      : null;

  /// The YouTube video whose text held no recipe, so that a screenshot is the
  /// way forward; null in every other state.
  String? get youTubeNeedingScreenshot => _phase == ImportPhase.needsHelp
      ? switch (_lastResult) {
          ImportNeedsUserHelp(needsScreenshot: true, :final sourceUrl?)
              when YouTubeLink.isYouTube(sourceUrl) =>
            sourceUrl,
          _ => null,
        }
      : null;

  static const _pageFailures = {
    ImportErrorCode.noRecipeContent,
    ImportErrorCode.platformBlocked,
    ImportErrorCode.urlNotAccessible,
    ImportErrorCode.botCheck,
  };

  /// The social post that gave nothing to read or finish by hand, so that the
  /// page shows the other ways to its recipe; null in every other state.
  /// Facebook has no reader of its own, so any help it asks for counts, and a
  /// failure that is about the page. [url] is the post's address as the import
  /// read it; [given] is the link as the user gave it, which "Väntar" holds.
  ({String url, String given, SocialSite site})? get postWithoutRecipe {
    final url = switch (_lastResult) {
      ImportNeedsUserHelp(
        :final sourceUrl,
        :final needsScreenshot,
        :final extractedText,
      )
          when _phase == ImportPhase.needsHelp &&
              (needsScreenshot ||
                  extractedText.trim().isEmpty ||
                  SocialSite.of(sourceUrl ?? _input) == SocialSite.facebook) =>
        sourceUrl ?? _input,
      // A time-out or a lost network says nothing about the post.
      ImportFailed(:final errorCode?)
          when _phase == ImportPhase.error &&
              _pageFailures.contains(errorCode) &&
              SocialSite.of(_input) == SocialSite.facebook =>
        _input,
      _ => null,
    };
    final site = SocialSite.of(url);
    if (url == null || site == null) return null;
    // A link typed without its scheme could not be opened.
    final link = url.trim();
    return (
      url: link.contains('://') ? link : 'https://$link',
      given: _input.trim(),
      site: site,
    );
  }

  /// The last pasted text the AI was asked about, and the answer. Importing
  /// the same text again gets it back instead of a second paid call.
  ({String text, ImportManagerResult result})? _aiReading;

  /// Bumped by every start and every cancel, so an answer that arrives for an
  /// older run is dropped instead of showing up after "Avbryt".
  int _importRun = 0;

  /// What the import gave without AI, kept while the user is asked.
  ImportManagerResult? _withoutAi;

  /// The running import was started with "Läs med AI", so the user is told when
  /// AI did not read after all.
  bool _askedForAi = false;

  bool _aiCouldRead = false;

  /// The link's page could have been read with AI, had the user said yes.
  bool get aiCouldRead => _aiCouldRead;

  bool get isOnline => _connectivity?.isConnectedToInternet ?? true;

  /// Elapsed time since import started. Duration.zero when idle.
  Duration get elapsed => _progressTracker.elapsed;

  /// Whether input is valid for import.
  bool get canImport => _input.trim().isNotEmpty;

  /// Whether an import is in progress.
  bool get isImporting =>
      _phase == ImportPhase.fetching ||
      _phase == ImportPhase.analyzing ||
      _phase == ImportPhase.creating;

  /// Swedish progress message for current phase.
  String get progressMessage {
    switch (_phase) {
      case ImportPhase.idle:
        return '';
      case ImportPhase.fetching:
        return AppLocale.current.importPhaseFetching;
      case ImportPhase.analyzing:
        return AppLocale.current.importPhaseAnalyzing;
      case ImportPhase.creating:
        return AppLocale.current.importPhaseCreating;
      case ImportPhase.complete:
        return AppLocale.current.importPhaseComplete;
      case ImportPhase.needsHelp:
        return AppLocale.current.importPhaseNeedsHelp;
      case ImportPhase.error:
        return error ?? AppLocale.current.importPhaseError;
    }
  }

  /// Current step number (1-3) for progress indicator.
  int get currentStep {
    switch (_phase) {
      case ImportPhase.idle:
        return 0;
      case ImportPhase.fetching:
        return 1;
      case ImportPhase.analyzing:
        return 2;
      case ImportPhase.creating:
      case ImportPhase.complete:
        return 3;
      case ImportPhase.needsHelp:
      case ImportPhase.error:
        return _lastStepBeforeError;
    }
  }

  int _lastStepBeforeError = 0;

  // Clipboard

  /// Check clipboard for a recipe URL. Called once when the import view opens.
  Future<void> checkClipboardForUrl() async {
    try {
      // Guard: check if clipboard has text before calling getData.
      // On iOS, getData() without this guard triggers the system permission
      // banner; if denied, subsequent calls silently return null.
      final hasContent = await Clipboard.hasStrings();
      if (isDisposed || !hasContent) return;

      final clipboardData = await Clipboard.getData(Clipboard.kTextPlain);
      if (isDisposed) return;
      final text = clipboardData?.text?.trim();
      if (text == null || text.isEmpty) return;

      final detection = _inputDetector.detect(text);
      if (!detection.isUrl) return;

      if (text == _lastPromptedUrl) return;

      _clipboardUrl = text;
      _lastPromptedUrl = text;
      notifyListeners();
    } catch (e) {
      AppLogger.warning('Clipboard check failed: $e');
    }
  }

  void clearClipboardSuggestion() {
    if (isDisposed) return;
    _clipboardUrl = null;
    notifyListeners();
  }

  // Input Handling

  /// Update input text and detect platform.
  void updateInput(String text) {
    if (isDisposed) return;

    _input = text;
    _detection = _inputDetector.detect(text);

    // Reset state when input changes
    if (_phase != ImportPhase.idle) {
      _phase = ImportPhase.idle;
      _lastResult = null;
      _withoutAi = null;
      _aiCouldRead = false;
      clearError();
    }

    notifyListeners();
  }

  /// Clear all input and state.
  void clearInput() {
    if (isDisposed) return;

    _input = '';
    _detection = null;
    _phase = ImportPhase.idle;
    _lastResult = null;
    _importedRecipe = null;
    _aiCouldRead = false;
    clearError();
    notifyListeners();
  }

  // Import Operations

  /// Start the import process. A page given as [pageHtml] held a recipe when
  /// the user pressed "Hämta", so it is read as it is, without AI.
  /// [askedForAi] is a press on "Läs med AI".
  Future<SmartImportResult> startImport({
    String? pageHtml,
    bool askedForAi = false,
  }) async {
    if (!canImport || isImporting) {
      return ImportFailed(AppLocale.current.errorImportConditionsNotMet);
    }

    clearError();
    _lastResult = null;
    _importedRecipe = null;
    _withoutAi = null;
    _askedForAi = askedForAi;
    _aiCouldRead = false;

    final linkCode = recipeLinkCodeOfShared(_input);
    if (linkCode != null) return ImportRecipeLink(linkCode);

    // Pre-check connectivity before starting network-dependent import
    if (!isOnline && _detection?.isUrl == true) return _saveForLater();

    final run = ++_importRun;
    bool cancelled() => run != _importRun;

    _progressTracker.start();
    try {
      // Initial phase — real transitions driven by ImportManager onProgress
      _setPhase(ImportPhase.fetching);
      _lastStepBeforeError = 1;

      // Text holding several recipes takes the text import's path, so two
      // pasted recipes become two instead of one merged recipe.
      // A link inside pasted text would be stored with the recipe's source.
      final input = withoutRecipeLinks(_input).trim();
      if (_detection?.isUrl != true &&
          ImportManager.recipeBlocks(input).length > 1) {
        _setPhase(ImportPhase.analyzing);
        final batch = await _inTime(
          () => _importManager.autoParseMulti(input),
        );
        if (cancelled()) return _cancelledResult();
        return await _handleBatchResult(batch);
      }

      // Execute import via ImportManager with real phase callbacks
      // Pasted text, not a link on its own.
      final pasted = input.contains(RegExp(r'\s'));
      final earlier = _aiReading;
      final result = earlier != null && earlier.text == input
          ? earlier.result
          : await _inTime(
              () => _importManager
                  .autoImport(
                    input,
                    onProgress: (step) {
                      if (!cancelled()) _progressTracker.onProgress(step);
                    },
                    aiWhenFewIngredients: pasted,
                    options: pageHtml == null
                        ? null
                        : {
                            ImportStrategy.pageHtmlOption: pageHtml,
                            'skipLlm': true,
                          },
                  )
                  .then((read) {
                    // Kept here so a paid answer survives the time limit.
                    if (pasted && read.metadata?['usedLlm'] == true) {
                      _aiReading = (text: input, result: read);
                    }
                    return read;
                  }),
            );

      if (cancelled()) return _cancelledResult();
      return _settle(await _handleImportResult(result));
    } on _ImportTimedOut {
      if (cancelled()) return _cancelledResult();
      return _giveUpWaiting();
    } catch (e) {
      if (cancelled()) return _cancelledResult();
      if (_isNetworkError('$e') && _detection?.isUrl == true) {
        await _waitingLinks.add(_input.trim());
      }
      // The exception goes to the log; the user reads what happened
      // (content-style-guide.md:94).
      AppLogger.error('Smart import failed', e);
      return _fail(AppLocale.current.importErrorNotImported);
    } finally {
      if (!cancelled()) _progressTracker.stop();
    }
  }

  /// Stops waiting for the running import. The text stays in the field and
  /// whatever the server answers later is thrown away.
  void cancelImport() {
    if (isDisposed || !isImporting) return;
    _importRun++;
    _cancel?.cancel();
    _progressTracker.stop();
    _lastResult = null;
    _setPhase(ImportPhase.idle);
  }

  SmartImportResult _cancelledResult() => const ImportFailed('');

  /// Longer than any single step: the AI call may take 60 s, a video fetch 30 s.
  static const Duration importTimeLimit = Duration(seconds: 150);

  /// Leave time to fetch the page and finish a 60-second server request.
  static const Duration linkTimeLimit = Duration(seconds: 75);

  /// A social link keeps the longer limit: its video text and AI reading can
  /// take longer than a web page.
  Duration get _timeLimit {
    final detection = _detection;
    final webPage =
        detection != null &&
        detection.isUrl &&
        // A pin's source may be a video, so it gets the longer limit.
        !PinterestLink.isPinterest(_input) &&
        (detection.platform == Platform.website ||
            detection.platform == Platform.unknown);
    return webPage ? linkTimeLimit : importTimeLimit;
  }

  /// The running import's cancel switch.
  ImportCancel? _cancel;

  /// Running limits, held so that [dispose] can stop them.
  final _limits = <Timer>{};

  Future<T> _inTime<T>(Future<T> Function() start) {
    // A run this one replaces is stopped, so Avbryt never loses hold of one.
    _cancel?.cancel();
    final cancel = _cancel = ImportCancel();
    final work = cancel.run(start);
    final done = Completer<T>();
    final limit = Timer(_timeLimit, () {
      if (!done.isCompleted) done.completeError(const _ImportTimedOut());
    });
    _limits.add(limit);
    work
        .then(
          (value) {
            if (!done.isCompleted) done.complete(value);
          },
          onError: (Object e, StackTrace stack) {
            if (!done.isCompleted) done.completeError(e, stack);
          },
        )
        .whenComplete(() {
          limit.cancel();
          _limits.remove(limit);
        });
    return done.future;
  }

  /// Like [cancelImport], whatever arrives later is thrown away.
  ImportFailed _giveUpWaiting() {
    _importRun++;
    _cancel?.cancel();
    _progressTracker.stop();
    AppLogger.warning('Smart import gave up after $_timeLimit');
    return _fail(AppLocale.current.errorImportTimeout);
  }

  /// The user wants AI to read the text: records a consent that was missing
  /// and imports again. Nothing is sent when the consent could not be saved.
  Future<SmartImportResult> readWithAi() async {
    final held = _withoutAi;
    if (held == null) return startImport();
    if (held.aiNotRead == AiNotRead.consentMissing) {
      final saved = await saveAiYes();
      if (isDisposed) return _cancelledResult();
      if (!saved) return _fail(AppLocale.current.textAiConsentSaveFailed);
    }
    // A slow answer is kept as a paid one; asking again is a new call.
    _aiReading = null;
    return startImport();
  }

  /// The user goes on with what the import gave without AI.
  Future<SmartImportResult> goOnWithoutAi() async {
    final held = _withoutAi;
    if (held == null) return _cancelledResult();
    _withoutAi = null;
    _askedForAi = false;
    // Only the page-line question reads the no, and only it marks the import.
    if (held.aiNotRead == AiNotRead.consentMissing &&
        (held.metadata?['noRecipeData'] == true || held.aiCouldRead)) {
      await keepAiNo();
      if (isDisposed) return _cancelledResult();
    }
    return _settle(await _handleImportResult(held.withoutAiNotRead()));
  }

  /// Handle import result from ImportManager.
  Future<SmartImportResult> _handleImportResult(
    ImportManagerResult result,
  ) async {
    _aiCouldRead = result.aiCouldRead;
    final aiNotRead = result.aiNotRead;
    if (aiNotRead != null) {
      _withoutAi = result;
      _setPhase(ImportPhase.needsHelp);
      final notReadResult = ImportAiNotRead(aiNotRead);
      _lastResult = notReadResult;
      return notReadResult;
    }

    // The user has already had the help this page gives, before the press.
    if (_askedForAi && _gaveNoRecipe(result)) {
      return _fail(
        AppLocale.current.importAiDidNotRead,
        errorCode: ImportErrorCode.noRecipeContent,
      );
    }

    // Check if user assistance is needed
    if (result.needsAssistance) {
      _setPhase(ImportPhase.needsHelp);
      final helpResult = ImportNeedsUserHelp(
        extractedText: result.extractedText.orEmpty(),
        suggestedTitle: result.suggestedTitle,
        thumbnailUrl: result.thumbnailUrl,
        sourceUrl: result.sourceUrl,
        likelyIngredientLines: result.likelyIngredientLines ?? [],
        needsScreenshot: result.needsScreenshot,
      );
      _lastResult = helpResult;
      return helpResult;
    }

    // BUT-1144: structured rate-limit denial — surfaces the limiter's real
    // retryAfter / limitType / suggestedAction. The ImportManager routes every
    // denial through ImportManagerResult.rateLimit(), so this is the only
    // rate-limit path. (BUT-1148 removed the legacy string-match fallback that
    // synthesised hardcoded perDay/1h defaults from the error message.)
    if (!result.isSuccess && result.rateLimitDenied != null) {
      _setPhase(ImportPhase.error);
      final limitedResult = ImportRateLimited(result.rateLimitDenied!);
      _lastResult = limitedResult;
      return limitedResult;
    }

    // Check for other errors
    if (!result.isSuccess) {
      return _fail(
        result.errorCode?.swedishMessage ??
            AppLocale.current.importErrorNotImported,
        strategies: result.availableStrategies,
        errorCode: result.errorCode,
      );
    }

    // Success!
    _setPhase(ImportPhase.creating);
    _lastStepBeforeError = 3;

    // Recipe is NOT saved yet - user will review and save in editor
    _importedRecipe = result.recipe;

    _setPhase(ImportPhase.complete);
    final successResult = ImportSucceeded(
      result.recipe!,
      relatedNames: relatedNamesOf(result.metadata),
      commentsOmitted: result.metadata?['commentsOmitted'] == true,
      aiDidNotRead:
          _askedForAi && !_aiTiers.contains(result.metadata?['successfulTier']),
    );
    _lastResult = successResult;
    return successResult;
  }

  /// How a page read with AI names its reading.
  static const _aiTiers = {PageLinesReading.tierName, 'LLM'};

  /// The page was fetched and no recipe came of it. Any other failure has a
  /// cause of its own to tell.
  static bool _gaveNoRecipe(ImportManagerResult result) =>
      result.needsAssistance ||
      !result.isSuccess &&
          result.rateLimitDenied == null &&
          const {
            null,
            ImportErrorCode.noRecipeContent,
            ImportErrorCode.parsingFailed,
          }.contains(result.errorCode);

  Future<SmartImportResult> _handleBatchResult(BatchImportResult batch) async {
    final recipes = batch.successfulRecipes;
    if (recipes.length > 1) {
      _setPhase(ImportPhase.complete);
      final successResult = ImportSucceededMultiple(recipes);
      _lastResult = successResult;
      return successResult;
    }
    if (batch.results.isEmpty) {
      return _fail(AppLocale.current.importErrorNotImported);
    }
    return _handleImportResult(
      batch.results.firstWhere(
        (r) => r.isSuccess && r.recipe != null,
        orElse: () => batch.results.first,
      ),
    );
  }

  /// Saves the recipes ticked in the multi-recipe picker; false on the first
  /// refused save, with the error set.
  Future<bool> saveSelectedRecipes(List<Recipe> recipes) async {
    clearError();
    try {
      for (final recipe in recipes) {
        final result = await _importManager.saveImportedRecipe(
          // These skip the editor, which writes an import's amounts as fractions.
          ImportFractions.recipe(recipe),
        );
        if (!result.isSuccess) {
          AppLogger.error(
            'Multi-recipe save failed: ${result.errorMessage.orEmpty()}',
          );
          setError(AppLocale.current.recipeSaveFailed);
          return false;
        }
      }
      return true;
    } catch (e) {
      AppLogger.error('Multi-recipe save failed', e);
      setError(AppLocale.current.recipeSaveFailed);
      return false;
    }
  }

  /// Handle recipe from AssistedImportDialog.
  Future<SmartImportResult> handleAssistedRecipe(Recipe recipe) async {
    try {
      _setPhase(ImportPhase.creating);

      // Save the recipe
      final saveResult = await _importManager.saveImportedRecipe(recipe);

      if (!saveResult.isSuccess) {
        AppLogger.error(
          'Assisted import save failed: ${saveResult.errorMessage.orEmpty()}',
        );
        return _saveFailed();
      }

      _importedRecipe = saveResult.recipe ?? recipe;
      _setPhase(ImportPhase.complete);
      final successResult = ImportSucceeded(_importedRecipe!);
      _lastResult = successResult;
      return _settle(successResult);
    } catch (e) {
      AppLogger.error('Assisted import save failed', e);
      return _saveFailed();
    }
  }

  /// P5-U06: a refused save of an assisted import. The view shows it as a
  /// failure snackbar with Försök igen, which saves the same recipe again, so
  /// no error line is set here, and an earlier import's line is cleared:
  /// one failure, one message.
  SmartImportResult _saveFailed() {
    clearError();
    _setPhase(ImportPhase.error);
    final failResult = ImportFailed(AppLocale.current.recipeSaveFailed);
    _lastResult = failResult;
    return failResult;
  }

  /// P5-U06: a failed import, three-part (content-style-guide.md:87-97):
  /// [message] says what happened, [failurePreserved] what was kept, and the
  /// routes are what you can do instead.
  ImportFailed _fail(
    String message, {
    List<String>? strategies,
    ImportErrorCode? errorCode,
  }) {
    _setPhase(ImportPhase.error);
    setError(message);
    final failResult = ImportFailed(
      message,
      routes: _routesFor(strategies, errorCode),
      errorCode: errorCode,
    );
    _lastResult = failResult;
    return failResult;
  }

  /// The other ways to the same content. [strategies] is the manager's
  /// `availableStrategies`; when it was not reported (a thrown import), the
  /// default manager's photo and text strategies are assumed. Pasting text
  /// is offered only in place of a link, and writing the recipe in by hand
  /// needs no strategy.
  ///
  /// The most helpful route stands first, by [errorCode]
  /// (flow 03 `hämtar`): a link that could not be
  /// read or sits behind a login offers pasting the text first, and a page
  /// without a recipe offers writing it in first. Any other cause keeps the
  /// order above.
  List<ImportRoute> _routesFor(
    List<String>? strategies,
    ImportErrorCode? errorCode,
  ) {
    bool has(String kind) =>
        strategies == null ||
        strategies.any((name) => name.toLowerCase().contains(kind));
    final routes = [
      if (has('photo')) ImportRoute.photo,
      if (_detection?.isUrl == true && has('text')) ImportRoute.pasteText,
      ImportRoute.manual,
    ];
    final first = switch (errorCode) {
      ImportErrorCode.urlNotAccessible ||
      ImportErrorCode.botCheck ||
      ImportErrorCode.platformBlocked => ImportRoute.pasteText,
      ImportErrorCode.noRecipeContent => ImportRoute.manual,
      _ => null,
    };
    if (first != null && routes.remove(first)) routes.insert(0, first);
    return routes;
  }

  /// Retry import without LLM (for rate limit fallback).
  Future<SmartImportResult> retryWithoutLlm() async {
    if (!canImport) {
      return ImportFailed(AppLocale.current.errorImportConditionsNotMet);
    }

    clearError();
    _lastResult = null;
    _askedForAi = false;
    _aiCouldRead = false;

    final run = ++_importRun;
    bool cancelled() => run != _importRun;

    _progressTracker.start();
    try {
      _setPhase(ImportPhase.fetching);
      _lastStepBeforeError = 1;

      // Execute import with skipLlm option and real phase callbacks
      final result = await _inTime(
        () => _importManager.autoImport(
          withoutRecipeLinks(_input).trim(),
          options: {'skipLlm': true},
          onProgress: (step) {
            if (!cancelled()) _progressTracker.onProgress(step);
          },
        ),
      );

      if (cancelled()) return _cancelledResult();
      return await _settle(await _handleImportResult(result));
    } on _ImportTimedOut {
      if (cancelled()) return _cancelledResult();
      return _giveUpWaiting();
    } catch (e) {
      if (cancelled()) return _cancelledResult();
      AppLogger.error('Import without AI failed', e);
      return _fail(AppLocale.current.importErrorNotImported);
    } finally {
      if (!cancelled()) _progressTracker.stop();
    }
  }

  /// Trigger manual import (show AssistedImportDialog).
  void triggerManualImport() {
    if (!canImport) return;

    // BUT-1146: needsHelp is a user-initiated state with no "prior step that
    // failed" — clear any stale step from a previous import so the progress
    // strip doesn't show a meaningless leftover number.
    _lastStepBeforeError = 0;
    _setPhase(ImportPhase.needsHelp);
    final helpResult = ImportNeedsUserHelp(
      extractedText: withoutRecipeLinks(_input).trim(),
      sourceUrl: _detection?.isUrl == true ? _input.trim() : null,
    );
    _lastResult = helpResult;
    notifyListeners();
  }

  // Private Helpers

  void _setPhase(ImportPhase phase) {
    if (isDisposed) return;
    _phase = phase;
    // Keep _lastStepBeforeError in sync with phase transitions from onProgress
    if (phase == ImportPhase.fetching) _lastStepBeforeError = 1;
    if (phase == ImportPhase.analyzing) _lastStepBeforeError = 2;
    if (phase == ImportPhase.creating) _lastStepBeforeError = 3;
    notifyListeners();
  }

  static bool _isNetworkError(String error) {
    final lower = error.toLowerCase();
    return lower.contains('network') ||
        lower.contains('timeout') ||
        lower.contains('no internet') ||
        lower.contains('could not reach');
  }

  void _setupConnectivityListener() {
    _connectivity = ServiceLocator.tryGet<ConnectivityMonitoringService>();
    _connectivity?.addListener(_onConnectivityChanged);
  }

  /// The box fetches a waiting link when the network comes back.
  void _onConnectivityChanged() {
    if (!isDisposed) notifyListeners();
  }

  Future<SmartImportResult> _saveForLater() async {
    final added = await _waitingLinks.add(_input.trim());
    if (isDisposed) return _cancelledResult();
    switch (added) {
      case WaitingLinkAdd.added || WaitingLinkAdd.alreadyWaiting:
        const saved = ImportSavedForLater();
        clearInput();
        _lastResult = saved;
        return saved;
      case WaitingLinkAdd.full:
        return _fail(AppLocale.current.importWaitingFull);
      case WaitingLinkAdd.notALink || WaitingLinkAdd.notSaved:
        return _fail(AppLocale.current.importErrorNoInternet);
    }
  }

  /// A link leaves "Väntar" only when a recipe came of it, so a cancelled
  /// question or a failed page does not lose it.
  Future<SmartImportResult> _settle(SmartImportResult outcome) async {
    if (_detection?.isUrl == true &&
        (outcome is ImportSucceeded || outcome is ImportSucceededMultiple)) {
      await _waitingLinks.remove(_input.trim());
    }
    return outcome;
  }

  @override
  Map<String, dynamic> get debugState => {
    ...super.debugState,
    'input': _input.length > 50 ? '${_input.substring(0, 50)}...' : _input,
    'phase': _phase.name,
    'detection': _detection?.platform.name,
    'canImport': canImport,
    'isImporting': isImporting,
    'isOnline': isOnline,
  };

  @override
  void dispose() {
    _cancel?.cancel();
    for (final limit in _limits) {
      limit.cancel();
    }
    _limits.clear();
    _progressTracker.dispose();
    _connectivity?.removeListener(_onConnectivityChanged);
    _input = '';
    _detection = null;
    _lastResult = null;
    _importedRecipe = null;
    _clipboardUrl = null;
    _lastPromptedUrl = null;
    super.dispose();
  }
}

class _ImportTimedOut implements Exception {
  const _ImportTimedOut();
}
