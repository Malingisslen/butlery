/// Hushållet del 4: the server's merge (`functions/src/family/
/// pantry-identity.ts`) ports `IngredientIdentity.nameKey`, `ProductMarks` and
/// `UnitDefinitions.canonical`, and its test checks the port against the
/// pairs in `pantry-identity-vectors.json`. This test checks the same pairs
/// against the Dart originals.
library;

import 'dart:convert';
import 'dart:io';

import 'package:butlery/services/ingredients/ingredient_identity.dart';
import 'package:butlery/services/ingredients/product_marks.dart';
import 'package:butlery/utils/text/unit_definitions.dart';
import 'package:flutter_test/flutter_test.dart';

const _vectorsPath =
    'functions/src/__tests__/fixtures/pantry-identity-vectors.json';

List<(String, String)> _pairs(Object? raw) => [
  for (final p in raw! as List<dynamic>)
    ((p as List<dynamic>)[0] as String, p[1] as String),
];

void main() {
  final vectors =
      jsonDecode(File(_vectorsPath).readAsStringSync()) as Map<String, dynamic>;
  final nameKeys = _pairs(vectors['nameKeys']);
  final productMarks = _pairs(vectors['productMarks']);
  final units = _pairs(vectors['units']);

  test('the fixture holds pairs for every function', () {
    expect(nameKeys, isNotEmpty);
    expect(productMarks, isNotEmpty);
    expect(units, isNotEmpty);
  });

  group('IngredientIdentity.nameKey', () {
    for (final (input, expected) in nameKeys) {
      test('"$input" -> "$expected"', () {
        expect(IngredientIdentity.nameKey(input), expected);
      });
    }
  });

  group('ProductMarks', () {
    for (final (input, expected) in productMarks) {
      test('"$input" -> "$expected"', () {
        expect(ProductMarks.join(ProductMarks.of(input).marks), expected);
      });
    }
  });

  group('UnitDefinitions.canonical', () {
    for (final (input, expected) in units) {
      test('"$input" -> "$expected"', () {
        expect(UnitDefinitions.canonical(input), expected);
      });
    }
  });
}
