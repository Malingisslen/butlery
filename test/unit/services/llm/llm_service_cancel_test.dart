/// BUT-2484: a cancelled import starts no new AI call.
library;

import 'package:butlery/core/circuit_breaker.dart';
import 'package:butlery/models/account/user_consent.dart';
import 'package:butlery/services/account/consent_service.dart';
import 'package:butlery/services/import/import_cancel.dart';
import 'package:butlery/services/import/import_rate_limiter.dart';
import 'package:butlery/services/import/models/rate_limit_models.dart';
import 'package:butlery/services/llm/llm_service.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_test/flutter_test.dart';

class _Limiter extends Fake implements ImportRateLimiter {
  int asked = 0;
  void Function()? onCheck;
  bool deny = false;

  @override
  Future<RateLimitResult> checkLimit(ImportOperation operation) async {
    asked++;
    onCheck?.call();
    if (deny) {
      return const RateLimitDenied(
        message: 'limit',
        retryAfter: Duration(minutes: 1),
        limitType: LimitType.perMinute,
        suggestedAction: FallbackAction.retryLater,
      );
    }
    return const RateLimitAllowed(
      remainingInWindow: 999,
      limitType: LimitType.perMinute,
    );
  }
}

class _Consent extends Fake implements ConsentService {
  @override
  Future<bool> hasConsent(ConsentPurpose purpose) async => true;
}

class _Functions extends Fake implements FirebaseFunctions {
  int asked = 0;

  @override
  HttpsCallable httpsCallable(String name, {HttpsCallableOptions? options}) {
    asked++;
    throw StateError('no server in this test');
  }
}

void main() {
  late _Limiter limiter;
  late _Functions functions;
  late LlmService service;

  setUp(() {
    limiter = _Limiter();
    functions = _Functions();
    service = LlmService(
      rateLimiter: limiter,
      consentService: _Consent(),
      functions: functions,
    );
  });

  test('a call asked for after the cancel reaches neither the limiter nor '
      'the server', () async {
    final cancel = ImportCancel()..cancel();

    final response = await cancel.run(
      () => service.structureRecipe(
        text: '2 dl mjöl och tre ägg i en bunke',
      ),
    );

    expect(response.success, isFalse);
    expect(limiter.asked, 0);
    expect(functions.asked, 0);
  });

  test('a cancel while the quota is checked stops the call', () async {
    final cancel = ImportCancel();
    limiter.onCheck = cancel.cancel;

    final response = await cancel.run(
      () => service.structureRecipe(
        text: '2 dl mjöl och tre ägg i en bunke',
      ),
    );

    expect(response.success, isFalse);
    expect(limiter.asked, 1);
    expect(functions.asked, 0);
  });

  for (final (name, stop) in [
    ('a cancel', (ImportCancel cancel) => limiter.onCheck = cancel.cancel),
    ('a quota refusal', (ImportCancel _) => limiter.deny = true),
  ]) {
    test('$name after the half-open probe gives the probe back', () async {
      final breaker = CircuitBreaker(
        failureThreshold: 1,
        resetTime: Duration.zero,
      )..recordFailure();
      service = LlmService(
        rateLimiter: limiter,
        consentService: _Consent(),
        functions: functions,
        backendBreaker: breaker,
      );
      final cancel = ImportCancel();
      stop(cancel);

      await cancel.run(
        () => service.structureRecipe(
          text: '2 dl mjöl och tre ägg i en bunke',
        ),
      );

      expect(limiter.asked, 1);
      expect(functions.asked, 0);
      expect(breaker.allowRequest(), isTrue);
    });
  }
}
