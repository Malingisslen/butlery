import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/models/parsing/field_result.dart';
import 'package:butlery/models/parsing/parsed_ingredient.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/services/nutrition/nutrition_line_reader.dart';
import 'package:butlery/utils/text/ingredient_parser.dart';
import 'package:butlery/utils/text/ingredient_quantity.dart';
import 'package:butlery/utils/text/quantity_parser.dart';
import 'package:butlery/widgets/common/input/portion_scaler_logic.dart';

RecipeIngredient _imported(String line, String? quantity) =>
    RecipeIngredient.fromParsed(
      ParsedIngredient(
        name: 'x',
        originalLine: line,
        quantity: quantity,
        unit: 'dl',
        confidence: ParseConfidence.high,
      ),
    );

void main() {
  group('BUT-2685: the amount a line parser hands over as written', () {
    const cases = <String, num>{
      '1/2': 0.5,
      '1 1/2': 1.5,
      '½': 0.5,
      '2 ½': 2.5,
      '1½': 1.5,
      '0,5': 0.5,
      '2-3': 2.5,
      '2–3': 2.5,
      '2—3': 2.5,
      '2‒3': 2.5,
      '2 - 3': 2.5,
      '1/2-1': 0.75,
      '1-1,5': 1.25,
      '1½-2': 1.75,
      '1 1/2-2': 1.75,
      'ca 2': 2,
      '2-ca 3': 2.5,
      '1-1/2': 1.5,
    };
    for (final c in cases.entries) {
      test('"${c.key}" is stored as ${c.value}', () {
        expect(_imported('${c.key} dl x', c.key).amount, c.value);
      });
    }

    for (final unreadable in [
      '1/0',
      '1-2-3',
      'några',
      '2 x 400',
      '-',
    ]) {
      test('"$unreadable" stays without an amount, never 1', () {
        expect(_imported('$unreadable dl x', unreadable).amount, isNull);
        expect(QuantityParser.readAmountRange(unreadable), isNull);
      });
    }
  });

  group('BUT-2685: typed and re-read lines', () {
    const lines = <String, (double, double)>{
      '2—3 dl grädde': (2, 3),
      '2‒3 dl grädde': (2, 3),
      '1 1/2-2 dl grädde': (1.5, 2),
      '1 ½ - 2 dl grädde': (1.5, 2),
      '1-1 ½ dl grädde': (1, 1.5),
      '½-1 dl grädde': (0.5, 1),
    };
    for (final c in lines.entries) {
      test('"${c.key}" keeps unit and both ends', () {
        final parsed = IngredientParser.parseIngredient(c.key);
        expect(parsed.quantity, (c.value.$1 + c.value.$2) / 2);
        expect(parsed.unit, 'dl');
        expect(parsed.name, 'grädde');
        final read = IngredientQuantity.read(c.key);
        expect((read.min, read.max), c.value);
      });
    }
  });

  group('BUT-2685: scaling to double portions', () {
    const scaled = <String, String>{
      '1 ½ - 2 msk olja': '3 ½ msk olja',
      '1 1/2-2 dl grädde': '3 ½ dl grädde',
      '½-1 tsk salt': '1 ½ tsk salt',
      '1/2-1 tsk salt': '1 ½ tsk salt',
      'ca 2-3 msk olja': 'ca 5 msk olja',
      '2—3 msk olja': '5 msk olja',
      '2-3dl grädde': '5dl grädde',
      'ungef. 2-3 dl grädde': 'ungef. 5 dl grädde',
    };
    for (final c in scaled.entries) {
      test(c.key, () {
        final entry = RecipeIngredient(
          name: 'x',
          raw: c.key,
          amount: 1,
          unit: 'msk',
        );
        expect(PortionScalerLogic.scaleEntries([entry], 4, 4, false), [c.key]);
        expect(PortionScalerLogic.scaleEntries([entry], 4, 8, false), [
          c.value,
        ]);
      });
    }
  });

  group('BUT-2685: a fraction line keeps its words when scaled', () {
    for (final raw in [
      '1/2 msk citronsaft, eller vinäger',
      '½ msk citronsaft, eller vinäger',
    ]) {
      test(raw, () {
        final entry = RecipeIngredient(
          name: 'citronsaft',
          raw: raw,
          amount: 0.5,
          unit: 'msk',
        );
        expect(PortionScalerLogic.scaleEntries([entry], 4, 8, false), [
          '1 msk citronsaft, eller vinäger',
        ]);
      });
    }
  });

  group('BUT-2685: nutrition takes the middle of a glyph or mixed range', () {
    const middles = <String, num>{
      '½–1 dl grädde': 0.75,
      '1-1 ½ dl grädde': 1.25,
      '1/2-1 dl grädde': 0.75,
      '⅓-⅔ dl grädde': 0.5,
      '2—3 dl grädde': 2.5,
    };
    for (final c in middles.entries) {
      test(c.key, () {
        final entry = _imported(c.key, c.key.split(' dl').first);
        final read = NutritionLineReader.read(entry);
        expect(read.single.alternatives.single.amount, c.value);
      });
    }
  });

  group('BUT-2685: the shopping list buys the top of an imported range', () {
    const tops = <String, double>{'1/2-1': 1, '1-1 ½': 1.5, '2—3': 3};
    for (final c in tops.entries) {
      test(c.key, () {
        final entry = _imported('${c.key} dl grädde', c.key);
        expect(IngredientQuantity.shoppingLine(entry).amount, c.value);
      });
    }
  });
}
