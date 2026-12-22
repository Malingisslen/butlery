/// BUT-2609: the server keeps no AI sample when the address it gets is
/// YouTube's. This pins the address as it leaves the phone, after the query
/// is stripped, for each call that can carry a video's text. The server's
/// answer to that exact value is in
/// functions/src/__tests__/youtube-sample-stop.test.ts.
library;

import 'package:butlery/models/account/user_consent.dart';
import 'package:butlery/services/account/consent_service.dart';
import 'package:butlery/services/import/import_rate_limiter.dart';
import 'package:butlery/services/import/llm/llm_enhancement_service.dart';
import 'package:butlery/services/import/models/import_result_v2.dart';
import 'package:butlery/services/import/models/rate_limit_models.dart';
import 'package:butlery/services/llm/llm_service.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_test/flutter_test.dart';

class _Limiter extends Fake implements ImportRateLimiter {
  @override
  Future<RateLimitResult> checkLimit(ImportOperation operation) async =>
      const RateLimitAllowed(
        remainingInWindow: 9,
        limitType: LimitType.perMinute,
      );

  @override
  Future<void> recordUsage(ImportOperation operation) async {}
}

class _Consent extends Fake implements ConsentService {
  @override
  Future<bool> hasConsent(ConsentPurpose purpose) async => true;
}

class _Result extends Fake
    implements HttpsCallableResult<Map<String, dynamic>> {
  @override
  Map<String, dynamic> get data => {'success': false, 'estimatedCost': 0.0};
}

class _Callable extends Fake implements HttpsCallable {
  _Callable(this.sent);

  final List<Map<Object?, Object?>> sent;

  @override
  Future<HttpsCallableResult<T>> call<T extends Object?>([
    Object? parameters,
  ]) async {
    sent.add(parameters! as Map);
    return _Result() as HttpsCallableResult<T>;
  }
}

class _Functions extends Fake implements FirebaseFunctions {
  final sent = <Map<Object?, Object?>>[];

  @override
  HttpsCallable httpsCallable(String name, {HttpsCallableOptions? options}) =>
      _Callable(sent);
}

void main() {
  test('every call about a video names YouTube to the server', () async {
    const url = 'https://www.youtube.com/watch?v=dQw4w9WgXcQ';
    final functions = _Functions();
    final service = LlmService(
      rateLimiter: _Limiter(),
      consentService: _Consent(),
      functions: functions,
    );
    final enhancement = LlmEnhancementService(
      llmService: service,
      rateLimiter: _Limiter(),
    );
    const text = 'Pasta med grädde och vitlök, koka ihop.';

    await enhancement.extractFromPageText(text, url);
    await service.parseIngredientLines(lines: ['2 dl grädde'], sourceUrl: url);
    await enhancement.enhance(
      const ImportPartial(
        partialData: {'title': 'Pasta', 'sourceUrl': url},
        confidence: 0.5,
        pipeline: 'website',
        tier: 3,
        missingFields: ['instructions'],
        extractedText: text,
      ),
    );

    expect(
      [for (final s in functions.sent) s['mode']],
      [
        'extract',
        'ingredientLines',
        'enhance',
      ],
    );
    for (final sent in functions.sent) {
      expect(sent['sourceUrl'], 'https://www.youtube.com/watch?#');
    }
  });
}
