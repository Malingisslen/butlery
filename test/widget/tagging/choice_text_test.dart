/// BUT-2483: "Blir {adjective} om du väljer {val}" names the right adjective
/// for every allergen and diet key a choice row can carry, in both languages,
/// and says nothing about what the recipe becomes for a key it cannot name.
library;

import 'package:butlery/l10n/app_localizations_en.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/services/tagging/config/allergen_config.dart';
import 'package:butlery/services/tagging/config/dietary_config.dart';
import 'package:butlery/widgets/tagging/choice_text.dart';
import 'package:flutter_test/flutter_test.dart';

/// key -> (sv adjective, en adjective), written out by hand so a wrong entry
/// in the app's table cannot hide behind itself.
const _expected = <String, (String, String)>{
  'gluten': ('glutenfritt', 'gluten-free'),
  'mjölk': ('mjölkfritt', 'dairy-free'),
  'ägg': ('äggfritt', 'egg-free'),
  'fisk': ('fiskfritt', 'fish-free'),
  'kräftdjur': ('kräftdjursfritt', 'crustacean-free'),
  'blötdjur': ('blötdjursfritt', 'mollusc-free'),
  'trädnötter': ('trädnötsfritt', 'tree-nut-free'),
  'jordnötter': ('jordnötsfritt', 'peanut-free'),
  'soja': ('sojafritt', 'soy-free'),
  'sesam': ('sesamfritt', 'sesame-free'),
  'selleri': ('sellerifritt', 'celery-free'),
  'senap': ('senapsfritt', 'mustard-free'),
  'lupin': ('lupinfritt', 'lupin-free'),
  'sulfiter': ('sulfitfritt', 'sulphite-free'),
  'laktos': ('laktosfritt', 'lactose-free'),
  'alkohol': ('alkoholfritt', 'alcohol-free'),
  'kött': ('köttfritt', 'meat-free'),
  'fläsk': ('fläskfritt', 'pork-free'),
  'nötkött': ('nötköttsfritt', 'beef-free'),
  'skaldjur': ('skaldjursfritt', 'shellfish-free'),
  'nötter': ('nötfritt', 'nut-free'),
  'vegetarisk': ('vegetariskt', 'vegetarian'),
  'vegansk': ('veganskt', 'vegan'),
  'pescetarian': ('pescetarianskt', 'pescatarian'),
  'graviditetssäker': ('graviditetssäkert', 'pregnancy-safe'),
  'barnvänlig': ('barnvänligt', 'child-friendly'),
  'halalanpassad': ('halalanpassat', 'halal-adapted'),
  'kosheranpassad': ('kosheranpassat', 'kosher-adapted'),
  'nötkötsfri': ('nötköttsfritt', 'beef-free'),
  'aip-vänlig': ('aip-vänligt', 'AIP-friendly'),
};

void main() {
  final sv = AppLocalizationsSv();
  final en = AppLocalizationsEn();

  group('the table covers every key a choice row can carry', () {
    test('every allergen key has an adjective', () {
      expect(
        AllergenConfig.allKeys.where((k) => !_expected.containsKey(k)),
        isEmpty,
      );
    });

    test('every diet key has an adjective', () {
      expect(
        DietaryConfig.allKeys.where((k) => !_expected.containsKey(k)),
        isEmpty,
      );
    });

    test('the app table and the expected table hold the same keys', () {
      expect(choiceAdjectiveIds.keys.toSet(), _expected.keys.toSet());
    });
  });

  group('choiceBecomes, one key at a time', () {
    for (final MapEntry(key: key, value: (svWord, enWord))
        in _expected.entries) {
      test('$key reads $svWord / $enWord', () {
        expect(
          choiceBecomes(sv, [key], ['margarin']),
          'Blir $svWord om du väljer margarin',
        );
        expect(
          choiceBecomes(en, [key], ['margarin']),
          'Becomes $enWord if you choose margarin',
        );
      });
    }
  });

  group('choiceBecomes, composed', () {
    test('two picks are joined', () {
      expect(
        choiceBecomes(sv, ['gluten'], ['glutenfri mjölmix', 'majsstärkelse']),
        'Blir glutenfritt om du väljer glutenfri mjölmix och majsstärkelse',
      );
    });

    test('two keys are joined and one adjective is not said twice', () {
      expect(
        choiceBecomes(sv, ['gluten', 'mjölk'], ['margarin']),
        'Blir glutenfritt och mjölkfritt om du väljer margarin',
      );
      expect(
        choiceBecomes(en, ['gluten', 'mjölk'], ['margarin']),
        'Becomes gluten-free and dairy-free if you choose margarin',
      );
      expect(
        choiceBecomes(sv, ['nötkött', 'nötkötsfri'], ['soja']),
        'Blir nötköttsfritt om du väljer soja',
      );
    });
  });

  group('an unmapped key makes no claim', () {
    for (final keys in [
      ['okänd'],
      ['gluten', 'okänd'],
      <String>[],
    ]) {
      test('$keys falls back to the neutral wording', () {
        expect(
          choiceBecomes(sv, keys, ['margarin']),
          'Väljer du margarin går det bra',
        );
        expect(
          choiceBecomes(en, keys, ['margarin']),
          'If you choose margarin, it works out',
        );
      });
    }
  });

  test('every id in the table is a case of the ARB select', () {
    for (final id in choiceAdjectiveIds.values.toSet()) {
      expect(sv.choiceAdjective(id), isNotEmpty, reason: 'sv $id');
      expect(en.choiceAdjective(id), isNotEmpty, reason: 'en $id');
    }
  });
}
