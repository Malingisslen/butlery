/// "Vilka äter?": which eater avoids an allergen the meal's dish contains,
/// and why an eater whose allergies or dish could not be checked is never
/// reported as clear.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/viewmodels/menu/meal_eater_allergens.dart';
import 'package:butlery/viewmodels/menu/menu_generator.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/correction_reader.dart';

Recipe _dish(
  Map<String, TriState> allergen, {
  bool tagged = true,
  String generatorVersion = kTagGeneratorVersion,
  Map<String, TriState> overrides = const {},
}) {
  final base = RecipeFactory.build(id: 'dish', title: 'Rätt');
  return Recipe(
    core: base.core.copyWith(
      tagResult: tagged
          ? TagResult(
              tags: const {},
              allergenStatus: allergen,
              dietaryStatus: const {},
              coverage: 1.0,
              generatedAt: DateTime(2026),
              generatorVersion: generatorVersion,
            )
          : null,
      tagOverrides: overrides.isEmpty
          ? null
          : TagOverrides(allergenOverrides: overrides),
    ),
    type: base.type,
  ).correctedBy();
}

UserAllergenPreferences _avoids(
  Set<String> allergens, {
  bool includeUnknown = true,
}) => UserAllergenPreferences(
  trackedAllergens: allergens,
  trackedDietary: const {},
  includeUnknownInMenu: includeUnknown,
);

void main() {
  setUp(() => readRecipesAs(kViewerId));

  group('one eater against one dish', () {
    test('names every avoided allergen the dish contains, and only those', () {
      final dish = _dish({
        'mjölk': TriState.contains,
        'gluten': TriState.contains,
        'nötter': TriState.free,
        'ägg': TriState.contains,
      });
      final result = MealEaterAllergens.check(dish, [
        EaterAllergenSource.known(
          'anna',
          _avoids({'mjölk', 'nötter', 'gluten'}),
        ),
      ]);
      final anna = result.findingFor('anna')!;
      expect(anna.contains, ['gluten', 'mjölk']);
      expect(anna.unchecked, isEmpty);
      expect(anna.hasConflict, isTrue);
      expect(anna.isClear, isFalse);
    });

    test('an allergen the dish could not be checked for is unchecked, not '
        'contains and not clear', () {
      final dish = _dish({'nötter': TriState.unknown});
      final result = MealEaterAllergens.check(dish, [
        EaterAllergenSource.known('anna', _avoids({'nötter'})),
      ]);
      final anna = result.findingFor('anna')!;
      expect(anna.contains, isEmpty);
      expect(anna.unchecked, ['nötter']);
      expect(anna.hasConflict, isFalse);
      expect(anna.isClear, isFalse);
    });

    test('a dish proven free of everything the eater avoids is clear', () {
      final dish = _dish({'nötter': TriState.free, 'mjölk': TriState.contains});
      final result = MealEaterAllergens.check(dish, [
        EaterAllergenSource.known('anna', _avoids({'nötter'})),
      ]);
      expect(result.findingFor('anna')!.isClear, isTrue);
    });

    test('a dish with no tag result reads unchecked for every avoided '
        'allergen', () {
      final dish = _dish(const {}, tagged: false);
      final result = MealEaterAllergens.check(dish, [
        EaterAllergenSource.known('anna', _avoids({'nötter', 'gluten'})),
      ]);
      final anna = result.findingFor('anna')!;
      expect(anna.contains, isEmpty);
      expect(anna.unchecked, ['gluten', 'nötter']);
    });

    test('a manual override on an untagged dish still names the allergen', () {
      final dish = _dish(
        const {},
        tagged: false,
        overrides: {'nötter': TriState.contains},
      );
      final result = MealEaterAllergens.check(dish, [
        EaterAllergenSource.known('anna', _avoids({'nötter'})),
      ]);
      expect(result.findingFor('anna')!.contains, ['nötter']);
    });

    test('a manual FREE override clears what the tagger found', () {
      final dish = _dish(
        {'mjölk': TriState.contains},
        overrides: {'mjölk': TriState.free},
      );
      final result = MealEaterAllergens.check(dish, [
        EaterAllergenSource.known('anna', _avoids({'mjölk'})),
      ]);
      expect(result.findingFor('anna')!.isClear, isTrue);
    });

    test('a FREE from an older tagger is not trusted', () {
      final dish = _dish({'gluten': TriState.free}, generatorVersion: '0.0.1');
      final result = MealEaterAllergens.check(dish, [
        EaterAllergenSource.known('anna', _avoids({'gluten'})),
      ]);
      expect(result.findingFor('anna')!.unchecked, ['gluten']);
    });

    test('an eater whose allergies are unknown is never clear, even on a '
        'dish that contains nothing', () {
      final dish = _dish({'nötter': TriState.free});
      final result = MealEaterAllergens.check(dish, [
        const EaterAllergenSource.unknown('bertil'),
      ]);
      final bertil = result.findingFor('bertil')!;
      expect(bertil.allergiesUnknown, isTrue);
      expect(bertil.contains, isEmpty);
      expect(bertil.isClear, isFalse);
    });

    test('an eater who declared no allergies is clear on any dish', () {
      final dish = _dish(const {}, tagged: false);
      final result = MealEaterAllergens.check(dish, [
        const EaterAllergenSource.known('cecilia', null),
        const EaterAllergenSource.known('david', UserAllergenPreferences.none),
      ]);
      expect(result.findingFor('cecilia')!.isClear, isTrue);
      expect(result.findingFor('david')!.isClear, isTrue);
    });
  });

  group('the meal, for whoever is ticked', () {
    final dish = _dish({
      'mjölk': TriState.contains,
      'nötter': TriState.free,
      'gluten': TriState.unknown,
    });
    final roster = [
      EaterAllergenSource.known('anna', _avoids({'mjölk'})),
      EaterAllergenSource.known('erik', _avoids({'nötter'})),
      EaterAllergenSource.known('frida', _avoids({'gluten'})),
      const EaterAllergenSource.unknown('bertil'),
    ];
    final result = MealEaterAllergens.check(dish, roster);

    test('conflicts follow the ticked set, in the order given', () {
      expect(
        result.conflictsAmong(['erik', 'anna']).map((f) => f.memberId),
        ['anna'],
      );
      expect(result.conflictsAmong(['erik', 'frida', 'bertil']), isEmpty);
    });

    test('all clear only when every ticked eater is clear', () {
      expect(result.allClearAmong(['erik']), isTrue);
      expect(result.allClearAmong(['erik', 'anna']), isFalse);
      expect(result.allClearAmong(['erik', 'frida']), isFalse);
      expect(result.allClearAmong(['erik', 'bertil']), isFalse);
    });

    test('an eater the check was not given is not clear', () {
      expect(result.findingFor('okänd'), isNull);
      expect(result.allClearAmong(['erik', 'okänd']), isFalse);
    });

    test('a dish that is not loaded judges nobody and clears nobody', () {
      final unjudged = MealEaterAllergens.check(null, roster);
      expect(unjudged.judged, isFalse);
      expect(unjudged.findingFor('erik'), isNull);
      expect(unjudged.conflictsAmong(['anna']), isEmpty);
      expect(unjudged.allClearAmong(['erik']), isFalse);
      expect(unjudged.allClearAmong(const []), isFalse);
    });
  });

  // The same verdict the menu filter reaches, per allergen and per caution
  // setting, so the sheet cannot clear a dish the calendar marks.
  test('agrees with the menu filter for every status and caution setting', () {
    const keys = ['gluten', 'mjölk'];
    for (final a in TriState.values) {
      for (final b in TriState.values) {
        for (final includeUnknown in [true, false]) {
          final dish = _dish({keys[0]: a, keys[1]: b});
          final prefs = _avoids(keys.toSet(), includeUnknown: includeUnknown);
          final finding = MealEaterAllergens.check(dish, [
            EaterAllergenSource.known('x', prefs),
          ]).findingFor('x')!;
          final filterKeeps = MenuGenerator.filterByPrefs(
            [dish],
            prefs,
            allergens: true,
          ).isNotEmpty;
          final findingKeeps =
              finding.contains.isEmpty &&
              (includeUnknown || finding.unchecked.isEmpty);
          expect(
            findingKeeps,
            filterKeeps,
            reason: '$a/$b includeUnknown=$includeUnknown',
          );
        }
      }
    }
  });
}
