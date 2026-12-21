/// Long imported steps are split into parts the recipe form saves
/// (helhetstest omgång 1: smittenkitchen and sallysbakingaddiction).
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/recipe_factory.dart';
import 'package:butlery/models/recipe/recipe_line_limits.dart';
import 'package:butlery/services/import/step_splitter.dart';

String sentence(int n, int length) {
  final body = 'Mening $n ${'x' * length}';
  return '${body.substring(0, length - 1)}.';
}

void main() {
  test('a long step is cut at sentence ends, whole sentences packed', () {
    final step = [
      for (var i = 0; i < 6; i++) sentence(i, 150),
    ].join(' ');
    expect(step.length, greaterThan(RecipeLineLimits.step));

    final parts = splitLongSteps([step]).steps;

    expect(parts, hasLength(2));
    expect(parts.join(' '), step);
    for (final p in parts) {
      expect(p.length, lessThanOrEqualTo(RecipeLineLimits.step));
      expect(p, endsWith('.'));
    }
  });

  test('a sentence end needs a capital letter after it', () {
    final step = '${'a' * 300}. ${'b' * 300}';
    final parts = splitLongSteps([step]).steps;

    // No capital after ". ": cut at the last space that fits instead.
    expect(parts, ['${'a' * 300}.', 'b' * 300]);
  });

  test('a step without sentence ends is cut at the last space that fits', () {
    final words = List.filled(130, 'ord1').join(' ');
    final parts = splitLongSteps([words]).steps;

    expect(parts.length, greaterThan(1));
    expect(parts.join(' '), words);
    for (final p in parts) {
      expect(p.length, lessThanOrEqualTo(RecipeLineLimits.step));
      expect(p, isNot(startsWith(' ')));
    }
  });

  test('a run with no space at all is cut at the limit', () {
    final run = 'x' * 1100;
    final parts = splitLongSteps([run]).steps;

    expect(parts.map((p) => p.length), [500, 500, 100]);
  });

  test('short steps are returned unchanged', () {
    const steps = ['Koka pastan.', 'Blanda allt.'];
    final split = splitLongSteps(steps);

    expect(split.steps, steps);
  });

  test('every part keeps its step heading', () {
    final long = [for (var i = 0; i < 4; i++) sentence(i, 200)].join(' ');
    final split = splitLongSteps(
      ['Kort.', long],
      sections: ['', 'Sås'],
    );

    expect(split.steps, hasLength(3));
    expect(split.sections, ['', 'Sås', 'Sås']);
  });

  test('a recipe keeps its headings aligned after the split', () {
    final long = [for (var i = 0; i < 4; i++) sentence(i, 200)].join(' ');
    final recipe = RecipeFactory.createPersonal(
      title: 't',
      description: '',
      ingredients: const ['1 ägg'],
      instructions: ['Kort.', long],
      mealType: 'Middag',
    ).copyWith(instructionSections: ['Deg', 'Sås']);

    final split = recipeWithStepsSplit(recipe);

    expect(split.instructions, hasLength(3));
    expect(split.core.alignedInstructionSections, ['Deg', 'Sås', 'Sås']);
  });
}
