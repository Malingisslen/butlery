// What "Om receptet" says a status rests on (BUT-2483).

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/choice_display.dart';
import 'package:butlery/models/tagging/household_tag_result.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/household_answers.dart';
import 'package:butlery/services/tagging/household_meaning_key.dart';
import 'package:butlery/services/tagging/status_basis.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/correction_reader.dart';
import '../../../infrastructure/helpers/fake_household_meanings.dart';

const _allergen = ChoiceKeyKind.allergen;
const _diet = ChoiceKeyKind.diet;
const _line = '1 msk sambal badjak';

void main() {
  final sambal = food('sambal oelek');
  final key = HouseholdMeaningKey.of(_line)!;
  late FakeHouseholdMeanings meanings;

  setUp(() {
    readRecipesAs(kViewerId);
    meanings = FakeHouseholdMeanings(unknown: {'sambal badjak'});
    meanings.answers[key] = sambal;
    HouseholdAnswers.readAs(meanings);
    addTearDown(() => HouseholdAnswers.readAs(null));
  });

  Recipe recipe({TagOverrides? overrides}) =>
      RecipeFactory.build(
        id: 'r1',
        title: 'Nasi goreng',
        ingredients: ['3 dl jasminris', _line],
      ).copyWith(
        tagResult: TagResult(
          tags: const {},
          allergenStatus: const {
            'gluten': TriState.contains,
            'mjölk': TriState.unknown,
          },
          dietaryStatus: const {'vegansk': TriState.unknown},
          coverage: 0.5,
          unknownIngredients: const ['sambal badjak'],
          generatedAt: DateTime(2026),
          generatorVersion: kTagGeneratorVersion,
          household: HouseholdTagResult(
            answers: {key: HouseholdMeaningKey.stamp(sambal)},
            coverage: 1,
            allergenStatus: const {
              'gluten': TriState.contains,
              'mjölk': TriState.free,
            },
            dietaryStatus: const {'vegansk': TriState.free},
          ),
        ),
        tagOverrides: overrides,
      );

  test('a status the household\'s answer settled names the food', () {
    for (final (kind, name) in [(_allergen, 'mjölk'), (_diet, 'vegansk')]) {
      final basis = StatusBasis.of(recipe(), kind, name);
      expect(
        basis,
        isA<FromHousehold>().having((b) => b.foods, 'foods', ['sambal badjak']),
        reason: name,
      );
    }
  });

  test('one the app settled by itself rests on nothing more', () {
    expect(StatusBasis.of(recipe(), _allergen, 'gluten'), isNull);
  });

  test('an answer the household has changed since is not named', () {
    meanings.answers[key] = food('sojasås', properties: {'soy'});
    expect(StatusBasis.of(recipe(), _allergen, 'mjölk'), isNull);
  });

  test('the reader\'s own correction says what the app thinks', () {
    final corrected = recipe(
      overrides: const TagOverrides(
        allergenOverrides: {'gluten': TriState.free},
        dietaryOverrides: {'vegansk': TriState.contains},
      ),
    ).correctedBy();
    expect(
      StatusBasis.of(corrected, _allergen, 'gluten'),
      isA<ChangedByViewer>().having((b) => b.app, 'app', TriState.contains),
    );
    expect(
      StatusBasis.of(corrected, _diet, 'vegansk'),
      isA<ChangedByViewer>().having((b) => b.app, 'app', TriState.free),
    );
  });

  test('someone else\'s correction is not called the reader\'s', () {
    final corrected = recipe(
      overrides: const TagOverrides(
        allergenOverrides: {'mjölk': TriState.contains},
      ),
    ).correctedBy('owner');
    expect(StatusBasis.of(corrected, _allergen, 'mjölk'), isNull);
  });
}
