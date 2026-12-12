/// BUT-2483 D1: a dish on a week reads "fritt med val" only from the choices
/// stored on that dish. Real chain over the committed registry snapshot, as
/// `household_choice_verdict_test.dart`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/repositories/firebase/firebase_ingredient_repository.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/services/tagging/household_choice_verdict.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import '../menu/entry_choice_fixtures.dart';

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

  Future<Recipe> tagged(List<String> lines) async {
    final recipe = Recipe.personal(
      title: 'Prov',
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
  const milk = {'mjölk'};

  EntryVariant choice(Recipe r, String chosen, {int line = 3}) => EntryVariant(
    ingredientIndex: line,
    lineHash: LineChoices.hashOf(r.core.ingredients[line]),
    chosen: chosen,
    reasonKey: 'mjölk',
    auto: true,
  );

  ChoiceVerdict milkRead(Recipe r, List<EntryVariant> v) =>
      HouseholdChoiceVerdict.forEntry(
        r,
        v,
        allergens: milk,
        diets: const {},
      ).allergens['mjölk']!.verdict;

  test('the stored margarine reads free with margarin, and says check the '
      'package', () async {
    final r = await tagged([...rest, butter]);
    final v = HouseholdChoiceVerdict.forEntry(
      r,
      [choice(r, 'margarin')],
      allergens: milk,
      diets: const {},
    ).allergens['mjölk']!;
    expect(v.verdict, ChoiceVerdict.freeWithChoice);
    expect(v.picks.keys, [3]);
    expect(v.picks[3]!.name, 'margarin');
    expect(v.checkPackage, isTrue);
  });

  test(
    'the original alternative stored as the choice still contains',
    () async {
      final r = await tagged([...rest, butter]);
      expect(milkRead(r, [choice(r, 'smör')]), ChoiceVerdict.contains);
    },
  );

  test('a dish with no stored choice contains', () async {
    final r = await tagged([...rest, butter]);
    expect(milkRead(r, const []), ChoiceVerdict.contains);
  });

  test(
    'a choice stored for the line as it was before an edit does not count',
    () async {
      final r = await tagged([...rest, butter]);
      final stale = EntryVariant(
        ingredientIndex: 3,
        lineHash: LineChoices.hashOf('50 g smör eller olja'),
        chosen: 'margarin',
      );
      expect(milkRead(r, [stale]), ChoiceVerdict.contains);
    },
  );

  test('a choice for another line index does not count', () async {
    final r = await tagged([...rest, butter]);
    final wrongIndex = EntryVariant(
      ingredientIndex: 0,
      lineHash: LineChoices.hashOf(butter),
      chosen: 'margarin',
    );
    expect(milkRead(r, [wrongIndex]), ChoiceVerdict.contains);
  });

  test('a swap or a choice for one person does not free the dish', () async {
    final r = await tagged([...rest, butter]);
    final mine = choice(r, 'margarin');
    final swap = EntryVariant(
      ingredientIndex: mine.ingredientIndex,
      lineHash: mine.lineHash,
      chosen: 'margarin',
      kind: EntryVariantKind.swap,
    );
    final forOne = EntryVariant(
      ingredientIndex: mine.ingredientIndex,
      lineHash: mine.lineHash,
      chosen: 'margarin',
      personId: 'p1',
    );
    expect(milkRead(r, [swap]), ChoiceVerdict.contains);
    expect(milkRead(r, [forOne]), ChoiceVerdict.contains);
  });

  test(
    'two rows that disagree on one line leave it without a choice',
    () async {
      final r = await tagged([...rest, butter]);
      expect(
        milkRead(r, [choice(r, 'margarin'), choice(r, 'smör')]),
        ChoiceVerdict.contains,
      );
      expect(
        milkRead(r, [choice(r, 'smör'), choice(r, 'margarin')]),
        ChoiceVerdict.contains,
      );
    },
  );

  test('two carrier lines with a choice on only one still contain', () async {
    final r = await tagged([
      ...rest,
      butter,
      '2 dl grädde eller havregrädde',
    ]);
    expect(
      r.tagResult!.lineChoices!.lines.map((l) => l.index),
      [3, 4],
      reason: 'premise: both lines are choice lines',
    );
    final one = [choice(r, 'margarin')];
    expect(milkRead(r, one), ChoiceVerdict.contains);
    expect(
      milkRead(r, [...one, choice(r, 'havregrädde', line: 4)]),
      ChoiceVerdict.freeWithChoice,
      reason: 'control: the same dish with both lines chosen is free',
    );
  });

  test('a stored choice naming an alternative the registry does not know '
      'does not count', () async {
    final r = await tagged([...rest, '50 g smör eller zorbafett']);
    expect(milkRead(r, [choice(r, 'zorbafett')]), ChoiceVerdict.contains);
  });

  test('a stored choice whose alternative is not fully known does not count '
      'even when it lists no allergen', () {
    final base = butterOrMargarine();
    final choices = base.tagResult!.lineChoices!;
    final line = choices.lines.single;
    final r = base.copyWith(
      tagResult: base.tagResult!.copyWith(
        lineChoices: LineChoices(
          lines: [
            ChoosableLine(
              index: 0,
              hash: line.hash,
              alternatives: [
                line.alternatives.first,
                const LineAlternative(
                  name: 'margarin',
                  allergens: {},
                  diets: {},
                  known: false,
                ),
              ],
            ),
          ],
          freeAllergens: choices.freeAllergens,
          freeDiets: choices.freeDiets,
        ),
      ),
    );
    final v = EntryVariant(
      ingredientIndex: 0,
      lineHash: line.hash,
      chosen: 'margarin',
    );
    expect(milkRead(r, [v]), ChoiceVerdict.contains);
    expect(
      milkRead(butterOrMargarine(), [v]),
      ChoiceVerdict.freeWithChoice,
      reason: 'control: the same choice on the fully known alternative',
    );
  });

  test(
    'a person\'s own CONTAINS on mjölk is never turned into a choice',
    () async {
      final tagged0 = await tagged([...rest, butter]);
      final r = tagged0.copyWith(
        tagOverrides: const TagOverrides(
          allergenOverrides: {'mjölk': TriState.contains},
        ),
      );
      expect(milkRead(r, [choice(r, 'margarin')]), ChoiceVerdict.contains);
    },
  );

  test(
    'a choice free of one avoided key still contains another it carries',
    () async {
      final r = await tagged([...rest, '2 dl grädde eller havregrädde']);
      final verdict = HouseholdChoiceVerdict.forEntry(
        r,
        [choice(r, 'havregrädde')],
        allergens: {'mjölk', 'gluten'},
        diets: const {},
      );
      expect(
        verdict.allergens['mjölk']!.verdict,
        ChoiceVerdict.freeWithChoice,
      );
      expect(verdict.allergens['gluten']!.verdict, ChoiceVerdict.contains);
    },
  );

  test(
    'a diet is freed by the stored alternative the same way an allergen is',
    () async {
      final r = await tagged([...rest, '2 dl grädde eller havregrädde']);
      final verdict = HouseholdChoiceVerdict.forEntry(
        r,
        [choice(r, 'havregrädde')],
        allergens: const {},
        diets: {'vegansk'},
      );
      expect(verdict.diets['vegansk']!.verdict, ChoiceVerdict.freeWithChoice);
    },
  );

  test('a tag result from an older generator gives no choice through a '
      'stored margarine (BUT-2483 D2)', () async {
    final fresh = await tagged([...rest, butter]);
    final r = fresh.copyWith(
      tagResult: fresh.tagResult!.copyWith(generatorVersion: '2.0.0'),
    );
    expect(r.tagResult!.needsRetagging, isTrue, reason: 'premise: stale');
    expect(milkRead(r, [choice(r, 'margarin')]), ChoiceVerdict.contains);
    expect(
      milkRead(fresh, [choice(fresh, 'margarin')]),
      ChoiceVerdict.freeWithChoice,
      reason: 'control: the same choice on the current tag result',
    );
  });

  test(
    'a line outside the choice line that is not known free blocks it',
    () async {
      final r = await tagged([...rest, butter, '50 g zorbafett']);
      expect(
        r.tagResult!.lineChoices!.lines.single.index,
        3,
        reason: 'premise: only the smör line is a choice',
      );
      final read = milkRead(r, [choice(r, 'margarin')]);
      expect(read, ChoiceVerdict.contains);
    },
  );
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
