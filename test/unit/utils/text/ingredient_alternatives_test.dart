import 'package:butlery/utils/text/ingredient_alternatives.dart';
import 'package:flutter_test/flutter_test.dart';

/// BUT-2549: every way a line offers a choice comes back as its own
/// alternative, and the ways that only describe one food do not.
void main() {
  group('IngredientAlternatives.split', () {
    final offered = <String, List<String>>{
      '50 g smör eller margarin': ['50 g smör', 'margarin'],
      'smör, eller margarin': ['smör', 'margarin'],
      'smör/margarin': ['smör', 'margarin'],
      'smör / margarin': ['smör', 'margarin'],
      'smör och/eller margarin': ['smör', 'margarin'],
      'smör el. margarin': ['smör', 'margarin'],
      'majsmjöl alt. vetemjöl': ['majsmjöl', 'vetemjöl'],
      'majsmjöl, alt. vetemjöl': ['majsmjöl', 'vetemjöl'],
      'majsmjöl alternativt vetemjöl': ['majsmjöl', 'vetemjöl'],
      'olja, t.ex. jordnötsolja': ['olja', 'jordnötsolja'],
      'olja, t ex jordnötsolja': ['olja', 'jordnötsolja'],
      'olja, till exempel jordnötsolja': ['olja', 'jordnötsolja'],
      'olja t.ex. jordnötsolja': ['olja', 'jordnötsolja'],
      'margarin (smör går också bra)': ['margarin', 'smör'],
      'margarin (smör istället)': ['margarin', 'smör'],
      'valfritt jordnötter': ['jordnötter'],
      'margarin (eller smör)': ['margarin', 'smör'],
      'havredryck (alt. mjölk)': ['havredryck', 'mjölk'],
      'mjöl (t.ex. vetemjöl)': ['mjöl', 'vetemjöl'],
      'sallad (eventuellt valnötter)': ['sallad', 'valnötter'],
      'margarin (kan bytas mot smör)': ['margarin', 'smör'],
      'margarin (smör funkar också)': ['margarin', 'smör'],
      'smör eller ½ dl olja': ['smör', '½ dl olja'],
      'ev. jordnötter': ['jordnötter'],
      'eventuellt 2 msk smör': ['2 msk smör'],
      'gul eller röd lök': ['gul lök', 'röd lök'],
      'vanlig eller turkisk yoghurt': ['vanlig yoghurt', 'turkisk yoghurt'],
      'kokt, kall och pressad eller mosad potatis': [
        'kokt, kall och pressad potatis',
        'mosad potatis',
      ],
      'smör eller smör+olja': ['smör', 'olja'],
      'smör eller (margarin)': ['smör', 'margarin'],
      'smör/(margarin)': ['smör', 'margarin'],
      'smör (eller margarin (alt. olja))': ['smör', 'margarin', 'olja'],
      'smör (eller margarin (och olja))': ['smör', 'margarin och olja'],
      'smör (alt. margarin) eller olja': ['smör', 'olja', 'margarin'],
      'smör el margarin': ['smör', 'margarin'],
      'smör alt margarin': ['smör', 'margarin'],
      'nötter, typ hasselnötter': ['nötter', 'hasselnötter'],
      'nötter, såsom hasselnötter': ['nötter', 'hasselnötter'],
      'nötter ex. hasselnötter': ['nötter', 'hasselnötter'],
      '2 msk smör, ev. margarin': ['2 msk smör', 'margarin'],
    };
    offered.forEach((line, expected) {
      test('"$line" offers $expected', () {
        expect(IngredientAlternatives.split(line), expected);
      });
    });

    test('a word ending in "-" borrows the end of the next alternative', () {
      bool isKnown(String name) =>
          {'limesaft', 'citronsaft', 'rapsolja', 'majsolja'}.contains(name);

      expect(
        IngredientAlternatives.split(
          'lime- eller citronsaft',
          isKnown: isKnown,
        ),
        ['limesaft', 'citronsaft'],
      );
      expect(
        IngredientAlternatives.split(
          'neutral raps- eller majsolja',
          isKnown: isKnown,
        ),
        ['neutral rapsolja', 'majsolja'],
      );
    });

    test('a food before "eller" keeps its own name', () {
      expect(
        IngredientAlternatives.split('vetemjöl eller glutenfri mjölmix'),
        ['vetemjöl', 'glutenfri mjölmix'],
      );
    });

    final single = <String, String>{
      'salt': 'salt',
      'malt': 'malt',
      'kantareller': 'kantareller',
      '1/2 dl grädde': '1/2 dl grädde',
      'lime (saften)': 'lime',
      'smör (rumstempererat)': 'smör',
      'salt och peppar': 'salt och peppar',
      'elefantvitlök': 'elefantvitlök',
      'altfiol': 'altfiol',
      '2 el. smör': '2 el. smör',
      '2 el smör': '2 el smör',
    };
    single.forEach((line, expected) {
      test('"$line" offers no choice', () {
        expect(IngredientAlternatives.split(line), [expected]);
      });
    });
  });

  group('IngredientAlternatives.offers', () {
    test('keeps a parenthesis that offers another ingredient, as written', () {
      expect(IngredientAlternatives.offers('Margarin (eller Smör)'), [
        '(eller Smör)',
      ]);
      expect(IngredientAlternatives.offers('mjöl (t.ex. vetemjöl)'), [
        '(t.ex. vetemjöl)',
      ]);
    });

    test('keeps a parenthesis that is the alternative after a choice word', () {
      expect(IngredientAlternatives.offers('smör eller (margarin)'), [
        '(margarin)',
      ]);
      expect(IngredientAlternatives.offers('smör/(margarin)'), ['(margarin)']);
    });

    test('leaves out one that describes the food', () {
      expect(IngredientAlternatives.offers('lime (saften)'), isEmpty);
      expect(IngredientAlternatives.offers('smör (ca 50 g)'), isEmpty);
    });
  });

  group('IngredientAlternatives.withoutDescription', () {
    test('drops the words in front that describe the food', () {
      expect(IngredientAlternatives.withoutDescription('smält smör'), 'smör');
      expect(
        IngredientAlternatives.withoutDescription('eventuellt ½ dl grädde'),
        '½ dl grädde',
      );
      expect(IngredientAlternatives.withoutDescription('annan fisk'), 'fisk');
    });

    test('keeps the last word', () {
      expect(IngredientAlternatives.withoutDescription('smält'), 'smält');
    });
  });

  // BUT-2483: only a line whose parts stand in for one another is a choice.
  group('IngredientAlternatives.choices', () {
    const offered = <String, List<String>>{
      '50 g smör eller margarin': ['50 g smör', 'margarin'],
      'smör/margarin': ['smör', 'margarin'],
      'majsmjöl alt. vetemjöl': ['majsmjöl', 'vetemjöl'],
      'olja, t.ex. jordnötsolja': ['olja', 'jordnötsolja'],
      'margarin (eller smör)': ['margarin', 'smör'],
      'smör och/eller margarin': ['smör', 'margarin'],
      'margarin (smör funkar också)': ['margarin', 'smör'],
    };
    offered.forEach((line, parts) {
      test('"$line" offers $parts', () {
        expect(IngredientAlternatives.choices(line), parts);
      });
    });

    const notChoices = [
      // Adds a food: the cook uses both.
      'salt + peppar',
      'olja, ev. smör',
      'olja, eventuellt smör',
      'sallad (ev. valnötter)',
      'smör eller smör+olja',
      // One food only.
      'ev. jordnötter',
      '2 dl mjölk',
      'smör (rumstempererat)',
    ];
    for (final line in notChoices) {
      test('"$line" offers no choice', () {
        expect(IngredientAlternatives.choices(line), isNull);
      });
    }

    test('an adding line still splits for the allergen verdict', () {
      expect(IngredientAlternatives.split('olja, ev. smör'), ['olja', 'smör']);
      expect(IngredientAlternatives.split('salt + peppar'), ['salt', 'peppar']);
    });
  });

  test('an English "or" and "and" part a line, "half and half" does not', () {
    expect(IngredientAlternatives.split('soy sauce or tamari'), [
      'soy sauce',
      'tamari',
    ]);
    expect(IngredientAlternatives.split('salt and pepper'), ['salt', 'pepper']);
    expect(IngredientAlternatives.choices('salt and pepper'), isNull);
    expect(IngredientAlternatives.split('half and half'), ['half and half']);
  });

  test('English and Swedish parenthetical additions split without choices', () {
    expect(IngredientAlternatives.split('2 dl water (optional pan juices)'), [
      '2 dl water',
      'pan juices',
    ]);
    expect(IngredientAlternatives.split('2 dl water (e.g. chicken stock)'), [
      '2 dl water',
      'chicken stock',
    ]);
    expect(IngredientAlternatives.split('2 dl vatten (och ev. steksky)'), [
      '2 dl vatten',
      'steksky',
    ]);
    expect(IngredientAlternatives.split('2 dl vatten (samt ev. steksky)'), [
      '2 dl vatten',
      'steksky',
    ]);
    expect(IngredientAlternatives.split('1 tsp salt (optional)'), [
      '1 tsp salt',
    ]);
    expect(
      IngredientAlternatives.choices('2 dl water (optional pan juices)'),
      isNull,
    );
    expect(
      IngredientAlternatives.choices('2 dl vatten (och ev. steksky)'),
      isNull,
    );
  });
}
