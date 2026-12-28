/// BUT-2758: "white" and "unsweetened" are registry names of egg white and
/// evaporated milk, and on English rows they mostly describe another food. So
/// do "plain" and an amount after a plant milk. Run over the committed registry snapshot, the real lookup and the real tagger.
library;

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../infrastructure/helpers/registry_snapshot.dart';

void main() {
  late IngredientLookupService lookup;

  setUpAll(() async {
    lookup = IngredientLookupService(
      ingredientRepository: await registrySnapshot(),
      userIngredientRepository: NoUserIngredients(),
    );
  });

  Future<TagResult> tagsOf(List<String> rows) async =>
      TagGenerator(firebaseConfig: null).generate(
        ingredients: await lookup.lookupFromRaw(rows),
        recipe: Recipe.personal(
          title: 'Curry',
          description: '',
          ingredients: rows,
          instructions: const ['Mix.'],
          mealType: 'middag',
        ),
      );

  group('a description after another food warns for nothing', () {
    for (final (row, keys) in [
      ('1 Medium Onion (White, Yellow or Brown, Chopped)', ['ägg']),
      ('1 onion, white', ['ägg']),
      ('onions (white)', ['ägg']),
      ('1 onion, white or yellow', ['ägg']),
      ('1 cup sugar (white)', ['ägg']),
      (
        '14 ounces Canned Coconut Milk ((1 can, 400ml) Full Fat, Unsweetened)',
        ['mjölk', 'laktos'],
      ),
      ('coconut milk, unsweetened', ['mjölk', 'laktos']),
      ('soy milk (unsweetened)', ['mjölk', 'laktos']),
      ('coconut milk (400ml)', ['mjölk', 'laktos', 'gluten']),
      ('1 can coconut milk (400ml)', ['mjölk', 'laktos']),
      ('2 cans full fat coconut milk (400ml)', ['mjölk', 'laktos']),
      ('soy milk, plain', ['mjölk', 'laktos', 'gluten']),
      ('1 1/2 cups soy milk, plain', ['mjölk', 'laktos']),
      ('soy milk, vanilla', ['mjölk', 'laktos', 'gluten']),
      ('1 cup soy milk, vanilla', ['mjölk', 'laktos']),
      ('soy milk (vanilla)', ['mjölk', 'laktos']),
      ('coconut milk, vanilla', ['mjölk', 'laktos', 'gluten']),
      ('oat milk, vanilla', ['mjölk', 'laktos']),
      ('oat milk (plain, unsweetened)', ['mjölk', 'laktos']),
      ('1 white or yellow onion', ['ägg', 'gluten']),
      ('1 large white or red onion, chopped', ['ägg']),
      ('½ white or yellow onion, diced', ['ägg']),
      ('2 cups white or brown onions (300g)', ['ägg']),
      ('1 white, yellow or red onion', ['ägg', 'gluten']),
      ('1 white, yellow or red onion, chopped', ['ägg']),
      ('2 white, yellow or red onions', ['ägg']),
    ]) {
      test('$row is unknown, not free', () async {
        final tags = await tagsOf([row]);
        for (final key in keys) {
          expect(tags.allergenStatus[key], TriState.unknown, reason: key);
        }
        expect(tags.dietaryStatus['vegansk'], isNot(TriState.free));
      });
    }
  });

  group('the food itself still warns', () {
    for (final (row, key) in [
      ('soy milk, plain', 'soja'),
      ('soy milk, vanilla', 'soja'),
      ('soy milk (400ml)', 'soja'),
      ('oat milk, plain', 'gluten'),
      ('oat milk, vanilla', 'gluten'),
      ('almond milk, vanilla', 'trädnötter'),
      ('1 white or yellow cheese', 'mjölk'),
      ('1 cup white or red wine', 'sulfiter'),
      ('white or dark chocolate', 'mjölk'),
      ('white or dark chocolate', 'laktos'),
      ('100 g white or dark chocolate', 'laktos'),
      ('200g white or dark chocolate, chopped', 'mjölk'),
      ('white or dark chocolate chips', 'mjölk'),
    ]) {
      test('$row holds $key', () async {
        final tags = await tagsOf([row]);
        expect(tags.allergenStatus[key], TriState.contains);
      });
    }
  });

  group('egg still warns', () {
    for (final row in [
      'egg white or yolk',
      '1 white or yolk',
      '1 white or 2 yolks',
      '1 white or yellow yolk',
      '1 white or brown egg',
      '2 whites or yellow onion',
      '1 egg white or yellow onion',
      '1 beaten white or yellow onion',
      '1 white or yellow onion, 1 egg',
      '1 egg white, yellow or red onion',
      '1 white, yellow or red egg',
      '1 white, yellow or red onion, 1 egg',
      '1 white or dark egg',
      '1 egg white and dark chocolate',
      'egg white and dark chocolate',
      '1 egg white or dark chocolate',
      '1 egg white / milk chocolate',
      '1 beaten white and dark chocolate',
      '1 beaten white or dark chocolate',
      '1 large white or dark chocolate',
      '1 white or yellow onion, separated',
      '1 white or yellow onion, whites',
      '1 white or yellow onion with egg',
      '1 white or yellow onion or egg',
      'egg or 1 white or yellow onion',
      '3 whites',
      '3 whites, beaten',
      '1 white',
      '1 large white',
      '3 large (white)',
      '1 extra-large, white',
      '2 separated (white)',
      '2 egg whites',
      '2 egg whites (white only)',
      'egg, separated (white)',
      '1 egg (white)',
      'egg (white and yolk)',
      '1 yolk, white',
      '1 egg yolk, 1 white',
      'sugar, 1 white',
      'sugar, white (30 g)',
      'sugar (1 large, white)',
      'sugar, white, beaten',
      'sugar (white of one egg)',
      'sugar, whites of 2 eggs',
      '1 onion (white, egg)',
      'onion and egg, white',
      'royal icing (white)',
      'albumen (white)',
      '2 äggvitor',
    ]) {
      test(row, () async {
        final tags = await tagsOf([row]);
        expect(tags.allergenStatus['ägg'], TriState.contains);
      });
    }
  });

  group('milk still warns', () {
    for (final row in [
      'coconut milk, milk',
      'coconut milk (milk)',
      'coconut milk (400ml, milk)',
      'coconut milk (400ml), milk',
      'soy milk or milk',
      'soy milk, plain, or milk',
      'milk or soy milk, plain',
      'dill sauce or soy milk, plain',
      'dill sauce and coconut milk, plain',
      'milk (400ml)',
      'milk, plain',
      'milk, vanilla',
      'soy milk, vanilla yogurt',
      'yogurt, plain',
      'buttermilk (400ml)',
      'goat milk (400ml)',
      'evaporated milk (400ml)',
      'fish balls (400g)',
      'milk (unsweetened)',
      'evaporated milk',
      'evaporated milk (400ml, unsweetened)',
      'coffee, unsweetened evaporated milk',
      'coffee (unsweetened milk)',
      'coffee, milk, unsweetened',
      'coconut milk or milk (unsweetened)',
      'coconut milk (evaporated, unsweetened)',
      'whipped cream, unsweetened',
      'yogurt, unsweetened',
    ]) {
      test(row, () async {
        final tags = await tagsOf([row]);
        expect(tags.allergenStatus['mjölk'], TriState.contains);
      });
    }
  });

  group('a row that would lose any other warning reads as before', () {
    for (final (row, keys) in [
      (
        'vegetarian meatballs, white',
        ['ägg', 'mjölk', 'laktos', 'gluten', 'kött', 'fläsk', 'nötkött'],
      ),
      ('pizza seasoning, white', ['ägg', 'mjölk', 'laktos']),
      ('instant noodles (unsweetened)', ['mjölk', 'laktos', 'sulfiter']),
      ('instant oats (unsweetened)', ['mjölk', 'laktos', 'sulfiter']),
      ('instant dry yeast (unsweetened)', ['mjölk', 'laktos', 'sulfiter']),
    ]) {
      test(row, () async {
        final tags = await tagsOf([row]);
        expect(
          tags.allergenStatus.entries
              .where((e) => e.value == TriState.contains)
              .map((e) => e.key),
          containsAll(keys),
        );
      });
    }
  });

  test('another row with egg or milk still warns for the recipe', () async {
    final tags = await tagsOf([
      '1 onion (white)',
      '2 egg whites',
      'coconut milk (unsweetened)',
      '1 dl milk',
    ]);
    expect(tags.allergenStatus['ägg'], TriState.contains);
    expect(tags.allergenStatus['mjölk'], TriState.contains);
  });

  test('a row that was known free stays so', () async {
    final tags = await tagsOf(['tea, unsweetened']);
    expect(tags.allergenStatus['mjölk'], TriState.free);
  });

  test('a food that holds milk itself keeps what it was free of', () async {
    final tags = await tagsOf(['milk (unsweetened)']);
    expect(tags.allergenStatus['ägg'], TriState.free);
    expect(tags.allergenStatus['gluten'], TriState.free);
  });

  test(
    'white or dark chocolate drops the false egg warning and keeps dairy',
    () async {
      for (final row in [
        'white or dark chocolate',
        '100 g white or dark chocolate',
        '200g white or dark chocolate, chopped',
        'white or dark chocolate chips',
      ]) {
        final tags = await tagsOf([row]);
        expect(
          tags.allergenStatus['ägg'],
          isNot(TriState.contains),
          reason: row,
        );
        expect(tags.allergenStatus['mjölk'], TriState.contains, reason: row);
        expect(tags.allergenStatus['laktos'], TriState.contains, reason: row);
      }
    },
  );
}
