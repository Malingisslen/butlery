import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/import/post_text/dish_name_allergens.dart';
import 'package:butlery/services/import/post_text/reading_cover.dart';

import '../../../../infrastructure/factories/recipe_factory.dart';

bool _improves(
  List<String> answer,
  List<String> ruled, {
  List<String> steps = const ['Blanda.'],
  List<String> ruledSteps = const [],
}) => ReadingCover.improvesOn(
  RecipeFactory.build(id: 'a', ingredients: answer, instructions: steps),
  RecipeFactory.build(id: 'r', ingredients: ruled, instructions: ruledSteps),
);

void main() {
  test('a reading that holds every food the rules found, and more', () {
    expect(_improves(['3 ägg', '2 dl mjöl', 'salt'], ['3 ägg']), isTrue);
    expect(_improves(['3 ägg', '2 dl mjöl', 'salt'], const []), isTrue);
  });

  test('without more ingredients it is no improvement', () {
    expect(_improves(['3 ägg'], ['3 ägg']), isFalse);
    expect(_improves(const [], const []), isFalse);
  });

  test('units and joining words may be left out', () {
    expect(_improves(['salt', 'peppar'], ['salt och peppar']), isTrue);
    expect(_improves(['smör', 'salt'], ['1 msk smör']), isTrue);
  });

  test('a left out food keeps the rules\' reading', () {
    expect(_improves(['3 ägg', '2 dl mjöl'], ['200 g räkor']), isFalse);
    expect(_improves(['3 ägg', '2 dl mjölk'], ['2 dl mjöl']), isFalse);
    expect(_improves(['3 ägg', '2 dl mjöl'], ['2 dl mjölk']), isFalse);
    expect(
      _improves(['3 ägg', 'salt'], ['1 burk dulce de leche']),
      isFalse,
    );
  });

  test('the same food in another form counts', () {
    for (final (ruled, answer) in [
      ('löken', '1 lök'),
      ('4 tomater', '4 tomat'),
      ('ägget', '1 ägg'),
      ('räkorna', '200 g räkor'),
      ('mjölken', '2 dl mjölk'),
      ('grädden', '2 dl grädde'),
      ('smöret', '50 g smör'),
    ]) {
      expect(_improves([answer, 'salt'], [ruled]), isTrue, reason: ruled);
    }
  });

  group('a line without line breaks', () {
    const line =
        '200 g spaghetti 150 g räkor Koka pastan i saltat vatten och blanda';

    test('a food in its prose may be named by a step', () {
      expect(
        _improves(
          ['200 g spaghetti', '150 g räkor'],
          [line],
          steps: ['Koka pastan i saltat vatten.', 'Blanda.'],
        ),
        isTrue,
      );
    });

    test('a food with an amount must be an ingredient', () {
      expect(
        _improves(
          ['200 g spaghetti', '1 krm salt'],
          [line],
          steps: ['Koka pastan i saltat vatten.', 'Blanda i räkor.'],
        ),
        isFalse,
      );
    });

    test('also when the amount comes after the verb', () {
      for (final (ruled, improves) in [
        ('200 g spaghetti Koka pastan 150 g räkor', false),
        ('200 g spaghetti Koka pastan och räkor', true),
      ]) {
        expect(
          _improves(
            ['200 g spaghetti', '1 krm salt'],
            [ruled],
            steps: ['Koka pastan.', 'Blanda i räkor.'],
          ),
          improves,
          reason: ruled,
        );
      }
    });

    test('so must a food listed after another', () {
      expect(
        _improves(
          ['1 msk smör', '1 krm salt'],
          ['smör och ägg'],
          steps: ['Vispa ägg.'],
        ),
        isFalse,
      );
      expect(
        _improves(
          ['200 g lax', '1 krm salt'],
          ['200 g lax och en näve jordnötter'],
          steps: ['Strö över en näve jordnötter.'],
        ),
        isFalse,
      );
    });
  });

  test('a word no food list knows may not disappear beside a known food', () {
    for (final line in [
      'skagenröra på rostat bröd',
      'bröd med skagenröra',
      'surdegsbaguette med ost och bröd',
    ]) {
      expect(
        _improves(['rostat bröd', 'ost', 'salt'], [line]),
        isFalse,
        reason: line,
      );
    }
    expect(
      _improves(
        ['2 dl skagenröra', '4 skivor rostat bröd'],
        ['skagenröra på rostat bröd'],
      ),
      isTrue,
    );
  });

  test('a line whose food is unknown must be found word for word', () {
    expect(
      _improves(['200 g zorbafrö', '3 ägg'], ['200 g zorbafrö']),
      isTrue,
    );
    expect(_improves(['3 ägg', 'salt'], ['200 g zorbafrö']), isFalse);
  });

  test('steps the rules found may not be lost', () {
    expect(
      _improves(
        ['3 ägg', 'salt'],
        ['3 ägg'],
        steps: const [],
        ruledSteps: ['Vispa.'],
      ),
      isFalse,
    );
    expect(
      _improves(['3 ägg'], const [], steps: const [], ruledSteps: ['Vispa.']),
      isFalse,
    );
    expect(_improves(['3 ägg', 'salt'], ['3 ägg'], steps: const []), isTrue);
  });

  group('foodsMissing', () {
    for (final (line, rows, missing) in [
      ('2 dl grädde', ['3 dl mjölk'], {'grädde'}),
      ('Smält smöret', ['50 g smör'], <String>{}),
      ('3 eggs', ['1 egg'], <String>{}),
      ('saften av en citron', ['1 citron'], <String>{}),
    ]) {
      test('"$line" beside $rows: $missing', () {
        expect(ReadingCover.foodsMissing(line, rows), missing);
      });
    }
  });

  test('mjöl is not mjölk, and an egg is the same egg in the plural', () {
    expect(ReadingCover.isSameWord('mjöl', 'mjölk'), isFalse);
    expect(ReadingCover.isSameWord('eggs', 'egg'), isTrue);
    expect(ReadingCover.isSameWord('ris', 'riset'), isTrue);
  });

  test('a food left out takes away a "fri från" only when no row has its '
      'allergen', () {
    expect(DishNameAllergens.addsOne('gräddsås', ['2 dl grädde']), isFalse);
    expect(DishNameAllergens.addsOne('gräddsås', ['1 dl vatten']), isTrue);
    expect(
      DishNameAllergens.addsOne('gräddsås', ['2 dl vegansk grädde']),
      isTrue,
    );
    // Aged cheese has the milk, and next to no lactose.
    expect(DishNameAllergens.addsOne('grädde', ['50 g parmesan']), isTrue);
    expect(DishNameAllergens.addsOne('morötter', const []), isFalse);
  });

  group('fish and bread words in DishNameAllergens (BUT-2781)', () {
    for (final word in [
      'forell',
      'regnbågsforell',
      'öring',
      'laxöring',
      'ål',
      'rödspätta',
      'abborre',
      'baguette',
      'surdegsbaguette',
      'ciabatta',
      'croissant',
      'tzatziki',
      'sojasås',
      'soy sauce',
      'crab',
      'oyster',
    ]) {
      test('"$word" adds an allergen when no row has it', () {
        expect(DishNameAllergens.mayHoldOne(word), isTrue);
        expect(DishNameAllergens.addsOne(word, ['1 dl vatten']), isTrue);
      });
    }

    test('soy sauce adds gluten even beside tofu, while tamari does not', () {
      expect(DishNameAllergens.addsOne('soy sauce', ['200 g tofu']), isTrue);
      expect(DishNameAllergens.addsOne('sojasås', ['200 g tofu']), isTrue);
      expect(
        DishNameAllergens.addsOne('sojasås', ['200 g tofu', '2 dl vetemjöl']),
        isFalse,
      );
      expect(DishNameAllergens.addsOne('tamari', ['200 g tofu']), isFalse);
    });

    test('rows holding the same fish or bread satisfy addsOne', () {
      expect(
        DishNameAllergens.addsOne('forell', ['400 g forellfilé']),
        isFalse,
      );
      expect(DishNameAllergens.addsOne('öring', ['400 g laxöring']), isFalse);
      expect(DishNameAllergens.addsOne('ål', ['200 g rökt ål']), isFalse);
      expect(
        DishNameAllergens.addsOne('rödspätta', ['400 g rödspättafilé']),
        isFalse,
      );
      expect(
        DishNameAllergens.addsOne('abborre', ['300 g abborrfilé']),
        isFalse,
      );
      expect(
        DishNameAllergens.addsOne('baguette', ['1 surdegsbaguette']),
        isFalse,
      );
      expect(
        DishNameAllergens.addsOne('baguette', ['1 glutenfri baguette']),
        isTrue,
      );
      expect(
        DishNameAllergens.addsOne('ciabatta', ['2 ciabattabröd']),
        isFalse,
      );
      expect(
        DishNameAllergens.addsOne('croissant', ['2 croissanter']),
        isFalse,
      );
      expect(DishNameAllergens.addsOne('tzatziki', ['2 dl tzatziki']), isFalse);
      expect(
        DishNameAllergens.addsOne('tzatziki', ['2 dl vegansk tzatziki']),
        isTrue,
      );
      expect(DishNameAllergens.addsOne('crab sauce', ['200 g crab']), isFalse);
      expect(
        DishNameAllergens.addsOne('oyster sauce', ['200 g oyster mushroom']),
        isTrue,
      );
    });

    test('non-fish Swedish words containing "ål" or "öring" stay false', () {
      for (final word in [
        'kål',
        'vitkål',
        'blomkål',
        'skål',
        'fläsksvål',
        'ålder',
        'omröring',
        'beröring',
      ]) {
        expect(DishNameAllergens.mayHoldOne(word), isFalse, reason: word);
        expect(
          DishNameAllergens.addsOne(word, ['1 dl vatten']),
          isFalse,
          reason: word,
        );
      }
    });

    test('havregryn, formfranska, and pinjenötter satisfy addsOne unless '
        'marked free-from', () {
      expect(
        DishNameAllergens.addsOne('havregrynsgröt', ['1 dl havregryn']),
        isFalse,
      );
      expect(
        DishNameAllergens.addsOne('havregrynsgröt', [
          '1 dl glutenfri havregryn',
        ]),
        isTrue,
      );
      expect(
        DishNameAllergens.addsOne('smörgåstårta', [
          '1 formfranska',
          '2 dl grädde',
        ]),
        isFalse,
      );
      expect(
        DishNameAllergens.addsOne('pesto', ['50 g pinjenötter', '2 dl grädde']),
        isFalse,
      );
    });
  });
}
