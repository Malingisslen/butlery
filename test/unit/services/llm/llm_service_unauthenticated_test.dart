// A server refusal of a signed-in caller must not be told as "log in".
// ignore_for_file: invalid_use_of_protected_member

import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/models/account/user_consent.dart';
import 'package:butlery/services/account/consent_service.dart';
import 'package:butlery/services/llm/llm_models.dart';
import 'package:butlery/services/llm/llm_service.dart';
import 'package:butlery/services/import/import_rate_limiter.dart';
import 'package:butlery/services/import/models/rate_limit_models.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_test/flutter_test.dart';

class _Limiter extends Fake implements ImportRateLimiter {
  @override
  Future<RateLimitResult> checkLimit(ImportOperation operation) async =>
      const RateLimitAllowed(
        remainingInWindow: 999,
        limitType: LimitType.perMinute,
      );
}

class _Consent extends Fake implements ConsentService {
  @override
  Future<bool> hasConsent(ConsentPurpose purpose) async => true;
}

class _RefusingFunctions extends Fake implements FirebaseFunctions {
  @override
  HttpsCallable httpsCallable(String name, {HttpsCallableOptions? options}) =>
      _RefusingCallable();
}

class _RefusingCallable extends Fake implements HttpsCallable {
  @override
  Future<HttpsCallableResult<T>> call<T>([dynamic parameters]) async =>
      throw FirebaseFunctionsException(
        code: 'unauthenticated',
        message: 'unauthenticated',
      );
}

Future<String> _messageFor({required bool signedIn}) async {
  final service = LlmService(
    rateLimiter: _Limiter(),
    consentService: _Consent(),
    functions: _RefusingFunctions(),
    isSignedIn: () => signedIn,
  );
  try {
    await service.structureRecipe(text: 'Pannkakor\n3 ägg\nVispa och stek');
  } on LlmException catch (e) {
    return e.message;
  }
  fail('the refused call did not throw');
}

void main() {
  test('a signed-in user is told the service is unavailable', () async {
    expect(
      await _messageFor(signedIn: true),
      AppLocale.current.llmTemporarilyUnavailable,
    );
  });

  test('a signed-out user is told to log in', () async {
    expect(
      await _messageFor(signedIn: false),
      AppLocale.current.llmMustBeLoggedIn,
    );
  });
}
