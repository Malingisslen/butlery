import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/services/recipe/embedded_part_baker.dart';

import '../../../infrastructure/factories/recipe_factory.dart';

void main() {
  final potAuFeu = RecipeFactory.build(
    id: 'pot',
    title: 'Pot au feu',
    ingredients: ['800 g högrev', '2 morötter', '', '1 bit rotselleri'],
    instructions: ['Koka köttet', 'Sjud med grönsakerna'],
  );

  group('eligibility', () {
    test('the recipe being edited cannot be baked into itself', () {
      expect(
        EmbeddedPartBaker.eligibility(potAuFeu, editingRecipeId: 'pot'),
        PartEligibility.self,
      );
    });

    test('an original already in the dish is refused', () {
      expect(
        EmbeddedPartBaker.eligibility(potAuFeu, bakedSourceIds: {'pot'}),
        PartEligibility.alreadyBaked,
      );
    });

    test('an original with a missing part is refused', () {
      final withMissing = potAuFeu.copyWith(
        embeddedParts: [
          const EmbeddedPart(
            heading: 'Buljong',
            sourceTitle: 'Buljong',
            status: EmbeddedPartStatus.missing,
          ),
        ],
      );
      expect(
        EmbeddedPartBaker.eligibility(withMissing),
        PartEligibility.hasMissingPart,
      );
    });

    test('an original with no ingredients is refused', () {
      expect(
        EmbeddedPartBaker.eligibility(
          RecipeFactory.build(ingredients: ['  ']),
        ),
        PartEligibility.empty,
      );
    });

    test('any other own recipe can be baked in', () {
      expect(
        EmbeddedPartBaker.eligibility(potAuFeu, editingRecipeId: 'dish'),
        PartEligibility.ok,
      );
    });
  });

  group('ingredientLines', () {
    test('drops blanks and excluded rows, keeps the rest at 1 batch', () {
      expect(
        EmbeddedPartBaker.ingredientLines(potAuFeu, scale: 1, excluded: {2}),
        ['800 g högrev', '2 morötter'],
      );
    });

    test('scales to half and double', () {
      expect(
        EmbeddedPartBaker.ingredientLines(potAuFeu, scale: 0.5).first,
        '400 g högrev',
      );
      expect(
        EmbeddedPartBaker.ingredientLines(potAuFeu, scale: 2).first,
        '1,6 kg högrev',
      );
    });
  });

  test('partFor keeps every original row and a fingerprint', () {
    final part = EmbeddedPartBaker.partFor(
      potAuFeu,
      heading: 'Pot au feu',
      scale: 0.5,
    );
    expect(part.status, EmbeddedPartStatus.ready);
    expect(part.sourceRecipeId, 'pot');
    expect(part.sourceIngredients, [
      '800 g högrev',
      '2 morötter',
      '1 bit rotselleri',
    ]);
    expect(part.sourceInstructions, ['Koka köttet', 'Sjud med grönsakerna']);
    expect(part.sourceFingerprint, EmbeddedPartBaker.fingerprintOf(potAuFeu));
  });

  group('fingerprint', () {
    test('changes with ingredients, steps and portions', () {
      final base = EmbeddedPartBaker.fingerprintOf(potAuFeu);
      expect(
        EmbeddedPartBaker.fingerprintOf(
          potAuFeu.copyWith(ingredients: ['900 g högrev']),
        ),
        isNot(base),
      );
      expect(
        EmbeddedPartBaker.fingerprintOf(
          potAuFeu.copyWith(instructions: ['Koka']),
        ),
        isNot(base),
      );
      expect(
        EmbeddedPartBaker.fingerprintOf(potAuFeu.copyWith(portions: 6)),
        isNot(base),
      );
    });

    test('does not change with the rating', () {
      expect(
        EmbeddedPartBaker.fingerprintOf(potAuFeu.copyWith(rating: 1.0)),
        EmbeddedPartBaker.fingerprintOf(potAuFeu),
      );
    });
  });

  test('rescale rebuilds untouched rows from the original, no drift', () {
    // Scaling "3 msk smör" to 2 batches and back as written gives
    // "0,6 dl smör"; rebuilt from the original it stays "3 msk smör".
    final source = ['3 msk smör', '1 ägg'];
    expect(
      EmbeddedPartBaker.scaleLines(
        EmbeddedPartBaker.scaleLines(source, from: 1, to: 2),
        from: 2,
        to: 1,
      ).first,
      isNot('3 msk smör'),
    );
    final twice = EmbeddedPartBaker.rescale(
      ['3 msk smör', '1 ägg', '1 krm salt'],
      source: source,
      from: 1,
      to: 2,
    );
    expect(twice, [
      EmbeddedPartBaker.scaleLines(['3 msk smör'], from: 1, to: 2).single,
      '2 ägg',
      EmbeddedPartBaker.scaleLines(['1 krm salt'], from: 1, to: 2).single,
    ]);
    final back = EmbeddedPartBaker.rescale(
      twice,
      source: source,
      from: 2,
      to: 1,
    );
    expect(back, ['3 msk smör', '1 ägg', '1 krm salt']);
  });

  test('rescale rebuilds repeated original rows too', () {
    final source = ['3 msk smör', '3 msk smör'];
    final twice = EmbeddedPartBaker.scaleLines(source, from: 1, to: 2);
    expect(
      EmbeddedPartBaker.rescale(twice, source: source, from: 2, to: 1),
      source,
    );
  });

  test('partFor stores an offered amount', () {
    final r = RecipeFactory.build(id: 'r', title: 'R', ingredients: ['1 ägg']);
    expect(EmbeddedPartBaker.partFor(r, heading: 'R', scale: 0.75).scale, 0.5);
  });

  test('an odd stored scale snaps to an offered amount', () {
    expect(EmbeddedPartBaker.snap(0.2), 0.5);
    expect(EmbeddedPartBaker.snap(0.75), 0.5);
    expect(EmbeddedPartBaker.snap(1.6), 2);
    expect(
      EmbeddedPartBaker.scaleLines(['2 ägg'], from: 1, to: 0.1),
      ['1 ägg'],
    );
  });

  group('merge', () {
    test('a row both sides edited keeps the user\'s and brings the new', () {
      expect(
        EmbeddedPartBaker.merge(
          base: ['1 dl a', 'b'],
          theirs: ['2 dl a', 'b'],
          mine: ['3 dl a', 'b'],
        ),
        ['2 dl a', '3 dl a', 'b'],
      );
    });

    test('a row the original added after a row the user removed comes in', () {
      expect(
        EmbeddedPartBaker.merge(
          base: ['a', 'b'],
          theirs: ['a', 'b', 'x'],
          mine: ['a'],
        ),
        ['a', 'x'],
      );
    });

    test('duplicate rows pair one to one', () {
      expect(
        EmbeddedPartBaker.merge(
          base: ['a', 'a', 'b'],
          theirs: ['a', 'b'],
          mine: ['a', 'a', 'b'],
        ),
        ['a', 'b'],
      );
    });

    test('a new first row replaces a removed first row', () {
      expect(
        EmbeddedPartBaker.merge(
          base: ['a', 'b'],
          theirs: ['x', 'b'],
          mine: ['a', 'b'],
        ),
        ['x', 'b'],
      );
    });

    test('the dish keeps its own order', () {
      expect(
        EmbeddedPartBaker.merge(
          base: ['a', 'b', 'c'],
          theirs: ['a', 'b', 'c', 'd'],
          mine: ['c', 'a', 'b'],
        ),
        ['c', 'd', 'a', 'b'],
      );
    });

    test('brings in a row the original added, after its neighbour', () {
      expect(
        EmbeddedPartBaker.merge(
          base: ['a', 'b'],
          theirs: ['a', 'x', 'b'],
          mine: ['a', 'b'],
        ),
        ['a', 'x', 'b'],
      );
    });

    test('a row the user removed stays removed', () {
      expect(
        EmbeddedPartBaker.merge(
          base: ['a', 'b', 'c'],
          theirs: ['a', 'b', 'c', 'd'],
          mine: ['a', 'c'],
        ),
        ['a', 'c', 'd'],
      );
    });

    test('a row the original removed goes; a user addition stays', () {
      expect(
        EmbeddedPartBaker.merge(
          base: ['a', 'b'],
          theirs: ['a'],
          mine: ['a', 'b', 'mine'],
        ),
        ['a', 'mine'],
      );
    });

    test('a row the original changed comes in changed', () {
      expect(
        EmbeddedPartBaker.merge(
          base: ['1 dl a', 'b'],
          theirs: ['2 dl a', 'b'],
          mine: ['1 dl a', 'b'],
        ),
        ['2 dl a', 'b'],
      );
    });

    test('compares through the dish scale', () {
      expect(
        EmbeddedPartBaker.merge(
          base: ['2 dl a'],
          theirs: ['2 dl a', '4 dl b'],
          mine: ['1 dl a'],
          toMine: (l) =>
              EmbeddedPartBaker.scaleLines([l], from: 1, to: 0.5).single,
        ),
        ['1 dl a', '2 dl b'],
      );
    });
  });
}
