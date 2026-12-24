/// BUT-2483: a registry match that does not account for what a row names adds
/// what it contains and never proves the row free of anything. Run over the
/// committed registry snapshot, the real lookup and the real tagger.
library;

import 'dart:convert';
import 'dart:io';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/repositories/firebase/firebase_ingredient_repository.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/services/cooking/substitution_safety_filter.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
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

  group('a product is never read free of what its name leaves open', () {
    for (final (row, allergen) in [
      ('200 g Philadelphia', 'mjölk'),
      ('2 Risifrutti', 'mjölk'),
      ('1 Kexchoklad', 'mjölk'),
      ('1 Cloetta Kexchoklad', 'soja'),
      ('4 skivor Pågen Lingongrova', 'gluten'),
      ('4 skivor Lingongrova', 'gluten'),
      ('2 dl Risenta müsli', 'gluten'),
      ('100 g Marabou Peanut butter & Toffee', 'jordnötter'),
      ('100 g Marabou Peanut butter & Toffee', 'soja'),
      ('100 g Marabou Oreo', 'mjölk'),
      ('100 g Marabou Jordnöt', 'mjölk'),
      ('100 g Geisha choklad', 'trädnötter'),
      ('1 dl Rhode Island dressing', 'ägg'),
      ('2 Punschrullar', 'trädnötter'),
      ('1 hönökaka', 'gluten'),
      ('Pågen Hönö', 'gluten'),
      ('1 dl chili cheese', 'mjölk'),
      ('1 dl mango raja', 'mjölk'),
      ('100 g baconost', 'mjölk'),
      ('300 g hjortkorv', 'gluten'),
      ('1 dl vitlöksost', 'mjölk'),
      ('200 g skinksallad', 'ägg'),
      ('2 dl vaniljyoghurt', 'mjölk'),
      ('1 dl saltlakrits', 'gluten'),
      ('1 dl currysill', 'mjölk'),
      ('1 dl zorkaioli', 'mjölk'),
    ]) {
      test('"$row" and $allergen', () async {
        expect(await status([row], allergen), isNot(TriState.free));
      });
    }
  });

  group('a misspelled or unread food is never read free (BUT-2678)', () {
    for (final (row, allergen) in [
      ('2 msk jordnltssmör', 'jordnötter'),
      ('2 msk jordnötsmör', 'jordnötter'),
      ('2 dl ris, rakro', 'kräftdjur'),
      ('2 dl ris med räkro', 'kräftdjur'),
      ('2 dl ris (selelri)', 'selleri'),
      ('1 msk olja + 1 msk sennap', 'senap'),
      ('2 dl manelmjöl', 'trädnötter'),
      ('1 dl sesmaolja', 'sesam'),
      ('2 dl peanut buter', 'jordnötter'),
    ]) {
      test('"$row" and $allergen', () async {
        expect(await status([row], allergen), isNot(TriState.free));
      });
    }

    test('it takes only the free away', () async {
      expect(await status(['2 msk jordnltssmör'], 'mjölk'), TriState.contains);
      expect(
        await status(['2 msk jordnltssmör'], 'jordnötter'),
        TriState.unknown,
      );
    });
  });

  group('a word near a food is not one (BUT-2678)', () {
    for (final (row, allergen) in [
      ('4 port ris', 'sulfiter'),
      ('1 kilo potatis', 'gluten'),
      ('1 msk hackade blad persilja', 'mjölk'),
      ('2 dl mjöl', 'mjölk'),
      ('1 burk Arla Köket matlagningsgrädde', 'blötdjur'),
    ]) {
      test('"$row" and $allergen', () async {
        expect(await status([row], allergen), TriState.free);
      });
    }
  });

  group('a plain ingredient still reads free', () {
    for (final (row, allergen) in [
      ('500 g potatis', 'mjölk'),
      ('2 tsk färskriven ingefära', 'fisk'),
      ('1 krm mald spiskummin', 'fisk'),
      ('2 dl siktat florsocker', 'fisk'),
      ('1 röd chilifrukt, urkärnad och hackad', 'mjölk'),
      ('2 dl polentagryn', 'mjölk'),
      ('3 msk paprikapulver', 'mjölk'),
      ('1 huvud sallat', 'mjölk'),
      ('2 kycklingfiléer', 'mjölk'),
      ('2 kantskurna brödskivor', 'fisk'),
      ('1 dl Arla mellanmjölk', 'gluten'),
      ('50 g smör eller margarin', 'gluten'),
      ('2 dl torkad frukt', 'mjölk'),
    ]) {
      test('"$row" and $allergen', () async {
        expect(await status([row], allergen), TriState.free);
      });
    }
  });

  test('a partial match still says what it contains', () async {
    expect(await status(['1 Kexchoklad'], 'gluten'), TriState.contains);
    expect(await status(['100 g Geisha choklad'], 'mjölk'), TriState.contains);
    expect(await status(['300 g mager fläskfärs'], 'fisk'), TriState.free);
  });

  for (final rows in [
    ['4 kex', '1 kexchoklad'],
    ['1 kexchoklad', '4 kex'],
  ]) {
    test('$rows: only the row the match falls short on is unknown', () async {
      final result = await lookup.lookupFromRaw(rows);
      final known = {
        for (var i = 0; i < rows.length; i++) rows[i]: result.lines[i].known,
      };
      expect(known, {'4 kex': true, '1 kexchoklad': false});
      expect(result.unmatched, ['kexchoklad']);
      expect(result.coverage, 0.5);
    });
  }

  for (final row in ['100 g geisha choklad', '1 dl vitlöksost']) {
    test('"$row" read alone is unknown, not clear', () async {
      final filter = SubstitutionSafetyFilter(
        lookupService: lookup,
        currentUserId: () => null,
      );
      expect(
        await filter.containedKeys(ingredientName: row, allergenKeys: {'ägg'}),
        isA<IngredientAllergenUnknown>(),
      );
    });
  }

  test('a partly read row keeps a choice beside it from freeing', () async {
    final plain = await tagged(['50 g smör eller margarin', '1 kg potatis']);
    final partly = await tagged([
      '50 g smör eller margarin',
      '100 g geisha choklad',
    ]);
    // Premise: beside a fully read row the choice does free something.
    expect(plain.lineChoices!.freeAllergens, contains('trädnötter'));
    expect(partly.lineChoices!.freeAllergens, isEmpty);
  });

  test('matching counts a partly matched name once, by its row', () async {
    final result = await lookup.lookupFromRaw(['100 g geisha choklad']);
    expect(result.unmatched, isNotEmpty);
    expect(result.matchKeys, {'choklad'});
  });

  test('a shopping row matched in part keeps its reminder', () async {
    final properties = await ShoppingDietaryHintsController.lookupProperties(
      lookup,
      ['Geisha choklad', 'Räksallad'],
    );
    expect(properties.first, contains('dairy'));
  });
}
