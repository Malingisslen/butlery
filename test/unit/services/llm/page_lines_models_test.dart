/// The page-line contract with `structureRecipe` (`page-lines.ts`): what is
/// sent, what an answer is read as, and what a refusal means (BUT-2609).
library;

// FirebaseFunctionsException's constructor is @protected.
// ignore_for_file: invalid_use_of_protected_member

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/circuit_breaker.dart';
import 'package:butlery/models/account/user_consent.dart';
import 'package:butlery/services/account/consent_service.dart';
import 'package:butlery/services/import/import_rate_limiter.dart';
import 'package:butlery/services/import/models/rate_limit_models.dart';
import 'package:butlery/services/llm/llm_models.dart';
import 'package:butlery/services/llm/llm_service.dart';

class _Limiter extends Fake implements ImportRateLimiter {
  final checked = <LlmOperationType?>[];
  final recorded = <LlmOperationType?>[];

  @override
  Future<RateLimitResult> checkLimit(ImportOperation operation) async {
    checked.add(operation.llmType);
    return const RateLimitAllowed(
      remainingInWindow: 9,
      limitType: LimitType.perMinute,
    );
  }

  @override
  Future<void> recordUsage(ImportOperation operation) async =>
      recorded.add(operation.llmType);
}

class _Consent extends Fake implements ConsentService {
  @override
  Future<bool> hasConsent(ConsentPurpose purpose) async => true;
}

class _Result<T> extends Fake implements HttpsCallableResult<T> {
  _Result(this.data);

  @override
  final T data;
}

class _Functions extends Fake implements FirebaseFunctions {
  final callable = _Callable();
  Map<String, dynamic>? get sent => callable.sent;

  @override
  HttpsCallable httpsCallable(String name, {HttpsCallableOptions? options}) =>
      callable;
}

class _Callable extends Fake implements HttpsCallable {
  Map<String, dynamic>? sent;
  Object? answer;

  @override
  Future<HttpsCallableResult<T>> call<T extends Object?>([
    Object? parameters,
  ]) async {
    sent = Map<String, dynamic>.from(parameters! as Map);
    final answer = this.answer!;
    if (answer is Exception) throw answer;
    return _Result<T>(answer as T);
  }
}

const _lines = ['Plättar', '3 ägg, 6 dl mjölk', '3 dl vetemjöl', 'Stek.'];

const _answer = <String, dynamic>{
  'success': true,
  'estimatedCost': 0.002,
  'promptVersion': 'lines-1.0.0',
  'pageLines': {
    'title': [0],
    'portions': {'line': 0, 'count': 4},
    'yieldLine': null,
    'minutes': {
      'lines': [3],
      'count': 20,
    },
    'groups': [
      {
        'head': null,
        'rows': [
          {
            'lines': [1],
            'quotes': [
              {
                'text': '3 ägg',
                'lines': [1],
              },
              {'text': '5 dl grädde', 'lines': <int>[]},
            ],
          },
          {
            'lines': [2],
          },
        ],
      },
    ],
    'steps': [
      {
        'head': 2,
        'lines': [3],
      },
    ],
    'unplacedIngredients': 1,
  },
};

void main() {
  group('PageLinesResponse.fromJson', () {
    PageLinesResponse read(Map<String, dynamic> json) =>
        PageLinesResponse.fromJson(json, lineCount: _lines.length);

    test('reads the server\'s answer', () {
      final recipe = read(_answer).recipe!;

      expect(read(_answer).success, isTrue);
      expect(recipe.title, [0]);
      expect(recipe.portions, 4);
      expect(recipe.minutes, 20);
      expect(recipe.unplacedIngredients, 1);
      expect(read(_answer).commentsOmitted, isFalse);
      expect(
        read({..._answer, 'commentsOmitted': true}).commentsOmitted,
        isTrue,
      );
      expect(recipe.steps.single.lines, [3]);
      expect(recipe.steps.single.head, 2);
      final rows = recipe.groups.single.rows;
      expect(rows.first.quotes.map((q) => (q.text, q.lines.length)), [
        ('3 ägg', 1),
        ('5 dl grädde', 0),
      ]);
      expect(rows.last.quotes, isEmpty);
    });

    test('a row that points outside the page counts as an ingredient not '
        'placed', () {
      final recipe = read({
        ..._answer,
        'pageLines': {
          'groups': [
            {
              'head': 99,
              'rows': [
                {
                  'lines': [2],
                },
                {
                  'lines': [99],
                },
              ],
            },
          ],
        },
      }).recipe!;

      expect(recipe.groups.single.head, isNull);
      expect(recipe.groups.single.rows, hasLength(1));
      expect(recipe.unplacedIngredients, 1);
    });

    test('an answer without this shape is no success', () {
      expect(read({'success': true, 'estimatedCost': 0.01}).success, isFalse);
      expect(
        read({
          'success': true,
          'ingredients': [
            {'name': 'ägg'},
          ],
        }).success,
        isFalse,
      );
    });

    test('a verdict it does not know counts as the recipe\'s', () {
      final response = read({
        'success': true,
        'skippedLines': [
          {'line': 1, 'kind': 'other'},
          {'line': 2, 'kind': 'duplicate'},
          {'line': 3, 'kind': 'något nytt'},
        ],
      });

      expect(response.skipped, {
        1: SkippedKind.other,
        2: SkippedKind.duplicate,
        3: SkippedKind.recipe,
      });
    });
  });

  group('PageLinesRequest.fits', () {
    test('holds to the server\'s limits', () {
      expect(PageLinesRequest.fits(_lines), isTrue);
      expect(PageLinesRequest.fits(const []), isFalse);
      expect(PageLinesRequest.fits(const ['kort']), isFalse);
      expect(PageLinesRequest.fits(List.filled(3001, 'abc')), isFalse);
      expect(PageLinesRequest.fits(['a' * 10001]), isFalse);
      // "0|" and the text, and a line break between rows.
      expect(PageLinesRequest.fits(['a' * 9998, 'b' * 9998]), isTrue);
      expect(PageLinesRequest.fits(List.filled(5, 'a' * 8997)), isTrue);
      expect(PageLinesRequest.fits(List.filled(5, 'a' * 8998)), isFalse);
    });
  });

  group('LlmService.askAboutPageLines', () {
    late _Limiter limiter;
    late _Functions functions;
    late CircuitBreaker breaker;
    late LlmService service;

    const first = PageLinesRequest(
      lines: _lines,
      pageTitle: 'Plättar',
      sourceUrl: 'https://plattar.example/recept',
    );
    const second = PageLinesRequest.skipped(
      lines: _lines,
      pageTitle: 'Plättar',
      sourceUrl: 'https://plattar.example/recept',
      chosen: [2],
      asked: [1],
    );

    setUp(() {
      limiter = _Limiter();
      functions = _Functions()..callable.answer = _answer;
      breaker = CircuitBreaker(failureThreshold: 1);
      service = LlmService(
        rateLimiter: limiter,
        consentService: _Consent(),
        functions: functions,
        backendBreaker: breaker,
      );
    });

    test('sends the page\'s lines and counts one AI reading', () async {
      final response = await service.askAboutPageLines(first);

      expect(response.recipe, isNotNull);
      expect(functions.sent!['mode'], 'pageLines');
      expect(functions.sent!['lines'], _lines);
      expect(functions.sent!['pageTitle'], 'Plättar');
      expect(functions.sent!.containsKey('askedLines'), isFalse);
      expect(limiter.recorded, [LlmOperationType.fullExtraction]);
    });

    test('the second question says which lines were taken and left', () async {
      functions.callable.answer = <String, dynamic>{
        'success': true,
        'estimatedCost': 0.001,
        'skippedLines': [
          {'line': 1, 'kind': 'recipe'},
        ],
      };

      final response = await service.askAboutPageLines(second);

      expect(response.skipped, {1: SkippedKind.recipe});
      expect(functions.sent!['mode'], 'skippedLines');
      expect(functions.sent!['chosenLines'], [2]);
      expect(functions.sent!['askedLines'], [1]);
      expect(limiter.checked, [LlmOperationType.skippedLines]);
    });

    test('a page the server finds too long is no failure of the '
        'service', () async {
      functions.callable.answer = FirebaseFunctionsException(
        code: 'invalid-argument',
        message: 'Sidans rader kan inte läsas.',
        details: const {'reason': 'page_too_long'},
      );

      for (var i = 0; i < 3; i++) {
        await expectLater(
          service.askAboutPageLines(first),
          throwsA(
            isA<LlmException>()
                .having((e) => e.code, 'code', LlmException.pageRefusedCode)
                .having((e) => e.isRefusal, 'isRefusal', isTrue),
          ),
        );
      }
      expect(limiter.recorded, isEmpty);
    });
  });
}
