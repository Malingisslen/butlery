import 'package:butlery/services/import/parsers/pasted_page_text.dart';
import 'package:flutter_test/flutter_test.dart';

// Intent: a recipe page copied off a website keeps every food with its own
// amount and loses the site's buttons and links. All text is invented.

const _method =
    'Gör så här\n'
    'Smält smöret i en kastrull på låg värme.\n'
    'Rör ner sockret och blanda tills allt är jämnt.';

List<String> _linesOf(String text) => PastedPageText.clean(text).split('\n');

List<String> _rows(String text) {
  final lines = _linesOf(text);
  return lines.sublist(
    lines.indexOf('Ingredienser') + 1,
    lines.indexOf('Gör så här') - 1,
  );
}

void main() {
  group('an amount on a line of its own goes back to its food', () {
    test('a copied table keeps the food above its tab cell', () {
      expect(
        _rows(
          'Ingredienser\nVetemjöl\n\t3 dl\nSocker\n\t2 dl\nsalt\n'
          '$_method',
        ),
        ['3 dl Vetemjöl', '2 dl Socker', 'salt'],
      );
    });

    test('plain lines with the food above the amount', () {
      expect(
        _rows('Ingredienser\nMjölk\n5 dl\nVetemjöl\n3 dl\n$_method'),
        ['5 dl Mjölk', '3 dl Vetemjöl'],
      );
    });

    test('plain lines with the amount above the food', () {
      expect(
        _rows('Ingredienser\n5 dl\nMjölk\n3 dl\nVetemjöl\n$_method'),
        ['5 dl Mjölk', '3 dl Vetemjöl'],
      );
    });

    test('when both directions fit, salt over the first amount is loose', () {
      expect(
        _rows('Ingredienser\nsalt\n5 dl\nMjölk\n3 dl\nVetemjöl\n$_method'),
        ['salt', '5 dl Mjölk', '3 dl Vetemjöl'],
      );
    });
  });

  test('a food without an amount is never lost', () {
    const bread = 'Smör och mjöl till formen, samt lite ströbröd att bröa med.';
    for (final list in [
      'salt\n2 dl\nMjölk\n3 dl\nVetemjöl',
      '2 dl\nMjölk\n3 dl\nVetemjöl\nsalt\n$bread',
      'Mjölk\n2 dl\nsalt\nVetemjöl\n3 dl\n$bread',
      'näringsjäst\n2 dl\nMjölk\n3 dl\nVetemjöl',
    ]) {
      final out = PastedPageText.clean('Ingredienser\n$list\n$_method');
      for (final food in list.split('\n')) {
        if (!food.startsWith(RegExp(r'\d'))) {
          expect(out, contains(food), reason: list);
        }
      }
    }
  });

  test('buttons, menu, portion converter and nutrition rows are dropped', () {
    final out = PastedPageText.clean(
      'Hem\nRecept\nLogga in\nHavregryn i ugn\nSpara\nDela\n'
      'Ingredienser\nAntal portioner:\n2\n4\n6\nMinska\nÖka\n'
      '3 dl havregryn\n2 msk honung\nAnnons\n1 ägg\n'
      'Näringsvärde per portion\n250 kcal\n12 g protein\n'
      '$_method',
    );
    expect(
      out,
      'Havregryn i ugn\n\n'
      'Ingredienser\n3 dl havregryn\n2 msk honung\n1 ägg\n\n'
      '$_method',
    );
  });

  group('what follows the method', () {
    const list = 'Ingredienser\n3 dl havregryn\n2 msk honung\n';

    test('ratings, comments and other recipes are cut after a step', () {
      final out = PastedPageText.clean(
        '${list}Spara\n$_method\n'
        'Vad tyckte du?\n3 kommentarer\nFler recept\nMorotssoppa med ingefära',
      );
      expect(out, endsWith('Rör ner sockret och blanda tills allt är jämnt.'));
      expect(out, isNot(contains('Morotssoppa')));
    });

    test('a recipe that goes on below a nutrition line keeps the rest', () {
      final out = PastedPageText.clean(
        '${list}Spara\n$_method\n'
        'Näringsvärde: lågt\nTill servering\n2 dl grädde\n'
        'Smaklig måltid!\nServera med sylt.',
      );
      expect(out, contains('2 dl grädde'));
      expect(out, endsWith('Servera med sylt.'));
    });

    test('a typed recipe that ends on a comment heading is left alone', () {
      const text =
          'Soppa\nIngredienser\n2 dl mjölk\n3 ägg\n$_method\n'
          'Kommentarer\nMormors favorit.';
      expect(identical(PastedPageText.clean(text), text), isTrue);
    });

    test('the same words above the first step cut nothing', () {
      final out = PastedPageText.clean(
        '${list}Spara\nGör så här\nVad tyckte du\n'
        'Rosta havregrynen gyllene i ugnen.',
      );
      expect(out, contains('Rosta havregrynen gyllene i ugnen.'));
    });

    test('repeated ingredient rows and lone step numbers are removed', () {
      final out = _linesOf(
        '${list}Spara\nGör så här\n1\n3 dl havregryn\n'
        'Rosta havregrynen i ugnen.\n2\nRör ner honungen direkt.',
      );
      expect(out.sublist(out.indexOf('Gör så här') + 1), [
        'Rosta havregrynen i ugnen.',
        'Rör ner honungen direkt.',
      ]);
    });
  });

  group('the title among the lines above the list', () {
    const list =
        'Ingredienser\n2 dl röda linser\n1 gul lök\n4 dl vatten\nDela\n';

    String titleOf(String head) => _linesOf('$head$list$_method').first;

    test('a menu does not beat the name', () {
      expect(
        titleOf('Meny\nSök recept\nFavoriter\nLinssoppa\nBetyg 4,5\n'),
        'Linssoppa',
      );
    });

    test('the breadcrumb names it', () {
      expect(
        titleOf(
          'Meny\nHem / Recept / Linssoppa med lök\nVårens bästa\n'
          'Linssoppa med lök\n',
        ),
        'Linssoppa med lök',
      );
    });

    test('"Fler recept" over the dish is never the title', () {
      expect(titleOf('Fler recept\nLinssoppa\n'), 'Linssoppa');
    });

    test('a block of related recipes is passed over', () {
      expect(
        titleOf(
          'Liknande recept\nLinsgryta med lök\nGrön linssallad\n'
          'Recept & mat\nSoppa på röda linser\nBetyg 4,5\n',
        ),
        'Soppa på röda linser',
      );
    });
  });

  group('servings', () {
    test('a label and its number on separate lines are one fact', () {
      final out = _linesOf(
        'Linssoppa\nPortioner\n4 - 6\nIngredienser\nSpara\n'
        '2 dl linser\n1 gul lök\n$_method',
      );
      expect(out, contains('Portioner: 4 - 6'));
    });

    test('a count in the list heading is kept', () {
      final out = _linesOf(
        'Ingredienser till 4 portioner.\nSpara\n2 dl linser\n1 gul lök\n'
        '$_method',
      );
      expect(out, [
        'Portioner: 4',
        'Ingredienser',
        '2 dl linser',
        '1 gul lök',
        '',
        ..._method.split('\n'),
      ]);
    });
  });

  test('a method heading with the time in it is a method heading', () {
    final out = _linesOf(
      'Ingredienser\nSpara\n2 dl linser\n1 gul lök\n'
      'Så här tillagar du receptet (20 minuter):\nKoka linserna mjuka.',
    );
    expect(out.sublist(out.indexOf('Gör så här') + 1), [
      'Koka linserna mjuka.',
    ]);
  });

  test('tab labels printed around the list do not end it early', () {
    expect(
      _rows(
        'Linssoppa\nIngredienser\nGör så här\nIngredienser\nSpara\n'
        '2 dl linser\n1 gul lök\nIngredienser\n$_method',
      ),
      ['2 dl linser', '1 gul lök'],
    );
  });

  group('text left as it came', () {
    void untouched(String text) =>
        expect(identical(PastedPageText.clean(text), text), isTrue);

    test('two ingredient lists', () {
      untouched(
        'Ingredienser\n5 dl\nMjölk\n3 dl\nVetemjöl\nSpara\n$_method\n'
        'Ingredienser\n2 dl\nGrädde\n1 dl\nSocker\n$_method',
      );
    });

    test('a typed recipe with notes above its list', () {
      untouched(
        'Mormors pannkakor\nBäst med sylt.\nIngredienser\n'
        '3 ägg\n6 dl mjölk\nsalt\n$_method',
      );
    });

    test('two ingredient lists over one method', () {
      untouched(
        'Kaka\nSpara\nIngredienser\n3 dl vetemjöl\n2 ägg\n'
        'Ingredienser\n1 dl grädde\n2 msk socker\n$_method',
      );
    });

    test('a short first list, and a single food above the list', () {
      for (final part in [
        'Ingredienser\n3 ägg\nsmör',
        'Ingredienser\nhasselnötter\nsmör',
        'Till garnering\n100 g hasselnötter',
      ]) {
        untouched(
          'Kaka\nSpara\n$part\nIngredienser\n1 dl grädde\n2 msk socker\n'
          '$_method',
        );
      }
    });

    test('a long run of list headings', () {
      untouched('Spara\n${'Ingredienser\n' * 5000}2 dl mjölk\n3 ägg\n$_method');
    });

    test('foods outside the list, however the row is written', () {
      for (final foods in [
        '• 100 g hasselnötter\n• 2 dl grädde',
        '- 100 g hasselnötter\n- 2 dl grädde',
        'ca 100 g hasselnötter\nca 2 dl grädde',
        '2 avokado\n3 persikor',
        '100 hasselnötter\n2 portabellosvampar',
        '4 hårdkokta ägg\n2 minimorötter',
      ]) {
        const list = 'Ingredienser\n1 dl mjölk\n2 msk socker\n$_method';
        untouched('Kaka\nSpara\nBotten\n$foods\n$list');
        untouched('Kaka\nSpara\n$list\nKommentarer\nTopping\n$foods');
      }
    });

    test('a method above the list', () {
      untouched(
        'Kaka\n$_method\nSpara\nIngredienser\n1 dl grädde\n2 msk socker\n'
        '$_method',
      );
    });

    test('a first recipe under a heading this reader does not know', () {
      untouched(
        'Nötkaka\nDetta behövs\n100 g hasselnötter\n2 ägg\n$_method\n'
        'Pannkaka\nIngredienser\n2 dl mjölk\n3 dl mjöl\nSkriv ut\n$_method',
      );
    });

    test('foods above the list heading, on one line or two', () {
      for (final part in [
        'Botten\n100 g hasselnötter\n2 ägg',
        'Botten\n100 g\nhasselnötter\n2\nägg',
      ]) {
        untouched(
          'Kaka\n$part\nIngredienser\n5 dl\nmjölk\n3 dl\nvetemjöl\n$_method',
        );
      }
    });

    test('a second recipe below the comments', () {
      untouched(
        'Soppa\nSpara\nIngredienser\n2 dl mjölk\n3 ägg\n$_method\n'
        'Kommentarer\nKaka\nDetta behövs\n100 g hasselnötter\n2 ägg',
      );
    });

    test('a list without a method heading', () {
      untouched('Ingredienser\n5 dl\nMjölk\n3 dl\nVetemjöl\nSpara');
    });
  });

  group('which food an amount on its own line belongs to', () {
    List<String> rows(String list) {
      final out = PastedPageText.clean(
        'Mild soppa\nIngredienser\n$list\nGör så här\nKoka upp allt i en gryta.',
      ).split('\n');
      return out.sublist(
        out.indexOf('Ingredienser') + 1,
        out.indexOf('Gör så här') - 1,
      );
    }

    test('a list that ends on a food without an amount keeps its amounts', () {
      expect(rows('Mjölk\n5 dl\nVetemjöl\n3 dl\nsalt'), [
        '5 dl Mjölk',
        '3 dl Vetemjöl',
        'salt',
      ]);
    });

    test('a heading over the first amount is not a food', () {
      expect(rows('Dressing\n1 dl\nolja\n2 msk\nvinäger'), [
        'Dressing',
        '1 dl olja',
        '2 msk vinäger',
      ]);
    });

    test('nothing is guessed when the lines do not say', () {
      for (final list in [
        'Mjölk\n5 dl\nVetemjöl\n3 dl\nSmör',
        '4\nMjölk\n5 dl\nVetemjöl\n3 dl',
        '00-mjöl\n5 dl\nJäst\n25 g\nVatten\n3 dl',
        'Krossade tomater\n1 burk\n400 g\nGrädde\n2 dl\nSmör\n50 g',
      ]) {
        final text = 'Soppa\nSpara\nIngredienser\n$list\n$_method';
        expect(identical(PastedPageText.clean(text), text), isTrue);
      }
    });

    test('a portion selector takes no amount from the first food', () {
      expect(rows('Antal portioner:\n4\n2\nägg\n3 dl\nmjölk'), [
        '2 ägg',
        '3 dl mjölk',
      ]);
      expect(rows('Antal portioner:\n2\n4\n6\n8\n3 dl\nmjölk\n2\nägg'), [
        '3 dl mjölk',
        '2 ägg',
      ]);
    });

    test('foods under a repeated list heading or a nutrition line stay', () {
      expect(
        rows('2 dl mjölk\n3 dl mjöl\nSpara\nIngredienser\nhasselnötter\nsmör'),
        ['2 dl mjölk', '3 dl mjöl', 'hasselnötter', 'smör'],
      );
      expect(
        rows('2 dl mjölk\nMåttomvandlare\n3 ägg\nsalt\n2 dl socker\nSpara'),
        ['2 dl mjölk', '3 ägg', 'salt', '2 dl socker'],
      );
    });

    test('port is a food', () {
      expect(rows('1 msk\nport\n2 dl\ngrädde'), ['1 msk port', '2 dl grädde']);
    });
  });

  test('a blog\'s menu and its own method heading are known', () {
    final text = PastedPageText.clean('''
Startsida
Om mig
Recept A-Ö
Päronkaka med täcke
Ingredienser
Jordnötter att strö över
100 g smör
3 dl vetemjöl
Så här gjorde jag
Smält smöret och låt det svalna.
Rör ner mjölet.
2 kommentarer
Så god kaka, tack!''');

    expect(text, startsWith('Päronkaka med täcke'));
    expect(text, contains('Jordnötter att strö över'));
    expect(text, contains('Gör så här'));
    expect(text, isNot(contains('Startsida')));
    expect(text, isNot(contains('Så god kaka')));
  });
}
