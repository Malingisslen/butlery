/// The substitution table against the registry and the tagger it is used with
/// (BUT-2488).
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/cooking/substitution_safety_filter.dart';
import 'package:butlery/services/cooking/substitution_table.dart';
import 'package:butlery/services/tagging/config/allergen_config.dart';
import 'package:butlery/services/tagging/config/dietary_config.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/phases/tag_phase1_allergen.dart';
import 'package:butlery/services/tagging/phases/tag_phase1_dietary.dart';

import '../../../../tools/nutrition_table_build.dart' show ingredientsCsvPath;
import '../../../../tools/substitution_build.dart';
import '../../../infrastructure/helpers/registry_snapshot.dart';

const _header =
    'från,till,visas som,mängd per del,passar när,kan lagas för sig,'
    'kan räknas i styck,förklaring,skriven av,granskad av';

void main() {
  final registryCsv = File(ingredientsCsvPath).readAsStringSync();
  String build(String row) => substitutionSource('$_header\n$row', registryCsv);

  test('the generated table is the one the list gives', () {
    String bare(String s) => s.replaceAll(RegExp(r'[\s,]'), '');
    expect(
      bare(File(outputPath).readAsStringSync()),
      bare(
        substitutionSource(
          File(substitutionsCsvPath).readAsStringSync(),
          registryCsv,
        ),
      ),
      reason: 'run: dart run tools/substitution_build.dart',
    );
  });

  test('a row nobody reviewed is left out', () {
    expect(
      build('cream,oat-cream,,1,mjölk,nej,ja,,a,b'),
      contains("'oat-cream'"),
    );
    expect(
      build('cream,oat-cream,,1,mjölk,nej,ja,,a,'),
      isNot(contains("'oat-cream'")),
    );
  });

  test('a row the app could not use stops the build', () {
    for (final row in [
      'cream,no-such-food,,1,mjölk,nej,ja,,a,b',
      'cream,cream,,1,mjölk,nej,ja,,a,b',
      'cream;cream,oat-cream,,1,mjölk,nej,ja,,a,b',
      'cream,oat-cream,,0,mjölk,nej,ja,,a,b',
      'cream,oat-cream,,1,mjölk,kanske,ja,,a,b',
      ',oat-cream,,1,mjölk,nej,ja,,a,b',
    ]) {
      expect(() => build(row), throwsFormatException, reason: row);
    }
  });

  group('read by the real registry', () {
    late IngredientLookupService lookup;
    late Map<String, String> names;
    setUpAll(() async {
      final registry = await registrySnapshot();
      lookup = IngredientLookupService(
        ingredientRepository: registry,
        userIngredientRepository: NoUserIngredients(),
      );
      names = {
        for (final id in {for (final row in kSubstitutionTable) ...row.from})
          id: (await registry.getById(id))!.swedish,
      };
    });

    Future<Map<String, TriState>> statuses(String name) async {
      final read = await lookup.lookupFromRaw([name]);
      return {
        ...Phase1AllergenCalculator.calculate(read, null).status,
        ...Phase1DietaryCalculator.calculate(read, null).status,
      };
    }

    test('every substitute is read whole as the food the row names', () async {
      for (final row in kSubstitutionTable) {
        final read = await lookup.lookupFromRaw([row.name]);
        expect(
          [for (final i in read.lines.single.ingredients) i.id],
          [row.to],
          reason: row.name,
        );
        expect(read.lines.single.known, isTrue, reason: row.name);
        expect(
          SubstitutionSafetyFilter.readsWholeName(read, row.name),
          isTrue,
          reason: row.name,
        );
      }
    });

    test('a row solves what it says: some food of its has it, and the '
        'substitute is free of it', () async {
      for (final row in kSubstitutionTable) {
        expect(row.fits, isNotEmpty, reason: '${row.from} > ${row.to}');
        final to = await statuses(row.name);
        final from = [for (final id in row.from) await statuses(names[id]!)];
        for (final key in row.fits) {
          final reason = '${row.from} > ${row.to}: $key';
          expect(
            AllergenConfig.allKeys.contains(key) ||
                DietaryConfig.allKeys.contains(key),
            isTrue,
            reason: reason,
          );
          expect(to[key], TriState.free, reason: reason);
          expect(
            from.any((s) => s[key] == TriState.contains),
            isTrue,
            reason: reason,
          );
        }
      }
    });
  });
}
