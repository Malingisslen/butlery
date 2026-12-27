/// LLM service for recipe extraction using Google Gemini via Cloud Functions.
///
/// This service provides:
/// - Text-to-recipe extraction (structureRecipe)
/// - Image-to-recipe OCR (ocrRecipeImage)
/// - Selective ingredient line parsing (parseIngredientLines)
/// - Rate limiting integration
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:butlery/services/import/import_cancel.dart';
import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/circuit_breaker.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/services/llm/llm_models.dart';
import 'package:butlery/services/llm/pii_scrubber.dart';
import 'package:butlery/services/import/import_rate_limiter.dart';
import 'package:butlery/services/import/models/rate_limit_models.dart';
import 'package:butlery/services/account/consent_service.dart';
import 'package:butlery/models/account/user_consent.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/services/guest/guest_import_session.dart';

/// Service for LLM-based recipe extraction.
///
/// Uses Firebase Cloud Functions to call Google Gemini securely.
/// API keys are stored in Firebase Secrets, never exposed to client.
class LlmService extends BaseService {
  @override
  String get serviceName => 'LlmService';

  final FirebaseFunctions _functions;
  final ImportRateLimiter _rateLimiter;
  final ConsentService _consentService;
  final GuestImportSession? _guestSession;
  final bool Function() _isGuest;
  final bool Function() _isSignedIn;

  /// BUT-589: shared circuit breaker for the Vertex/Gemini backend.
  /// Trips after [_failureThreshold] consecutive Cloud Function failures and
  /// short-circuits to a fast denied response for [_resetTime]. One callable
  /// trip protects every LLM operation (extract / OCR / ingredient lines)
  /// because they all share the same Gemini backend — if it's down for one,
  /// it's down for all.
  ///
  /// Rate-limit denials and consent denials are NOT failures (they're normal
  /// flow), so they don't increment the breaker.
  final CircuitBreaker _backendBreaker;

  final Duration _retryDelay;

  static const int _failureThreshold = 3;
  static const Duration _resetTime = Duration(seconds: 60);

  /// Region for Cloud Functions (matches deployment)
  static const _region = 'europe-west1';

  /// Consent purpose key for AI processing (GDPR Art. 5(1)(b))
  static const _consentPurpose = ConsentPurpose.aiProcessing;

  LlmService({
    required ImportRateLimiter rateLimiter,
    required ConsentService consentService,
    FirebaseFunctions? functions,
    CircuitBreaker? backendBreaker,
    GuestImportSession? guestSession,
    bool Function()? isGuest,
    bool Function()? isSignedIn,
    Duration retryDelay = const Duration(seconds: 1),
  }) : _rateLimiter = rateLimiter,
       _retryDelay = retryDelay,
       _consentService = consentService,
       _guestSession = guestSession,
       _isGuest = isGuest ?? (() => false),
       _isSignedIn = isSignedIn ?? (() => false),
       _functions = functions ?? FirebaseFunctions.instanceFor(region: _region),
       _backendBreaker =
           backendBreaker ??
           CircuitBreaker(
             failureThreshold: _failureThreshold,
             resetTime: _resetTime,
           );

  /// Test seam: read-only view of the backend circuit breaker so unit tests
  /// can assert open/closed transitions without poking the private field.
  @visibleForTesting
  CircuitBreaker get backendBreakerForTest => _backendBreaker;

  /// Extract structured recipe from text.
  ///
  /// [text] - Raw text containing recipe (HTML, plain text, etc.)
  /// [mode] - Extraction mode (extract, enhance, spoken)
  /// [partialData] - Optional partial data to enhance
  /// [sourceUrl] - Source URL for reference
  ///
  /// Returns [StructureRecipeResponse] with extracted recipe or error.
  /// Throws [LlmException] on Firebase errors.
  Future<StructureRecipeResponse> structureRecipe({
    required String text,
    StructureMode mode = StructureMode.extract,
    Map<String, dynamic>? partialData,
    String? sourceUrl,
  }) async {
    AppLogger.debug(
      'LlmService: structureRecipe called with ${text.length} chars, mode=$mode',
    );

    final llmType = mode == StructureMode.enhance
        ? LlmOperationType.enhancement
        : LlmOperationType.fullExtraction;
    final operation = ImportOperation.withLlm('llm', llmType);
    final request = StructureRecipeRequest(
      // The server refuses a longer text outright, so a long video transcript
      // is cut to the limit rather than failing the whole import.
      text: text.length > llmMaxInputChars
          ? text.substring(0, llmMaxInputChars)
          : text,
      mode: mode,
      partialData: partialData,
      sourceUrl: sourceUrl,
      // BUT-984: ride the active UI locale so the CF prompt can nudge
      // output language. Additive payload — older CF versions ignore it.
      locale: AppLocale.current.localeName,
    );

    final response = await _executeLlmCall(
      operation: operation,
      functionName: 'structureRecipe',
      requestJson: request.toJson(),
      parseResponse: StructureRecipeResponse.fromJson,
      buildDeniedResponse: (message) => StructureRecipeResponse(
        success: false,
        error: message,
        estimatedCost: 0.0,
      ),
      recordUsageOnFailure: true,
    );

    if (response.success) {
      // BUT-804 HIGH-AI2: do NOT log recipe.title — user recipes can carry
      // personal/health context (e.g. "Anna's gluten-free diet plan",
      // "post-chemo soft food"). Log just the cost signal.
      AppLogger.info(
        'LlmService: Successfully extracted recipe '
        '(cost: \$${response.estimatedCost.toStringAsFixed(4)})',
      );
    }

    return response;
  }

  /// Extract recipe from image using OCR and vision AI.
  ///
  /// [imageBytes] - Image data as bytes
  /// [imageUrl] - Alternative: URL to image
  /// [mimeType] - Optional MIME type (auto-detected if not provided)
  /// [context] - Optional context (e.g., filename)
  /// [isHandwritten] - BUT-684: when true, the Cloud Function uses a
  ///   handwriting-tuned Swedish OCR prompt. Default false = printed-text
  ///   prompt (unchanged behaviour).
  ///
  /// Returns [OcrRecipeImageResponse] with extracted recipe or raw text.
  /// Throws [LlmException] on Firebase errors.
  Future<OcrRecipeImageResponse> ocrRecipeImage({
    Uint8List? imageBytes,
    String? imageUrl,
    String? mimeType,
    String? context,
    bool isHandwritten = false,
  }) async {
    if (imageBytes == null && imageUrl == null) {
      throw const LlmException(
        'Either imageBytes or imageUrl must be provided',
      );
    }

    AppLogger.debug(
      'LlmService: ocrRecipeImage called '
      '${imageBytes != null ? "with ${imageBytes.length} bytes" : "with URL: $imageUrl"}',
    );

    final operation = ImportOperation.withLlm('llm', LlmOperationType.vision);
    // BUT-984: thread active UI locale into the CF payload. Additive —
    // older CF versions ignore it.
    final locale = AppLocale.current.localeName;

    final OcrRecipeImageRequest request;
    if (imageBytes != null) {
      request = OcrRecipeImageRequest.fromBytes(
        imageBytes,
        mimeType: mimeType,
        context: context,
        locale: locale,
        isHandwritten: isHandwritten,
      );
    } else {
      request = OcrRecipeImageRequest.fromUrl(
        imageUrl!,
        context: context,
        locale: locale,
        isHandwritten: isHandwritten,
      );
    }

    final response = await _executeLlmCall(
      operation: operation,
      functionName: 'ocrRecipeImage',
      requestJson: request.toJson(),
      parseResponse: OcrRecipeImageResponse.fromJson,
      buildDeniedResponse: (message) => OcrRecipeImageResponse(
        success: false,
        error: message,
        estimatedCost: 0.0,
      ),
      recordUsageOnFailure: true,
    );

    if (response.success) {
      // BUT-804 HIGH-AI2: see structureRecipe — no recipe.title in logs.
      AppLogger.info(
        'LlmService: Successfully extracted recipe from image '
        '(cost: \$${response.estimatedCost.toStringAsFixed(4)})',
      );
    } else if (response.rawText != null) {
      AppLogger.info(
        'LlmService: Got raw text (${response.rawText!.length} chars) but no structured recipe',
      );
    }

    return response;
  }

  /// Parse individual ingredient lines via LLM.
  ///
  /// Used by selective CRF→LLM routing: only low-confidence CRF lines
  /// are sent for re-parsing instead of the entire recipe.
  /// Returns a [StructureRecipeResponse] where `recipe.ingredients`
  /// contains the parsed lines (other recipe fields are placeholders).
  /// [sourceUrl] is where the lines come from: the server keeps no sample of
  /// an answer about a YouTube video, and knows one by its address.
  Future<StructureRecipeResponse> parseIngredientLines({
    required List<String> lines,
    String? sourceUrl,
  }) async {
    if (lines.isEmpty) {
      return const StructureRecipeResponse(
        success: false,
        error: 'No ingredient lines to parse',
        estimatedCost: 0.0,
      );
    }

    AppLogger.debug(
      'LlmService: parseIngredientLines called with ${lines.length} lines',
    );

    final operation = ImportOperation.withLlm(
      'llm',
      LlmOperationType.ingredientLines,
    );
    final request = StructureRecipeRequest(
      text: lines.join('\n'),
      mode: StructureMode.ingredientLines,
      sourceUrl: sourceUrl,
      // BUT-984: locale on ingredient-line parsing too — keeps Swedish
      // ingredient names canonical instead of getting translated by the
      // model's English bias.
      locale: AppLocale.current.localeName,
    );

    final response = await _executeLlmCall(
      operation: operation,
      functionName: 'structureRecipe',
      requestJson: request.toJson(),
      parseResponse: StructureRecipeResponse.fromJson,
      buildDeniedResponse: (message) => StructureRecipeResponse(
        success: false,
        error: message,
        estimatedCost: 0.0,
      ),
      recordUsageOnFailure: true,
    );

    if (response.success) {
      AppLogger.info(
        'LlmService: Parsed ${response.recipe?.ingredients.length ?? 0} '
        'ingredient lines (cost: \$${response.estimatedCost.toStringAsFixed(4)})',
      );
    }

    return response;
  }

  /// Asks where on a web page the recipe stands, or what the lines left out
  /// are. An answer holds line numbers only; the caller has the words.
  ///
  /// Throws [LlmException] on Firebase errors.
  Future<PageLinesResponse> askAboutPageLines(PageLinesRequest request) =>
      _executeLlmCall(
        operation: ImportOperation.withLlm(
          'llm',
          request.isSecondQuestion
              ? LlmOperationType.skippedLines
              : LlmOperationType.fullExtraction,
        ),
        functionName: 'structureRecipe',
        requestJson: request.toJson(),
        parseResponse: (json) => PageLinesResponse.fromJson(
          json,
          lineCount: request.lines.length,
        ),
        buildDeniedResponse: (_) =>
            const PageLinesResponse(success: false, estimatedCost: 0),
        recordUsageOnFailure: true,
      );

  /// Parser shadow comparison (ADR-0037): sends one finished import to the
  /// server, which may compare it with the AI. It skips the user's import
  /// rate limiter and the backend breaker on purpose, because the server
  /// spends its own bucket and budget, and a failed sample must never block
  /// or slow the user's real imports. Never throws: returns whether the
  /// server took a sample.
  Future<bool> shadowCompareImport(Map<String, dynamic> payload) async {
    try {
      final callable = _functions.httpsCallable(
        'shadowCompareImport',
        options: HttpsCallableOptions(timeout: _shadowTimeout),
      );
      final result = await callable
          .call<Map<String, dynamic>>(scrubPayload(payload))
          .timeout(_shadowTimeout);
      return result.data['sampled'] == true;
    } catch (e) {
      AppLogger.debug('LlmService: shadow comparison skipped - $e');
      return false;
    }
  }

  static const Duration _shadowTimeout = Duration(seconds: 30);

  /// Check if LLM service is available (not rate limited, not killed).
  ///
  /// BUT-439: dual-control kill switch on the client too:
  ///   - `ai_enabled` (master) — kills every LLM-fronted feature.
  ///   - `llm_parser_enabled` (per-feature) — kills only recipe parsing.
  ///
  /// Both keys default to true in `FeatureFlagService`, which hands the
  /// defaults to Remote Config at startup. We fail open: the server-side
  /// gate inside `structureRecipe` / `ocrRecipeImage` is the authoritative
  /// enforcement layer; the client check exists to short-circuit UI
  /// before the user spends rate-limit tokens.
  Future<bool> isAvailable() async =>
      !isSwitchedOff && await _rateLimiter.isLlmAvailable();

  /// Whether a kill switch is off, as opposed to a used-up quota.
  bool get isSwitchedOff {
    try {
      final remoteConfig = FirebaseRemoteConfig.instance;
      return !remoteConfig.getBool('ai_enabled') ||
          !remoteConfig.getBool('llm_parser_enabled');
    } catch (_) {
      // Remote Config not available — allow (server-side will enforce)
      return false;
    }
  }

  /// Get current LLM usage stats.
  Future<UsageLimits> getUsageStats() async {
    return _rateLimiter.getUsageStats();
  }

  /// Shared pipeline: consent → rate limit → Firebase callable → record usage.
  ///
  /// Encapsulates the boilerplate shared by all LLM operations:
  /// 1. GDPR consent check
  /// 2. Rate-limit guard
  /// 3. Firebase Cloud Function call + response parsing
  /// 4. Usage recording (on success, or on a billed failure if [recordUsageOnFailure])
  /// 5. Error handling (Firebase and generic exceptions)
  Future<T> _executeLlmCall<T extends LlmAnswer>({
    required ImportOperation operation,
    required String functionName,
    required Map<String, dynamic> requestJson,
    required T Function(Map<String, dynamic> data) parseResponse,
    required T Function(String message) buildDeniedResponse,
    bool recordUsageOnFailure = false,
  }) async {
    if (!await _consentService.hasConsent(_consentPurpose)) {
      throw LlmException(
        AppLocale.current.llmAiConsentRequired,
        code: LlmException.aiConsentRequiredCode,
      );
    }

    // A cancelled import starts no new call; one already sent goes on.
    if (ImportCancel.requested) return buildDeniedResponse('Import cancelled.');

    // BUT-589: check the breaker BEFORE the rate-limit Firestore read so an
    // open circuit short-circuits without paying I/O. This is the exact
    // scenario the breaker was added to protect — Gemini outage causing
    // request pile-up — and reading Firestore for a guaranteed-denied call
    // would defeat the cost protection.
    if (!_backendBreaker.allowRequest()) {
      AppLogger.warning(
        'LlmService: backend circuit breaker OPEN, short-circuiting',
      );
      return buildDeniedResponse(
        'AI-tjänsten är tillfälligt otillgänglig. Försök igen om en minut.',
      );
    }

    // Only the call holding the half-open probe may give it back.
    final isProbe = _backendBreaker.isHalfOpen;
    final RateLimitResult limitCheck;
    try {
      limitCheck = await _rateLimiter.checkLimit(operation);
    } catch (_) {
      if (isProbe) _backendBreaker.releaseProbe();
      rethrow;
    }
    if (limitCheck.isDenied) {
      if (isProbe) _backendBreaker.releaseProbe();
      final denied = limitCheck as RateLimitDenied;
      AppLogger.warning('LlmService: Rate limited - ${denied.message}');
      return buildDeniedResponse(denied.swedishMessage);
    }
    if (ImportCancel.requested) {
      if (isProbe) _backendBreaker.releaseProbe();
      return buildDeniedResponse('Import cancelled.');
    }

    try {
      final callable = _functions.httpsCallable(
        functionName,
        options: HttpsCallableOptions(
          timeout: const Duration(seconds: 60),
        ),
      );
      // Defence-in-depth: scrub PII on the client before the payload hits the
      // wire so Cloud Logging never ingests raw PII. The server-side scrubber
      // (functions/src/llm/pii-scrubber.ts) still runs as the second line of
      // defence; keep the Dart patterns in sync with the TS ones.
      final scrubbedJson = scrubPayload(requestJson);
      // The import id is ours, not user text, so it is added after scrubbing.
      final guestSession = _guestSessionFor(functionName);
      if (guestSession != null) {
        scrubbedJson['guestImportId'] = guestSession.currentId;
      }
      Future<HttpsCallableResult<Map<String, dynamic>>> send() =>
          callable.call<Map<String, dynamic>>(scrubbedJson);
      HttpsCallableResult<Map<String, dynamic>> result;
      try {
        result = await send();
      } on FirebaseFunctionsException catch (e) {
        // The function's own `unavailable` is thrown by its cost-ceiling read
        // (`checkCostCeiling` in functions/src/middleware/llm_cost_ledger.ts),
        // before any model call. A timeout is not retried: the server may
        // still be paying for the first call.
        if (e.code != 'unavailable') rethrow;
        AppLogger.warning('LlmService: $functionName unavailable, retrying');
        await Future<void>.delayed(_retryDelay);
        result = await send();
      }
      final response = parseResponse(result.data);
      _backendBreaker.recordSuccess();

      final success = response.success;
      if (success || (recordUsageOnFailure && response.estimatedCost > 0)) {
        await _rateLimiter.recordUsage(operation);
      }
      if (success) await guestSession?.recordSuccess();

      return response;
    } on FirebaseFunctionsException catch (e) {
      final error = LlmException.fromFirebase(e, signedIn: _isSignedIn());
      if (error.code == LlmException.guestImportLimitCode ||
          error.code == LlmException.guestCallLimitCode) {
        AppLogger.warning('LlmService: ${error.code}');
        unawaited(_guestSession?.recordLimitReached());
      }
      // The session's copy said yes, so the consent was withdrawn elsewhere.
      if (error.code == LlmException.aiConsentRequiredCode) {
        _consentService.forgetCachedConsent();
      }
      // A refusal is no outage and says nothing about the model.
      if (!error.isRefusal) {
        _backendBreaker.recordFailure();
      } else if (isProbe) {
        _backendBreaker.releaseProbe();
      }
      AppLogger.error('LlmService: Firebase error - ${e.code}: ${e.message}');
      throw error;
    } catch (e) {
      _backendBreaker.recordFailure();
      AppLogger.error('LlmService: Unexpected error - $e');
      throw LlmException(AppLocale.current.llmUnexpectedError('$e'));
    }
  }

  /// The server requires an import id from a guest on these two callables.
  GuestImportSession? _guestSessionFor(String functionName) {
    if (functionName != 'structureRecipe' && functionName != 'ocrRecipeImage') {
      return null;
    }
    return _isGuest() ? _guestSession : null;
  }
}
