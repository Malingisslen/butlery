// Row 3's suggestion on Hem, ranked by what in the pantry expires soonest
// (Malin 2026-12-20, "Rangordna efter färskvaror").

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart';
import 'package:butlery/viewmodels/hem/hem_viewmodel.dart';

import '../../../infrastructure/builders/recipe_builder.dart';

// Friday 10 July 2026, evening: a day whose rotation does not pick the
// ranked top, so a test can tell the two orders apart.
final _day = DateTime(2026, 7, 10, 18);

const _glutenAllergy = UserAllergenPreferences(
  trackedAllergens: {'gluten'},
  trackedDietary: {},
  includeUnknownInMenu: true,
);

WeeklyMenuPlanRead _emptyWeek() => WeeklyMenuPlanRead(
  plan: WeeklyMenuPlan.empty(userId: 'u1', date: _day),
  readFailed: false,
);

Recipe _uses(String id, List<String> ingredients, {TriState? gluten}) {
  final builder = RecipeBuilder()
    ..id = id
    ..title = 'Recept $id';
  if (gluten != null) {
    builder.withTagResult(
      TagResult(
        tags: const {},
        allergenStatus: {'gluten': gluten},
        dietaryStatus: const {},
        coverage: 1.0,
        generatedAt: DateTime(2026, 1, 1),
        generatorVersion: kTagGeneratorVersion,
        hasCoverageAnomaly: false,
      ),
    );
  }
  final recipe = builder.build();
  recipe.core.ingredientsNormalized = ingredients;
  return recipe;
}

HemViewModel _vm(
  List<Recipe> library, {
  UserAllergenPreferences prefs = UserAllergenPreferences.none,
  Future<Map<String, int>> Function()? expiring,
  Future<Set<String>> Function()? pantryIds,
}) => HemViewModel(
  readWeek: (_) async => _emptyWeek(),
  recipeById: (_) => null,
  pantryIngredientIds: pantryIds ?? () async => const {},
  pantryExpiringSoon: expiring,
  isOnline: () => true,
  library: () => library,
  householdPrefs: () async => prefs,
);

Future<String?> _shown(HemViewModel vm) async {
  await withClock(Clock.fixed(_day), vm.load);
  return vm.hero?.recipe?.id;
}

Future<String?> _next(HemViewModel vm) async {
  await withClock(Clock.fixed(_day), vm.nextSuggestion);
  return vm.hero?.recipe?.id;
}

void main() {
  final library = [
    _uses('a', ['flour']),
    _uses('b', ['milk']),
    _uses('c', ['egg']),
  ];

  test('the recipe using what expires soonest is suggested first, and '
      '"Byt förslag" goes down the ranking', () async {
    final vm = _vm(library, expiring: () async => {'milk': 2, 'egg': 0});
    expect(await _shown(vm), 'c');
    expect(vm.hero?.isSuggestion, isTrue);
    expect(await _next(vm), 'b');
    expect(await _next(vm), 'a');
    expect(await _next(vm), 'c');
    vm.dispose();
  });

  test('no source, a failing source or no match: the day rotation as '
      'before', () async {
    // What the day rotation shows on _day, and after one "Byt förslag".
    const rotated = 'b';
    const rotatedNext = 'c';
    for (final source in <Future<Map<String, int>> Function()?>[
      null,
      () async => throw StateError('pantry'),
      () async => {'cream': 0},
    ]) {
      final vm = _vm(library, expiring: source);
      expect(await _shown(vm), rotated);
      expect(await _next(vm), rotatedNext);
      vm.dispose();
    }
  });

  test('a recipe the allergen filter refuses is never suggested, even when '
      'its ingredient expires today', () async {
    final vm = _vm(
      [
        _uses('gluten', ['milk'], gluten: TriState.contains),
        _uses('unknown', ['milk'], gluten: TriState.unknown),
        _uses('free', ['flour'], gluten: TriState.free),
        _uses('freeEgg', ['egg'], gluten: TriState.free),
      ],
      prefs: _glutenAllergy,
      expiring: () async => {'milk': 0, 'egg': 3},
    );
    expect(await _shown(vm), 'freeEgg');
    final seen = <String?>{'freeEgg'};
    for (var i = 0; i < 5; i++) {
      seen.add(await _next(vm));
    }
    expect(seen, {'freeEgg', 'free'});
    vm.dispose();
  });

  test('one suggestion costs one pantry read, shared by the pantry line '
      'and the ranking', () async {
    var reads = 0;
    final pantry = HemPantryRead(() async {
      reads++;
      return const [];
    });
    final vm = _vm(
      library,
      expiring: pantry.expiringSoon,
      pantryIds: pantry.ingredientIds,
    );
    expect(await _shown(vm), isNotNull);
    expect(reads, 1);
    vm.dispose();
  });
}
