// What a food holds is said before it is chosen as an answer (BUT-2483), so a
// food with an allergen is never listed as if it had none.

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/tagging/config/allergen_config.dart';
import 'package:butlery/services/tagging/food_allergens.dart';

import '../../../infrastructure/helpers/fake_household_meanings.dart';

void main() {
  test('names every allergen, and a group by what it holds', () {
    expect(
      FoodAllergens.of(food('sojasås', properties: {'soy', 'contains-gluten'})),
      ['gluten', 'soja'],
    );
    expect(FoodAllergens.of(food('mandel', properties: {'tree-nut'})), [
      'trädnötter',
    ]);
    expect(FoodAllergens.of(food('sambal oelek')), isEmpty);
  });

  test('no property an allergen rests on is left unsaid', () {
    for (final entry in AllergenConfig.all) {
      for (final property in entry.triggerProperties) {
        expect(
          FoodAllergens.of(food('x', properties: {property})),
          isNotEmpty,
          reason: property,
        );
      }
    }
  });

  test('says to read the package where a brand may hold more', () {
    expect(
      FoodAllergens.readPackage(food('margarin', id: 'margarine')),
      isTrue,
    );
    expect(
      FoodAllergens.readPackage(food('harissa', id: 'harissa')),
      isTrue,
    );
    // What makers add is already named, so nothing is left to read.
    expect(
      FoodAllergens.readPackage(
        food('harissa', id: 'harissa', properties: {'sulfites'}),
      ),
      isFalse,
    );
    expect(
      FoodAllergens.readPackage(food('skaldjurssås', properties: {'seafood'})),
      isTrue,
    );
    expect(
      FoodAllergens.readPackage(
        food('räkor', properties: {'seafood', 'crustacean'}),
      ),
      isFalse,
    );
  });
}
