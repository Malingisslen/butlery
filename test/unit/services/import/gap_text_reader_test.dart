/// BUT-2484 del 4: what an import left out, and what a pasted text gives for
/// that one gap. A missing number of servings is never made up.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/import/gap_text_reader.dart';

import '../../../infrastructure/factories/recipe_factory.dart';

void main() {
  group('importGapsOf', () {
    test('a full recipe has no gap', () {
      expect(
        importGapsOf(
          RecipeFactory.build(
            title: 'Pannkakor',
            portions: 4,
            ingredients: const ['3 ägg'],
            instructions: const ['Stek.'],
          ),
        ),
        isEmpty,
      );
    });

    test('a translated fallback still leaves a gap for the person to fill', () {
      for (final title in [
        'Imported recipe',
        'Importerat recept',
        'Imported Recipe',
      ]) {
        expect(
          importGapsOf(RecipeFactory.build(title: title)),
          contains(ImportGap.title),
        );
      }
    });

    test('a reader placeholder title and blank rows are gaps', () {
      final gaps = importGapsOf(
        RecipeFactory.build(
          title: 'Imported Recipe',
          portions: 0,
          ingredients: const [' '],
          instructions: const [],
        ),
      );
      expect(gaps, ImportGap.values.toSet());
    });
  });

  test('what the recipe makes leaves no portions gap', () {
    final gaps = importGapsOf(
      RecipeFactory.build(
        title: 'Kanelbullar',
        ingredients: const ['5 dl mjölk'],
        instructions: const ['Baka.'],
      ).copyWith(portions: null, yieldText: '20 bullar'),
    );
    expect(gaps, isEmpty);
  });

  group('portions', () {
    const reader = GapTextReader();

    test('reads a stated number or a bare one', () {
      expect(reader.portions('6'), 6);
      expect(reader.portions('För 4 personer'), 4);
      expect(reader.portions('Tid: 30 min, 4-6 portioner'), 4);
    });

    test('a text that states none gives none', () {
      expect(reader.portions('Grädda i 30 minuter'), isNull);
      expect(reader.portions('26 stycken'), isNull);
      expect(reader.portions(''), isNull);
      expect(reader.portions('400'), isNull);
    });

    test('what the recipe makes is read apart from servings', () {
      expect(reader.makes('20 bullar'), '20 bullar');
      expect(reader.makes('Kanelbullar\nGer 20 bullar\nBaka.'), '20 bullar');
      expect(reader.makes('4 portioner'), isNull);
      expect(reader.makes('Grädda i 30 minuter'), isNull);
      expect(reader.makes('Mjöl\n5 dl mjölk'), isNull);
      expect(reader.makes(''), isNull);
    });
  });

  group('title', () {
    const reader = GapTextReader();

    test('is the first line', () {
      expect(reader.title('\nTitel: Laxpudding\n600 g potatis'), 'Laxpudding');
    });

    test('too short a line is no title', () {
      expect(reader.title('ab'), isNull);
    });
  });

  group('lines', () {
    const reader = GapTextReader();

    test('pasted steps fill as they are, without their numbers', () {
      final lines = reader.lines(
        ImportGap.steps,
        '1. Sätt ugnen på 200 grader.\n2) Rör ner 2 msk smör.\n'
        'Steg 3: Grädda.',
      );
      expect(lines, [
        'Sätt ugnen på 200 grader.',
        'Rör ner 2 msk smör.',
        'Grädda.',
      ]);
    });

    test('pasted ingredients keep their amounts and lose bullets', () {
      final lines = reader.lines(
        ImportGap.ingredients,
        '- 600 g potatis\n• 1.5 dl mjölk\n2 ägg',
      );
      expect(lines, ['600 g potatis', '1.5 dl mjölk', '2 ägg']);
    });

    test('rows written as sentences are all kept', () {
      final lines = reader.lines(
        ImportGap.ingredients,
        '2 dl ris\n1 msk soja\nRostade sesamfrön.\nJordnötter.',
      );
      expect(lines, [
        '2 dl ris',
        '1 msk soja',
        'Rostade sesamfrön.',
        'Jordnötter.',
      ]);
    });

    test('short steps without a full stop are all kept', () {
      final lines = reader.lines(
        ImportGap.steps,
        '1. Koka pastan\n2. Stek löken\n3. Blanda allt och servera.',
      );
      expect(lines, ['Koka pastan', 'Stek löken', 'Blanda allt och servera.']);
    });

    test('a sub-heading inside the list cuts nothing', () {
      final lines = reader.lines(
        ImportGap.ingredients,
        '600 g lax\nIngredienser till såsen:\n2 dl grädde',
      );
      expect(lines, [
        '600 g lax',
        'Ingredienser till såsen:',
        '2 dl grädde',
      ]);
    });

    test('with one heading only that line is left out', () {
      final lines = reader.lines(
        ImportGap.ingredients,
        '600 g lax\nIngredienser:\n2 dl grädde',
      );
      expect(lines, ['600 g lax', '2 dl grädde']);
    });

    test('with both headings only the asked part is taken', () {
      const text =
          'Laxpudding\nIngredienser:\n2 ägg\nGör så här:\nVispa.\nGrädda.';
      expect(reader.lines(ImportGap.steps, text), ['Vispa.', 'Grädda.']);
      expect(reader.lines(ImportGap.ingredients, text), ['2 ägg']);
    });
  });
}
