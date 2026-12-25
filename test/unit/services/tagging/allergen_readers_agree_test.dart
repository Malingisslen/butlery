/// BUT-2692: the readers that judge a food from its registry row, without a
/// tagged recipe, never say more than the tagger does. Every row of the
/// committed registry snapshot against every allergen.
library;

import 'dart:convert';
import 'dart:io';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/models/cooking/ingredient_substitution.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/tagging/ingredient_lookup_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/repositories/firebase/firebase_ingredient_repository.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/services/cooking/substitution_safety_filter.dart';
import 'package:butlery/services/tagging/config/allergen_config.dart';
import 'package:butlery/services/tagging/food_allergens.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/phases/tag_phase1_allergen.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _NoUserIngredients extends Mock implements UserIngredientRepository {}

void main() {
  late IngredientLookupService lookup;
  late SubstitutionSafetyFilter filter;
  late List<IngredientData> foods;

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
    foods = await repo.getAll();
    lookup = IngredientLookupService(
      ingredientRepository: repo,
      userIngredientRepository: _NoUserIngredients(),
    );
    filter = SubstitutionSafetyFilter(
      lookupService: lookup,
      currentUserId: () => null,
    );
  });

  Map<String, TriState> statusOf(IngredientLookupResult result) =>
      Phase1AllergenCalculator.calculate(result, null).status;

  test('a substitute is safe only where the tagger says free', () async {
    expect(foods.length, greaterThan(1000));
    final wrong = <String>[];
    var kept = 0;
    for (final food in foods) {
      final status = statusOf(await lookup.lookupFromRaw([food.swedish]));
      for (final entry in AllergenConfig.all) {
        final safe = await filter.safeFor(
          candidates: [IngredientSubstitution(name: food.swedish, ratio: 1)],
          allergenKeys: {entry.key},
        );
        if (safe.isEmpty) continue;
        kept++;
        if (status[entry.key] != TriState.free) {
          wrong.add('${food.swedish}: ${entry.key}');
        }
      }
    }
    expect(wrong, isEmpty, reason: '${wrong.length} of $kept');
    // Withholding everything would pass the line above.
    expect(kept, greaterThan(foods.length * AllergenConfig.all.length / 2));
  });

  test('a food the tagger does not free says so where it is chosen', () {
    final silent = <String>[];
    for (final food in foods) {
      final status = statusOf(
        IngredientLookupResult(
          matched: [food],
          unmatched: const [],
          coverage: 1,
        ),
      );
      final said = FoodAllergens.of(food);
      if (FoodAllergens.readPackage(food)) continue;
      for (final entry in AllergenConfig.all) {
        if (entry.isCombined || said.contains(entry.key)) continue;
        if (status[entry.key] != TriState.free) {
          silent.add('${food.swedish}: ${entry.key}');
        }
      }
    }
    expect(silent, isEmpty, reason: '${silent.length} left unsaid');
  });
}
