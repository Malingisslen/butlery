/// BUT-2673: a call that never reached the model gives the half-open probe
/// back, so the next call can test whether the backend is up again.
library;

import 'package:butlery/core/circuit_breaker.dart';
import 'package:butlery/models/account/user_consent.dart';
import 'package:butlery/services/account/consent_service.dart';
import 'package:butlery/services/import/import_rate_limiter.dart';
import 'package:butlery/services/import/models/rate_limit_models.dart';
import 'package:butlery/services/llm/llm_service.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_test/flutter_test.dart';

class _Limiter extends Fake implements ImportRateLimiter {
  bool fails = false;

  @override
  Future<RateLimitResult> checkLimit(ImportOperation operation) async {
    if (fails) throw StateError('quota store is down');
    return const RateLimitAllowed(
      remainingInWindow: 9,
      limitType: LimitType.perMinute,
    );
  }
}

class _Consent extends Fake implements ConsentService {
  @override
  Future<bool> hasConsent(ConsentPurpose purpose) async => true;

  @override
  void forgetCachedConsent() {}
}

class _Callable extends Fake implements HttpsCallable {
  _Callable(this.error);
  final Object error;

  @override
  Future<HttpsCallableResult<T>> call<T>([dynamic parameters]) async =>
      throw error;
}

class _Functions extends Fake implements FirebaseFunctions {
  Object error = StateError('not used');

  @override
  HttpsCallable httpsCallable(String name, {HttpsCallableOptions? options}) =>
      _Callable(error);
}

void main() {
  late _Limiter limiter;
  late _Functions functions;
  late CircuitBreaker breaker;
  late LlmService service;

  setUp(() {
    limiter = _Limiter();
    functions = _Functions();
    // One failure opens it, and it is at once due for a probe.
    breaker = CircuitBreaker(failureThreshold: 1, resetTime: Duration.zero)
      ..recordFailure();
    service = LlmService(
      rateLimiter: limiter,
      consentService: _Consent(),
      functions: functions,
      backendBreaker: breaker,
    );
  });

  Future<void> probeIsFreeAfterTheCall() async {
    await expectLater(
      service.structureRecipe(text: '2 dl mjöl och tre ägg i en bunke'),
      throwsA(anything),
    );
    expect(breaker.failureCount, 1, reason: 'nothing was learned');
    expect(breaker.allowRequest(), isTrue);
  }

  test('when the quota check fails', () async {
    limiter.fails = true;
    await probeIsFreeAfterTheCall();
  });

  for (final reason in [
    'llm_cost_day',
    'llm_cost_month',
    'ai-consent-required',
    'guest-import-limit',
    'guest-call-limit',
    'guest-capacity',
  ]) {
    test('when the server refuses with $reason', () async {
      functions.error = FirebaseFunctionsException(
        code: 'resource-exhausted',
        message: 'no',
        details: {'reason': reason},
      );
      await probeIsFreeAfterTheCall();
    });
  }
}
