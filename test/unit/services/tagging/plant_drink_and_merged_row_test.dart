/// BUT-2608: plant drinks are not milk, an English row is read as what it is,
/// and a row several ingredients ran together in is never read free. Run over
/// the committed registry snapshot, the real lookup and the real tagger.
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
import 'package:butlery/services/tagging/merged_row.dart';
import 'package:butlery/services/tagging/tag_generator.dart';
import 'package:butlery/viewmodels/shopping/shopping_dietary_hints_controller.dart';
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

  // The name lookup only: lookupFromRaw still cuts the row to "oatly" while
  // the generated KnownIngredients lacks "oatly barista".
  test('"oatly barista" is a name of the registry barista oat drink', () async {
    final result = await lookup.lookupIngredients(['oatly barista']);

    expect(result.matched.map((m) => m.id), ['oat-milk-barista']);
  });

  group('a plant drink says what it is made of, and is not milk', () {
    for (final (row, allergen) in [
      ('⅓ cup unsweetened almond milk', 'trädnötter'),
      ('1 cup unsweetened vanilla almond milk', 'trädnötter'),
      ('250 ml chilled almond milk', 'trädnötter'),
      ('2 dl osötad mandelmjölk', 'trädnötter'),
      ('2 dl mandeldryck', 'trädnötter'),
      ('1 cup almond beverage', 'trädnötter'),
      ('1 cup soy beverage', 'soja'),
      ('1 cup oat beverage', 'gluten'),
      ('2 dl cashewmjölk', 'trädnötter'),
      ('2 dl hasselnötsmjölk', 'trädnötter'),
      ('1 cup unsweetened oat milk', 'gluten'),
      ('3 dl barista havredryck', 'gluten'),
      ('2 dl havremjölk', 'gluten'),
      ('1 cup low-fat soy milk', 'soja'),
      ('2 dl sojadryck', 'soja'),
      ('2 tbsp creamy peanut butter', 'jordnötter'),
    ]) {
      test('"$row" and $allergen', () async {
        final status = (await tagged([row])).allergenStatus;
        expect(status[allergen], TriState.contains);
        expect(status['mjölk'], isNot(TriState.contains));
      });
    }

    test('coconut and rice drinks are read free of milk', () async {
      for (final row in ['1 can full-fat coconut milk', '2 dl rismjölk']) {
        expect(await status([row], 'mjölk'), TriState.free, reason: row);
      }
    });
  });

  group('a claim to be free of the match leaves the row unknown', () {
    for (final (row, allergen) in [
      ('1 cup plant-based milk', 'mjölk'),
      ('1 cup dairy-free milk', 'mjölk'),
      ('1 cup non-dairy yogurt', 'mjölk'),
      ('1 cup vegan milk', 'mjölk'),
      ('2 dl vegansk mjölk', 'mjölk'),
      ('2 dl växtmjölk', 'mjölk'),
      ('2 dl växtbaserad grädde', 'mjölk'),
      ('1 dl mjölkfritt margarin', 'mjölk'),
      ('2 msk äggfri majonnäs', 'ägg'),
    ]) {
      test('"$row"', () async {
        final status = (await tagged([row])).allergenStatus;
        expect(status[allergen], TriState.unknown);
        expect(status['trädnötter'], TriState.unknown);
        expect(status['soja'], TriState.unknown);
      });
    }

    test('lactose-free milk is still milk', () async {
      for (final row in ['2 dl laktosfri mjölk', '100 g laktosfritt smör']) {
        expect(await status([row], 'mjölk'), TriState.contains, reason: row);
      }
    });

    test('the claim covers its own food only', () async {
      for (final row in [
        'mjölk eller vegansk mjölk',
        'vegan butter or butter',
        'vegansk ost, smör',
        'smör och vegansk grädde',
        'mjölkfritt margarin alt. smör',
        'vegansk grädde alternativt grädde',
        'vegansk yoghurt el. yoghurt',
      ]) {
        expect(await status([row], 'mjölk'), TriState.contains, reason: row);
      }
    });

    test('a plant version beside the food proves nothing free', () async {
      for (final (row, contains) in [
        ('1 cup milk or plant-based milk', 'mjölk'),
        ('1 cup plant-based milk or milk', 'mjölk'),
        ('1 cup heavy cream or vegan cream', 'mjölk'),
        ('2 dl mjölk eller växtbaserad mjölk', 'mjölk'),
        ('2 dl grädde eller vegansk grädde', 'mjölk'),
        ('2 dl vegansk grädde alt. grädde', 'mjölk'),
        ('2 dl vegansk grädde & grädde', 'mjölk'),
        ('2 dl växtbaserad yoghurt ev. yoghurt', 'mjölk'),
        ('1 cup milk or plant milk', 'mjölk'),
        ('1 cup plant milk or milk', 'mjölk'),
        ('1 cup milk or unsweetened plant milk', 'mjölk'),
        ('1 cup milk of choice', 'mjölk'),
        ('1 cup any kind of milk', 'mjölk'),
        ('1 cup milk or dairy alternative', 'mjölk'),
        ('1 cup milk or alternative', 'mjölk'),
        ('1 cup cream or dairy alternative', 'mjölk'),
        ('1 cup yogurt or dairy alternative', 'mjölk'),
        ('1 cup milk or your favorite alternative', 'mjölk'),
        ('1 cup milk or dairy substitute', 'mjölk'),
        ('1 cup milk or substitute', 'mjölk'),
        ('1 cup milk of your preference', 'mjölk'),
        ('1 cup milk of preference', 'mjölk'),
        ('1 cup milk or your preferred milk', 'mjölk'),
        ('1 cup milk or alternative milk', 'mjölk'),
        ('1 cup milk (dairy or plant)', 'mjölk'),
        ('2 dl mjölk (valfri)', 'mjölk'),
        ('2 dl mjölk eller vegomjölk', 'mjölk'),
        ('1/2 cup butter or alternative', 'mjölk'),
        ('2 eggs or substitute', 'ägg'),
        ('1 cup unsweetened dairy alternative', null),
        ('1 cup unsweetened dairy-free alternative', null),
        ('1 cup unsweetened plant-based beverage', null),
        ('1 cup unsweetened plant beverage', null),
        ('2 dl valfri mjölk', 'mjölk'),
        ('1 cup plant milk', null),
        ('1 cup unsweetened plant milk', null),
        ('1 cup plant milk of choice', null),
        ('1 cup plant cream', null),
        ('1 cup nondairy milk', null),
        ('1 cup dairyfree milk', null),
        ('2 dl vegetabilisk mjölk', null),
        ('2 dl vegetabilisk grädde', null),
        ('2 dl plantbaserad mjölk', null),
        ('2 dl mejerifri grädde', null),
        ('1 pkt vegansk pytt i panna', null),
        ('600 g vegetarisk pytt i panna', null),
      ]) {
        final status = (await tagged([row])).allergenStatus;
        for (final allergen in ['gluten', 'soja', 'trädnötter']) {
          expect(
            status[allergen],
            isNot(TriState.free),
            reason: '$row: $allergen',
          );
        }
        if (contains != null) {
          expect(status[contains], TriState.contains, reason: row);
        }
      }
    });

    test('a word for "free" is not the food', () async {
      for (final row in [
        '2 dl glutenfri mjölk',
        '100 g glutenfri ost',
        '100 g glutenfritt smör',
        '2 dl glutenfri grädde',
        '1 färdig',
      ]) {
        expect(await status([row], 'mjölk'), isNot(TriState.free), reason: row);
      }
    });

    test('another row with the same food keeps it', () async {
      expect(
        await status(['2 dl vegansk mjölk', '1 dl mjölk'], 'mjölk'),
        TriState.contains,
      );
    });
  });

  group('a claim takes nothing but what it rules out', () {
    for (final (row, allergens) in [
      ('500 g mjölkfria köttbullar', ['gluten', 'ägg']),
      ('500 g äggfria köttbullar', ['gluten', 'mjölk']),
      ('1 pkt mjölkfri smördeg', ['gluten']),
      ('1 pkt vegansk smördeg', ['gluten']),
      ('200 g egg-free pasta', ['gluten']),
      ('1 dl dairy-free pesto', ['trädnötter']),
      // The registry's own name for the vegetarian sausage.
      ('400 g vegokorv', ['mjölk', 'ägg', 'soja']),
      ('4 vegokorvar', ['mjölk', 'ägg', 'soja']),
      ('2 växtkorv', ['mjölk', 'ägg', 'soja']),
      ('1 vegan sausage', ['mjölk', 'ägg', 'soja']),
    ]) {
      test('"$row"', () async {
        final status = (await tagged([row])).allergenStatus;
        for (final allergen in allergens) {
          expect(status[allergen], TriState.contains, reason: allergen);
        }
      });
    }
  });

  test('a claim keeps alcohol and heat, which only diets avoid', () async {
    for (final (row, diet) in [
      ('5 dl glutenfri lager', 'graviditetssäker'),
      ('5 dl glutenfri lager', 'halalanpassad'),
      ('2 msk äggfri srirachamajonnäs', 'barnvänlig'),
    ]) {
      expect(
        (await tagged([row])).dietaryStatus[diet],
        TriState.contains,
        reason: '$row: $diet',
      );
    }
  });

  test('a shopping row keeps the reminder a claim leaves', () async {
    const rows = [
      'mjölk eller vegansk mjölk',
      'valfri mjölk',
      'dairy-free pesto',
      'vegansk mjölk',
    ];
    final properties = await ShoppingDietaryHintsController.lookupProperties(
      lookup,
      rows,
    );
    expect(properties[0], contains('dairy'));
    expect(properties[1], contains('dairy'));
    expect(properties[2], contains('tree-nut'));
    expect(properties[2], isNot(contains('dairy')));
    expect(properties[3] ?? const <String>{}, isEmpty);
  });

  test('a row counts once when ingredient lists are compared', () async {
    Future<Set<String>> keys(String row) async =>
        (await lookup.lookupFromRaw([row])).matchKeys;
    expect(await keys('valfri mjölk'), await keys('mjölk'));
    expect(await keys('3 dl mjölk 2 ägg 1 klick smör'), {
      ...await keys('mjölk'),
      ...await keys('ägg'),
      ...await keys('smör'),
    });
  });

  test('a name of another food with egg is never read free of egg', () async {
    for (final row in [
      '1 pannkaka',
      '4 st pannkaka',
      '300 g quorn pieces',
      '300 g frozen quorn pieces',
      '300 g quorn pieces, thawed',
    ]) {
      expect(await status([row], 'ägg'), isNot(TriState.free), reason: row);
    }
    expect(await status(['8 pannkakor'], 'ägg'), TriState.contains);
    // The recipe form asks by name.
    final byName = await lookup.lookupIngredients(['pannkaka']);
    expect(byName.lines.single.known, isFalse);
  });

  group('English rows', () {
    for (final (row, allergen, expected) in [
      ('1 cup beer', 'gluten', TriState.contains),
      ('1 bottle lager', 'gluten', TriState.contains),
      ('1 tbsp melted butter', 'mjölk', TriState.contains),
      ('butter or olive oil', 'mjölk', TriState.contains),
      ('olive oil and butter', 'mjölk', TriState.contains),
      ('1 cup hazelnut milk', 'trädnötter', TriState.unknown),
      ('1 cup hazelnut milk', 'mjölk', TriState.unknown),
      ('1 cup chopped walnut milk', 'trädnötter', TriState.unknown),
      ('4 teaspoons mayonnaise', 'ägg', TriState.contains),
      ('4 teaspoons mayonnaise', 'fisk', TriState.free),
    ]) {
      test('"$row" and $allergen', () async {
        expect(await status([row], allergen), expected);
      });
    }
  });

  group('a word that names no food is not read as one', () {
    for (final (row, allergen, expected) in [
      ('150 g Grana Padano 16 mån', 'blötdjur', TriState.unknown),
      ('150 g Grana Padano 16 mån', 'mjölk', TriState.unknown),
      ('6 styckfrysta flundrafiléer', 'fisk', TriState.contains),
      ('300 g färdig mandelmassa', 'mjölk', TriState.free),
      ('300 g färdig mandelmassa', 'trädnötter', TriState.contains),
      ('3 lök, gula, stora', 'ägg', TriState.free),
    ]) {
      test('"$row" and $allergen', () async {
        expect(await status([row], allergen), expected);
      });
    }

    test('no meat from "bitar", "bollar", "delade" or "ren"', () async {
      for (final row in [
        '200 g mozzarellaost, riven eller bollar som du bryter i bitar',
        '2 paprikor, delade i fjärdedelar',
        '1 tsk ren vaniljextrakt',
      ]) {
        expect(
          (await tagged([row])).dietaryStatus['vegetarisk'],
          isNot(TriState.contains),
          reason: row,
        );
      }
    });

    test('reindeer is still meat', () async {
      expect(
        (await tagged(['400 g ren'])).dietaryStatus['vegetarisk'],
        TriState.contains,
      );
    });
  });

  test('everyday rows are checked in full', () async {
    for (final row in [
      '1 kg köttfärs',
      '1 dl frysta ärtor',
      '2 dl ärter',
      '2 msk röd currypasta',
      '1/4 cup tomato paste',
      '2/3 cup milk (whole or low fat)',
      '1 tbsp plant butter',
      '1 msk vegetabilisk olja',
      '1 dl mjölk (valfritt)',
      '3 dl siktat dinkelmjöl',
    ]) {
      final result = await lookup.lookupFromRaw([row]);
      expect(result.lines.single.known, isTrue, reason: row);
      expect(result.unmatched, isEmpty, reason: row);
    }
  });

  group('a row several ingredients ran together in', () {
    const mash =
        '1 kg mjölig potatis 2–3 dl mjölk 1 klick smör 0,5 tsk lökpulver salt';
    const fish =
        'styckfrysta flundrafiléer 2 ägg 2 dl vetemjöl 2–3 dl ströbröd salt, '
        'svartpeppar smör till stekning';

    test('says what every ingredient in it contains', () async {
      expect(await status([mash], 'mjölk'), TriState.contains);
      final status2 = (await tagged([fish])).allergenStatus;
      for (final allergen in ['fisk', 'ägg', 'gluten', 'mjölk']) {
        expect(status2[allergen], TriState.contains, reason: allergen);
      }
    });

    test('is never free of anything', () async {
      for (final row in [mash, fish, '1 dl vatten 2 dl olja 3 tomater']) {
        final result = await tagged([row]);
        expect(
          result.allergenStatus.values,
          everyElement(isNot(TriState.free)),
          reason: row,
        );
        expect(
          result.dietaryStatus.values,
          everyElement(isNot(TriState.free)),
          reason: row,
        );
      }
    });

    test('keeps milk a claim or a parenthesis stands beside', () async {
      for (final row in [
        '2 dl vegansk grädde 3 dl mjölk 1 ägg',
        '1 dl vegansk majonnäs 2 dl mjölk 1 klick smör',
        '100 g margarin (eller smör) 2 dl socker 3 dl vetemjöl',
        '2 dl vatten (eller mjölk) 3 dl majsmjöl',
      ]) {
        expect(await status([row], 'mjölk'), TriState.contains, reason: row);
      }
    });

    test('a food after a bare number is not read free', () async {
      for (final (row, allergen) in [
        ('2 dl olja 1 gädda', 'fisk'),
        ('2 dl olja 2 ägg', 'ägg'),
        ('1 kg potatis 1 lök 2 dl mjölk', 'mjölk'),
        ('1 kg potatis 1 gädda 2 dl olja', 'fisk'),
      ]) {
        final verdict = await status([row], allergen);
        expect(verdict, isNot(TriState.free), reason: row);
        if (row.startsWith('1 kg')) {
          expect(verdict, TriState.contains, reason: row);
        }
      }
    });

    test('is told from an ordinary row with two amounts', () {
      for (final row in [
        '2 burkar à 400 g krossade tomater',
        '1 dl (ca 90 g) strösocker',
        '2 x 125 g mozzarella',
        '1 msk + 1 tsk olja',
        '1 1/2 dl mjölk',
        '2 ½–3 dl mjölk',
        'grädde 40 % 2 dl',
        '1 liter mjölk 3 %',
        'potatis ca 1 kg',
        '1 dl grädde eller 1 dl mjölk',
        '1 1/2 tsk salt, drygt 1/2 tsk peppar',
        '1 msk smör och 2 msk vetemjöl',
        'några strån gräslök och eventuellt 1/2 dl grädde',
      ]) {
        expect(MergedRow.isMerged(row), isFalse, reason: row);
      }
    });
  });
}
