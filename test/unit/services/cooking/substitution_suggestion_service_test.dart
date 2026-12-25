/// What "Byt ut" offers for one ingredient line (BUT-2488), over the real
/// table, registry and safety filter.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/services/cooking/substitution_safety_filter.dart';
import 'package:butlery/services/cooking/substitution_suggestion_service.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';

import '../../../infrastructure/helpers/registry_snapshot.dart';

void main() {
  late IngredientRepository registry;
  setUpAll(() async => registry = await registrySnapshot());

  Future<List<String>> offered(
    String line, {
    Set<String> allergens = const {},
    Set<String> diets = const {},
  }) async {
    final lookup = IngredientLookupService(
      ingredientRepository: registry,
      userIngredientRepository: NoUserIngredients(),
    );
    final service = SubstitutionSuggestionService(
      lookupService: lookup,
      safetyFilter: SubstitutionSafetyFilter(lookupService: lookup),
      avoided: () => UserAllergenPreferences(
        trackedAllergens: allergens,
        trackedDietary: diets,
      ),
    );
    return [for (final s in await service.suggestFor(line)) s.name];
  }

  test('offers at most three, the best first', () async {
    final names = await offered('2 dl grädde');
    expect(names, hasLength(SubstitutionSuggestionService.maxSuggestions));
    expect(names.first, 'havregrädde');
  });

  test('never offers what the person avoids', () async {
    expect(
      await offered('2 dl grädde', allergens: {'gluten'}),
      isNot(contains('havregrädde')),
    );
    expect(
      await offered('500 g nötfärs', allergens: {'ägg', 'soja'}),
      ['ärtproteinfärs', 'linser', 'kycklingfärs'],
    );
  });

  test('never offers one whose maker decides about the allergen', () async {
    expect(
      await offered('100 g smör', allergens: {'soja'}),
      isNot(contains('växtbaserat smör')),
    );
  });

  test('never offers one that breaks a diet the person follows', () async {
    final names = await offered('500 g nötfärs', diets: {'vegansk'});
    expect(names, ['sojafärs', 'ärtproteinfärs', 'linser']);
  });

  test(
    'a line of two foods gets nothing, since a swap would take both',
    () async {
      expect(await offered('grädde och salt'), isEmpty);
    },
  );

  test('a food the table or the registry lacks gets nothing', () async {
    expect(await offered('2 dl vatten'), isEmpty);
    expect(await offered('1 msk zhoug'), isEmpty);
    expect(await offered('  '), isEmpty);
  });
}
