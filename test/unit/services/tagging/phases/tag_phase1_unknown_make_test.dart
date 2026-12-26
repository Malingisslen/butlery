/// BUT-2572: bought products whose contents vary by brand never prove an
/// allergen absent.
///
/// Malin 2026-12-07: unspecified bouillon, sausage and sauce read
/// "Ej kontrollerat" for gluten, mjölk, soja and selleri. The registry rows
/// these lines match carry no allergen properties (e.g. `buljong`, alias
/// buljongtärning), so before this change they proved every allergen FREE.
/// Chocolate (chokladkonfekt matches the `choklad` row) follows for mjölk,
/// gluten and soja, mayonnaise for senap.
///
/// What a count of Swedish products says is usually absent reads FREE instead
/// (`UsualMake`, Malin 2026-12-25).
///
/// Both config branches are pinned: the static fallback and the Firebase
/// config built from the JSON seeded to production tag_configs.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/models/tagging/firebase_tag_config.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/tagging/ingredient_lookup_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/phases/tag_phase1_allergen.dart';
import 'package:butlery/services/tagging/phases/tag_phase1_dietary.dart';
import 'package:butlery/services/tagging/unsaid_animal.dart';

/// Registry rows as they stand in scripts/crf/data/firebase_ingredients.json.
IngredientData _row(String id, String swedish, Set<String> properties) =>
    IngredientData(
      id: id,
      swedish: swedish,
      english: swedish,
      group: 'other',
      properties: properties,
    );

final _buljong = _row('buljong', 'buljong', {'plant-based', 'vegan-friendly'});
final _buljongpulver = _row('bouillon-powder', 'buljongpulver', {
  'plant-based',
  'processed',
  'vegan-friendly',
});
final _honsbuljong = _row('chicken-broth', 'kycklingbuljong', {
  'animal-product',
  'meat',
  'poultry',
});
final _vegetableBroth = _row('vegetable-broth', 'grönsaksbuljong', {
  'plant-based',
  'vegan-friendly',
});
final _skaldjursfond = _row('skaldjursfond', 'skaldjursfond', {
  'animal-product',
  'processed',
  'seafood',
});
final _falukorv = _row('falukorv', 'falukorv', {
  'animal-product',
  'meat',
  'pork',
  'processed',
});
final _sas = _row('sas', 'sås', {'plant-based', 'processed', 'vegan-friendly'});
final _chilisas = _row('chili-sauce-mild', 'chilisås', {
  'is-spicy',
  'nightshade',
  'plant-based',
  'processed',
  'vegan-friendly',
});
final _sojasas = _row('soy-sauce', 'sojasås', {
  'contains-gluten',
  'plant-based',
  'soy',
  'vegan-friendly',
});
final _fisksas = _row('fish-sauce', 'fisksås', {
  'animal-product',
  'fish',
  'seafood',
});
final _choklad = _row('choklad', 'choklad', {'plant-based', 'vegan-friendly'});
final _majonnas = _row('mayonnaise', 'majonnäs', {
  'animal-product',
  'egg',
  'processed',
});
final _potatis = _row('potatis', 'potatis', {'plant-based', 'vegan-friendly'});
final _gradde = _row('gradde', 'grädde', {
  'animal-product',
  'dairy',
  'contains-lactose',
});
final _notfars = _row('notfars', 'nötfärs', {'animal-product', 'meat', 'beef'});
final _smor = _row('smor', 'smör', {
  'animal-product',
  'dairy',
  'contains-lactose',
});

IngredientLookupResult _lookup(List<IngredientData> rows) =>
    IngredientLookupResult(matched: rows, unmatched: const [], coverage: 1.0);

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
const _brothKeys = ['gluten', 'mjölk', 'laktos', 'soja', 'selleri'];

void main() {
  for (final (branch, seeded) in _branches) {
    final config = seeded ? _seededConfig() : null;
    Map<String, TriState> allergens(List<IngredientData> rows) =>
        Phase1AllergenCalculator.calculate(_lookup(rows), config).status;
    Map<String, TriState> diet(List<IngredientData> rows) =>
        Phase1DietaryCalculator.calculate(_lookup(rows), config).status;

    test('[$branch] a cut with no animal named proves no diet that leaves one '
        'out, and says so once', () {
      final lamb = _row('lamb', 'lamm', {'animal-product', 'meat', 'lamb'});
      final cut = lamb.copyWith(
        properties: {...lamb.properties, UnsaidAnimal.property},
      );
      final before = diet([lamb]);
      final result = Phase1DietaryCalculator.calculate(_lookup([cut]), config);
      final withheld = {
        for (final MapEntry(:key, :value) in before.entries)
          if (result.status[key] != value) key,
      };
      expect(withheld, {'halalanpassad', 'kosheranpassad', 'nötkötsfri'});
      for (final key in withheld) {
        expect(before[key], TriState.free, reason: key);
        expect(result.status[key], TriState.unknown, reason: key);
      }
      for (final key in before.keys) {
        final said = result.decisions.where((d) => d.key == key);
        expect(said, hasLength(1), reason: key);
        expect(
          said.single.reason == UnsaidAnimal.reason,
          withheld.contains(key),
          reason: key,
        );
      }
    });

    test('[$branch] margarine leaves the diets as a plain oil does', () {
      const plain = {'plant-based', 'vegan-friendly'};
      final margarine = _row('margarine', 'margarin', plain);
      final status = diet([margarine]);
      expect(status, diet([_row('oil-generic', 'olja', plain)]));
      expect(status['vegansk'], TriState.free);
      expect(diet([_smor, margarine])['vegansk'], TriState.contains);
    });

    group('[$branch] allergens', () {
      test('a known product alone stays FREE (the control)', () {
        final status = allergens([_potatis]);
        for (final key in [..._brothKeys, 'fisk', 'blötdjur']) {
          expect(status[key], TriState.free, reason: key);
        }
      });

      for (final row in [
        _honsbuljong,
        _vegetableBroth,
      ]) {
        test('${row.swedish} withholds selleri, and is usually without the '
            'rest', () {
          final status = allergens([_potatis, row]);
          expect(status['selleri'], TriState.unknown);
          for (final key in ['gluten', 'mjölk', 'laktos', 'soja']) {
            expect(status[key], TriState.free, reason: key);
          }
        });
      }

      for (final (row, expected) in [
        (_falukorv, TriState.free),
        (_chilisas, TriState.free),
      ]) {
        test('${row.swedish} reads $expected on all of them', () {
          final status = allergens([_potatis, row]);
          for (final key in _brothKeys) {
            expect(status[key], expected, reason: key);
          }
        });
      }

      for (final row in [
        _skaldjursfond,
        _sas,
        // Reached by its id alone: the name neither says buljong nor ends
        // in fond.
        _row('chicken-broth-x', 'hönsspad', {'animal-product', 'meat'}),
        _row('bouillon-cube-x', 'tärning', {'plant-based'}),
        _row('pork-sausage', 'grillkorvar', {'animal-product', 'meat'}),
      ]) {
        test('${row.swedish} withholds FREE on gluten, mjölk, laktos, '
            'soja, selleri', () {
          final status = allergens([_potatis, row]);
          for (final key in _brothKeys) {
            expect(status[key], TriState.unknown, reason: key);
          }
          expect(status['ägg'], TriState.free);
        });
      }

      test('choklad withholds mjölk and soja but not gluten or selleri', () {
        final status = allergens([_choklad]);
        expect(status['mjölk'], TriState.unknown);
        expect(status['gluten'], TriState.free);
        expect(status['soja'], TriState.unknown);
        expect(status['selleri'], TriState.free);
      });

      for (final (id, name, withheld) in [
        ('miso', 'miso', ['gluten']),
        ('miso-paste-red', 'röd misopasta', ['gluten']),
        ('falafel-mix', 'falafelmix', ['gluten', 'sesam', 'soja']),
        ('falafel', 'falafel', ['gluten']),
        ('a', 'vegetarisk färs', ['gluten', 'soja', 'ägg', 'mjölk', 'laktos']),
        ('b', 'vegofärs', ['gluten', 'soja', 'ägg', 'mjölk', 'laktos']),
        ('c', 'växtbaserad färs', ['gluten', 'soja', 'ägg', 'mjölk']),
        ('d', 'quornbitar', ['gluten', 'soja', 'ägg', 'mjölk']),
        ('vegan-feta', 'fetaersättning', ['gluten', 'soja', 'trädnötter']),
        ('plant-butter', 'växtsmör', ['gluten', 'soja', 'trädnötter']),
        ('e', 'kycklingnuggets', ['ägg', 'soja', 'selleri', 'mjölk']),
        ('f', 'senapsdressing', ['gluten', 'soja', 'ägg', 'senap', 'mjölk']),
        ('g', 'vinaigrette', ['gluten', 'soja', 'ägg', 'senap', 'selleri']),
        ('h', 'glass', ['gluten', 'soja', 'ägg', 'trädnötter']),
        ('i', 'fiskbullar', ['gluten', 'ägg', 'mjölk', 'laktos']),
        ('j', 'potatisgratäng', ['gluten', 'ägg']),
        ('lasagne-ready', 'lasagne', ['gluten', 'ägg']),
        ('skaldjursfond', 'spad', ['fisk', 'blötdjur']),
        ('shellfish-broth', 'spad', ['fisk', 'blötdjur']),
        ('streusel', 'streusel', ['mjölk', 'laktos']),
        ('k', 'potatismos', ['mjölk', 'laktos']),
      ]) {
        test('$name ($id) withholds $withheld', () {
          final status = allergens([
            _potatis,
            _row(id, name, {'processed'}),
          ]);
          for (final key in withheld) {
            expect(status[key], TriState.unknown, reason: key);
          }
          expect(status['jordnötter'], TriState.free);
        });
      }

      test('remoulad withholds senap', () {
        final remoulad = _row('remoulade', 'remouladsås', {
          'animal-product',
          'egg',
          'processed',
        });
        expect(allergens([remoulad])['senap'], TriState.unknown);
      });

      test('ströbröd is free of mjölk and laktos and keeps gluten', () {
        final strobrod = _row('breadcrumbs', 'ströbröd', {
          'contains-gluten',
          'plant-based',
          'vegan-friendly',
        });
        final status = allergens([strobrod]);
        expect(status['mjölk'], TriState.free);
        expect(status['laktos'], TriState.free);
        expect(status['soja'], TriState.free);
        expect(status['gluten'], TriState.contains);
        expect(status['selleri'], TriState.free);
      });

      test('mixed pickles withhold sulfiter, pickled cucumber does not', () {
        final pickled = _row('pickled-cucumber', 'inlagd gurka', {
          'plant-based',
          'vegan-friendly',
        });
        final mixed = _row('picklade-grönsaker', 'picklade grönsaker', {
          'plant-based',
          'vegan-friendly',
        });
        expect(allergens([pickled])['sulfiter'], TriState.free);
        expect(allergens([mixed])['sulfiter'], TriState.unknown);
        expect(allergens([mixed])['mjölk'], TriState.free);
      });

      test('majonnäs withholds senap only', () {
        final status = allergens([_majonnas]);
        expect(status['senap'], TriState.unknown);
        expect(status['mjölk'], TriState.free);
        expect(status['ägg'], TriState.contains);
      });

      test('a CONTAINS is never weakened', () {
        final status = allergens([_buljong, _gradde]);
        expect(status['mjölk'], TriState.contains);
        expect(status['laktos'], TriState.contains);
      });

      test('sojasås is a known product: soja and gluten CONTAINS, mjölk '
          'FREE', () {
        final status = allergens([_sojasas]);
        expect(status['soja'], TriState.contains);
        expect(status['gluten'], TriState.contains);
        expect(status['mjölk'], TriState.free);
      });

      test('every soy sauce row is a known product: mjölk FREE', () {
        final japanese = _row('japanese-soy-sauce', 'sojasås japansk', {
          'contains-gluten',
          'plant-based',
          'soy',
        });
        expect(allergens([japanese])['mjölk'], TriState.free);
      });

      test('a fruit purée whose id says sauce is not a sauce', () {
        final applesauce = _row('applesauce', 'äppelmos', {
          'plant-based',
          'vegan-friendly',
        });
        final status = allergens([applesauce]);
        for (final key in _brothKeys) {
          expect(status[key], TriState.free, reason: key);
        }
      });

      test('fisksås is a known product: mjölk FREE', () {
        expect(allergens([_fisksas])['mjölk'], TriState.free);
      });
    });

    group('[$branch] diets', () {
      test('unspecified buljong and sås withhold vegetarian FREE', () {
        for (final row in [
          _buljong,
          _buljongpulver,
          _sas,
          _row('buljongtarning', 'buljongtärning', {'plant-based'}),
          _row('fond', 'fond', {'plant-based'}),
        ]) {
          final status = diet([_potatis, row]);
          expect(status['vegetarisk'], TriState.unknown, reason: row.swedish);
          expect(status['vegansk'], TriState.unknown, reason: row.swedish);
          expect(status['pescetarian'], TriState.unknown, reason: row.swedish);
        }
      });

      test('diets that do not exclude meat are not touched by buljong', () {
        final status = diet([_potatis, _buljong]);
        expect(status['barnvänlig'], TriState.free);
        expect(status['halalanpassad'], TriState.free);
      });

      test('grönsaksbuljong names its make and stays vegetarian', () {
        final status = diet([_potatis, _vegetableBroth]);
        expect(status['vegetarisk'], TriState.free);
      });

      test('meat with milk breaks kosher', () {
        expect(diet([_notfars, _smor])['kosheranpassad'], TriState.contains);
      });

      test('meat alone and milk alone stay kosher', () {
        expect(diet([_notfars])['kosheranpassad'], TriState.free);
        expect(diet([_gradde, _smor])['kosheranpassad'], TriState.free);
      });
    });
  }
}
