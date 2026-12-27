import 'package:butlery/services/analytics/usage_tally_service.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockFunctions extends Mock implements FirebaseFunctions {}

class _MockCallable extends Mock implements HttpsCallable {}

class _Result extends Fake implements HttpsCallableResult<void> {}

void main() {
  late _MockFunctions functions;
  late _MockCallable callable;

  setUp(() {
    functions = _MockFunctions();
    callable = _MockCallable();
    when(() => functions.httpsCallable(any())).thenReturn(callable);
    when(() => callable.call<void>(any())).thenAnswer((_) async => _Result());
  });

  UsageTallyService service(Future<bool> Function() hasConsent) =>
      UsageTallyService(functions: () => functions, hasConsent: hasConsent);

  test('sends the fixed question and the answer, and nothing else', () async {
    final tally = service(() async => true);
    for (final (answer, sent) in [
      (AllergyQuestionAnswer.yes, 'yes'),
      (AllergyQuestionAnswer.no, 'no'),
      (AllergyQuestionAnswer.none, 'none'),
    ]) {
      clearInteractions(callable);
      await tally.countAllergyQuestion(answer);
      expect(verify(() => callable.call<void>(captureAny())).captured, [
        {'question': 'allergyDoubt', 'answer': sent},
      ]);
    }
    verify(() => functions.httpsCallable('countUsage')).called(3);
  });

  test('sends nothing without consent to analytics', () async {
    await service(
      () async => false,
    ).countAllergyQuestion(AllergyQuestionAnswer.yes);
    verifyNever(() => functions.httpsCallable(any()));
  });

  test('an unreadable consent sends nothing and does not throw', () async {
    await service(
      () async => throw StateError('no'),
    ).countAllergyQuestion(AllergyQuestionAnswer.yes);
    verifyNever(() => functions.httpsCallable(any()));
  });

  test('a call that fails does not throw', () async {
    when(() => callable.call<void>(any())).thenThrow(
      FirebaseFunctionsException(message: 'offline', code: 'unavailable'),
    );
    await service(
      () async => true,
    ).countAllergyQuestion(AllergyQuestionAnswer.no);
    verify(() => callable.call<void>(any())).called(1);
  });
}
