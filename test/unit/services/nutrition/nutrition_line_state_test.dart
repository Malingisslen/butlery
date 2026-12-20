import 'package:butlery/services/nutrition/nutrition_line_state.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../fixtures/nutrition_state_pairs.dart';

void main() {
  group('state words against the matched food', () {
    test('the fixture holds at least 40 pairs, both answers', () {
      expect(nutritionStatePairs.length, greaterThanOrEqualTo(40));
      expect(nutritionStatePairs.where((p) => p.conflicts), isNotEmpty);
      expect(nutritionStatePairs.where((p) => !p.conflicts), isNotEmpty);
    });

    for (final pair in nutritionStatePairs) {
      test('"${pair.line}" against "${pair.food}"', () {
        expect(
          NutritionLineState.conflicts(pair.line, pair.food),
          pair.conflicts,
        );
      });
    }
  });

  group('a negated or dry-pasta state word', () {
    test('"ej light" is the full-fat food, not light', () {
      expect(
        NutritionLineState.conflicts(
          'kokosmjölk (ej light)',
          'Kokosmjölk fett ca 18%',
        ),
        isFalse,
      );
    });

    test('"light" itself still conflicts with the full-fat food', () {
      expect(
        NutritionLineState.conflicts(
          'kokosmjölk light',
          'Kokosmjölk fett ca 18%',
        ),
        isTrue,
      );
    });

    test('dried pasta matches the uncooked pasta row', () {
      expect(
        NutritionLineState.conflicts('tagliatelle (torkad)', 'Pasta okokt'),
        isFalse,
      );
    });
  });

  group('state words put in front of the name', () {
    test('a cooked line tries both forms the table uses', () {
      expect(NutritionLineState.prefixes('3 dl kokt ris'), ['kokt', 'kokta']);
    });

    test('a state given after the food still counts', () {
      expect(
        NutritionLineState.prefixes('4 fast potatis, kokta med skal'),
        ['kokt', 'kokta'],
      );
    });

    test('"färdigkokta" is read as cooked', () {
      expect(
        NutritionLineState.prefixes('380 g färdigkokta vita bönor'),
        ['kokt', 'kokta'],
      );
    });

    test('"förkokt" is parboiled and sold dry, so it is no cooked state', () {
      expect(NutritionLineState.prefixes('3 dl förkokt ris'), isEmpty);
    });

    test('"lätt" before a participle is how it is made, not light', () {
      expect(
        NutritionLineState.prefixes('2 dl crème fraiche, lätt vispad'),
        isEmpty,
      );
      expect(NutritionLineState.prefixes('2 dl lätt crème fraiche'), [
        'lätt',
      ]);
    });

    test('a line without state words gives none', () {
      expect(NutritionLineState.prefixes('2 dl grädde'), isEmpty);
    });
  });

  group('edible share', () {
    test('a whole chicken counts its meat, not its bones', () {
      expect(
        NutritionLineState.edibleShare(
          '1 hel kyckling',
          'Kyckling kött rå m. skinn',
          weighed: false,
        ),
        0.68,
      );
    });

    test('chicken fillet is all eaten', () {
      expect(
        NutritionLineState.edibleShare(
          '500 g kycklingfilé',
          'Kyckling bröstfilé rå u. skinn',
          weighed: true,
        ),
        isNull,
      );
    });

    test('thigh fillet is not taken for a drumstick', () {
      expect(
        NutritionLineState.edibleShare(
          '600 g kycklinglårfilé',
          'Kyckling lår rå u. skinn',
          weighed: true,
        ),
        isNull,
      );
    });

    test('shell-on prawns count about half', () {
      expect(
        NutritionLineState.edibleShare(
          '1 kg räkor med skal',
          'Räka kokt',
          weighed: true,
        ),
        0.45,
      );
    });

    test('peeled prawns are all eaten', () {
      expect(
        NutritionLineState.edibleShare(
          '400 g skalade räkor',
          'Räka kokt',
          weighed: true,
        ),
        isNull,
      );
    });

    test('a whole fish by weight counts its fillets', () {
      expect(
        NutritionLineState.edibleShare(
          '1 kg hel torsk',
          'Torsk rå',
          weighed: true,
        ),
        0.55,
      );
    });

    test('a whole fish by piece keeps the table\'s piece weight', () {
      expect(
        NutritionLineState.edibleShare(
          '2 hela torskar',
          'Torsk rå',
          weighed: false,
        ),
        isNull,
      );
    });

    test('"hel" on anything but raw fish or chicken changes nothing', () {
      expect(
        NutritionLineState.edibleShare(
          '1 tsk hel spiskummin',
          'Spiskummin frö torkad',
          weighed: true,
        ),
        isNull,
      );
    });
  });

  group('poured away', () {
    for (final line in [
      '1 liter olja till fritering',
      'rapsolja för frityr',
      '2 l frityrolja',
      'olja att fritera i',
      'salt till kokvattnet',
      'salt i pastavattnet',
    ]) {
      test('"$line" is not eaten', () {
        expect(NutritionLineState.isPouredAway(line), isTrue);
      });
    }

    for (final line in [
      '2 msk olja till stekning',
      '3 dl kokt pasta',
      '1 dl grädde',
    ]) {
      test('"$line" is eaten', () {
        expect(NutritionLineState.isPouredAway(line), isFalse);
      });
    }
  });

  group('piece size', () {
    test('large pieces weigh half again the table\'s piece', () {
      expect(
        NutritionLineState.pieceSize('4 stora potatisar', 'Potatis rå'),
        1.5,
      );
    });

    test('small pieces weigh less', () {
      expect(
        NutritionLineState.pieceSize('6 små potatisar', 'Potatis rå'),
        0.6,
      );
    });

    test('no size word keeps the table\'s piece', () {
      expect(NutritionLineState.pieceSize('4 potatisar', 'Potatis rå'), 1);
    });

    test('egg size classes are not scaled', () {
      expect(NutritionLineState.pieceSize('2 stora ägg', 'Ägg rått'), 1);
    });
  });
}
