/// BUT-2483: the verdicts read with a household's answers counted. Run over the
/// committed registry snapshot, the real lookup and the real first phase.
library;

import 'package:butlery/models/tagging/household_tag_result.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/repositories/firebase/firebase_ingredient_repository.dart';
import 'package:butlery/services/tagging/household_meaning_key.dart';
import 'package:butlery/services/tagging/household_statuses.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/phases/tag_phase1_base.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/registry_snapshot.dart';

void main() {
  late FirebaseIngredientRepository registry;
  late IngredientLookupService lookup;
  final phase1 = TagPhase1Base();

  setUpAll(() async {
    registry = await registrySnapshot();
    lookup = IngredientLookupService(
      ingredientRepository: registry,
      userIngredientRepository: NoUserIngredients(),
    );
  });

  /// [rows] read by a household that says `zhoug` is [id].
  Future<HouseholdTagResult?> read(List<String> rows, {String? id}) async {
    final meanings = <String, IngredientData>{
      if (id != null)
        HouseholdMeaningKey.of('zhoug')!: (await registry.getById(id))!,
    };
    final found = await lookup.lookupFromRaw(rows, meanings: meanings);
    return HouseholdStatuses.read(
      found.household,
      RecipeFactory.build(ingredients: rows),
      phase1,
    );
  }

  test('without an answered line there is no household reading', () async {
    expect(await read(['2 msk zhoug', '1 lök']), isNull);
  });

  test('with every name known, what nothing holds is free', () async {
    final result = (await read(['2 msk zhoug', '1 lök'], id: 'koriander'))!;

    expect(result.coverage, 1.0);
    expect(result.allergenStatus['mjölk'], TriState.free);
    expect(result.answers.keys, ['zhoug']);
  });

  test('with a name still unknown, nothing is free', () async {
    final result = (await read(
      ['2 msk zhoug', '1 dl mirepoix'],
      id: 'koriander',
    ))!;

    expect(result.coverage, lessThan(1));
    expect(result.allergenStatus.values, isNot(contains(TriState.free)));
  });

  test('what the answer or another line holds stays CONTAINS', () async {
    final result = (await read(
      ['2 msk zhoug', '1 dl mjölk'],
      id: 'peanuts',
    ))!;

    expect(result.allergenStatus['jordnötter'], TriState.contains);
    expect(result.allergenStatus['mjölk'], TriState.contains);
  });

  test('a brand-dependent answer is never free of what it may hold', () async {
    final result = (await read(['50 g zhoug', '1 lök'], id: 'dressing'))!;

    expect(result.allergenStatus['mjölk'], TriState.unknown);
    expect(result.allergenStatus['laktos'], TriState.unknown);
    expect(result.allergenStatus['ägg'], TriState.unknown);
    expect(result.allergenStatus['fisk'], TriState.free);

    final fruit = (await read(['50 g zhoug', '1 lök'], id: 'frukt'))!;
    expect(fruit.allergenStatus['sulfiter'], TriState.unknown);
  });

  test('an answer usually without something is free of it', () async {
    final result = (await read(['50 g zhoug', '1 lök'], id: 'margarine'))!;

    expect(result.allergenStatus['mjölk'], TriState.free);
    expect(result.allergenStatus['laktos'], TriState.free);
    expect(result.dietaryStatus['vegansk'], TriState.free);
  });
}
