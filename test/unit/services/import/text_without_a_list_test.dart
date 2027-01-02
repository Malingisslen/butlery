/// A pasted text with no ingredient list is read out of its steps, where a food
/// no list knows can be missed, so the app never calls it free (BUT-2842).
/// The recipes are invented.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/import/text_import_strategy.dart';
import 'package:butlery/services/tagging/allergen_correction.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/tagging_service.dart';

import '../../../import_gate/tag_gate.dart';
import '../../../infrastructure/helpers/correction_reader.dart';

void main() {
  late TaggingService tagger;
  setUpAll(() async => tagger = (await buildTagger()).tagger);
  setUp(() => readRecipesAs(kViewerId));

  Future<Recipe> import(String text) async {
    final read = (await TextImportStrategy().import(text)).recipe!;
    return read.copyWith(tagResult: await tagger.generateTags(read));
  }

  Iterable<TriState> verdicts(Recipe recipe) => recipe
      .tagResult!
      .allergenStatus
      .keys
      .map((a) => AllergenVerdict.forAllergen(recipe, a).effective);

  const withoutList = {
    'Swedish sentences':
        'Vardagsgryta\n\nKoka 500 g potatis och 2 morötter i 20 minuter. '
        'Servera genast.',
    'not opening on the verb, no full stop':
        'Vardagsgryta\n\nFörst kokar du 500 g potatis och 2 morötter i 20 '
        'minuter',
    'English sentences':
        'Carrot soup\n\nBoil 500 g potatoes and 2 carrots for 20 minutes. '
        'Serve at once.',
    'numbered steps':
        'Vardagsgryta\n\nGör så här\n'
        '1. Koka 500 g potatis och 2 morötter i 20 minuter.\n'
        '2. Servera genast.',
  };

  for (final MapEntry(key: name, value: text) in withoutList.entries) {
    test('no list, never free: $name', () async {
      final recipe = await import(text);
      expect(recipe.ingredients, isNotEmpty);
      expect(recipe.core.embeddedParts, const [EmbeddedPart.unreadFood]);
      expect(verdicts(recipe), isNot(contains(TriState.free)));
    });
  }

  test('steps that gave no row are marked too', () async {
    final recipe = (await TextImportStrategy().import(
      'Gryta\n\nKoka potatis och morötter mjuka. Rör ner vitlök.',
    )).recipe!;
    expect(recipe.ingredients, isEmpty);
    expect(recipe.core.embeddedParts, const [EmbeddedPart.unreadFood]);
  });

  test('a food the steps put in is still told', () async {
    final recipe = await import(
      'Vardagsgryta\n\nKoka 500 g potatis i 20 minuter. '
      'Vispa ner 2 dl grädde och servera genast.',
    );
    expect(
      AllergenVerdict.forAllergen(recipe, 'mjölk').effective,
      TriState.contains,
    );
  });

  test("the person's own answer counts", () async {
    final recipe = (await import(withoutList.values.first))
        .copyWith(
          tagOverrides: const TagOverrides(
            allergenOverrides: {'mjölk': TriState.free},
          ),
        )
        .correctedBy();
    expect(
      AllergenVerdict.forAllergen(recipe, 'mjölk').effective,
      TriState.free,
    );
    expect(
      AllergenVerdict.forAllergen(recipe, 'ägg').effective,
      TriState.unknown,
    );
  });

  test('a food the app finds later stands beside the own answer', () async {
    final recipe = (await import(withoutList.values.first))
        .copyWith(
          tagOverrides: const TagOverrides(
            allergenOverrides: {'mjölk': TriState.free},
          ),
        )
        .correctedBy();
    expect(AllergenCorrection.of(recipe), isEmpty);

    final edited = recipe.copyWith(
      ingredients: [...recipe.ingredients, '2 dl grädde'],
    );
    expect(edited.core.embeddedParts, const [EmbeddedPart.unreadFood]);
    final later = edited.copyWith(tagResult: await tagger.generateTags(edited));
    expect(
      AllergenVerdict.forAllergen(later, 'mjölk').overrideHidesContains,
      isTrue,
    );
    expect(AllergenCorrection.of(later).map((c) => c.allergenKey), ['mjölk']);
  });

  const withList = {
    'under a heading':
        'Vardagsgryta\n\nIngredienser\n500 g potatis\n2 morötter\n\n'
        'Gör så här\nKoka potatisen i 20 minuter. Servera genast.',
    'with no heading':
        'Vardagsgryta\n\n500 g potatis\n2 morötter\n1 gul lök\n\n'
        'Koka potatisen i 20 minuter. Servera genast.',
    'with no amounts':
        'Vardagsgryta\n\nPotatis\nMorötter\nGul lök\n\n'
        'Koka potatisen i 20 minuter. Servera genast.',
  };

  for (final MapEntry(key: name, value: text) in withList.entries) {
    test('a list is read as before: $name', () async {
      final recipe = await import(text);
      expect(recipe.core.embeddedParts, isNull);
      expect(verdicts(recipe), contains(TriState.free));
    });
  }
}
