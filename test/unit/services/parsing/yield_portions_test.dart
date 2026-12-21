import 'package:butlery/services/import/extractors/schema_org_recipe_extractor.dart';
import 'package:butlery/services/parsing/yield_portions.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('portionsFromYield', () {
    test('a count of servings is portions', () {
      expect(portionsFromYield('4 portioner'), 4);
      expect(portionsFromYield('Serves 4'), 4);
      expect(portionsFromYield('4'), 4);
      expect(portionsFromYield(6), 6);
      expect(portionsFromYield('4 personer'), 4);
    });

    test('a count of pieces names no portions', () {
      expect(portionsFromYield('Cirka 26 stycken'), isNull);
      expect(portionsFromYield('10 – 12 st'), isNull);
      expect(portionsFromYield('24 bitar'), isNull);
      expect(portionsFromYield('12 pcs'), isNull);
    });

    test('a word that merely starts with st is not a count of pieces', () {
      expect(portionsFromYield('4 stora portioner'), 4);
    });

    test('nothing numeric, zero and out-of-range are null', () {
      expect(portionsFromYield('a lot'), isNull);
      expect(portionsFromYield(null), isNull);
      expect(portionsFromYield('0'), isNull);
      expect(portionsFromYield('5000'), isNull);
    });

    test('is what the schema extractor reads', () {
      expect(
        SchemaOrgRecipeExtractor.extractYield({
          'recipeYield': 'Cirka 26 stycken',
        }),
        isNull,
      );
      expect(
        SchemaOrgRecipeExtractor.extractYield({'recipeYield': '4 servings'}),
        4,
      );
    });
  });
}
