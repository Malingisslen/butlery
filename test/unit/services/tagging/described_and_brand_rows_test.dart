/// An English row whose description stuck to the name, foods named only after
/// a comma or in a parenthesis, and ready-made foods whose recipe the brand
/// decides. Run over the committed registry snapshot, the real lookup and the
/// real tagger.
library;

import 'dart:convert';
import 'dart:io';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/repositories/firebase/firebase_ingredient_repository.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _NoUserIngredients extends Mock implements UserIngredientRepository {}

void main() {
  late IngredientLookupService lookup;

  setUpAll(() async {
    final firestore = FakeFirebaseFirestore();
    final rows =
        jsonDecode(
              File(
                'scripts/crf/data/firebase_ingredients.json',
              ).readAsStringSync(),
            )
            as List;
    for (final row in rows.cast<Map<String, dynamic>>()) {
      await firestore
          .collection(FirestoreCollections.ingredients)
          .doc(row['id'] as String)
          .set(row);
    }
    final repo = FirebaseIngredientRepository(firestore: firestore);
    await repo.initialize();
    lookup = IngredientLookupService(
      ingredientRepository: repo,
      userIngredientRepository: _NoUserIngredients(),
    );
  });

  Future<TagResult> tagged(List<String> rows) async {
    final result = await lookup.lookupFromRaw(rows);
    return TagGenerator(firebaseConfig: null).generate(
      ingredients: result,
      recipe: Recipe.personal(
        title: 'Rätt',
        description: '',
        ingredients: rows,
        instructions: const ['Blanda.'],
        mealType: 'middag',
        portions: 4,
        timeMinutes: 10,
      ),
    );
  }

  Future<TriState> status(List<String> rows, String allergen) async =>
      (await tagged(rows)).allergenStatus[allergen] ?? TriState.unknown;

  group('an English description is not part of the name', () {
    for (final (row, allergen) in [
      ('1 egg, lightly beaten', 'ägg'),
      ('2 eggs (room temperature)', 'ägg'),
      ('3 eggs, separated', 'ägg'),
      ('1 cup butter, softened', 'mjölk'),
      ('1 cup flour (plus more for dusting)', 'gluten'),
      ('1 cup walnuts, chopped', 'trädnötter'),
      ('8 oz pasta, cooked and drained', 'gluten'),
    ]) {
      test('"$row" is read in full', () async {
        final status = (await tagged([row])).allergenStatus;
        expect(status[allergen], TriState.contains);
        expect(status['sesam'], TriState.free);
      });
    }

    test('a word the app cannot read keeps the row unknown', () async {
      for (final row in ['1 cup flour, xanthan', '1 cup flour (with milk)']) {
        expect(await status([row], 'mjölk'), TriState.unknown, reason: row);
      }
    });

    test('two cloves of garlic are garlic', () async {
      final read = await lookup.lookupFromRaw(['2 cloves garlic, minced']);
      expect(read.matched.map((m) => m.id), ['garlic']);
      final some = await lookup.lookupFromRaw(['2 cloves of garlic']);
      expect(some.matched.map((m) => m.id), ['garlic']);
      final spice = await lookup.lookupFromRaw(['1 tsp ground cloves']);
      expect(spice.matched.map((m) => m.id), ['cloves-ground']);
    });
  });

  group('a match after the comma does not answer for the food before it', () {
    for (final (row, allergen) in [
      ('1 tbsp soy sauce (low salt)', 'soja'),
      ('1 cup rice, cooked with cream', 'gluten'),
    ]) {
      test('"$row"', () async {
        expect(await status([row], allergen), TriState.unknown);
      });
    }
  });

  test('adjectives before a comma are no unread food', () async {
    for (final row in [
      '1 medelstort, syrligt äpple',
      '½ dl starkt, ljummet kaffe',
    ]) {
      expect(await status([row], 'gluten'), TriState.free, reason: row);
    }
  });

  group('a food in a parenthesis is read', () {
    for (final (row, allergen) in [
      ('2 dl mjöl (med mjölk)', 'mjölk'),
      ('1 pkt nudlar (med ägg)', 'ägg'),
      ('2 dl pesto (med cashewnötter)', 'trädnötter'),
      ('2 dl ris eller bulgur (med mjölk)', 'mjölk'),
      ('2 dl mjöl (med mjölk, utan ägg)', 'mjölk'),
      ('2 dl ris (innehåller mjölk, se förpackningen)', 'mjölk'),
      ('2 msk fett (olja eller smör till stekning)', 'mjölk'),
      ('1 dl dryck (vatten eller mjölk utan laktos)', 'mjölk'),
      ('2 dl vätska (vatten eller mjölk för en krämigare sås)', 'mjölk'),
      ('300 g fyllning (kyckling eller räkor utan skal)', 'skaldjur'),
      ('1 dl topping (till exempel jordnötter eller russin)', 'jordnötter'),
      ('2 dl ris (räkor utan skal)', 'skaldjur'),
      ('2 dl ris (med mjölk utan socker)', 'mjölk'),
      ('2 msk fett (olja utan smak eller smör)', 'mjölk'),
      ('2 msk fett (olja utan smak, smör)', 'mjölk'),
      ('2 msk smör (till stekning eller bakning)', 'mjölk'),
      ('2 ägg (ris utan smak eller potatis)', 'ägg'),
      ('2 msk fett (vatten/smör)', 'mjölk'),
      ('300 g ris (vatten eller ketjap manis med lime)', 'soja'),
      ('300 g fisk (gös, torsk eller kolja)', 'fisk'),
      ('2 dl ris (hackad persilja och smält smör)', 'mjölk'),
      ('300 g fisk (torsk utan skinn eller räkor)', 'skaldjur'),
      ('2 msk fett (inte margarin, men smör eller ghee)', 'mjölk'),
    ]) {
      test('"$row"', () async {
        expect(await status([row], allergen), TriState.contains);
      });
    }

    test('unless it says what is left out or what it is for', () async {
      for (final row in ['200 g pasta (utan ägg)', '1 dl mjöl (till ägg)']) {
        expect(
          await status([row], 'ägg'),
          isNot(TriState.contains),
          reason: row,
        );
      }
    });
  });

  test(
    'a food the parenthesis cannot be read for is not proven absent',
    () async {
      for (final row in [
        '1 cup fat (for frying butter or oil)',
        '300 g pasta (olja eller zorbin med salt)',
        '300 g pasta (olja eller tryffelpesto med salt)',
        '300 g pasta (olja eller annat fett) till stekning',
      ]) {
        expect(await status([row], 'mjölk'), isNot(TriState.free), reason: row);
      }
    },
  );

  test('a full stop between two foods separates them', () async {
    expect(await status(['2 dl vatten. smör'], 'mjölk'), TriState.contains);
    expect(await status(['vegansk ost. smör'], 'mjölk'), TriState.unknown);
    for (final row in ['1 förp. tomater', '1 matsk. olja', '1 msk. smör']) {
      expect(await status([row], 'gluten'), TriState.free, reason: row);
    }
  });

  group('the registry names the allergen', () {
    for (final (row, allergens) in [
      ('2 dl räksås', ['skaldjur', 'kräftdjur', 'ägg']),
      ('2 dl skaldjurssås', ['skaldjur']),
      ('100 g krabbsticks', ['kräftdjur', 'fisk']),
      ('400 g vegofärs', ['soja']),
      ('2 msk nutella', ['soja', 'trädnötter']),
      ('100 g biscoff', ['soja', 'gluten']),
      ('300 g blodpudding', ['gluten']),
      ('300 g quorn', ['ägg']),
      ('200 g egg noodles', ['ägg', 'gluten']),
      ('1 dl light soured cream', ['mjölk']),
      ('2 dl imat fraiche', ['gluten']),
      ('2 pkt Finn Crisp', ['gluten']),
    ]) {
      test('"$row"', () async {
        final status = (await tagged([row])).allergenStatus;
        for (final a in allergens) {
          expect(status[a], TriState.contains, reason: a);
        }
      });
    }
  });

  group('the brand decides, so the row proves nothing free', () {
    for (final (row, allergens) in [
      ('2 msk miso', ['gluten']),
      ('2 msk vit misopasta', ['gluten']),
      ('300 g falafel', ['gluten', 'sesam', 'soja']),
      ('8 vegetariska köttbullar', ['gluten', 'ägg', 'soja', 'mjölk']),
      ('300 g quornfärs', ['gluten', 'mjölk']),
      ('100 g vegansk ost', ['gluten', 'soja', 'trädnötter']),
      ('50 g växtbaserat smör', ['soja']),
      ('10 kycklingnuggets', ['ägg', 'mjölk', 'laktos', 'selleri']),
      ('1 dl dressing', ['senap', 'ägg', 'mjölk', 'soja', 'gluten']),
      ('1 dl vinaigrette', ['senap']),
      ('1 l glass', ['ägg', 'gluten', 'trädnötter']),
      ('4 fiskbullar', ['gluten', 'ägg']),
      ('1 potatisgratäng', ['gluten']),
      ('500 g potatismos', ['mjölk', 'laktos']),
      ('2 dl räkröra', ['ägg', 'mjölk', 'laktos', 'gluten', 'senap']),
      ('2 dl räk röra', ['ägg', 'mjölk']),
      ('1 dl gubbröra', ['mjölk', 'gluten']),
      ('200 g leverpaté', ['gluten', 'ägg', 'mjölk']),
      ('1 burk linssoppa', ['selleri', 'mjölk', 'gluten']),
      ('200 g rödbetssallad', ['ägg', 'mjölk', 'senap']),
      ('1 caesarsallad', ['senap', 'soja', 'selleri']),
      ('2 dl skaldjursbuljong', ['fisk', 'blötdjur']),
      ('1 dl streusel', ['mjölk']),
      ('100 g leverpatté', ['gluten', 'senap']),
      ('1 leverpastej', ['gluten', 'senap']),
      ('100 g pâtés', ['gluten', 'senap']),
      ('100 g terrin', ['gluten', 'senap']),
      ('1 dl rillette', ['gluten', 'senap']),
      ('1 tub räkost', ['gluten', 'senap']),
      ('2 dl coleslaw', ['gluten', 'senap']),
      ('1 l gazpacho', ['gluten', 'senap']),
      ('1 l borsjtj', ['gluten', 'senap']),
      ('4 fiskbakelse', ['gluten', 'senap']),
      ('200 g sillsallad', ['gluten', 'senap']),
      ('200 g nubbesallad', ['gluten', 'senap']),
      ('500 g potatissallad färdig', ['gluten', 'senap']),
    ]) {
      test('"$row"', () async {
        final status = (await tagged([row])).allergenStatus;
        for (final a in allergens) {
          expect(status[a], isNot(TriState.free), reason: a);
        }
      });
    }

    test('what no brand puts there is still free', () async {
      expect(await status(['2 msk miso'], 'mjölk'), TriState.free);
      expect(await status(['1 l glass'], 'fisk'), TriState.free);
      expect(await status(['1 burk linssoppa'], 'fisk'), TriState.free);
      expect(await status(['300 g falafel'], 'mjölk'), TriState.free);
    });
  });
}
