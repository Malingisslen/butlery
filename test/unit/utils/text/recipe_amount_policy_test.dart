import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/services/nutrition/nutrition_line_reader.dart';
import 'package:butlery/services/parsing/crf/crf_ingredient_parser.dart';
import 'package:butlery/utils/text/ingredient_parser.dart';
import 'package:butlery/utils/text/ingredient_preprocessor.dart';
import 'package:butlery/utils/text/ingredient_quantity.dart';
import 'package:butlery/utils/text/quantity_parser.dart';
import 'package:butlery/utils/text/structured_ingredient_deriver.dart';
import 'package:butlery/utils/text/unit_converter.dart';
import 'package:butlery/widgets/common/input/portion_scaler_logic.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('nutrition and shopping read legacy ranges from what was written', () {
    for (final text in [
      '2–3 dl mjölk',
      '2 - 3 dl mjölk',
      '2 to 3 dl milk',
      '2 till 3 dl mjölk',
    ]) {
      final row = RecipeIngredient(
        raw: text,
        name: 'milk',
        amount: 2,
        unit: 'dl',
      );
      expect(
        NutritionLineReader.read(row).single.alternatives.single.amount,
        2.5,
        reason: text,
      );
      expect(IngredientQuantity.shoppingLine(row).amount, 3, reason: text);
    }
    const mixed = RecipeIngredient(
      raw: '1-1/2 cups milk',
      name: 'milk',
      amount: 1,
      unit: 'cups',
    );
    expect(
      NutritionLineReader.read(mixed).single.alternatives.single.amount,
      1.5,
    );
  });
  test('conversion is explicit and spoon volumes are exact', () {
    expect(
      SmartUnitConverter.shouldConvert(3, 'cup', convertToSwedish: false),
      isFalse,
    );
    expect(SmartUnitConverter.convertToReadableUnit(20, 'tsk').quantity, 1);
    expect(SmartUnitConverter.convertToReadableUnit(10, 'msk').quantity, 1.5);
  });
  test('keep a written range, scale its midpoint and shop its upper bound', () {
    for (final text in ['2–3 dl mjölk', '2-3 dl mjölk']) {
      final item = StructuredIngredientDeriver.derive(text);
      expect(item.raw, text);
      expect(item.amount, 2.5);
      expect(IngredientQuantity.shoppingLine(item).amount, 3);
      expect(PortionScalerLogic.scaleEntries([item], 2, 2, false), [text]);
      expect(PortionScalerLogic.scaleEntries([item], 2, 4, false), [
        '5 dl mjölk',
      ]);
    }
  });
  test('read a simple and a mixed fraction before considering ranges', () {
    expect(QuantityParser.parse('1/2'), .5);
    expect(QuantityParser.parse('2 1/2'), 2.5);
    expect(QuantityParser.parse('1-1/2'), 1.5);
    expect(IngredientParser.parseIngredient('1-1/2 cups water').quantity, 1.5);
    final mixed = IngredientPreprocessor.preprocess('1-1/2 cups oats');
    expect(mixed.hadRange, isFalse);
    expect(mixed.cleaned, '1 1/2 cups oats');
    expect(IngredientQuantity.read('1-1/2 cups milk').forShopping, 1.5);
  });
  test('an English thousands separator is different from a decimal comma', () {
    expect(QuantityParser.parse('1,000'), 1000);
    expect(QuantityParser.parse('1,5'), 1.5);
    expect(QuantityParser.parse('0,125'), .125);
    expect(IngredientParser.parseIngredient('1,000 g flour').quantity, 1000);
  });
  test('two four-ounce fillets are not a two-to-four range', () {
    expect(
      CrfIngredientParser.withWrittenRange('2 4 oz fillets'),
      '2 4 oz fillets',
    );
    expect(
      CrfIngredientParser.withWrittenRange('4 6 dl rödvin'),
      '4-6 dl rödvin',
    );
  });
  test('both spoon sizes preserve their volume', () {
    for (final pair in [(5.0, 'msk'), (15.0, 'tsk')]) {
      final converted = SmartUnitConverter.convertToReadableUnit(
        pair.$1,
        pair.$2,
      );
      expect(converted.unit, 'dl');
      expect(converted.quantity, .75);
    }
  });
  test('scaling retains the US unit unless conversion is requested', () {
    expect(
      PortionScalerLogic.scaleIngredients(['1 cup milk'], 1, 2, false).single,
      contains('cup'),
    );
    expect(
      PortionScalerLogic.scaleIngredients(['1 cup milk'], 1, 2, true).single,
      isNot(contains('cup')),
    );
  });
}
