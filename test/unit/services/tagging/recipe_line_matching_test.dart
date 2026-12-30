import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../infrastructure/helpers/registry_snapshot.dart';

void main() {
  late IngredientLookupService service;
  setUpAll(() async {
    service = IngredientLookupService(
      ingredientRepository: await registrySnapshot(),
      userIngredientRepository: NoUserIngredients(),
    );
  });

  Future<TagResult> tags(List<String> lines) async => TagGenerator().generate(
    ingredients: await service.lookupFromRaw(lines),
    recipe: Recipe.personal(
      title: 'Rätt',
      description: '',
      ingredients: lines,
      instructions: const ['Blanda.'],
      mealType: 'middag',
      portions: 4,
      timeMinutes: 20,
    ),
  );

  test('plural eggs and sesame colours name the right food', () async {
    for (final (row, id) in const [
      ('2 eggs', 'egg-chicken'),
      ('2 large eggs', 'större-ägg'),
      ('2 duck eggs', 'egg-duck'),
      ('toasted sesame oil', 'sesame-oil'),
      ('white and black sesame seeds', 'sesame-seeds'),
    ]) {
      final result = await service.lookupFromRaw([row]);
      expect(result.matched.map((m) => m.id), [id], reason: row);
      expect(result.unmatched, isEmpty, reason: row);
    }
    expect(
      (await tags(['2 large eggs'])).allergenStatus['ägg'],
      TriState.contains,
    );
    expect(
      (await tags(['white and black sesame seeds'])).allergenStatus['sesam'],
      TriState.contains,
    );
  });

  test('pork shoulder is not lamb, even brined', () async {
    final t = await tags(['250 g rimmat bogfläsk', '2 morötter']);
    expect(t.hasTag('fläskkött'), isTrue);
    expect(t.hasTag('lamm'), isFalse);
    expect((await tags(['250 g lammbog'])).hasTag('lamm'), isTrue);
  });

  for (final row in [
    '1 kg stek av älg',
    '1 ½ kg stek av älg, ren, hjort eller rådjur',
  ]) {
    test('game roast stays game in $row', () async {
      final t = await tags([row]);
      expect(t.hasTag('vilt'), isTrue);
      expect(t.hasTag('nötkött'), isFalse);
    });
  }

  test('cut potatoes do not add reindeer to chicken curry', () async {
    final t = await tags([
      '750 g kyckling',
      '500 g färskpotatis, oskalad, borstad och skuren i halvor',
    ]);
    expect(t.hasTag('kyckling'), isTrue);
    expect(t.hasTag('vilt'), isFalse);
    expect((await tags(['200 g ren'])).hasTag('vilt'), isTrue);
  });

  test('headings take no food slot but preserve choice line indices', () async {
    const lines = ['Till såsen:', '2 dl vatten', '2 tbsp soy sauce or tamari'];
    final lookup = await service.lookupFromRaw(lines);
    expect(lookup.lines, hasLength(3));
    expect(lookup.lines.first.ingredients, isEmpty);
    expect(lookup.unmatched, isEmpty);
    final t = await tags(lines);
    expect(t.allergenStatus['mjölk'], TriState.free);
    expect(t.lineChoices!.lines.single.index, 2);
    expect(
      (await tags(['Till såsen:', '2 dl grädde'])).allergenStatus['mjölk'],
      TriState.contains,
    );
  });

  for (final row in [
    '2 cups broccoli florets',
    '1 tsp red pepper flakes',
    '1 tsk krusmynta',
    '2 (14 oz) cans chickpeas, drained and rinsed',
    '2 1/2 tbsp fish sauce (nam pla)',
  ]) {
    test('read the whole ingredient in $row', () async {
      final result = await service.lookupFromRaw([row]);
      expect(result.matched, isNotEmpty);
      expect(result.unmatched, isEmpty);
      if (row.contains('nam pla')) {
        expect((await tags([row])).allergenStatus['fisk'], TriState.contains);
      }
    });
  }
  test('milk and nuts in descriptions stay visible', () async {
    for (final row in [
      'Mjölk:',
      'Till såsen: 2 dl mjölk',
      'broccoli florets with milk',
      'red pepper flakes and milk',
    ]) {
      expect(
        (await tags(['ris', row])).allergenStatus['mjölk'],
        isNot(TriState.free),
        reason: row,
      );
    }
    expect(
      (await tags(['broccoli florets, peanuts'])).allergenStatus['jordnötter'],
      isNot(TriState.free),
    );
  });
}
