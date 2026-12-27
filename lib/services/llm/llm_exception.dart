import 'package:cloud_functions/cloud_functions.dart';

import 'package:butlery/core/l10n/app_locale.dart';

/// Exception thrown by LLM service operations.
class LlmException implements Exception {
  final String message;
  final String? code;
  final bool isRateLimited;
  final Duration? retryAfter;

  const LlmException(
    this.message, {
    this.code,
    this.isRateLimited = false,
    this.retryAfter,
  });

  /// [code] of the server's per-user AI cost ceiling (BUT-2243).
  static const costCeilingCode = 'llm-cost-ceiling';

  /// [code] when a guest has used its three imports.
  static const guestImportLimitCode = 'guest-import-limit';

  /// [code] when a guest has made the server's maximum number of AI calls.
  /// The guest sees the same limit as [guestImportLimitCode]; the code is
  /// separate so the two can be told apart in logs.
  static const guestCallLimitCode = 'guest-call-limit';

  /// [code] when the server's daily ceiling for guest imports is reached.
  static const guestCapacityCode = 'guest-capacity';

  /// [code] when the server refuses because the user has not consented to AI
  /// processing (`functions/src/llm/ai-consent.ts`).
  static const aiConsentRequiredCode = 'ai-consent-required';

  /// [code] when the server refuses the lines of a web page for their size.
  static const pageRefusedCode = 'page-refused';

  /// What `functions/src/llm/page-lines.ts` calls such a page.
  static const _pageRefusals = {
    'no_lines', 'too_many_lines', 'line_too_long', 'page_too_long', //
    'page_too_short', 'too_many_asked_lines',
  };

  static const _refusals = {
    costCeilingCode,
    guestImportLimitCode,
    guestCallLimitCode,
    guestCapacityCode,
    aiConsentRequiredCode,
    pageRefusedCode,
  };

  /// Whether a healthy backend refused the call before it asked the model.
  bool get isRefusal => _refusals.contains(code);

  @override
  String toString() => 'LlmException: $message';

  /// Create from Firebase Functions error.
  ///
  /// [signedIn] tells an 'unauthenticated' answer apart: with someone signed
  /// in it is a refused App Check token, not a missing login.
  factory LlmException.fromFirebase(Object error, {bool signedIn = false}) {
    final errorStr = error.toString();
    final l = AppLocale.current;

    if (errorStr.contains('unauthenticated')) {
      return LlmException(
        signedIn ? l.llmTemporarilyUnavailable : l.llmMustBeLoggedIn,
        code: 'unauthenticated',
      );
    }

    // BUT-2243: the server's per-user AI cost ceiling. Its own message and no
    // one-minute retry: the ceiling lasts until the next UTC day or month.
    final reason = error is FirebaseFunctionsException && error.details is Map
        ? (error.details as Map)['reason']
        : null;
    if (reason == 'llm_cost_day' || reason == 'llm_cost_month') {
      return LlmException(
        reason == 'llm_cost_month'
            ? l.llmCostCeilingMonth
            : l.llmCostCeilingDay,
        code: costCeilingCode,
        isRateLimited: true,
      );
    }

    if (reason == aiConsentRequiredCode) {
      return LlmException(l.llmAiConsentRequired, code: aiConsentRequiredCode);
    }

    // Both are answers from a healthy backend, and neither is worth a retry.
    if (reason == guestImportLimitCode) {
      return LlmException(
        l.llmGuestImportLimit,
        code: guestImportLimitCode,
        isRateLimited: true,
      );
    }
    if (reason == guestCallLimitCode) {
      return LlmException(
        l.llmGuestImportLimit,
        code: guestCallLimitCode,
        isRateLimited: true,
      );
    }
    if (reason == guestCapacityCode) {
      return LlmException(
        l.llmGuestCapacity,
        code: guestCapacityCode,
        isRateLimited: true,
      );
    }

    if (_pageRefusals.contains(reason)) {
      return LlmException(
        l.llmInvalidArgument('$reason'),
        code: pageRefusedCode,
      );
    }

    if (errorStr.contains('resource-exhausted')) {
      return LlmException(
        l.llmServiceOverloaded,
        code: 'resource-exhausted',
        isRateLimited: true,
        retryAfter: const Duration(minutes: 1),
      );
    }

    if (errorStr.contains('invalid-argument')) {
      return LlmException(
        l.llmInvalidArgument(errorStr),
        code: 'invalid-argument',
      );
    }

    // BUT-582: deadline-exceeded and unavailable previously fell into the
    // generic "unknown" bucket with the same opaque message. Split them so
    // the user sees actionable copy: timeout vs transient outage.
    if (errorStr.contains('deadline-exceeded')) {
      return LlmException(
        l.llmTimeout,
        code: 'deadline-exceeded',
      );
    }

    if (errorStr.contains('unavailable')) {
      return LlmException(
        l.llmTemporarilyUnavailable,
        code: 'unavailable',
      );
    }

    return LlmException(
      l.llmGenericError(errorStr),
      code: 'unknown',
    );
  }
}
