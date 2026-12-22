/// BUT-2625: `ImportManager` lets AI read a pasted text once, and only when
/// the rules found no ingredients in it.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/import_event.dart';
import 'package:butlery/services/import/import_links.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/import/import_rate_limiter.dart';
import 'package:butlery/services/import/import_strategy.dart';
import 'package:butlery/services/import/models/ai_not_read.dart';
import 'package:butlery/services/import/models/import_result_v2.dart';
import 'package:butlery/services/import/models/rate_limit_models.dart';
import 'package:butlery/services/import/text_import_strategy.dart';
import 'package:butlery/services/parsing/parse_event_logger.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';

class _SpyParseEventLogger extends ParseEventLogger {
  final List<ImportEvent> events = [];

  @override
  void log(ImportEvent event) => events.add(event);
}

class _Strategy extends ImportStrategy {
  _Strategy(this.answer, {this.name = 'Text Import'});
  final ImportResult Function() answer;
  final String name;
  final List<String> inputs = [];
  final List<bool> skippedLlm = [];

  @override
  String get strategyName => name;
  @override
  bool canHandle(String input) => true;
  @override
  bool validateInput(String input) => true;
  @override
  String get inputExample => '';
  @override
  String get description => '';

  @override
  Future<ImportResult> import(
    String input, {
    Map<String, dynamic>? options,
  }) async {
    inputs.add(input);
    skippedLlm.add(options?['skipLlm'] == true);
    return answer();
  }
}

class _DenyingLimiter extends Fake implements ImportRateLimiter {
  @override
  Future<RateLimitResult> checkLimit(ImportOperation operation) async =>
      const RateLimitDenied(
        message: 'nej',
        retryAfter: Duration(minutes: 1),
        limitType: LimitType.perMinute,
        suggestedAction: FallbackAction.retryLater,
      );
}

const _use = {'usedLlm': true, 'llmCost': 0.001};

Recipe _recipe(String id, List<String> ingredients) => RecipeFactory.build(
  id: id,
  title: id,
  ingredients: ingredients,
  instructions: ['Rör ihop.'],
);

void main() {
  late _SpyParseEventLogger spy;
  late _Strategy ai;

  setUpAll(() async => BaseUnitTest.setupUnit());

  setUp(() {
    spy = _SpyParseEventLogger();
    ai = _Strategy(
      () => ImportResult.success(
        _recipe('ai', ['200 g räkor']),
        metadata: _use,
      ),
      name: 'Text Import AI',
    );
  });

  tearDown(() async {
    BaseUnitTest.resetMocks();
    await TestServiceLocator.reset();
  });

  tearDownAll(() async => BaseUnitTest.teardownUnit());

  ImportManager manager(ImportStrategy rules) => ImportManager.withStrategies(
    MockPersonalRecipeOperations(),
    [rules],
    eventLogger: spy,
    pastedTextAi: ai,
  );

  _Strategy rules(List<String> ingredients) =>
      _Strategy(() => ImportResult.success(_recipe('rules', ingredients)));

  const paste = 'Räksallad som mormor gjorde den, med dill och majonnäs';

  test('no ingredients by the rules: the AI recipe is the answer, measured '
      'once as a text import that used AI', () async {
    final r = await manager(
      rules(const []),
    ).autoParseMulti(paste, aiWhenNoIngredients: true);

    expect(ai.inputs, [paste]);
    expect(r.successfulRecipes.single.title, 'ai');
    expect(r.results.single.isSuccess, isTrue);
    final event = spy.events.single;
    expect(event.strategy, 'text');
    expect(event.outcome, 'recipe');
    expect(event.usedLlm, isTrue);
    expect(event.estimatedCostUsd, 0.001);
  });

  test('blank ingredient lines count as none', () async {
    await manager(
      rules(const ['  ']),
    ).autoParseMulti(paste, aiWhenNoIngredients: true);

    expect(ai.inputs, hasLength(1));
  });

  test('text the rules cannot read at all goes to AI too', () async {
    final r = await manager(
      TextImportStrategy(),
    ).autoParseMulti('Fin dag i dag, tycker jag', aiWhenNoIngredients: true);

    expect(r.successfulRecipes.single.title, 'ai');
    expect(r.errors, isEmpty);
  });

  test('AI is not asked when the rules found an ingredient', () async {
    final r = await manager(
      rules(const ['3 ägg']),
    ).autoParseMulti(paste, aiWhenNoIngredients: true);

    expect(ai.inputs, isEmpty);
    expect(r.successfulRecipes.single.title, 'rules');
  });

  test('AI is not asked by a caller that did not ask for it, as the photo '
      'import does not', () async {
    final m = manager(rules(const []));

    await m.autoParseMulti(paste);
    await m.autoParseMulti(paste, channel: ImportChannel.photo, reflow: true);
    await m.autoImport(paste);

    expect(ai.inputs, isEmpty);
  });

  test('AI is not asked about a lone link, but about text that opens with '
      'one', () async {
    final m = manager(rules(const []));

    await m.autoParseMulti('https://ica.se/recept', aiWhenNoIngredients: true);
    expect(ai.inputs, isEmpty);

    await m.autoParseMulti(
      'https://ica.se/recept $paste',
      aiWhenNoIngredients: true,
    );
    expect(ai.inputs, hasLength(1));
  });

  test('AI is not asked again when the reading already used it', () async {
    await manager(
      _Strategy(
        () => ImportResult.success(_recipe('r', const []), metadata: _use),
      ),
    ).autoParseMulti(paste, aiWhenNoIngredients: true);

    expect(ai.inputs, isEmpty);
  });

  test(
    'AI is not asked again when an earlier strategy paid for a call and '
    'failed, as the link reading of text that opens with a link can',
    () async {
      const linked = 'https://ica.se/recept $paste';
      for (final preferred in [false, true]) {
        final link = _Strategy(
          () => ImportResult.failure('nej', metadata: _use),
          name: 'URL Import',
        );
        final text = rules(const []);
        ImportManager both() => ImportManager.withStrategies(
          MockPersonalRecipeOperations(),
          preferred ? [text] : [link, text],
          eventLogger: spy,
          pastedTextAi: ai,
        );
        final first = preferred ? link : null;

        final batch = await both().autoParseMulti(
          linked,
          preferredStrategy: first,
          aiWhenNoIngredients: true,
        );
        final single = await both().autoImport(
          linked,
          preferredStrategy: first,
          aiWhenNoIngredients: true,
        );

        expect(ai.inputs, isEmpty);
        expect(batch.successfulRecipes.single.title, 'rules');
        expect(single.recipe?.title, 'rules');
        expect(link.skippedLlm, [false, false]);
        expect(text.skippedLlm, [true, true]);
        for (final event in spy.events) {
          expect(event.usedLlm, isTrue);
          expect(event.estimatedCostUsd, 0.001);
        }
      }
    },
  );

  test(
    'several recipes in one paste are left as the rules read them',
    () async {
      const page = '''
Pannkakor
Ingredienser:
3 dl vetemjöl
2 ägg
Gör så här:
Vispa ihop smeten och stek i smör.

Våfflor
Ingredienser:
4 dl vetemjöl
3 dl grädde
Gör så här:
Grädda i våffeljärn tills gyllene.''';

      final r = await manager(
        rules(const []),
      ).autoParseMulti(page, aiWhenNoIngredients: true);

      expect(r.results, hasLength(2));
      expect(ai.inputs, isEmpty);
    },
  );

  test('when AI finds nothing the rules\' result stands, with the cost on the '
      'event', () async {
    for (final answer in [
      () => ImportResult.failure('nej', metadata: _use),
      () => ImportResult.success(_recipe('ai', const []), metadata: _use),
    ]) {
      ai = _Strategy(answer);
      spy.events.clear();

      final r = await manager(
        rules(const []),
      ).autoParseMulti(paste, aiWhenNoIngredients: true);

      expect(ai.inputs, hasLength(1));
      expect(r.successfulRecipes.single.title, 'rules');
      expect(spy.events.single.usedLlm, isTrue);
      expect(spy.events.single.estimatedCostUsd, 0.001);
    }
  });

  test(
    'when AI was not reached the result is exactly the rules\' own',
    () async {
      ai = _Strategy(() => ImportResult.failure('AI was not asked'));
      final m = manager(TextImportStrategy());
      const unreadable = 'Fin dag i dag, tycker jag';

      final today = await m.autoParseMulti(unreadable);
      final r = await m.autoParseMulti(unreadable, aiWhenNoIngredients: true);

      expect(r.successfulRecipes, isEmpty);
      expect(r.errors, today.errors);
      expect(r.results.single.errorCode, today.results.single.errorCode);
      expect(spy.events.last.usedLlm, isFalse);
    },
  );

  group('a text AI did not read says why', () {
    ImportResult refused() => ImportResult.failure(
      'AI was not asked',
      metadata: AiNotRead.consentMissing.asMetadata,
    );

    test('beside what the rules found, on both paste screens', () async {
      ai = _Strategy(refused);
      final m = manager(rules(const []));

      final batch = await m.autoParseMulti(paste, aiWhenNoIngredients: true);
      expect(batch.results.single.aiNotRead, AiNotRead.consentMissing);
      expect(batch.successfulRecipes.single.title, 'rules');

      final one = await m.autoImport(paste, aiWhenNoIngredients: true);
      expect(one.aiNotRead, AiNotRead.consentMissing);
      expect(one.withoutAiNotRead().aiNotRead, isNull);
      expect(one.withoutAiNotRead().recipe?.title, 'rules');

      // A call that timed out may be paid for and still have read nothing.
      ai = _Strategy(
        () => ImportResult.failure(
          'nej',
          metadata: {'usedLlm': true, ...AiNotRead.unavailable.asMetadata},
        ),
      );
      final slow = await manager(
        rules(const []),
      ).autoImport(paste, aiWhenNoIngredients: true);
      expect(slow.aiNotRead, AiNotRead.unavailable);
      expect(slow.metadata?['usedLlm'], isTrue);
    });

    test(
      'also when a later strategy ends the import, but not on a recipe',
      () async {
        ImportManager after(ImportResult Function() last) =>
            ImportManager.withStrategies(
              MockPersonalRecipeOperations(),
              [
                _Strategy(refused, name: 'URL Import'),
                _Strategy(last),
              ],
              eventLogger: spy,
            );
        const link = 'https://exempel.se/pasta';

        expect(
          (await after(
            // Kept over the first failure, which carries the reason.
            () => ImportResult.failure(
              'nej',
              errorCode: ImportErrorCode.noRecipeContent,
            ),
          ).autoImport(link)).aiNotRead,
          AiNotRead.consentMissing,
        );
        expect(
          (await after(
            () => ImportResult.assistance(extractedText: 'text'),
          ).autoImport(link)).aiNotRead,
          AiNotRead.consentMissing,
        );
        expect(
          (await after(
            () => ImportResult.success(_recipe('r', ['3 ägg'])),
          ).autoImport(link)).aiNotRead,
          isNull,
        );
      },
    );
  });

  group('one recipe through autoImport, as Smart import does', () {
    test('no ingredients by the rules: the AI recipe is the answer, measured '
        'once', () async {
      final r = await manager(
        rules(const []),
      ).autoImport(paste, aiWhenNoIngredients: true);

      expect(ai.inputs, [paste]);
      expect(r.recipe?.title, 'ai');
      expect(spy.events.single.strategy, 'text');
      expect(spy.events.single.usedLlm, isTrue);
    });

    test(
      'AI finding nothing leaves the rules\' result, with the cost',
      () async {
        ai = _Strategy(() => ImportResult.failure('nej', metadata: _use));

        final r = await manager(
          rules(const []),
        ).autoImport(paste, aiWhenNoIngredients: true);

        expect(r.recipe?.title, 'rules');
        expect(spy.events.single.estimatedCostUsd, 0.001);
      },
    );

    test('AI is not asked when the import was refused, needs the user\'s '
        'help, or already found ingredients', () async {
      final denied = ImportManager.withStrategies(
        MockPersonalRecipeOperations(),
        [rules(const [])],
        eventLogger: spy,
        pastedTextAi: ai,
        links: ImportLinks(rateLimiter: _DenyingLimiter.new),
      );
      final r = await denied.autoImport(paste, aiWhenNoIngredients: true);
      expect(r.rateLimitDenied, isNotNull);

      await manager(
        _Strategy(() => ImportResult.assistance(extractedText: 'text')),
      ).autoImport(paste, aiWhenNoIngredients: true);
      await manager(
        rules(const ['3 ägg']),
      ).autoImport(paste, aiWhenNoIngredients: true);

      expect(ai.inputs, isEmpty);
    });
  });
}
