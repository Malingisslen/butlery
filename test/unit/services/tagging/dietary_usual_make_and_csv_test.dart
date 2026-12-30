/// BUT-2792: 1-in-5 (`UsualMake.openFor` / `UnknownMake`) withholding in
/// `Phase1DietaryCalculator` for vegan, vegetarian, and kosher diets, plus
/// registry/CSV fixes for tapenade, massaman curry paste, light margarine,
/// and pepparkakor.
///
/// Runs over both config branches (static fallback and seeded Firebase
/// `tag_configs`) and the committed ingredient registry snapshot.
library;

import 'dart:convert';
import 'dart:io';

import 'package:butlery/models/tagging/firebase_tag_config.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/tagging/ingredient_lookup_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/phases/tag_phase1_allergen.dart';
import 'package:butlery/services/tagging/phases/tag_phase1_dietary.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../infrastructure/helpers/registry_snapshot.dart';

FirebaseTagConfig _seededConfig() {
  Map<String, dynamic> load(String name) =>
      jsonDecode(
            File('scripts/output/tagConfigs/$name.json').readAsStringSync(),
          )
          as Map<String, dynamic>;
  return FirebaseTagConfig.fromDocuments(
    allergensData: load('allergens'),
    dietaryData: load('dietary'),
    cuisinesData: load('cuisines'),
    propertiesData: load('properties'),
    displayData: load('display'),
  );
}

const _branches = [('static fallback', false), ('firebase config', true)];

void main() {
  late IngredientLookupService lookup;
  late List<IngredientData> registry;

  setUpAll(() async {
    lookup = IngredientLookupService(
      ingredientRepository: await registrySnapshot(),
      userIngredientRepository: NoUserIngredients(),
    );
    registry = [
      for (final row
          in (jsonDecode(
                    File(
                      'scripts/crf/data/firebase_ingredients.json',
                    ).readAsStringSync(),
                  )
                  as List)
              .cast<Map<String, dynamic>>())
        IngredientData(
          id: row['id'] as String,
          swedish: row['swedish'] as String,
          english: (row['english'] as String?) ?? '',
          group: row['group'] as String,
          properties: {...(row['properties'] as List).cast<String>()},
        ),
    ];
  });

  IngredientData byId(String id) => registry.singleWhere((r) => r.id == id);

  for (final (branch, seeded) in _branches) {
    final config = seeded ? _seededConfig() : null;

    group('[$branch] 1-in-5 dietary withholding via UsualMake.openFor', () {
      for (final (id, expected) in [
        // 32/39 egg, 11/39 dairy → not proven vegan; still vegetarian
        (
          'dressing',
          {'vegansk': TriState.unknown, 'vegetarisk': TriState.free},
        ),
        // 3/4 egg → not proven vegan; still vegetarian
        (
          'beetroot-salad',
          {'vegansk': TriState.unknown, 'vegetarisk': TriState.free},
        ),
        // 4/6 dairy → not proven vegan; still vegetarian
        (
          'blockchoklad',
          {'vegansk': TriState.unknown, 'vegetarisk': TriState.free},
        ),
        // 1/2 crustacean (shrimp paste) → not proven vegan, vegetarian, or kosher
        (
          'curry-paste-red',
          {
            'vegansk': TriState.unknown,
            'vegetarisk': TriState.unknown,
            'kosheranpassad': TriState.unknown,
          },
        ),
        // 4/11 dairy, 3/11 egg → not proven vegan; still vegetarian
        (
          'hamburger-buns',
          {'vegansk': TriState.unknown, 'vegetarisk': TriState.free},
        ),
        // 2/8 dairy, 2/8 egg → not proven vegan; still vegetarian
        (
          'veggie-burger',
          {'vegansk': TriState.unknown, 'vegetarisk': TriState.free},
        ),
        // 2/3 dairy → not proven vegan; still vegetarian
        ('gnocchi', {'vegansk': TriState.unknown, 'vegetarisk': TriState.free}),
        // Fresh sheets often contain egg → not proven vegan; still vegetarian
        (
          'wonton-wrappers',
          {'vegansk': TriState.unknown, 'vegetarisk': TriState.free},
        ),
        // Malin's 2.4.23 decision: margarine (1/20 dairy) stays vegan/vegetarian/kosher FREE
        (
          'margarine',
          {
            'vegansk': TriState.free,
            'vegetarisk': TriState.free,
            'kosheranpassad': TriState.free,
          },
        ),
        // Malin's 2.4.23 decision: dark chocolate (3/25 dairy) stays vegan/vegetarian/kosher FREE
        (
          'dark-chocolate',
          {
            'vegansk': TriState.free,
            'vegetarisk': TriState.free,
            'kosheranpassad': TriState.free,
          },
        ),
      ]) {
        test('$id gives $expected', () {
          final result = Phase1DietaryCalculator.calculate(
            IngredientLookupResult(
              matched: [byId(id)],
              unmatched: const [],
              coverage: 1.0,
            ),
            config,
          );
          for (final MapEntry(:key, :value) in expected.entries) {
            expect(result.status[key], value, reason: '$id -> $key');
            final matches = result.decisions.where((d) => d.key == key);
            expect(matches, hasLength(1), reason: '$id -> $key decision');
            expect(matches.single.result, value, reason: '$id -> $key log');
          }
        });
      }

      test(
        'kimchi (1/4 crustacean) downgrades kosheranpassad from FREE to UNKNOWN when row lacks seafood',
        () {
          final plantKimchi = IngredientData(
            id: 'kimchi',
            swedish: 'kimchi',
            english: 'kimchi',
            group: 'other/condiment',
            properties: const {'is-spicy', 'plant-based'},
          );
          final result = Phase1DietaryCalculator.calculate(
            IngredientLookupResult(
              matched: [plantKimchi],
              unmatched: const [],
              coverage: 1.0,
            ),
            config,
          );
          expect(result.status['kosheranpassad'], TriState.unknown);
          expect(result.status['vegetarisk'], TriState.unknown);
          expect(result.status['vegansk'], TriState.unknown);
        },
      );

      test(
        'real registry kimchi (with fish/seafood) keeps CONTAINS, never weakened to UNKNOWN',
        () {
          final result = Phase1DietaryCalculator.calculate(
            IngredientLookupResult(
              matched: [byId('kimchi')],
              unmatched: const [],
              coverage: 1.0,
            ),
            config,
          );
          expect(result.status['kosheranpassad'], TriState.contains);
          expect(result.status['vegetarisk'], TriState.contains);
          expect(result.status['vegansk'], TriState.contains);
        },
      );

      test(
        'ht1-15 (Fyllda veganska auberginer with Röd Currypasta) is not proven vegan, vegetarian, or kosher',
        () async {
          final ht115Ingredients = [
            'Aubergine',
            'Svartpeppar Malen',
            'Morötter',
            'Vitlökspulver',
            'Bjäst',
            'Krossade Tomater',
            'Körsbärstomater',
            'Paprikakrydda',
            'Röd Currypasta',
            'Pinjenötter',
            'Gul lök',
            'Matvete',
            'Persilja - färsk',
            'Salt',
          ];
          final found = await lookup.lookupFromRaw(ht115Ingredients);
          final dietary = Phase1DietaryCalculator.calculate(
            found,
            config,
          ).status;
          final allergens = Phase1AllergenCalculator.calculate(
            found,
            config,
          ).status;
          expect(allergens['kräftdjur'], TriState.unknown);
          expect(dietary['vegansk'], TriState.unknown);
          expect(dietary['vegetarisk'], TriState.unknown);
          expect(dietary['kosheranpassad'], TriState.unknown);
        },
      );
    });

    group('[$branch] CSV & ingredient gap fixes (BUT-2792)', () {
      test(
        'tapenade gives CONTAINS fisk, vegansk, and vegetarisk (and FREE sulfiter)',
        () async {
          final found = await lookup.lookupFromRaw(['2 msk tapenade']);
          final allergens = Phase1AllergenCalculator.calculate(
            found,
            config,
          ).status;
          final dietary = Phase1DietaryCalculator.calculate(
            found,
            config,
          ).status;
          expect(allergens['fisk'], TriState.contains);
          expect(allergens['sulfiter'], TriState.free);
          expect(dietary['vegansk'], TriState.contains);
          expect(dietary['vegetarisk'], TriState.contains);
          expect(dietary['pescetarian'], TriState.free);
        },
      );

      test(
        'massaman curry paste is not guaranteed nut-free or vegan/vegetarian/kosher',
        () async {
          final found = await lookup.lookupFromRaw([
            '2 msk massaman currypasta',
          ]);
          final allergens = Phase1AllergenCalculator.calculate(
            found,
            config,
          ).status;
          final dietary = Phase1DietaryCalculator.calculate(
            found,
            config,
          ).status;
          expect(allergens['jordnötter'], TriState.unknown);
          expect(allergens['trädnötter'], TriState.unknown);
          expect(allergens['nötter'], TriState.unknown);
          expect(allergens['kräftdjur'], TriState.unknown);
          expect(allergens['fisk'], TriState.free);
          expect(allergens['soja'], TriState.free);
          expect(dietary['vegansk'], TriState.unknown);
          expect(dietary['vegetarisk'], TriState.unknown);
          expect(dietary['kosheranpassad'], TriState.unknown);
        },
      );

      test('light-margarine gives CONTAINS laktos as well as mjölk', () async {
        for (final line in ['50 g lättmargarin', '50 g margarin (lätt)']) {
          final found = await lookup.lookupFromRaw([line]);
          final allergens = Phase1AllergenCalculator.calculate(
            found,
            config,
          ).status;
          final dietary = Phase1DietaryCalculator.calculate(
            found,
            config,
          ).status;
          expect(allergens['mjölk'], TriState.contains, reason: line);
          expect(allergens['laktos'], TriState.contains, reason: line);
          expect(allergens['gluten'], TriState.free, reason: line);
          expect(allergens['soja'], TriState.free, reason: line);
          expect(dietary['vegansk'], TriState.contains, reason: line);
        }
      });

      test(
        'pepparkakor is not guaranteed milk-free or vegan, stays soy-free',
        () async {
          final found = await lookup.lookupFromRaw(['10 pepparkakor']);
          final allergens = Phase1AllergenCalculator.calculate(
            found,
            config,
          ).status;
          final dietary = Phase1DietaryCalculator.calculate(
            found,
            config,
          ).status;
          expect(allergens['gluten'], TriState.contains);
          expect(allergens['mjölk'], TriState.unknown);
          expect(allergens['laktos'], TriState.unknown);
          expect(allergens['soja'], TriState.free);
          expect(dietary['vegansk'], TriState.unknown);
          expect(dietary['vegetarisk'], TriState.free);
        },
      );
    });
  }
}
