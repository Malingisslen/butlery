/// BUT-2609 B.3: junk leaves a post's text, and nothing that could be an
/// ingredient or an allergen leaves with it. The texts are invented.
library;

import 'package:butlery/constants/known_ingredients.dart';
import 'package:butlery/services/import/post_text/post_text_cleaner.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  List<String> cleaned(String text) => PostTextCleaner.clean(
    text,
  ).split('\n').where((l) => l.trim().isNotEmpty).toList();

  test('certain junk goes', () {
    expect(
      cleaned('''
200 g pasta
#middag #vardagsmat #foodtok
Följ mig för mer vardagsmat!
Följ mig för fler enkla middagar
Använd koden KOCK15 för 15% rabatt
Subscribe for more videos
Instagram: @testkocken
Recept
👩‍🍳 RECEPT 👇
Hela receptet:
© 2026 Testkocken
Copyright Testkocken. All rights reserved.
Vad är din favoritpasta?
Gillar du jordnötter? 😋
What would you add?
Smaklig måltid!
Hoppas att det smakar!
Thanks for watching
Jag heter Anna och lagar mat varje dag.
På min blogg finns mer.
\uFFFD
Insta @kock99 och TikTok @kock99
0:00 Intro
1:10 Så gör du
4:32 Servering
1 dl vatten'''),
      ['200 g pasta', '1 dl vatten'],
    );
  });

  group('a row that could carry food stays', () {
    for (final row in [
      // Swedish.
      'Innehåller cashew',
      'Kan innehålla spår av nötter',
      'Sesamsås:',
      'Jordnötssås',
      '15% rabatt på Oatly med koden HAVRE',
      'Rabattkod på Zorbinos produkter: 20% rabatt på Zorbino',
      'Följ mig! Grädda i 20 min på 200 grader.',
      'Glöm inte att spara receptet och ha i 2 msk sojasås',
      'Följ gärna och tillsätt grädden',
      'Tahini och citron',
      'Smör, använd koden KOCK15',
      '2 eggs, use code KOCK15',
      '1 egg (follow me for more)',
      '1 jar peanut sauce, use my code NUTTY',
      'Nut butter - use code NUTTY',
      'Buttermilk, use code BAKE10',
      '200 gram soybeans, use code X',
      '1 packet crab sticks, use code X',
      '2 råg, följ mig för mer',
      'Cashewsås, spara receptet',
      '200 g @philadelphiasverige',
      '1 l @oatly',
      '½ @avokadobolaget',
      '2 @tortillabrod och @salsa.se',
      '1 e @zorbino www.zorbino.example',
      '🥜',
      'Smör eller margarin?',
      'Har du ingen grädde? Ta 2 dl mjölk.',
      'Vad behövs: ägg, mjölk?',
      'Receptet: 2 ägg',
      '© Testkocken, smör',
      'Smaklig måltid med parmesan',
      'Hoppas att det smakar, grädda i 20 min',
      'Jordnötterna från min kanal',
      'Hoppas du gillar det! Knåda sedan degen.',
      'Hope you enjoy! Whisk it all together.',
      'My channel favourite: fold in the whites',
      'Do not overmix the batter, ok?',
      'What you need?',
      // English.
      'May contain nuts',
      'Contains: milk, egg, soy',
      'Peanut sauce:',
      'Use code NUTTY for 10% off almond butter',
      'Follow me! Bake for 20 minutes.',
      'Subscribe, then add 1/2 cup tahini',
      '1:1 vatten och socker',
      '1:30 h i ugnen',
    ]) {
      test(row, () => expect(cleaned('Pasta\n$row\nSalt'), contains(row)));
    }
  });

  test('a row that only says where the recipe is from goes', () {
    expect(cleaned('Pasta\nRecept från www.zorbino.example\nSalt'), [
      'Pasta',
      'Salt',
    ]);
  });

  test('a chapter that names something the text does not say keeps its name '
      'and loses its time', () {
    expect(
      cleaned('0:00 Intro\n1:05 Sesamsåsen\n3:40 Zorbino\n5:00 Servering'),
      ['Sesamsåsen', 'Zorbino'],
    );
  });

  test('no food the app knows is lost in any kind of junk row', () {
    final lost = <String>[];
    // "12 månader" is the age of a cheese, and no food by itself.
    for (final food in KnownIngredients.all.where(
      // "Oj" is Swedish for "oh" before it is orange juice.
      (f) => !f.contains(RegExp(r'\d')) && f != 'oj',
    )) {
      for (final row in [
        'Följ mig för mer $food',
        'Rabattkod på $food: KOCK15',
        'Use code KOCK15 for 10% off $food',
        'Subscribe for more $food',
        '0:00 Intro\n1:10 $food\n2:20 Servering',
        '© Testkocken $food',
        'Hoppas att det smakar $food',
        'På min blogg $food',
      ]) {
        final kept = PostTextCleaner.clean('Pasta\n$row\nVatten');
        if (!kept.toLowerCase().contains(food.toLowerCase())) lost.add(row);
      }
    }
    expect(lost, isEmpty);
  });

  test('a question to the viewers goes also when it names a food', () {
    // The app counts the recipe's own rows only, and a question is not one.
    expect(cleaned('2 ägg\nVilken nöt är godast?'), ['2 ägg']);
  });

  test('a question over a list is its heading and stays', () {
    for (final heading in [
      'What you need?',
      "What you'll need?",
      'What goes in it?',
      'Vad behövs?',
      'Vad har vi i den?',
    ]) {
      for (final first in ['3 eggs', 'Mjölk', 'Peanut butter']) {
        expect(cleaned('Pancakes\n$heading\n\n$first'), contains(heading));
      }
    }
  });

  test('a heading the parser knows stays whatever follows it', () {
    expect(
      cleaned('Pancakes\nWhat you need?\n👇\nMilk'),
      contains('What you need?'),
    );
  });

  test('the parts around a recipe label stay apart', () {
    expect(
      PostTextCleaner.clean('Pasta\nRecept\n2 ägg'),
      'Pasta\n\n2 ägg',
    );
  });

  test('a title loses its emojis and nothing else', () {
    expect(PostTextCleaner.cleanTitle('🍝 Krämig pasta 🍝😋'), 'Krämig pasta');
    expect(
      PostTextCleaner.cleanTitle('Pasta 👩‍🍳 på 15 min!'),
      'Pasta på 15 min!',
    );
    expect(PostTextCleaner.cleanTitle('Tacos | 🌮 |'), 'Tacos');
    expect(PostTextCleaner.cleanTitle('Kaka (🍫)'), 'Kaka');
    expect(
      PostTextCleaner.cleanTitle('Crème brûlée & kaffe'),
      'Crème brûlée & kaffe',
    );
    expect(
      PostTextCleaner.cleanTitle('3\uFE0F\u20E3-ingredienspasta'),
      '3-ingredienspasta',
    );
    expect(PostTextCleaner.cleanTitle('🍝🍝'), '🍝🍝');
  });

  test('one row that looks like a time is not a chapter list', () {
    expect(cleaned('1:05 Sås\n2 dl grädde'), ['1:05 Sås', '2 dl grädde']);
  });

  test('a food written as a hashtag in an amount row keeps its name', () {
    expect(cleaned('2 msk #sojasås'), ['2 msk sojasås']);
  });

  test('a long line of symbols does not stall the cleaning', () {
    final clock = Stopwatch()..start();
    PostTextCleaner.clean('${'#a' * 20000}!\n${'1:1' * 10000}');
    expect(clock.elapsed, lessThan(const Duration(seconds: 5)));
  });

  test('talk above the list goes only when the steps have their own heading', () {
    const talk = 'Den här rätten lagade min mormor varje söndag hemma.';
    const list = 'Ingredienser:\n2 dl mjölk';
    expect(cleaned('Gröt\n$talk\n$list\nGör så här:\nKoka upp.'), [
      'Gröt',
      'Ingredienser:',
      '2 dl mjölk',
      'Gör så här:',
      'Koka upp.',
    ]);
    expect(cleaned('Gröt\n$talk\n$list'), contains(talk));
    expect(
      cleaned(
        'Gröt\nDu tar 2 dl grädde och lite av osten först.\n$list\nGör så här:',
      ),
      contains('Du tar 2 dl grädde och lite av osten först.'),
      reason: 'an amount may be a row',
    );
    expect(
      cleaned(
        'Gröt\n3 stora ägg från hönorna hos min granne\n$list\nGör så här:',
      ),
      contains('3 stora ägg från hönorna hos min granne'),
      reason: 'a number may be a row too',
    );
  });

  test('advice under "Tips" goes, an amount row and what follows stay', () {
    expect(
      cleaned(
        'Tips för att lyckas :\n*Använd rumsvarmt smör.\n1 dl mjölk\n\n'
        'Stek i smör.\nTips! Byt smöret mot olja.',
      ),
      ['1 dl mjölk', 'Stek i smör.', 'Tips! Byt smöret mot olja.'],
    );
  });

  test('a group of the list under "Tips" ends the advice', () {
    expect(cleaned('Tips:\nLåt vila.\nSås:\nJordnötssmör\nSesamolja'), [
      'Sås:',
      'Jordnötssmör',
      'Sesamolja',
    ]);
  });

  test('a place and half an emoji go, a food under a pin stays', () {
    expect(cleaned('📍 Malmö, Sverige 🇸🇪\n📍 Jordnötter\nsalt\uD83C'), [
      '📍 Jordnötter',
      'salt',
    ]);
  });

  group('BUT-2609: links, adverts and styled letters', () {
    test('letters from the mathematical alphabets are read plain', () {
      expect(cleaned('𝐈𝐧𝐠𝐫𝐞𝐝𝐢𝐞𝐧𝐬𝐞𝐫\n𝟐 𝐝𝐥 grädde'), [
        'Ingredienser',
        '2 dl grädde',
      ]);
    });

    test('a row that only sells a tool goes, with the heading over it', () {
      expect(
        cleaned(
          '2 dl grädde\nMin köksutrustning:\n'
          'Stekpanna: https://butik.example/a\n'
          'Smörkniv: https://butik.example/b',
        ),
        ['2 dl grädde'],
      );
    });

    test('a food named only on a link row stays', () {
      expect(
        cleaned('Kaka\nMandelmjöl: https://butik.example/c'),
        contains('Mandelmjöl: https://butik.example/c'),
      );
    });

    test('an amount and a food stay, also with a link', () {
      expect(
        cleaned('Gröt\n2 dl havregryn https://butik.example/d'),
        contains('2 dl havregryn https://butik.example/d'),
      );
    });

    test('a count of pieces after the portions is no row', () {
      expect(cleaned('Ca 2 portioner - 8 st små pannkakor'), ['2 portioner']);
    });

    test('a food after the portions and a comma stays', () {
      expect(cleaned('4 portioner, 2 st mandelkubb'), [
        '4 portioner, 2 st mandelkubb',
      ]);
    });

    test('a handle for another service goes', () {
      expect(cleaned('2 ägg\nMitt PS4-handle: anna.lagar'), ['2 ägg']);
    });

    test('a list heading that names a group becomes two headings', () {
      expect(cleaned('Ingredienser - Köttfärssås\n400 g färs'), [
        'Ingredienser:',
        'Köttfärssås:',
        '400 g färs',
      ]);
    });
  });

  test('an advert goes with its link, a food with a link stays', () {
    const recipe = '''Pannkakor

Ingredienser:
3 dl mjöl
2 ägg

Gör så här:
Vispa ihop allt och stek i smör.
''';
    expect(
      cleaned('''$recipe
Missa inte: "5 saker som är goda"
https://example.com/a

Plastflaska med olja i: https://example.com/b'''),
      cleaned(recipe),
    );
    for (final row in [
      'Jordnötter',
      'Jordnötssås',
      'Mjölkflaska med mjölk i',
    ]) {
      expect(
        cleaned('$recipe\nTopping:\n$row: https://example.com/b'),
        contains(contains(row)),
      );
    }
  });

  test('a food or a step right over a bare link stays', () {
    for (final row in [
      'Och så lite zorbinokräm förstås',
      'Missa inte lite smör på toppen',
      'Zorbinokräm',
    ]) {
      expect(cleaned('$row\nhttps://example.com/a').first, row);
    }
    expect(
      cleaned('2 dl zorbinopulver: https://example.com/a').first,
      startsWith('2 dl zorbinopulver'),
    );
    expect(
      cleaned('Smör till stekning\nhttps://example.com/a'),
      contains('Smör till stekning'),
    );
    expect(
      cleaned('Vispa och grädda i ugnen\nhttps://example.com/a'),
      contains('Vispa och grädda i ugnen'),
    );
  });

  test('a row that says the recipe is further down is no title', () {
    expect(
      cleaned('Pannkakor\n📌 Recept och ingredienser längre ner 👇\n3 dl mjöl'),
      ['Pannkakor', '3 dl mjöl'],
    );
  });
}
