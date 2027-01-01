import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/services/tagging/match_certainty.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const foods = {
    'kex',
    'choklad',
    'ris',
    'räka',
    'räk',
    'lingon',
    'gröt',
    'bröd',
    'paprika', //
    'mjölk', 'havre', 'tomat', 'ost', 'bacon', 'sallad', 'vitlök', 'sås',
    'ål',
  };

  IngredientData food(
    String name, {
    String group = 'vegetable/fresh',
    List<String> aliases = const [],
    Set<String> properties = const {},
    String english = '',
  }) => IngredientData(
    id: name,
    swedish: name,
    english: english,
    group: group,
    properties: properties,
    aliasesSv: aliases,
  );

  String? unexplained(String line, String name, IngredientData hit) =>
      MatchCertainty.unexplained(
        line: line,
        written: line,
        name: name,
        hit: hit,
        isFood: foods.contains,
      );

  final bread = food('bröd', group: 'grain/bread');
  final chocolate = food('choklad', group: 'other/dessert');
  final cheese = food('ost', group: 'dairy/cheese', properties: {'dairy'});

  group('a match after the comma', () {
    final butter = food('smör', aliases: ['pa', 'tebu']);
    for (final line in [
      'paprika, smör',
      'te, smör',
      'ris (med smör)',
    ]) {
      test('leaves the food before it unread in "$line"', () {
        expect(unexplained(line, 'smör', butter), 'smör');
      });
    }

    for (final (line, name, hit) in [
      ('smör, smält', 'smör', butter),
      ('landsmör, smält', 'smör', butter),
      ('öl, kall', 'öl', food('öl')),
      ('sill, rökt', 'sill', food('ättiksill', group: 'protein/fish')),
      ('stort, smör', 'smör', butter),
      ('hackad, smör', 'smör', butter),
    ]) {
      test('does not matter in "$line"', () {
        expect(unexplained(line, name, hit), isNull);
      });
    }
  });

  test('English words about a food', () {
    for (final word in ['beaten', 'chopped', 'for', 'and']) {
      expect(MatchCertainty.describesInEnglish(word), isTrue, reason: word);
    }
    for (final word in ['milk', 'hackad']) {
      expect(MatchCertainty.describesInEnglish(word), isFalse, reason: word);
    }
  });

  group('accounts for the row', () {
    for (final (line, name, hit) in [
      ('paprikapulver', 'paprika', food('paprika')),
      ('tomater', 'tomat', food('tomat')),
      ('hackad färsk tomat', 'tomat', food('tomat')),
      ('polentagryn', 'polenta', food('polenta', group: 'grain/other')),
      ('rödspätta', 'spätta', food('rödspätta', group: 'protein/fish')),
      ('havrebröd', 'bröd', bread),
      ('skivat bröd', 'bröd', bread),
      (
        'roquefortost',
        'roquefort',
        food('roquefort', group: 'dairy/cheese', properties: {'dairy'}),
      ),
      (
        'tabascosås',
        'tabasco',
        food('tabasco', group: 'other/condiment'),
      ),
      ('fiberhavregryn', 'havregryn', food('havregryn', group: 'grain/cereal')),
      ('färsk timjan', 'timjan', food('kryddtimjan', aliases: ['timjan'])),
      ('körsbärstomat till tomatsoppa', 'tomat', food('tomat')),
      ('sommartomat', 'tomat', food('tomat')),
      ('grön sallad', 'sallad', food('sallad')),
      ('blandad sallad', 'sallad', food('sallad')),
      ('isbergs sallad', 'sallad', food('sallad')),
      ('färsk sallad', 'sallad', food('sallad')),
      ('lollo rosso sallad', 'sallad', food('sallad')),
      ('gräddglass', 'glass', food('glass', properties: {'dairy'})),
      ('sallad till soppa', 'sallad', food('sallad')),
      ('cream cheese', 'cheese', food('färskost', english: 'cream cheese')),
      ('spätta', 'spätta', food('rödspätta', group: 'protein/fish')),
      ('fetaost', 'ost', cheese),
      ('fetaost zorka', 'ost', cheese),
      ('sill', 'sill', food('ättiksill', group: 'protein/fish')),
      ('avoka', 'avokado', food('avokado')),
      ('avokad', 'avokado', food('stor avokado')),
      ('räkor', 'räka', food('räka', group: 'protein/shellfish')),
      ('fresh thyme', 'thyme', food('timjan', english: 'thyme')),
      ('risotto ris', 'ris', food('ris', aliases: ['risotto'])),
      ('risotto rice', 'ris', food('ris', aliases: ['risotto', 'rice'])),
    ]) {
      test('"$line" as $name', () {
        expect(unexplained(line, name, hit), isNull);
      });
    }
  });

  group('leaves something unread', () {
    for (final (line, name, hit, unread) in [
      ('kexchoklad', 'kex', food('kex', group: 'grain/bread'), 'kexchoklad'),
      ('geisha choklad', 'choklad', chocolate, 'choklad'),
      ('marabou choklad', 'choklad', chocolate, 'choklad'),
      ('baconost', 'bacon', food('bacon', group: 'protein/meat'), 'baconost'),
      ('chili cheese', 'chili', food('chili'), 'chili'),
      ('räksallad', 'sallad', food('sallad'), 'sallad'),
      ('räk sallad', 'sallad', food('sallad'), 'sallad'),
      ('räk-sallad', 'sallad', food('sallad'), 'sallad'),
      ('skaldjurs sallad', 'sallad', food('sallad'), 'sallad'),
      ('räk röra', 'räka', food('räka'), 'räka'),
      ('grekisk sallad', 'sallad', food('sallad'), 'sallad'),
      ('risotto', 'ris', food('ris', aliases: ['risotto']), 'ris'),
      ('räk risotto', 'ris', food('ris', aliases: ['risotto']), 'ris'),
      ('räkrisotto', 'ris', food('ris', aliases: ['risotto']), 'ris'),
      ('vegetarisk lasagne', 'lasagne', food('lasagne'), 'lasagne'),
      ('räkcurry', 'curry', food('curry'), 'curry'),
      ('gräddglass', 'glass', food('glass'), 'glass'),
      ('fin tomat soppa', 'tomat', food('tomat'), 'tomat'),
      ('lingongrova', 'rova', food('rova'), 'rova'),
      ('lingongrova', 'ova', food('ova'), 'ova'),
      ('grötrova', 'ova', food('ova'), 'ova'),
      ('ålsbröd', 'bröd', bread, 'bröd'),
      ('tomater cheese', 'tomat', food('tomat'), 'tomat'),
      ('lake', 'lake', food('laks', group: 'protein/fish'), 'lake'),
      ('saler', 'saler', food('salt'), 'saler'),
      ('räksallad', 'räka', food('räka'), 'räka'),
      ('zorkabröd', 'bröd', bread, 'bröd'),
      ('likör', 'likör', food('nejlikor'), 'likör'),
      ('roquefortost', 'roquefort', food('roquefort'), 'roquefortost'),
      ('fläsk', 'äsk', food('äsk'), 'äsk'),
      ('lax röra', 'röra', food('röra'), 'röra'),
      ('lax soppa', 'soppa', food('soppa'), 'soppa'),
      ('lax gryta', 'gryta', food('gryta'), 'gryta'),
      ('lax gratäng', 'gratäng', food('gratäng'), 'gratäng'),
      ('lax paj', 'paj', food('paj'), 'paj'),
      ('lax pudding', 'pudding', food('pudding'), 'pudding'),
      ('lax stuvning', 'stuvning', food('stuvning'), 'stuvning'),
      ('lax cocktail', 'cocktail', food('cocktail'), 'cocktail'),
      ('lax pastej', 'pastej', food('pastej'), 'pastej'),
      ('lax tårta', 'tårta', food('tårta'), 'tårta'),
    ]) {
      test('"$line" as $name', () {
        expect(unexplained(line, name, hit), unread);
      });
    }
  });

  test(
    'a search term counts as a whole, never in part or on a composed food',
    () {
      IngredientData mince(String group) => IngredientData(
        id: 'nötfärs',
        swedish: 'nötfärs',
        english: 'ground beef',
        group: group,
        properties: const {'meat'},
        searchTerms: const ['köttfärs'],
      );
      final meat = mince('protein/meat');
      expect(unexplained('köttfärs', 'köttfärs', meat), isNull);
      expect(unexplained('zorka köttfärs', 'köttfärs', meat), 'köttfärs');
      expect(
        unexplained('köttfärs', 'köttfärs', mince('other/prepared-meal')),
        'köttfärs',
      );
    },
  );

  test('the registry entry of a name is told from a food it ends in', () {
    final curry = food('röd currypasta', aliases: ['currypasta, röd']);
    expect(MatchCertainty.isOwnName('röd currypasta', curry), isTrue);
    expect(MatchCertainty.isOwnName('zorka currypasta', curry), isFalse);
  });

  test('an unknown word beside a food leaves the row unexplained', () {
    expect(unexplained('zorka tomat', 'tomat', food('tomat')), 'tomat');
    expect(unexplained('zorka bröd', 'bröd', bread), 'bröd');
    expect(unexplained('smulad ost', 'ost', cheese), isNull);
  });

  test('a describing word is no food, a food is no describing word', () {
    for (final word in ['mald', 'siktat', 'färskriven', 'glutenfri', 'g']) {
      expect(MatchCertainty.describes(word), isTrue, reason: word);
    }
    for (final word in ['choklad', 'tomat', 'ris', 'ål']) {
      expect(MatchCertainty.describes(word), isFalse, reason: word);
    }
  });

  test('a form of a name ends in an ending or a part of the food', () {
    expect(MatchCertainty.isFormOf('polentagryn', 'polenta'), isTrue);
    expect(MatchCertainty.isFormOf('tomatskivor', 'tomat'), isTrue);
    expect(MatchCertainty.isFormOf('kexchoklad', 'kex'), isFalse);
    expect(MatchCertainty.isFormOf('tomatsoppa', 'tomat'), isFalse);
    expect(MatchCertainty.isFormOf('rödlök', 'lök'), isFalse);
  });

  test('a filled food, a marinade and "såsen" never say of what', () {
    for (final name in ['dumplings', 'marinad', 'såsen']) {
      expect(unexplained(name, name, food(name)), name);
    }
    expect(unexplained('gurka', 'gurka', food('gurka')), isNull);
  });

  test('pig the registry lacks is not the food its name happens to hold', () {
    final plum = food('plommon', group: 'fruit/stone', english: 'plum');
    final rice = food('ris', group: 'grain/whole');
    final pork = food('gris', properties: {'pork', 'meat'});
    for (final (line, name, hit) in [
      ('pluma', 'pluma', plum),
      ('ibericogris', 'ibericogris', rice),
      ('ibericogrisen', 'ibericogrisen', rice),
      ('pluma av ibericogris', 'pluma av ibericogris', rice),
    ]) {
      expect(unexplained(line, name, hit), name);
    }
    expect(unexplained('plommon', 'plommon', plum), isNull);
    expect(unexplained('jasminris', 'jasminris', rice), isNull);
    expect(unexplained('gris', 'gris', pork), isNull);
  });

  test('crisp chilli read as plain chilli is not the food, chilli oil is', () {
    final chilli = food('chili');
    final oil = food('chili-oil', aliases: ['krispig chili']);
    expect(unexplained('krispig chili', 'chili', chilli), 'chili');
    expect(unexplained('krispig chili', 'krispig chili', oil), isNull);
    expect(unexplained('chili', 'chili', chilli), isNull);
  });

  test('an English food found by its last part only is not read', () {
    final mushroom = IngredientData(
      id: 'slippery-jack',
      swedish: 'smörsopp',
      english: 'slippery jack',
      group: 'vegetable/mushroom',
      properties: const {},
      aliasesEn: const ['jack', 'butter mushroom'],
    );
    expect(unexplained('monterey jack', 'jack', mushroom), 'jack');
    expect(unexplained('jack', 'jack', mushroom), 'jack');
    expect(unexplained('slippery jack', 'slippery jack', mushroom), isNull);
    expect(unexplained('butter mushroom', 'butter mushroom', mushroom), isNull);

    final snaps = food('snaps', aliases: ['gingersnaps']);
    final gin = food('gin', aliases: ['gingersnap']);
    final other = food('kaka', aliases: ['gingersnaps']);
    expect(unexplained('gingersnaps', 'snaps', snaps), 'snaps');
    expect(unexplained('gingersnap', 'gin', gin), 'gin');
    expect(unexplained('snaps', 'snaps', snaps), isNull);
    expect(unexplained('gin', 'gin', gin), isNull);
    expect(unexplained('gingersnaps', 'gingersnaps', other), isNull);
  });

  test('a crust or filling counts unless the match has it in a name', () {
    final fish = food('fisk', aliases: ['breaded fish', 'battered fish']);
    for (final word in [
      'breaded', 'battered', 'breadcrumbed', 'crumbed', 'coated', 'stuffed', //
    ]) {
      final prawns = food('räkor', aliases: ['$word prawn']);
      expect(
        unexplained('$word räkor', 'räkor', food('räkor')),
        'räkor',
        reason: word,
      );
      expect(unexplained('$word prawn', 'prawn', prawns), isNull, reason: word);
    }
    expect(unexplained('breaded fish', 'fish', fish), isNull);
    expect(unexplained('fisk', 'fisk', fish), isNull);
  });

  test('the shape in a food name does not say which food it is', () {
    final sausage = food('falukorv ring', group: 'protein/sausage');
    expect(
      unexplained('zhoug ring', 'falukorv ring', sausage),
      'falukorv ring',
    );
    expect(unexplained('falukorv', 'falukorv ring', sausage), isNull);
  });

  test(
    'a two-word own name checks past describing words up to a link word',
    () {
      final lfMilk = food(
        'laktosfri mjölk',
        aliases: ['minus l', 'laktosfri'],
        group: 'dairy/milk',
        properties: {'dairy'},
      );
      expect(unexplained('minus l', 'minus l', lfMilk), isNull);
      expect(unexplained('minus l färsk', 'minus l', lfMilk), isNull);
      expect(unexplained('minus l mjölk', 'minus l', lfMilk), isNull);
      expect(unexplained('minus l med ost', 'minus l', lfMilk), isNull);
      expect(unexplained('minus l pasta', 'minus l', lfMilk), 'minus l');
      expect(unexplained('minus l färsk pasta', 'minus l', lfMilk), 'minus l');
    },
  );

  test('salad leaf qualifiers only describe salads, never other foods', () {
    final sallad = food('sallad');
    final sallat = food('sallat');
    final milk = food('mjölk', group: 'dairy/milk', properties: {'dairy'});
    expect(unexplained('isbergs sallad', 'sallad', sallad), isNull);
    expect(unexplained('isbergs sallat', 'sallat', sallat), isNull);
    expect(unexplained('isbergs mjölk', 'mjölk', milk), 'mjölk');
    expect(unexplained('zorka sallad', 'sallad', sallad), 'sallad');
    expect(unexplained('zorka sallat', 'sallat', sallat), 'sallat');
  });

  test(
    'trademarked or hyphenated plant brands strip only for explicit plant bases',
    () {
      final soyMilk = food(
        'sojadryck',
        aliases: ['sojamjölk'],
        group: 'other/beverage',
        properties: {'soy', 'plant-based'},
      );
      final milk = food('mjölk', group: 'protein/dairy', properties: {'dairy'});
      expect(unexplained('Alpro® sojamjölk', 'sojamjölk', soyMilk), isNull);
      expect(unexplained('Alpro-sojamjölk', 'sojamjölk', soyMilk), isNull);
      expect(unexplained('Alpro® mjölk', 'mjölk', milk), 'mjölk');
      expect(unexplained('Alpro-mjölk', 'mjölk', milk), 'mjölk');
      expect(unexplained('zorka® mjölk', 'mjölk', milk), isNull);
    },
  );
}
