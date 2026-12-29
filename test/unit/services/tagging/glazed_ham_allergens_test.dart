/// Glazed ham and Christmas ham say the gluten, egg and mustard of the crust
/// they are often sold with. Run over the committed registry snapshot, the
/// real lookup and the real tagger.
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

  Future<TriState> status(String row, String allergen) async =>
      (await tagged([row])).allergenStatus[allergen] ?? TriState.unknown;

  Future<List<String>> ids(String row) async =>
      (await lookup.lookupFromRaw([row])).matched.map((i) => i.id).toList();

  const crust = ['gluten', 'ägg', 'senap'];

  group('glazed ham holds gluten, egg and mustard', () {
    for (final row in [
      '2 kg griljerad skinka',
      '200 g glaserad skinka',
      '1 kg glazed ham',
      '1 kg baked ham',
    ]) {
      test(row, () async {
        expect(await ids(row), ['griljerad-skinka']);
        for (final allergen in crust) {
          expect(
            await status(row, allergen),
            TriState.contains,
            reason: allergen,
          );
        }
        expect(await status(row, 'fläsk'), TriState.contains);
      });
    }
  });

  group('Christmas ham proves no gluten, egg or mustard absent', () {
    for (final row in [
      '1 julskinka',
      '300 g julskinka, i skivor',
      '2 kg rimmad julskinka',
      '1 griljerad julskinka',
    ]) {
      test(row, () async {
        expect(await ids(row), ['christmas-ham']);
        for (final allergen in crust) {
          expect(
            await status(row, allergen),
            TriState.unknown,
            reason: allergen,
          );
        }
        expect(await status(row, 'fläsk'), TriState.contains);
      });
    }

    test('it still reads free of what no crust holds', () async {
      expect(await status('1 julskinka', 'mjölk'), TriState.free);
      expect(await status('1 julskinka', 'fisk'), TriState.free);
    });
  });

  test('plain ham is unchanged', () async {
    for (final allergen in crust) {
      expect(
        await status('200 g kokt skinka', allergen),
        TriState.free,
        reason: allergen,
      );
    }
  });

  test('unknown prefix before griljerad stays fail-closed', () async {
    for (final row in ['1 kg julgriljerad skinka', 'zhouggriljerad skinka']) {
      final result = await lookup.lookupFromRaw([row]);
      expect(result.coverage, lessThan(1), reason: row);
      final tag = await tagged([row]);
      expect(
        tag.allergenStatus.values,
        isNot(contains(TriState.free)),
        reason: row,
      );
      for (final allergen in crust) {
        expect(
          tag.allergenStatus[allergen],
          TriState.contains,
          reason: '$row $allergen',
        );
      }
    }
  });
}
