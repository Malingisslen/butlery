/// BUT-2483 D2: the suggested week's pool may take a dish the household's
/// allergen filter refuses only because a choice line ("smör eller
/// margarin") carries the allergen. Real chain over the committed registry
/// snapshot, as `household_choice_entry_verdict_test.dart`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/repositories/firebase/firebase_ingredient_repository.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart';
import 'package:butlery/viewmodels/menu/menu_generator/menu_pool_prefs.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late IngredientLookupService lookup;
  final generator = TagGenerator(firebaseConfig: null);

  setUpAll(() async {
    final raw =
        jsonDecode(
              File(
                'scripts/crf/data/firebase_ingredients.json',
              ).readAsStringSync(),
            )
            as List;
    final firestore = FakeFirebaseFirestore();
    for (final record in raw.whereType<Map>()) {
      final map = record.cast<String, dynamic>();
      final id = map['id']?.toString();
      if (id == null || id.isEmpty) continue;
      await firestore
          .collection(FirestoreCollections.ingredients)
          .doc(id)
          .set(map);
    }
    final repo = FirebaseIngredientRepository(firestore: firestore);
    await repo.initialize();
    lookup = IngredientLookupService(
      ingredientRepository: repo,
      userIngredientRepository: _NoUserIngredients(),
    );
  });

  Future<Recipe> tagged(String id, List<String> lines) async {
    final recipe = Recipe.personal(
      title: id,
      description: '',
      ingredients: lines,
      instructions: const [],
      mealType: 'middag',
    );
    final result = generator.generate(
      ingredients: await lookup.lookupFromRaw(lines),
      recipe: recipe,
    );
    return recipe.copyWith(tagResult: result);
  }

  const rest = ['500 g potatis', '1 gul lök', 'salt'];
  const butter = '50 g smör eller margarin';
  const avoidsMilk = UserAllergenPreferences(
    trackedAllergens: {'mjölk'},
    trackedDietary: {},
  );

  List<String> ids(List<Recipe> recipes) => [
    for (final r in recipes) r.core.title,
  ];

  test('"smör eller margarin" is taken by choice for a household avoiding '
      'mjölk, while the household filter still refuses it', () async {
    final r = await tagged('smor', [...rest, butter]);
    expect(
      MenuPoolPrefs.filterByPrefs([r], avoidsMilk, allergens: true),
      isEmpty,
      reason: 'the household filter stays strict',
    );
    expect(ids(MenuPoolPrefs.admittedByChoice([r], avoidsMilk)), ['smor']);
  });

  test('another line carrying mjölk keeps the dish out', () async {
    final r = await tagged('mjolk', [...rest, butter, '2 dl mjölk']);
    expect(MenuPoolPrefs.admittedByChoice([r], avoidsMilk), isEmpty);
  });

  test(
    'an alternative the registry does not know keeps the dish out',
    () async {
      final r = await tagged('okand', [...rest, '50 g smör eller zorbafett']);
      expect(MenuPoolPrefs.admittedByChoice([r], avoidsMilk), isEmpty);
    },
  );

  test('a person\'s own CONTAINS on mjölk keeps the dish out', () async {
    final r = (await tagged('rattad', [...rest, butter])).copyWith(
      tagOverrides: const TagOverrides(
        allergenOverrides: {'mjölk': TriState.contains},
      ),
    );
    expect(MenuPoolPrefs.admittedByChoice([r], avoidsMilk), isEmpty);
  });

  test('a stale tag result keeps the dish out', () async {
    final fresh = await tagged('gammal', [...rest, butter]);
    final r = fresh.copyWith(
      tagResult: fresh.tagResult!.copyWith(generatorVersion: '2.0.0'),
    );
    expect(r.tagResult!.needsRetagging, isTrue, reason: 'premise');
    expect(MenuPoolPrefs.admittedByChoice([r], avoidsMilk), isEmpty);
  });

  test('a dish the filter already lets through is not counted as taken by '
      'choice', () async {
    final r = await tagged('fri', rest);
    expect(
      MenuPoolPrefs.filterByPrefs([r], avoidsMilk, allergens: true),
      hasLength(1),
      reason: 'premise: plainly free',
    );
    expect(MenuPoolPrefs.admittedByChoice([r], avoidsMilk), isEmpty);
  });

  test('another avoided allergen the dish contains keeps it out', () async {
    final r = await tagged('vete', [...rest, butter, '2 dl vetemjöl']);
    expect(
      MenuPoolPrefs.admittedByChoice(
        [r],
        avoidsMilk.copyWith(trackedAllergens: {'mjölk', 'gluten'}),
      ),
      isEmpty,
    );
    expect(
      ids(MenuPoolPrefs.admittedByChoice([r], avoidsMilk)),
      ['vete'],
      reason: 'control: gluten alone was what kept it out',
    );
  });
}

class _NoUserIngredients implements UserIngredientRepository {
  @override
  Future<IngredientData?> findByName(String userId, String name) async => null;
  @override
  Future<IngredientData?> getById(String userId, String ingredientId) async =>
      null;
  @override
  Future<List<IngredientData>> getAll(String userId) async => const [];
  @override
  Future<IngredientData> create(
    String userId,
    IngredientData ingredient,
  ) async => ingredient;
  @override
  Future<void> update(String userId, IngredientData ingredient) async {}
  @override
  Future<void> delete(String userId, String ingredientId) async {}
  @override
  Stream<List<IngredientData>> watchAll(String userId) =>
      Stream.value(const []);
}
