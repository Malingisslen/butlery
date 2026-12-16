import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/services/nutrition/nutrition_line_reader.dart';
import 'package:flutter_test/flutter_test.dart';

/// First alternative of every counted line as "amount unit name".
List<String> _read(String raw) => NutritionLineReader.read(
  RecipeIngredient(name: '', raw: raw),
).map((l) => l.alternatives.first).map(_show).toList();

String _show(RecipeIngredient i) => '${i.amount} ${i.unit} ${i.name}';

void main() {
  group('one amount for several names', () {
    test('"av varje" gives each name the same amount', () {
      expect(_read('svarta och gröna oliver, 50 g av varje'), [
        '50 g svarta oliver',
        '50 g gröna oliver',
      ]);
      expect(_read('gräslök och dill, 1/2 knippa av varje'), [
        '0.5 knippe gräslök',
        '0.5 knippe dill',
      ]);
    });

    test('two amounts joined by "och" are two lines', () {
      expect(_read('1/2 kopp mjölk och 1/2 kopp grädde'), [
        '0.75 dl mjölk',
        '0.75 dl grädde',
      ]);
    });

    test('one shared name after two amounts stays one line', () {
      expect(_read('1/2 stor grön och 1/2 stor röd paprika'), hasLength(1));
      expect(_read('1/2 dl mjölk och 1/2 dl grädde'), hasLength(2));
    });
  });

  group('alternatives', () {
    test('a hyphenated first alternative reads as the second word', () {
      expect(_read('1/2 tsk mald svart- eller vitpeppar'), [
        '0.5 tsk mald vitpeppar',
      ]);
      expect(_read('150 g riven gruyère- eller emmentalerost'), [
        '150 g riven emmentalerost',
      ]);
    });

    test('a lone adjective borrows the noun of the next alternative', () {
      expect(
        _read('1 kvist färsk eller 1/2 tsk torkad timjan').first,
        endsWith('färsk timjan'),
      );
      expect(
        _read('2 msk röd eller grön thailändsk currypasta').first,
        endsWith('röd currypasta'),
      );
    });
  });

  group('units', () {
    test('a cup is a Swedish coffee cup, 1.5 dl', () {
      expect(_read('1 kopp mjölk'), ['1.5 dl mjölk']);
    });

    test('a knife tip and "en aning" are pinches', () {
      expect(_read('1 knivsudd riven muskotnöt'), ['1.0 nypa riven muskotnöt']);
      expect(_read('en aning riven muskotnöt'), ['1.0 aning riven muskotnöt']);
    });

    test('centilitres in brackets are the amount', () {
      expect(_read('1 flaska öl (33 cl)'), ['33.0 cl öl']);
      expect(_read('1 flaska öl, 33 cl'), ['33.0 cl öl']);
    });

    test('a can without a weight is the canned food', () {
      expect(_read('1 burk tomater'), ['1 burk tomater på burk']);
    });

    test('a net holds the weight it names', () {
      expect(_read('1 nät blåmusslor (1 kg)'), ['1000.0 g blåmusslor']);
    });
  });

  group('weights written beside the count', () {
    test('a weight for each piece multiplies', () {
      expect(_read('3 korvar, 80 g styck, skalade'), ['240.0 g korvar']);
    });

    test('"ca" weight in brackets is for the whole amount', () {
      expect(_read('2 stora filéer (ca 600 g)'), ['600.0 g stora filéer']);
    });

    test('a count followed by a weight range is the middle of the range', () {
      expect(_read('20–24 söta kex, 225–250 g'), ['237.5 g söta kex']);
    });

    test('a unit word after the count never becomes part of the name', () {
      for (final raw in [
        '2 msk smör, 30 g',
        '2 dl vatten (ca 200 g)',
        '1 kg potatis (ca 1 kg)',
        '1 förp körsbärstomater (ca 250 g)',
        '3 st korvar, 80 g styck',
        '1 burk kikärter, 400 g',
        '1 knippe persilja, 30 g',
        '4 portioner pasta, 300 g',
      ]) {
        for (final line in NutritionLineReader.read(
          RecipeIngredient(name: '', raw: raw),
        )) {
          expect(
            line.alternatives.first.name,
            isNot(
              matches(RegExp(r'^(st|dl|msk|kg|förp|burk|knippe|portioner)\b')),
            ),
            reason: raw,
          );
        }
      }
    });

    test('a weight in brackets after the amount replaces it', () {
      expect(_read('1/2 dl (50 g) kvarg'), ['50 g kvarg']);
    });
  });

  group('words around the food', () {
    test('preparation words are not part of the name', () {
      expect(
        _read('2 tsk färskpressad citronsaft').single,
        isNot(contains('färskpressad')),
      );
      expect(_read('2 dl siktat florsocker').single, endsWith('florsocker'));
    });

    test('"kan uteslutas" makes the line optional and is dropped', () {
      final lines = NutritionLineReader.read(
        RecipeIngredient(name: '', raw: '2 tsk stött fänkål (kan uteslutas)'),
      );
      expect(lines.single.optional, isTrue);
      expect(lines.single.alternatives.first.name, 'stött fänkål');
    });

    test('a quality note is not part of the name', () {
      expect(
        _read('1 dl äkta majonnäs av god kvalitet').single,
        endsWith('äkta majonnäs'),
      );
    });

    test('what is done to an egg is not the food', () {
      expect(
        _read('2 ägg som vispas sönder och blandas med').single,
        endsWith('ägg'),
      );
    });

    test('colour and strength before a comma are part of the food', () {
      expect(
        _read('2 färska gröna, milda chili, urkärnade').single,
        contains('gröna chili'),
      );
    });

    test('"stånd" is a piece and "spad" is the stock', () {
      expect(_read('1/2 stånd fänkål').single, '0.5 null fänkål');
      expect(
        _read('1/2 dl spad från musslor och krabba').single,
        endsWith('spad'),
      );
    });

    test('crushed and dried chili read as the negligible chili flakes', () {
      expect(
        _read('1/2 tsk krossad torkad röd chili').single,
        endsWith('chiliflakes'),
      );
    });
  });
}
