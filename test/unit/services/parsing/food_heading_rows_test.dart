/// A food the AI read as a group heading is a row again: allergens are read
/// from the rows only.
library;

import 'dart:io';

import 'package:csv/csv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/services/llm/llm_models.dart';
import 'package:butlery/services/parsing/food_heading_rows.dart';

void main() {
  List<(String, String?)> read(List<(String, String?)> rows) => [
    for (final i in withFoodHeadingsAsRows([
      for (final (name, section) in rows)
        ExtractedIngredient(name: name, section: section),
    ]))
      (i.name, i.section),
  ];

  test('a heading the caller finds nothing new in stays a heading', () {
    final rows = withFoodHeadingsAsRows(
      const [ExtractedIngredient(name: 'socker', section: 'Smör')],
      isNeeded: (heading) => heading != 'Smör',
    );
    expect(rows.single.section, 'Smör');
  });

  for (final food in [
    'Smör', 'Mjölk', 'Vetemjöl', 'Mjöl', 'Ägg', 'Soja', 'Ost', 'Räkor', //
    'Lax', 'Jordnötter', 'Mandel', 'Sesamfrön', 'Selleri', 'Senap',
    'Yoghurt',
    'Parmesan',
    'Rivet ost',
    'Grädde',
    'Bröd',
    'Jordnötssmör',
    'Vitlökssmör',
    'Silllag',
    'Mandelsmör',
  ]) {
    test('"$food" as a heading only becomes a row', () {
      expect(
        read([('jäst', null), ('socker', food), ('kanel', food)]),
        [('jäst', null), (food, null), ('socker', null), ('kanel', null)],
      );
    });
  }

  for (final (food, other) in [
    ('Mjöl', 'mjölk'),
    ('Mjölk', 'kokosmjölk'),
    ('Smör', 'jordnötssmör'),
    ('Grädde', 'kokosgrädde'),
    ('Nötter', 'jordnötter'),
    ('Ägg', 'pålägg'),
    ('Ost', 'ostronsås'),
    ('Smör', 'smörgåsgurka'),
    ('Rivet ost', 'rivet citronskal'),
  ]) {
    test('"$other" is not the "$food" of the heading', () {
      expect(read([(other, food)]), [(food, null), (other, null)]);
    });
  }

  for (final name in [
    'Deg', 'Fyllning', 'Till servering', 'Till kycklingen', 'Ostsås', //
    'Smörkräm', 'Pajdeg', 'Köttbullar', 'Potatissallad', 'Laxen',
    'Kanelsmör',
    'Sockerlag',
    'Deg 1',
    'Kryddor',
    'Botten',
    'Tillbehör',
    'Glasyr',
  ]) {
    test('the group name "$name" is left alone', () {
      final rows = [('socker', name), ('kanel', name)];
      expect(read(rows), rows);
    });
  }

  for (final (heading, row) in [
    ('Kyckling', 'kycklingfilé'),
    ('Lax', 'laxfilé'),
    ('Potatis', 'fast potatis'),
    ('Räkor', 'räkor, skalade'),
  ]) {
    test('"$heading" over "$row" stays a heading', () {
      final rows = [(row, heading), ('salt', heading)];
      expect(read(rows), rows);
    });
  }

  test('a row under a food heading keeps amount, unit and preparation', () {
    final out = withFoodHeadingsAsRows(const [
      ExtractedIngredient(
        name: 'socker',
        amount: 2,
        unit: 'dl',
        preparation: 'siktat',
        section: 'Smör',
      ),
    ]);
    expect(
      [
        for (final i in out)
          (i.name, i.amount, i.unit, i.preparation, i.section),
      ],
      [('Smör', null, null, null, null), ('socker', 2, 'dl', 'siktat', null)],
    );
  });

  test('every registry food with an allergen becomes a row, except what is '
      'made as a part of a dish', () {
    final rows = csv.decode(
      File(
        'docs/tagging/data/Butlery_Ingredients_INGREDIENTS.csv',
      ).readAsStringSync().replaceAll('\r\n', '\n'),
    );
    final name = rows.first.indexOf('swedish');
    final properties = rows.first.indexOf('properties');
    final left = {
      for (final row in rows.skip(1))
        if (_allergen.hasMatch('${row[properties]}') &&
            read([('xxx', '${row[name]}')]).length == 1)
          '${row[name]}'.toLowerCase(),
    };
    expect(rows.length, greaterThan(2000));
    expect(left.difference(_partsOfADish), isEmpty);
  });
}

final _allergen = RegExp(
  r'\b(?:dairy|contains-lactose|contains-gluten|egg|tree-nut|peanut|soy|fish|'
  r'crustacean|mollusc|celery|mustard|sesame|lupin|sulfites|seafood)\b',
);

// As a heading these name what the rows below make.
const _partsOfADish = {
  'aioli',
  'baba ghanoush',
  'bagelkrydda',
  'bagna cauda',
  'bearnaisesås',
  'besciamelsås',
  'beurre blanc',
  'blomkålssoppa',
  'bordelaisesås',
  'brownie',
  'brunsås',
  'brödkryddor',
  'bulgogisås',
  'caesar dressing',
  'caesarsallad',
  'champagnesås',
  'cheesecake',
  'chokladsås',
  'cocktailsås',
  'coleslaw',
  'cumberlandsås',
  'dijonnaise',
  'dillsås',
  'fisksoppa',
  'frangipane',
  'fudge',
  'färdig tikka masala',
  'ganache',
  'ganachetryfflar',
  'glögg',
  'granola',
  'gribichesås',
  'gräddsås',
  'grönsakssoppa',
  'gubbröra',
  'hamburgerdressing',
  'hollandaisesås',
  'honungssenap',
  'hovmästarsås',
  'hummersoppa',
  'janssons frestelse',
  'jordärtskockssoppa',
  'kanelbullar',
  'kladdkaka',
  'knäck',
  'krokant',
  'köttbullar',
  'lasagne',
  'lussekatt',
  'maräng',
  'marängbottnar',
  'mazarin',
  'mentsuyu',
  'minestronesoppa',
  'mornaysås',
  'muhammara',
  'mördeg',
  'nam jim',
  'nougatglass',
  'nubbesallad',
  'okonomiyakisås',
  'ostsås',
  'panch phoron',
  'pepparsås',
  'piadina',
  'piccalilli',
  'plättar',
  'potatisgratäng',
  'pralin',
  'prinsesstårta',
  'pytt i panna',
  'ranchdressing',
  'ranchkrydda',
  'ravigotesås',
  'remouladsås',
  'romescosås',
  'rouille',
  'rulltårta',
  'rödvinssås',
  'saffransbullar',
  'salmorejo',
  'salsa macha',
  'satésås',
  'semla',
  'senapsdressing',
  'sillsallad',
  'skagenröra',
  'smörgåssås',
  'smörkräm',
  'sockerkaka',
  'spettekaka',
  'spätzle',
  'streusel',
  'stuvade makaroner',
  'tapenade',
  'taramasalata',
  'tartarsås',
  'tempurasmet',
  'thousand island',
  'tonkatsusås',
  'toscakaka',
  'tzatziki',
  'tårtbotten',
  'unagisås',
  'vaniljkräm',
  'vaniljsås',
  'veloutésås',
  'vinaigrette',
  'vitlökssås',
  'vitvinssås',
  'vol-au-vent',
  'västerbottenpaj',
  'våfflor',
  'ädelostdressing',
};
