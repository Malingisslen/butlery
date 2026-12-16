/// The generated v2 table must answer every name the hand-kept v1 table
/// answered, with the same food and weights, so moving to the dictionary-keyed
/// CSV changes no figure for a name that already matched.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/nutrition/nutrition_key.dart';
import 'package:butlery/services/nutrition/nutrition_table.dart';

void main() {
  final foodsJson = File(
    'assets/data/livsmedel_naring.json',
  ).readAsStringSync();
  final v1Json = File(
    'test/fixtures/nutrition/naring_matchning_v1.json',
  ).readAsStringSync();
  final v1Doc = jsonDecode(v1Json) as Map<String, dynamic>;
  final v1 = NutritionTable.fromJsonStrings(
    foodsJson: foodsJson,
    matchingJson: v1Json,
  );
  final v2 = NutritionTable.fromJsonStrings(
    foodsJson: foodsJson,
    matchingJson: File('assets/data/naring_matchning.json').readAsStringSync(),
  );

  final v1Names = <String>{
    for (final k in (v1Doc['ingredients'] as Map<String, dynamic>).keys)
      NutritionKey.lookupKey(k),
    for (final k in (v1Doc['aliases'] as Map<String, dynamic>).keys)
      NutritionKey.lookupKey(k),
  };

  test('v1 fixture is the v1 shape', () {
    expect(v1Doc['version'], 1);
    expect(v1Names.length, greaterThan(500));
  });

  test('every v1 key and alias resolves to the same curated entry', () {
    final diffs = <String>[];
    for (final name in v1Names) {
      final a = v1.curated(name);
      final b = v2.curated(name);
      if (a == null) {
        if (b != null) diffs.add('$name: v1 none, v2 food ${b.foodId}');
        continue;
      }
      if (b == null) {
        diffs.add('$name: missing in v2');
        continue;
      }
      // The new table may fill in what v1 lacked (a volume weight, another
      // piece unit) but never changes a value v1 already had.
      final unitsKept = a.gramsPerUnit.entries.every(
        (e) => b.gramsPerUnit[e.key] == e.value,
      );
      final same =
          a.foodId == b.foodId &&
          (a.gramsPerDl == null || a.gramsPerDl == b.gramsPerDl) &&
          a.toTaste == b.toTaste &&
          a.defaultAmount?.amount == b.defaultAmount?.amount &&
          a.defaultAmount?.unit == b.defaultAmount?.unit &&
          unitsKept;
      if (!same) diffs.add('$name: differs');
    }
    expect(diffs, isEmpty);
  });

  test('every v1 negligible name is still negligible and still uncurated', () {
    final diffs = <String>[];
    for (final raw in v1Doc['negligible'] as List<dynamic>) {
      final name = NutritionKey.lookupKey(raw as String);
      if (!v2.isNegligible(name)) diffs.add('$name: no longer negligible');
      if (v1.curated(name) == null && v2.curated(name) != null) {
        diffs.add('$name: gained a food in v2');
      }
    }
    expect(diffs, isEmpty);
  });
}
