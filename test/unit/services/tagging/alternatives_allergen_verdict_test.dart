/// BUT-2549: a line that offers a choice ("smör eller margarin") must never
/// read as free from an allergen that any of its alternatives contains. These
/// run the real chain: the line as written, through the lookup's name split,
/// to the Phase 1 allergen and diet verdicts. Only the registry is faked.
library;

import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/tagging/ingredient_lookup_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/services/parsing/ingredient_registry_service.dart';
import 'package:butlery/services/tagging/ingredient_line_parts.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/phases/tag_phase1_allergen.dart';
import 'package:butlery/services/tagging/phases/tag_phase1_dietary.dart';
import 'package:butlery/utils/text/ingredient_processor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _Repository extends Mock implements IngredientRepository {}

class _UserRepository extends Mock implements UserIngredientRepository {}

class _Registry extends Mock implements IngredientRegistryService {}

/// The registry: each food under the names a line can reach it by.
final _foods = <String, Set<String>>{
  'smör': {'dairy', 'animal-product'},
  'margarin': {'plant-based'},
  'mjölk': {'dairy', 'animal-product'},
  'havredryck': {'plant-based', 'contains-gluten'},
  'vetemjöl': {'contains-gluten'},
  'majsmjöl': {'plant-based'},
  'jordnötter': {'peanut'},
  'cashewnötter': {'tree-nut'},
  'socker': {'plant-based'},
  'olja': {'plant-based'},
  'jordnötsolja': {'peanut'},
};

void main() {
  late IngredientLookupService lookup;

  setUpAll(() => registerFallbackValue(''));

  setUp(() {
    final byKey = <String, IngredientData>{};
    final names = <String>{};
    for (final MapEntry(key: name, value: properties) in _foods.entries) {
      final food = IngredientData(
        id: name,
        swedish: name,
        english: name,
        group: 'test',
        properties: properties,
      );
      // The saved name of a line is built without the registry, so a food
      // is also reached by the name that gives.
      final saved = IngredientProcessor.parseAndNormalize(name).normalizedName;
      final normalized = IngredientLineParts.of(name).single.normalized;
      for (final key in {name, saved, normalized}) {
        byKey[IngredientLookupService.cleanForLookup(key)] = food;
        names.add(key);
      }
    }
    final repository = _Repository();
    when(() => repository.findByName(any())).thenAnswer(
      (call) async => byKey[call.positionalArguments.single as String],
    );
    when(() => repository.findByAlias(any())).thenAnswer((_) async => []);
    when(() => repository.idsForKey(any())).thenAnswer((_) async => {});
    when(() => repository.idsNear(any())).thenAnswer((_) async => {});
    when(
      () => repository.searchIngredients(any(), limit: any(named: 'limit')),
    ).thenAnswer((_) async => []);
    final users = _UserRepository();
    when(() => users.findByName(any(), any())).thenAnswer((_) async => null);
    final registry = _Registry();
    when(() => registry.allIngredients).thenReturn(names);
    lookup = IngredientLookupService(
      ingredientRepository: repository,
      userIngredientRepository: users,
      registry: () => registry,
    );
  });

  Future<IngredientLookupResult> look(String line) =>
      lookup.lookupFromRaw([line]);

  Future<TriState?> allergen(String line, String key) async =>
      Phase1AllergenCalculator.calculate(await look(line), null).status[key];

  group('every alternative counts', () {
    const contains = <String, String>{
      '50 g smör eller margarin': 'mjölk',
      '50 g margarin eller smör': 'mjölk',
      'smör/margarin': 'mjölk',
      'margarin/smör': 'mjölk',
      '2 dl mjölk/havredryck': 'mjölk',
      'margarin (eller smör)': 'mjölk',
      'margarin (alt. smör)': 'mjölk',
      'margarin, alt. smör': 'mjölk',
      'margarin och/eller smör': 'mjölk',
      'margarin eller smör och socker': 'mjölk',
      '3 dl vetemjöl eller majsmjöl': 'gluten',
      '3 dl majsmjöl eller vetemjöl': 'gluten',
      'majsmjöl alternativt vetemjöl': 'gluten',
      'majsmjöl (t.ex. vetemjöl)': 'gluten',
      'jordnötter eller cashewnötter': 'jordnötter',
      'cashewnötter eller jordnötter': 'jordnötter',
      'olja, t.ex. jordnötsolja': 'jordnötter',
      'ev. jordnötter': 'jordnötter',
      'socker och smör': 'mjölk',
    };
    contains.forEach((line, key) {
      test('"$line" contains $key', () async {
        expect(await allergen(line, key), TriState.contains);
      });
    });

    test('both nut allergens are seen in one line', () async {
      final status = Phase1AllergenCalculator.calculate(
        await look('jordnötter eller cashewnötter'),
        null,
      ).status;
      expect(status['jordnötter'], TriState.contains);
      expect(status['trädnötter'], TriState.contains);
    });

    test('a diet is broken by any alternative', () async {
      final status = Phase1DietaryCalculator.calculate(
        await look('50 g margarin eller smör'),
        null,
      ).status;
      expect(status['vegansk'], TriState.contains);
    });
  });

  group('the split does not overreach', () {
    test('alternatives that are all free read as free', () async {
      expect(await allergen('margarin eller olja', 'mjölk'), TriState.free);
    });

    test('an unknown alternative reads unknown, never free', () async {
      expect(
        await allergen('margarin eller okändvara', 'mjölk'),
        TriState.unknown,
      );
    });
  });

  test('every way of writing a pair carries the union of both', () async {
    const templates = [
      '{a} eller {b}',
      '{b} eller {a}',
      '{a}/{b}',
      '{a} ({b} funkar också)',
      '{a} (eller {b})',
      '{a} alt. {b}',
      '{a}, t.ex. {b}',
    ];
    const watched = {
      'mjölk': 'dairy',
      'gluten': 'contains-gluten',
      'jordnötter': 'peanut',
      'trädnötter': 'tree-nut',
    };
    for (final a in _foods.keys) {
      for (final b in _foods.keys) {
        if (a == b) continue;
        for (final template in templates) {
          final line = template.replaceAll('{a}', a).replaceAll('{b}', b);
          final status = Phase1AllergenCalculator.calculate(
            await look(line),
            null,
          ).status;
          watched.forEach((key, property) {
            final either =
                _foods[a]!.contains(property) || _foods[b]!.contains(property);
            expect(
              status[key],
              either ? TriState.contains : TriState.free,
              reason: '"$line" for $key',
            );
          });
        }
      }
    }
  });

  test('the known names tagging read before are all still read', () {
    const lines = [
      '50 g smör eller margarin',
      'gul eller röd lök',
      'salt och nymald svartpeppar',
      'lime- eller citronsaft',
      '1 dl mjölk (eller havredryck)',
      'ev. jordnötter',
      'smör (rumstempererat)',
    ];
    final known = {..._foods.keys, 'lök', 'salt', 'svartpeppar', 'citronsaft'};
    for (final line in lines) {
      final before = IngredientLineParts.of(
        IngredientProcessor.parseAndNormalize(line).normalizedName,
        additionalKnown: known,
      ).map((part) => part.normalized).where(known.contains);
      final now = IngredientLineParts.withAlternatives(
        line,
        additionalKnown: known,
      ).map((part) => part.normalized);
      expect(now, containsAll(before), reason: line);
    }
  });

  // BUT-2571: a food after a comma is a food, never dropped.
  group('a comma line names every food in it', () {
    final known = _foods.keys.toSet();

    test('a food after a comma counts toward the allergen verdict', () async {
      const lines = {
        '2 dl olja, mjölk': 'mjölk',
        '1 msk olja, smör, margarin': 'mjölk',
        'olja, smör': 'mjölk',
        '1 dl olja; mjölk': 'mjölk',
        '1 dl socker, lite smör eller olja': 'mjölk',
        '3 dl socker, mjölk eller havredryck': 'mjölk',
      };
      for (final entry in lines.entries) {
        expect(
          await allergen(entry.key, entry.value),
          TriState.contains,
          reason: entry.key,
        );
      }
    });

    test('a comma that only describes the food adds no name', () {
      for (final line in ['1 olja, hackad', '2 dl mjölk, ljummen']) {
        final names = IngredientLineParts.read(
          line,
          additionalKnown: known,
        ).names.map((p) => p.normalized.replaceAll(',', '')).toSet();
        expect(names.length, 1, reason: line);
      }
    });

    test('a comma inside an alternative is no choice', () {
      for (final line in [
        '½ stånd fänkål, lite smör eller olja',
        '1 ½–2 dl socker, mjölk eller olja',
      ]) {
        expect(
          IngredientLineParts.read(line, additionalKnown: known).choice,
          isNull,
          reason: line,
        );
      }
    });
  });

  // BUT-2483: the choice comes out of the same reading as the names.
  group('IngredientLineParts.read', () {
    final known = _foods.keys.toSet();

    test('a choice line names each alternative, and nothing else', () {
      final read = IngredientLineParts.read(
        '50 g smör eller margarin',
        additionalKnown: known,
      );
      expect(read.choice?.map((a) => a.names), [
        ['smör'],
        ['margarin'],
      ]);
      expect(read.choice?.map((a) => a.label), ['smör', 'margarin']);
      expect(
        read.names.map((p) => p.normalized).toSet(),
        {'smör', 'margarin'},
      );
    });

    test('an adding line keeps its names and offers no choice', () {
      for (final line in ['smör + olja', 'olja, ev. smör']) {
        final read = IngredientLineParts.read(line, additionalKnown: known);
        expect(read.choice, isNull, reason: line);
        expect(
          read.names.map((p) => p.normalized).toSet(),
          {'smör', 'olja'},
          reason: line,
        );
      }
    });
  });
}
