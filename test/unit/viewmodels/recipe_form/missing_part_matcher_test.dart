import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/viewmodels/recipe_form/missing_part_matcher.dart';

import '../../../infrastructure/factories/recipe_factory.dart';

/// Which own recipe could be the missing part: an equal title alone, else a
/// title that holds the name as a whole word.
void main() {
  const part = EmbeddedPart(
    heading: 'Vaniljkräm',
    sourceTitle: 'Vaniljkräm',
    status: EmbeddedPartStatus.missing,
  );
  final exact = RecipeFactory.build(id: 'a', title: ' vaniljkräm ');
  final longer = RecipeFactory.build(id: 'b', title: 'Mormors vaniljkräm');
  final compound = RecipeFactory.build(id: 'c', title: 'Vaniljkrämbullar');
  final dish = RecipeFactory.build(id: 'dish', title: 'Vaniljkräm');

  test('an equal title wins alone', () {
    expect(
      MissingPartMatcher.candidates(part, [longer, exact]).map((r) => r.id),
      ['a'],
    );
  });

  test('otherwise titles with the name as a whole word', () {
    expect(
      MissingPartMatcher.candidates(part, [longer, compound]).map((r) => r.id),
      ['b'],
    );
  });

  test('the dish itself is never offered', () {
    expect(
      MissingPartMatcher.candidates(part, [dish], dishId: 'dish'),
      isEmpty,
    );
  });

  group('a draft recipe without an id', () {
    final draft = RecipeFactory.build(id: '', title: 'Vaniljkräm');

    test('is offered when the dish has no id either', () {
      expect(
        MissingPartMatcher.candidates(part, [draft], dishId: ''),
        [same(draft)],
      );
    });

    test('is offered when the dish has an id', () {
      expect(
        MissingPartMatcher.candidates(part, [draft], dishId: 'dish'),
        [same(draft)],
      );
    });

    test('is offered when no dish is named', () {
      expect(MissingPartMatcher.candidates(part, [draft]), [same(draft)]);
    });
  });
}
