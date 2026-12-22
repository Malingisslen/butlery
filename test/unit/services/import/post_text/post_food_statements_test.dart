/// BUT-2609: which foods a post states outright, and which it only denies or
/// mentions. A food that is stated and not found here is shown as absent by
/// the allergen check. The sentences are invented.
library;

import 'package:butlery/services/import/post_text/post_food_statements.dart';
import 'package:butlery/services/import/post_text/post_food_tokens.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  List<String> foods(String text) => [
    for (final s in PostFoodStatements.foodsIn(text)) s.food,
  ];

  group('never loses a food, whatever stands around it', () {
    for (final (line, food) in [
      ('Innehåller inte bara jordnötter utan sesam också.', 'jordnötter sesam'),
      ('Innehåller inte bara mjölk, utan dessutom ägg.', 'mjölk ägg'),
      ('Innehåller inte endast mjölk utan ägg.', 'mjölk ägg'),
      ('Innehåller utan tvekan jordnötter.', 'jordnötter'),
      ('Contains without doubt peanuts.', 'peanuts'),
      ('Innehåller inte mindre än 3 ägg.', 'ägg'),
      ('Contains no less than four eggs.', 'eggs'),
      ('Innehåller inte helt oväntat ost.', 'ost'),
      ('Contains none of the major allergens except soy.', 'soy'),
      ('Contains no major allergens except soy.', 'soy'),
      ('Innehåller inga av de vanliga allergenerna förutom soja.', 'soja'),
      ('Contains no allergens apart from milk.', 'milk'),
      ('Contains no allergens other than milk.', 'milk'),
      ('Innehåller inga allergener utöver senap.', 'senap'),
      ('Innehåller inte nötter men väl jordnötter.', 'jordnötter'),
      ('Innehåller inga nötter men väl sesam.', 'sesam'),
      ('Innehåller ingen mjölk men mycket ägg.', 'ägg'),
      ('Innehåller inte ägg men rikligt med senap.', 'senap'),
      ('Innehåller inte ägg men faktiskt selleri.', 'selleri'),
      ('Contains no nuts but plenty of sesame.', 'sesame'),
      ('Contains no milk but lots of eggs.', 'eggs'),
      ('Innehåller som sagt mjölk.', 'mjölk'),
      ('Innehåller som vanligt nötter.', 'nötter'),
      ('Såsen innehåller, som ni vet, jordnötter.', 'jordnötter'),
      ('Innehåller för dig som undrar sesam.', 'sesam'),
      ('Contains, as you can see, eggs.', 'eggs'),
      ('Contains, if you were wondering, peanuts.', 'peanuts'),
      // Contact counts as traces.
      ('Kan ha kommit i kontakt med jordnötter.', 'jordnötter'),
      ('Produced in a facility that handles sesame.', 'sesame'),
      // A denial that is no plain denial.
      ('May or may not contain nuts', 'nuts'),
      ('Innehåller mjölk, serveras med eller utan nötter', 'mjölk nötter'),
      ('Contains almost no milk', 'milk'),
      ('Innehåller så gott som ingen mjölk', 'mjölk'),
      ('Contains no nuts, peanuts though', 'peanuts'),
      ('Innehåller ingen mjölk, ägg däremot', 'ägg'),
      ('Contains no milk, no soy, eggs', 'eggs'),
      ('Contains no nuts, and eggs', 'eggs'),
      ('Allergener: inga nötter, mjölk, ägg', 'mjölk ägg'),
      ("Check that the stock doesn't contain celery", 'celery'),
      ("Contains eggs and can't, sadly, be made without milk", 'milk'),
      ('Contains no nuts?', 'nuts'),
      ('Innehåller den nötter? Ja, cashew.', 'cashew'),
      ('Glutenfri? Nej.', 'gluten'),
      // The sentence goes on after its sign.
      ('Contains... Peanuts!', 'peanuts'),
      ('Innehåller: Mjölk. Ägg. Och Nötter.', 'mjölk ägg nötter'),
      ('CONTAINS MILK! EGGS! NUTS!', 'milk eggs nuts'),
      ('Innehåller inga nötter eller mjölk. Dock ägg!', 'ägg'),
      ('Contains no dairy. Has eggs tho', 'eggs'),
      ('Contains milk. Not nuts. But egg', 'milk egg'),
      ('Does this contain nuts? No. Milk? Yes!', 'milk'),
      // An open list that is answered or qualified after it.
      ('Contains no nuts, milk: yes', 'milk'),
      ('Contains no nuts, milk... yes', 'milk'),
      ('Innehåller inga nötter, mjölk ✅', 'mjölk'),
      ('Contains no nuts, milk (optional)', 'milk'),
      ('Cannot be guaranteed free from nuts', 'nuts'),
      ('Choose a stock that does not contain celery', 'celery'),
      ('Allergi:nötter', 'nötter'),
    ]) {
      test(line, () {
        expect(
          foods(line),
          containsAll(food.split(' ')),
        );
      });
    }
  });

  // Written after the rules above were built, before they were run on them.
  group('forty sentences the rules were not built from', () {
    for (final (line, there) in [
      ('OBS!! innehåller ju faktiskt en hel del cashew 🥜', ['cashew']),
      ('psst... såsen kan innehålla lite sesam', ['sesam']),
      (
        'Innehåller absolut inte bara grädde, det är smör i också',
        ['grädde', 'smör'],
      ),
      (
        'Ingen mjölk i degen men fyllningen innehåller mascarpone',
        ['mascarpone'],
      ),
      (
        'heads up: this one contains tahini + a splash of soy',
        [
          'tahini',
          'soy',
        ],
      ),
      (
        "Contains dairy (yes, real butter!!) don't @ me",
        ['dairy', 'butter'],
      ),
      (
        'No nuts in the base, however the topping contains pistachio',
        ['pistachio'],
      ),
      (
        'This contains zero regrets and about a pound of cheese lol',
        ['cheese'],
      ),
      (
        'allergens - wheat / egg / may have traces of almond',
        [
          'wheat',
          'egg',
          'almond',
        ],
      ),
      (
        'Innehåller ej ägg däremot massa mjölk så se upp',
        ['mjölk'],
      ),
      (
        'Contains not one but two kinds of shrimp',
        ['shrimp'],
      ),
      (
        'innehåller mer jordnötter än man tror, inte så konstigt kanske',
        ['jordnötter'],
      ),
      ('Allergener = vete, selleri & senap', ['vete', 'selleri', 'senap']),
      (
        'Never skip the fish sauce, it contains anchovies',
        ['anchovies'],
      ),
      (
        'Innehåller inga konstigheter, bara ägg, smör, vetemjöl',
        ['ägg', 'smör', 'vetemjöl'],
      ),
      (
        "Doesn't just contain milk, there's hazelnut in there too",
        ['milk', 'hazelnut'],
      ),
      (
        'Den vegetariska varianten innehåller fortfarande ost, fri från kött',
        ['ost'],
      ),
      (
        'Contains no egg unless you count the mayo',
        ['mayo'],
      ),
      (
        'Kan tyvärr inte sägas vara fri från nötter, innehåller valnöt',
        ['nötter', 'valnöt'],
      ),
      (
        'Allergy info: made with lobster stock, zero dairy otherwise',
        ['lobster'],
      ),
    ]) {
      test('states: $line', () {
        expect(foods(line), containsAll(there));
      });
    }

    for (final line in [
      'Innehåller varken ägg, mjölk eller nötter 🙌',
      'innehåller INTE gluten!!',
      'Receptet innehåller inga nötter eller mandel, perfekt till kalaset',
      'Såklart helt fri från laktos & gluten. Innehåller kärlek.',
      'Contains no dairy, no eggs and no nuts',
      "This recipe doesn't contain any soy or wheat.",
      'free from gluten, dairy and egg - contains only good vibes',
      'Contains neither fish nor shellfish',
      'nut free, dairy free & contains no egg',
      'Innehåller ingen mjölk alls :)',
      'Allergener: inga (fri från mjölk, ägg och soja)',
      'mjölkfri, äggfri och nötfri, innehåller inga allergener',
      'Bullarna innehåller inte ägg.',
      'Innehåller inga spår av jordnötter eller sesam',
      'Does not contain nuts, sesame, or mustard.',
      'Allergens: gluten-free, nut-free, contains no lupin',
      'Ett recept som inte innehåller selleri, senap eller fisk',
      'Contains zero gluten!!! 🎉',
      'Den här innehåller ej laktos eller ägg',
      'Gjord utan ägg och mjölk, innehåller inga nötter heller',
    ]) {
      test('denies: $line', () {
        expect(foods(line), isEmpty);
      });
    }
  });

  group('a label over a list', () {
    for (final (text, stated) in [
      ('Allergener:\nMjölk\nÄgg i såsen\n\nGör så här:\nSkär lök', 'mjölk ägg'),
      ('Allergens:\n\n- Milk (cream)\n- lots of nuts', 'milk cream nuts'),
      ('Allergener:\nMjölk\n\nÄgg\n\nNötter', 'mjölk ägg nötter'),
      ('Allergener:\nMjölk\n(alltid)\nÄgg', 'mjölk ägg'),
      ('Allergener:\nMjölk\nInga nötter', 'mjölk'),
      ('Innehåller mjölk,\nmassor av ägg och\nnötter', 'mjölk ägg nötter'),
      ('Contains milk\nEggs, soy', 'milk eggs soy'),
    ]) {
      test(text.replaceAll('\n', ' / '), () {
        final found = foods(text);
        expect(found, containsAll(stated.split(' ')));
        expect(found, isNot(contains('lök')));
      });
    }

    test('a denial on each line, and traces on each line', () {
      expect(foods('Does not contain:\n- milk\n- eggs'), isEmpty);
      expect(
        [
          for (final s in PostFoodStatements.foodsIn(
            'May contain:\nnuts\nsoy',
          ))
            s.row,
        ],
        ['nuts (traces)', 'soy (traces)'],
      );
    });
  });

  group('a denial counts only for the food it governs', () {
    for (final (line, stated) in [
      // The denial is about who can eat it.
      (
        'Innehåller jordnötter, så den passar inte för nötallergiker',
        ['jordnötter', 'nötter'],
      ),
      (
        'Contains peanuts, so not suitable for nut allergies',
        ['peanuts', 'nuts'],
      ),
      ('Inte för allergiker: innehåller cashew och ägg', ['cashew', 'ägg']),
      ('Not for everyone, as it contains sesame', ['sesame']),
      ('Passar ej den som är känslig, innehåller selleri', ['selleri']),
      ('Contains almonds. Do not serve to guests with allergies', ['almonds']),
      ("Contains shellfish, so don't share it blindly", ['shellfish']),
      ('No, this one contains walnuts', ['walnuts']),
      ('Innehåller senap, ingen fara för de flesta', ['senap']),
      // One is there and the other is not.
      ('Innehåller mjölk men inte ägg', ['mjölk']),
      ('Innehåller soja, inga nötter', ['soja']),
      ('Contains no nuts, but may contain traces of milk', ['milk']),
      ('Inga nötter i, men kan innehålla spår av mjölk', ['mjölk']),
      ('Contains peanuts, no milk, soy', ['peanuts', 'soy']),
      ('Innehåller fisk, utan mjölk och ägg', ['fisk']),
      ('Innehåller inte bara mjölk utan även ägg', ['mjölk', 'ägg']),
      ('Innehåller inte mjölk utan mandel', ['mandel']),
      ('Contains no allergens except mustard', ['mustard']),
      // Denied twice is there.
      ('Contains soy and is not gluten-free', ['soy', 'gluten']),
      ('Innehåller ägg och är inte nötfri', ['ägg', 'nötter']),
      ("Contains eggs and can't be made without milk", ['eggs', 'milk']),
      ('Warning: not nut free', ['nuts']),
      ('Obs, inte fri från selleri', ['selleri']),
      ('Innehåller inget kött, bara fisk', ['fisk']),
      ('Innehåller varken gluten eller ägg men däremot mandel', ['mandel']),
      // Said to be there after a dot that ends no sentence.
      ('Innehåller allergener, t.ex. jordnötter', ['jordnötter']),
      // Beside something about the video.
      ('Contains peanuts (link to the sauce below)', ['peanuts', 'sauce']),
    ]) {
      test(line, () => expect(foods(line), stated));
    }
  });

  group('states nothing', () {
    for (final line in [
      'Innehåller inte nötter',
      'Innehåller inga nötter, mjölk eller ägg',
      'Innehåller varken mjölk eller ägg',
      'Innehåller ingen mjölk',
      'Innehåller inte några spår av jordnötter',
      'Kan inte innehålla nötter',
      'Contains no nuts',
      'Does not contain milk, eggs or soy',
      "Doesn't contain any peanuts",
      'Contains neither milk nor eggs',
      'Allergens: none',
      'Allergener: fri från gluten, mjölk och ägg',
      'Contains zero dairy',
      'Mjölk- och glutenfri, inga allergener',
      'Vispa grädden',
    ]) {
      test(line, () => expect(foods(line), isEmpty));
    }
  });

  test('what a food is free of stays beside it in the row', () {
    expect(
      PostFoodStatements.foodsIn('Innehåller glutenfri pasta och ägg'),
      [
        (food: 'pasta', row: 'glutenfri pasta'),
        (food: 'ägg', row: 'ägg'),
      ],
    );
    expect(
      [
        for (final s in PostFoodStatements.foodsIn(
          'Innehåller vegansk grädde.\nContains plant-based milk.',
        ))
          s.row,
      ],
      ['vegansk grädde', 'plant-based milk'],
    );
  });

  test('the row says whether the food is there or may be', () {
    expect(
      [
        for (final s in PostFoodStatements.foodsIn(
          'Innehåller mjölk och kan innehålla spår av nötter.\n'
          'Contains soy, may contain traces of peanuts.',
        ))
          s.row,
      ],
      [
        'mjölk',
        'nötter (spår)',
        'soy',
        'peanuts (traces)',
      ],
    );
  });

  group('one sentence at a time', () {
    for (final (line, stated) in [
      ('Innehåller jordnötter', ['jordnötter']),
      ('Kan innehålla spår av nötter och sesam', ['nötter', 'sesam']),
      ('Allergener: mjölk, ägg', ['mjölk', 'ägg']),
      ('Allergens such as milk and egg', ['milk', 'egg']),
      ('Allergy warning: peanuts', ['peanuts']),
      ('Såsen innehåller cashew', ['såsen', 'cashew']),
      (
        'Innehåller jordnötter i toppingen och mandel',
        ['jordnötter', 'mandel'],
      ),
      ('Contains no milk but a little egg', ['egg']),
      // Every food in such a sentence counts, a row too many included.
      (
        'Innehåller jordnötter, så byt till mandel om du vill',
        ['jordnötter', 'mandel'],
      ),
      ('Innehåller reklam för mjölk', ['mjölk']),
      ('Min kokbok innehåller 50 recept med choklad', ['choklad']),
      ('Kycklingen innehåller ingen mjölk', ['kycklingen']),
      // About an allergy, so every food counts.
      (
        'Har du nötallergi? Byt mandel mot solrosfrön',
        ['nötter', 'mandel', 'solrosfrön'],
      ),
      ('Allergisk mot mjölk? Använd havregrädde', ['mjölk', 'havregrädde']),
      ('Allergy to milk is common', ['milk']),
      ('Jag älskar jordnötter', <String>[]),
    ]) {
      test(
        line,
        () => expect(foods(line), stated),
      );
    }
  });

  test('a row loses the food it says is not there', () {
    for (final (row, left) in [
      ('300 g glutenfri pasta', '300 g pasta'),
      ('2 dl mjölkfri grädde', '2 dl grädde'),
      ('300 g gluten-free pasta', '300 g pasta'),
      ('1 cup dairy free cream', '1 cup cream'),
      ('2 dl mjölk- och äggfri dressing', '2 dl dressing'),
      ('300 g pasta utan ägg', '300 g pasta'),
      ('1 cup sauce (without nuts), salt', '1 cup sauce ( ), salt'),
      ('2 free-range eggs', '2 free-range eggs'),
      ('2 dl mjölk', '2 dl mjölk'),
    ]) {
      expect(
        PostFoodTokens.withoutFreeOf(row).replaceAll(RegExp(r'\s+'), ' '),
        left,
      );
    }
  });
}
