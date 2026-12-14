// BUT-2576: a diet hidden from users is still computed and stored on the
// recipe, but no profile or household share tracks it and no picker offers it.

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/household_allergen_share.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/tagging/config/dietary_config.dart';

const _aip = 'aip-vänlig';

void main() {
  group('the hidden set', () {
    test('holds AIP, and the tagger still knows the key', () {
      expect(DietaryConfig.hiddenFromUsers, contains(_aip));
      expect(DietaryConfig.allKeys, containsAll(DietaryConfig.hiddenFromUsers));
      expect(DietaryConfig.getByKey(_aip), isNotNull);
    });

    test('userVisible is the full list minus the hidden set, in order', () {
      expect(DietaryConfig.userVisibleKeys, [
        for (final k in DietaryConfig.allKeys)
          if (!DietaryConfig.hiddenFromUsers.contains(k)) k,
      ]);
      expect(DietaryConfig.userVisibleKeys, isNot(contains(_aip)));
      expect(DietaryConfig.userVisibleKeys, contains('vegansk'));
    });

    test('a stored AIP status still parses on the recipe', () {
      final stored = TagResult(
        tags: const {},
        allergenStatus: const {},
        dietaryStatus: const {_aip: TriState.free, 'vegansk': TriState.free},
        coverage: 1.0,
        generatedAt: DateTime(2026, 12, 11),
        generatorVersion: '2.4.5',
      );
      final result = TagResult.fromFirestore(stored.toFirestore());
      expect(result.dietaryStatus.keys, containsAll([_aip, 'vegansk']));
    });
  });

  group('tracked diets', () {
    test('the picker offers no hidden diet', () {
      for (final key in DietaryConfig.hiddenFromUsers) {
        expect(AllergenPreferenceOptions.dietary.keys, isNot(contains(key)));
      }
      expect(AllergenPreferenceOptions.dietary.keys, contains('vegansk'));
    });

    test('AIP alone is dropped on read', () {
      final prefs = UserAllergenPreferences.fromFirestore({
        'trackedAllergens': ['mjölk'],
        'trackedDietary': [_aip],
      });
      expect(prefs.trackedDietary, isEmpty);
      expect(prefs.trackedAllergens, {'mjölk'});
    });

    test('AIP beside another diet leaves the other diet', () {
      final prefs = UserAllergenPreferences.fromFirestore({
        'trackedAllergens': <String>[],
        'trackedDietary': [_aip, 'vegansk'],
      });
      expect(prefs.trackedDietary, {'vegansk'});
    });

    test('AIP beside a legacy diet: both rules apply', () {
      final prefs = UserAllergenPreferences.fromFirestore({
        'trackedAllergens': <String>[],
        'trackedDietary': [_aip, 'glutenfri'],
      });
      expect(prefs.trackedDietary, isEmpty);
      expect(prefs.trackedAllergens, {'gluten'});
    });

    test('the next save writes the list without AIP', () {
      final prefs = UserAllergenPreferences.fromFirestore({
        'trackedAllergens': <String>[],
        'trackedDietary': [_aip, 'vegansk'],
      });
      expect(prefs.toFirestore()['trackedDietary'], ['vegansk']);
    });

    test('a household share drops AIP too', () {
      final share = HouseholdAllergenShare.fromMap('x', {
        'trackedAllergens': <String>[],
        'trackedDietary': [_aip, 'vegetarisk'],
      });
      expect(share.trackedDietary, {'vegetarisk'});
    });
  });
}
