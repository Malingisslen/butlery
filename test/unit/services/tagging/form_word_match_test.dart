/// BUT-2773: a row is not known because a registry name shares its packing or
/// shape with it ("zhoug ur burken" is not "bruna bönor burk"), and the food
/// after "plus" is read. Run over the committed registry snapshot, the real
/// lookup and the real tagger.
library;

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/plus_food.dart';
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

  Future<TagResult> tagged(String row) async =>
      TagGenerator(firebaseConfig: null).generate(
        ingredients: await lookup.lookupFromRaw([row]),
        recipe: Recipe.personal(
          title: 'Rätt',
          description: '',
          ingredients: [row],
          instructions: const ['Blanda.'],
          mealType: 'middag',
          portions: 4,
          timeMinutes: 10,
        ),
      );

  Future<List<String>> found(String row) async => [
    for (final hit in (await lookup.lookupFromRaw([
      row,
    ])).lines.single.ingredients)
      hit.swedish,
  ];

  group('a food the app cannot read is free of nothing', () {
    for (final row in [
      'zhoug ur burken',
      'zhoug från burken',
      'zhoug i burk',
      'zhoug burk',
      'zhoug from a tube',
      'zhoug ring',
      'zhoug till servering',
      'zhoug till garnering',
      'senap plus zhoug',
      '1 msk senap plus zhoug',
      '1 dl grädde plus 1 msk zhoug',
      '1 dl mjölk, plus zhoug',
      'smör plus zhoug till formen',
      'butter plus zhoug',
      '1 msk Senap PLUS Zhoug',
      'bacon plus stekflott',
      'senap plus (ev.) zhoug',
      'senap plus (lite) zhoug',
      'senap plus mix',
      'senap plus kulor',
      'senap plus spray',
      'olja eller spray',
      'butter or spray',
      'mjöl eller mix',
      'choklad eller kulor',
    ]) {
      test('"$row"', () async {
        final result = await tagged(row);
        expect(result.coverage, lessThan(1));
        expect(result.allergenStatus.values, isNot(contains(TriState.free)));
      });
    }
  });

  group('no new question mark on a row the app reads', () {
    for (final row in [
      '1 burk bruna bönor',
      'bruna bönor burk',
      'bruna bönor i burk',
      'tonfisk i burk',
      'majs på burk',
      'kaviar på tub',
      'tomatpuré på tub',
      '1 ring falukorv',
      'squid tubes',
      'ris till servering',
      'krossat vete till servering',
      'citronklyftor till servering',
      'senap plus grädde',
      'salt plus peppar',
      '3 ägg plus 1 äggula',
      '1 citron plus skal',
      '1 dl plus 2 msk mjöl',
      '1 cup plus 2 tbsp flour',
      '2 dl socker plus 1 msk',
      'senap plus extra till servering',
      'smör plus mer till formen',
      'smör, plus extra for dusting',
      'smör plus 1 msk till stekning',
      'mjöl plus extra vid utbakning',
      'mjöl plus extra efter behov',
      'smör plus lite mer vid behov',
      'smör plus lite (riven ost)',
      'smör plus en klick till servering',
      'mjöl plus ev. lite extra',
      '2 dl mjöl plus lite att strö på',
      '2 dl vatten plus 1 dl till såsen',
      'persilja plus några kvistar till garnering',
      'basilika plus några blad till garnering',
      '200 g halloumi, i skivor / bitar',
      '7 ounces extra-firm tofu, drained and cut into 4 slices',
      '7 ounces extra-firm tofu, drained and cut into 4 (1/2-inch thick) slices',
    ]) {
      test('"$row"', () async {
        expect((await tagged(row)).coverage, 1);
      });
    }
  });

  group('the shape of a food finds no other food', () {
    for (final (row, foods) in [
      ('zhoug till servering', <String>[]),
      ('zhoug till garnering', <String>[]),
      ('200 g halloumi, i skivor / bitar', ['halloumi']),
      ('7 ounces tofu, drained and cut into 4 slices', ['tofu']),
      ('1 ring falukorv', ['falukorv ring']),
    ]) {
      test('"$row"', () async => expect(await found(row), foods));
    }
  });

  test('both foods around "plus" are contained', () async {
    final result = await tagged('1 msk senap plus 1 dl grädde');
    expect(result.allergenStatus['senap'], TriState.contains);
    expect(result.allergenStatus['mjölk'], TriState.contains);
  });

  test('"yoghurt med bitar" does not become plain yoghurt', () async {
    expect((await tagged('yoghurt med bitar')).coverage, lessThan(1));
  });

  test('each "plus" of a row is judged by what follows it', () {
    expect(
      PlusFood.asAnd('smör plus lite till formen'),
      'smör plus lite till formen',
    );
    expect(
      PlusFood.asAnd('ägg plus mjölk plus extra till servering'),
      'ägg och mjölk plus extra till servering',
    );
    expect(
      PlusFood.asAnd('2 dl vatten (plus ev. steksky)'),
      '2 dl vatten (ev. steksky)',
    );
    expect(
      PlusFood.asAnd('2 dl vatten(plus ev. steksky)'),
      '2 dl vatten(ev. steksky)',
    );
    expect(
      PlusFood.asAnd('2 dl vatten (plus lite till såsen)'),
      '2 dl vatten (plus lite till såsen)',
    );
    expect(
      PlusFood.asAnd('2 dl vatten ( plus ev. steksky ) plus grädde'),
      '2 dl vatten (ev. steksky) och grädde',
    );
  });

  group('parenthetical additions fail closed (A4)', () {
    for (final row in [
      '2 dl vatten (plus ev. steksky)',
      '2 dl vatten(plus ev. steksky)',
      '2 dl vatten (plus steksky)',
      '2 dl vatten (ev. plus steksky)',
      '2 dl vatten (plus lite, ev. steksky)',
      '2 dl vatten (plus lite, pan drippings)',
      '2 dl vatten (och ev. steksky)',
      '2 dl vatten (samt ev. steksky)',
      '2 dl vatten (med ev. steksky)',
      '2 dl vatten (+ ev. steksky)',
      '2 dl water (plus pan juices)',
      '2 dl water (plus pan drippings)',
      '2 dl water (plus optional pan drippings)',
      '2 dl water (optional pan drippings)',
      '2 dl water (and pan drippings)',
      '2 dl water (with pan drippings)',
      '2 dl water (e.g. pan drippings)',
      '2 dl vatten (eg white)',
    ]) {
      test('"$row" is never free of allergens or meat', () async {
        final result = await tagged(row);
        expect(result.coverage, lessThan(1));
        expect(result.allergenStatus.values, isNot(contains(TriState.free)));
      });
    }

    test('known stock/gravy inside parenthetical adds its warnings', () async {
      for (final row in [
        '2 dl vatten (plus ev. kycklingbuljong)',
        '2 dl water (plus optional chicken stock)',
        '2 dl vatten (plus ev. sky)',
      ]) {
        final result = await tagged(row);
        expect(
          result.allergenStatus['kött'],
          TriState.contains,
          reason: row,
        );
      }
      expect(
        (await tagged('2 dl vatten (plus ev. sky)')).allergenStatus['mjölk'],
        TriState.contains,
      );
    });

    for (final row in [
      '2 dl vatten (plus lite till såsen)',
      '2 dl vatten (plus ev. lite extra)',
      '2 dl mjöl (plus mer vid behov)',
      '1 cup flour (plus more for dusting)',
      '1 tsp salt (optional)',
      'lax (med skinn och ben)',
      '2 dl yoghurt (med 10% fett)',
    ]) {
      test('"$row" keeps full coverage', () async {
        expect((await tagged(row)).coverage, 1);
      });
    }
  });

  group('"plus något mer" does not match sea bass (A5)', () {
    test(
      '"mjölk plus något mer" warns for milk only and never sea bass',
      () async {
        expect(await found('mjölk plus något mer'), ['mjölk']);
        final result = await tagged('mjölk plus något mer');
        expect(result.coverage, lessThan(1));
        expect(result.allergenStatus['mjölk'], TriState.contains);
        expect(result.allergenStatus['laktos'], TriState.contains);
        expect(result.allergenStatus['fisk'], TriState.unknown);
        expect(result.allergenStatus.values, isNot(contains(TriState.free)));
      },
    );

    for (final row in ['något mer', 'mer', 'lite mer']) {
      test('"$row" matches no food', () async {
        expect(await found(row), isEmpty);
      });
    }

    for (final row in [
      '200 g havsabborre',
      '200 g loup de mer',
      '200 g sea bass',
    ]) {
      test('"$row" still warns for fish', () async {
        expect((await tagged(row)).allergenStatus['fisk'], TriState.contains);
      });
    }
  });
}
