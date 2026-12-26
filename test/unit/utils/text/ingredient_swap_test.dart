// BUT-2557: a swap keeps what the recipe said about how much, and is offered
// only on a recipe the account can save.

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/cooking/ingredient_substitution.dart';
import 'package:butlery/utils/text/ingredient_swap.dart';

import '../../../infrastructure/factories/recipe_factory.dart';

String? _swap(String line, {double ratio = 1}) => swappedIngredientLine(
  line,
  IngredientSubstitution(name: 'havregrädde', ratio: ratio),
);

void main() {
  test('a substitute not counted in pieces has no counted line', () {
    const loose = IngredientSubstitution(
      name: 'sojabitar',
      ratio: 1,
      counted: false,
    );
    expect(swappedIngredientLine('4 kycklingfiléer', loose), isNull);
    expect(
      swappedIngredientLine('600 g kycklingfilé', loose),
      '600 g sojabitar',
    );
  });

  group('swappedIngredientLine', () {
    const x = IngredientSubstitution(name: 'X', ratio: 1);

    test('keeps the amount and unit on every supported line shape', () {
      const lines = {
        '2 till 3 dl vispgrädde': '2 till 3 dl X',
        '2 1/2-3 dl grädde': '2 1/2-3 dl X',
        '2 st. lökar': '2 st. X',
        '1 förpackning (250 g) kesella': '1 förpackning (250 g) X',
        '- 2 dl grädde': '- 2 dl X',
        '• 2 dl grädde': '• 2 dl X',
        '1 000 g mjöl': '1 000 g X',
        'två dl vispgrädde': 'två dl X',
        '2 dl vispgrädde (40 %)': '2 dl X',
        'en aning salt': 'en aning X',
        '1 tetra grädde': '1 tetra X',
        '1 (400 g) burk tomater': '1 (400 g) burk X',
        '2 dl grädde,vispad': '2 dl X,vispad',
      };
      for (final entry in lines.entries) {
        expect(
          swappedIngredientLine(entry.key, x),
          entry.value,
          reason: entry.key,
        );
      }
    });

    test('applies the ratio to thousands and to amounts in words', () {
      const some = IngredientSubstitution(name: 'X', ratio: 0.75);
      expect(swappedIngredientLine('1 000 g mjöl', some), '750 g X');
      expect(swappedIngredientLine('två dl grädde', some), '1 ½ dl X');
    });

    test('offers no swap where part of the amount sits in the name', () {
      for (final line in [
        'saften av 1 citron',
        'vispgrädde 2 dl',
        '1 dl/100 g ost',
      ]) {
        expect(swappedIngredientLine(line, x), isNull, reason: line);
      }
    });

    test('keeps a preparation note after a comma', () {
      expect(
        swappedIngredientLine(
          '2 msk smör, rumsvarmt',
          const IngredientSubstitution(name: 'olja', ratio: 1),
        ),
        '2 msk olja, rumsvarmt',
      );
    });

    test('ratio 1 keeps amount and unit as written', () {
      expect(_swap('2 dl vispgrädde'), '2 dl havregrädde');
      expect(_swap('ca 1 1/2 dl vispgrädde'), 'ca 1 1/2 dl havregrädde');
    });

    test('another ratio scales the amount and keeps the unit', () {
      expect(_swap('2 dl vispgrädde', ratio: 0.75), '1 ½ dl havregrädde');
      expect(_swap('2,5 dl vispgrädde', ratio: 0.75), '1,9 dl havregrädde');
      expect(_swap('100g vispgrädde', ratio: 0.75), '75g havregrädde');
    });

    test('both ends of a range are scaled', () {
      expect(_swap('2-3 dl vispgrädde'), '2-3 dl havregrädde');
      expect(
        _swap('2-3 dl vispgrädde', ratio: 0.75),
        '1 ½-2 ¼ dl havregrädde',
      );
    });

    test('a fraction glyph is read and scaled', () {
      expect(_swap('½ dl vispgrädde'), '½ dl havregrädde');
      expect(_swap('½ dl vispgrädde', ratio: 2), '1 dl havregrädde');
      expect(_swap('1½ dl vispgrädde', ratio: 2), '3 dl havregrädde');
    });

    test('a line with no amount gets no invented one', () {
      expect(_swap('vispgrädde', ratio: 0.75), 'havregrädde');
    });

    test('extra space before the name becomes one', () {
      expect(_swap('2 dl  vispgrädde'), '2 dl havregrädde');
    });

    test('an empty line cannot be swapped', () {
      expect(_swap(''), isNull);
    });
  });

  group('canSaveSwap', () {
    final own = RecipeFactory.build(createdBy: 'me');

    test('the owner can save', () {
      expect(canSaveSwap(own, 'me'), isTrue);
    });

    test('another account\'s recipe cannot be saved', () {
      expect(canSaveSwap(own, 'someone-else'), isFalse);
    });

    test('a shared recipe cannot be saved, even by its owner', () {
      expect(canSaveSwap(RecipeFactory.buildShared(), 'test_user'), isFalse);
    });

    test('an unknown account or owner is left to the service', () {
      expect(canSaveSwap(own, null), isTrue);
      expect(canSaveSwap(RecipeFactory.build(createdBy: ''), 'me'), isTrue);
    });
  });

  group('foodNameOfLine', () {
    for (final (line, name) in [
      ('2 dl havregrädde', 'havregrädde'),
      ('havregrädde', 'havregrädde'),
      ('4 kycklingfiléer', 'kycklingfiléer'),
      ('50 g smör, rumsvarmt', 'smör'),
      ('saften av 1 citron', null),
      ('', null),
    ]) {
      test('"$line" names $name', () => expect(foodNameOfLine(line), name));
    }
  });

  group('weighedIngredientLine', () {
    for (final (line, grams, weighed) in [
      ('4 kycklingfiléer', 125.0, '500 g kycklingfiléer'),
      ('2-3 ägg, vispade', 55.0, '165 g ägg, vispade'),
      ('2 dl grädde', 100.0, null),
      ('salt', 100.0, null),
      ('4 ägg', 0.0, null),
    ]) {
      test('"$line" at $grams g is $weighed', () {
        expect(weighedIngredientLine(line, grams), weighed);
      });
    }
  });

  group('amountOfLine', () {
    for (final (line, amount) in [
      ('110 g banan', (amount: 110.0, unit: 'g')),
      ('1,5 dl mjölk', (amount: 1.5, unit: 'dl')),
      ('4 ägg', (amount: 4.0, unit: '')),
      ('2-3 dl mjölk', null),
      ('0 g smör', null),
      ('salt', null),
    ]) {
      test('"$line" states $amount', () => expect(amountOfLine(line), amount));
    }
  });
}
