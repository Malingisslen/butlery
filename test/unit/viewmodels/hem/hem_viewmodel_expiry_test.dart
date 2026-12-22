// Row 3's suggestion on Hem, ranked by what in the pantry expires soonest
// (Malin 2026-12-20, "Rangordna efter färskvaror").

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart';
import 'package:butlery/viewmodels/hem/hem_viewmodel.dart';

import '../../../infrastructure/builders/recipe_builder.dart';
import '../../../test_support/pantry_rows.dart';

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
    ..title = 'Recept $id'
    ..ingredients = ingredients;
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
  return builder.build();
}

/// The pantry with each named item expiring in that many days.
Future<List<PantryItem>> Function() _expiring(Map<String, int> days) =>
    () async => [
      for (final MapEntry(:key, :value) in days.entries)
        pantryRow(key, expiry: DateTime(2026, 7, 10 + value, 12)),
    ];

HemViewModel _vm(
  List<Recipe> library, {
  UserAllergenPreferences prefs = UserAllergenPreferences.none,
  Future<List<PantryItem>> Function()? pantry,
}) => HemViewModel(
  readWeek: (_) async => _emptyWeek(),
  recipeById: (_) => null,
  pantry: pantry ?? () async => const [],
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
    _uses('a', ['vetemjöl']),
    _uses('b', ['mjölk']),
    _uses('c', ['ägg']),
  ];

  test('the recipe using what expires soonest is suggested first, and '
      '"Byt förslag" goes down the ranking', () async {
    final vm = _vm(library, pantry: _expiring({'mjölk': 2, 'ägg': 0}));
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
    for (final source in <Future<List<PantryItem>> Function()?>[
      null,
      () async => throw StateError('pantry'),
      _expiring({'grädde': 0}),
      _expiring({'ägg': -1, 'vetemjöl': 9}),
    ]) {
      final vm = _vm(library, pantry: source);
      expect(await _shown(vm), rotated);
      expect(await _next(vm), rotatedNext);
      vm.dispose();
    }
  });

  test('a recipe the allergen filter refuses is never suggested, even when '
      'its ingredient expires today', () async {
    final vm = _vm(
      [
        _uses('gluten', ['mjölk'], gluten: TriState.contains),
        _uses('unknown', ['mjölk'], gluten: TriState.unknown),
        _uses('free', ['vetemjöl'], gluten: TriState.free),
        _uses('freeEgg', ['ägg'], gluten: TriState.free),
      ],
      prefs: _glutenAllergy,
      pantry: _expiring({'mjölk': 0, 'ägg': 3}),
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
    final vm = _vm(library, pantry: pantry.items);
    expect(await _shown(vm), isNotNull);
    expect(reads, 1);
    vm.dispose();
  });

  test('a suggestion says "allt i skafferiet" only when nothing is '
      'missing', () async {
    final both = [
      _uses('both', ['2 dl vetemjöl', '2 ägg']),
    ];
    for (final (names, all) in [
      (['vetemjöl'], false),
      (['vetemjöl', 'ägg'], true),
    ]) {
      final vm = _vm(both, pantry: () async => names.map(pantryRow).toList());
      expect(await _shown(vm), 'both');
      expect(vm.hero?.allInPantry, all);
      vm.dispose();
    }
  });
}
