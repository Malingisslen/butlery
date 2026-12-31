part of 'llm_service.dart';

extension _LlmCallableRequest on LlmService {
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
    if (!await _consentService.hasConsent(LlmService._consentPurpose)) {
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
