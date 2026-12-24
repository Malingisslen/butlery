/// What the tagging pipeline reports about a phase in its structured log.
library;

import 'package:butlery/models/tagging/ingredient_lookup_result.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart';
import 'package:butlery/services/tagging/tagging_pipeline_runner.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../infrastructure/builders/recipe_builder.dart';

class _MockLookup extends Mock implements IngredientLookupService {}

void main() {
  /// The log entry of the lookup phase, run through [lookup].
  Future<Map<String, Object?>> logged(_MockLookup lookup) async {
    final run = await TaggingPipelineRunner(
      lookupService: lookup,
      generator: TagGenerator(),
    ).run(recipe: RecipeBuilder().build(), ingredients: ['zhoug']);
    return run.outcomes.single.toLogMap();
  }

  test('a phase that threw names the error class', () async {
    final lookup = _MockLookup();
    when(
      () => lookup.lookupFromRaw(
        any(),
        userId: any(named: 'userId'),
        meanings: any(named: 'meanings'),
      ),
    ).thenThrow(StateError('offline'));

    final entry = await logged(lookup);

    expect(entry['result'], 'error');
    expect(entry['error_class'], 'StateError');
  });

  test('a phase that went well carries no error class', () async {
    final lookup = _MockLookup();
    when(
      () => lookup.lookupFromRaw(
        any(),
        userId: any(named: 'userId'),
        meanings: any(named: 'meanings'),
      ),
    ).thenAnswer(
      (_) async => const IngredientLookupResult(
        matched: [],
        unmatched: ['zhoug'],
        coverage: 0,
      ),
    );

    final entry = await logged(lookup);

    expect(entry['result'], 'ok');
    expect(entry.containsKey('error_class'), isFalse);
  });
}
