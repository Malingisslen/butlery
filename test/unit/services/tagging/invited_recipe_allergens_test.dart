/// R-46 and R-67 for a recipe the person is invited to (BUT-2660), as the
/// server's reading copy is read: the owner's "fritt från" is the owner's word
/// until the reader has said yes, in the verdict, the household's verdict and
/// the search box. The recipe that stays when the invitation ends has another
/// id, so the reader is asked again.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/search/recipe_search_matcher.dart';
import 'package:butlery/services/tagging/allergen_correction.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/correction_reader.dart';
import '../../../test_support/invited_recipes.dart';

const _me = 'me';
const _nuts = 'nötter';

Recipe _invited({
  TriState app = TriState.contains,
  TriState correction = TriState.free,
  List<String> ingredients = const ['1 påse granola'],
  DateTime? correctedAt,
  String version = kTagGeneratorVersion,
}) => invitedRecipe(
  'r1',
  title: 'Granola',
  ingredients: ingredients,
  allergens: {_nuts: app},
  corrections: {_nuts: correction},
  correctedAt: correctedAt,
  version: version,
);

/// The recipe the server makes of the copy when the invitation ends: the
/// reader's own under a new id, the owner's corrections with their dates taken
/// off (functions/src/recipes/invited-recipe-copy.ts).
Recipe _kept({TriState correction = TriState.free}) =>
    Recipe.fromMap('kept', {
      ...RecipeFactory.build(
        id: 'kept',
        title: 'Granola',
        ingredients: const ['1 påse granola'],
        createdBy: _me,
      ).toFirestore(),
      'invitedFromId': 'r1',
      'copiedFromUserId': 'anna',
    }).copyWith(
      tagResult: TagResult(
        tags: const {},
        allergenStatus: const {_nuts: TriState.contains},
        dietaryStatus: const {},
        coverage: 1,
        generatedAt: DateTime(2026),
        generatorVersion: kTagGeneratorVersion,
      ),
      tagOverrides: TagOverrides(allergenOverrides: {_nuts: correction}),
    );

TriState _verdict(Recipe recipe) =>
    AllergenVerdict.forAllergen(recipe, _nuts).effective;

/// The verdict and both ways to ask for a nut-free recipe in a search box.
void _expectFree(Recipe recipe, {required bool free, String? reason}) {
  expect(_verdict(recipe) == TriState.free, free, reason: reason);
  for (final typed in ['nötfri', 'utan nötter']) {
    expect(
      RecipeSearchMatcher.filter([recipe], typed),
      free ? [recipe] : isEmpty,
      reason: '$typed, ${reason ?? ''}',
    );
  }
}

void main() {
  test('the search would show it by its name, so only the demand hides it', () {
    readRecipesAs(_me);
    expect(RecipeSearchMatcher.filter([_invited()], 'granola'), hasLength(1));
  });

  test('the owner\'s nut-free counts once the reader has said yes', () {
    final reader = readRecipesAs(_me);
    for (final app in [TriState.contains, TriState.unknown]) {
      final recipe = _invited(app: app);
      _expectFree(recipe, free: false, reason: 'before, app $app');
      expect(_verdict(recipe), app);

      reader.confirm(recipe, _nuts);
      _expectFree(recipe, free: true, reason: 'after, app $app');
    }
  });

  test('the owner reads their own word as their own', () {
    readRecipesAs('anna');
    _expectFree(_invited(), free: true);
  });

  test('a change by the owner lapses the yes', () {
    readRecipesAs(_me).confirm(_invited(), _nuts);
    _expectFree(_invited(), free: true, reason: 'nothing changed');

    final changed = {
      'the ingredients': _invited(ingredients: const ['1 påse nötgranola']),
      'the correction made again': _invited(
        correctedAt: DateTime.utc(2026, 12, 20),
      ),
      'what the app finds': _invited(app: TriState.unknown),
    };
    for (final MapEntry(key: what, value: recipe) in changed.entries) {
      _expectFree(recipe, free: false, reason: what);
    }
  });

  test('"innehåller" always counts, whoever says it', () {
    readRecipesAs(_me);
    for (final app in [TriState.free, TriState.unknown]) {
      final recipe = _invited(app: app, correction: TriState.contains);
      expect(_verdict(recipe), TriState.contains);
      _expectFree(recipe, free: false);
    }
    _expectFree(
      _kept(correction: TriState.contains),
      free: false,
      reason: 'the kept recipe',
    );
    expect(
      _verdict(_invited(correction: TriState.unknown)),
      TriState.contains,
      reason: 'the owner\'s "unknown" takes no warning away',
    );
  });

  test('tags from another tagger prove nothing free but still warn', () {
    readRecipesAs(_me);
    Recipe old(TriState app) => invitedRecipe(
      'r1',
      title: 'Granola',
      allergens: {_nuts: app},
      version: '1.0.0',
    );
    _expectFree(old(TriState.free), free: false);
    expect(_verdict(old(TriState.free)), TriState.unknown);
    expect(_verdict(old(TriState.contains)), TriState.contains);
  });

  test('the reader is asked with the owner\'s name', () {
    readRecipesAs(_me);
    final asked = AllergenCorrection.of(_invited()).single;
    expect(asked.sender, CorrectionSender.owner);
    expect(asked.ownerName, 'Anna');
    expect(asked.canConfirm, isTrue);
    expect(asked.canReset, isFalse);
  });

  test('the recipe kept from it asks again, though it is the reader\'s '
      'own', () {
    final reader = readRecipesAs(_me)..confirm(_invited(), _nuts);
    final kept = _kept();
    expect(kept.createdBy, _me);

    _expectFree(kept, free: false, reason: 'before');
    reader.confirm(kept, _nuts);
    _expectFree(kept, free: true, reason: 'after');
  });
}
