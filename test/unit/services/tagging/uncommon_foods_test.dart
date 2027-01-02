import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/tagging_service.dart';
import 'package:butlery/services/tagging/uncommon_make.dart';
import 'package:butlery/services/tagging/unknown_make.dart';

import '../../../import_gate/tag_gate.dart';

/// Uncommon foods with an allergen: as a row they say what they hold, and
/// named only by a step they hold back "free from" (BUT-2839).
void main() {
  late TaggingService tagger;
  late Map<String, IngredientData> registry;
  setUpAll(() async {
    tagger = (await buildTagger()).tagger;
    final rows =
        jsonDecode(
              File(
                'scripts/crf/data/firebase_ingredients.json',
              ).readAsStringSync(),
            )
            as List;
    registry = {
      for (final row in rows.cast<Map<String, dynamic>>())
        row['id'] as String: IngredientData(
          id: row['id'] as String,
          swedish: row['swedish'] as String,
          english: row['english'] as String? ?? '',
          group: row['group'] as String,
          properties: {...(row['properties'] as List).cast<String>()},
        ),
    };
  });

  const base = ['500 g potatis', '1 gul lök', '2 msk rapsolja'];

  Future<Map<String, TriState>> read(List<String> rows, String step) async =>
      (await tagger.readTags(
        Recipe.personal(
          title: 'Gryta',
          description: '',
          mealType: 'Middag',
          ingredients: rows,
          instructions: ['Koka potatisen.', step],
        ),
      ))!.allergenStatus;

  const allergenOf = {
    'contains-gluten': 'gluten',
    'dairy': 'mjölk',
    'egg': 'ägg',
    'fish': 'fisk',
    'crustacean': 'kräftdjur',
    'mollusc': 'blötdjur',
    'tree-nut': 'trädnötter',
    'peanut': 'jordnötter',
    'soy': 'soja',
    'sesame': 'sesam',
    'celery': 'selleri',
    'mustard': 'senap',
    'lupin': 'lupin',
    'sulfites': 'sulfiter',
  };

  test('without them the recipe is free from all of it', () async {
    final tags = await read(base, 'Rör om och låt puttra.');
    for (final allergen in allergenOf.values) {
      expect(tags[allergen], TriState.free, reason: allergen);
    }
  });

  test('what makers add is said of rows that exist, never twice', () {
    for (final MapEntry(key: id, value: added) in uncommonMakersAdd.entries) {
      final row = registry[id];
      expect(row, isNotNull, reason: id);
      expect(row!.properties.intersection(added), isEmpty, reason: id);
      expect(UnknownMake.of(row), containsAll(added), reason: id);
    }
  });

  for (final (name, english, holds, maybe) in const [
    ('doubanjiang', 'toban djan', {'gluten'}, {'soja', 'sesam'}),
    ('söt bönsås', 'tianmianjiang', {'gluten', 'soja'}, {'sesam'}),
    (
      'xo-sås',
      'xo sauce',
      {'kräftdjur', 'blötdjur', 'soja'},
      {'fisk', 'fläsk', 'sesam', 'jordnötter'},
    ),
    ('mentsuyu', 'tsuyu', {'gluten', 'fisk', 'soja'}, {'sulfiter'}),
    ('tonkatsusås', 'tonkatsu sauce', {'gluten', 'soja'}, {'fisk', 'sesam'}),
    ('bulgogisås', 'bulgogi sauce', {'gluten', 'soja', 'sesam'}, {'fisk'}),
    ('bagoong', 'bagoong', {'kräftdjur'}, {'fisk', 'fläsk'}),
    ('muhammara', 'muhammara', {'gluten', 'trädnötter'}, {'sesam'}),
    ('ambasås', 'amba sauce', {'senap'}, {'gluten'}),
    ('sambarpulver', 'sambar powder', {'senap'}, {'selleri'}),
    ('tomyumpasta', 'laksa paste', {'kräftdjur', 'soja'}, {'fisk'}),
    ('nam prik pao', 'nam prik pao', {'kräftdjur'}, {'fisk', 'soja'}),
    ('jordnötssås', 'satay sauce', {'jordnötter', 'soja'}, {'sesam'}),
    ('lao gan ma', 'lao gan ma', {'soja'}, {'jordnötter', 'gluten'}),
    ('marmite', 'marmite', {'gluten', 'selleri'}, <String>{}),
    ('old bay', 'old bay seasoning', {'selleri'}, {'senap'}),
    ('ranchdressing', 'ranch dressing', {'mjölk', 'ägg'}, {'senap'}),
    (
      'thousand island',
      'rhode island',
      {'ägg'},
      {'senap', 'gluten', 'mjölk', 'selleri'},
    ),
    ('veloutésås', 'velouté', {'gluten', 'mjölk'}, {'kött', 'nötkött'}),
    ('piadina', 'piadina', {'gluten'}, {'fläsk'}),
    ('romescosås', 'romesco', {'trädnötter'}, {'gluten'}),
    ('ansjovispasta', 'anchovy paste', {'fisk'}, <String>{}),
    ('kefalotyri', 'graviera', {'mjölk'}, <String>{}),
    ('maltvinäger', 'malt vinegar', {'gluten', 'sulfiter'}, <String>{}),
    ('amaretti', 'amaretti', {'ägg', 'trädnötter'}, {'gluten', 'mjölk'}),
    ('spätzle', 'spaetzle', {'gluten', 'ägg'}, {'mjölk'}),
    ('lupinbönor', 'lupini beans', {'lupin'}, {'sulfiter'}),
    ('nougat', 'nougat', {'trädnötter'}, {'mjölk', 'ägg'}),
    ('taramasalata', 'tarama', {'gluten', 'fisk'}, {'ägg'}),
    ('sellerisalt', 'celery salt', {'selleri'}, <String>{}),
    ('soya', 'kecap manis', {'gluten', 'soja'}, <String>{}),
    ('matyoghurt', 'matlagningsyoghurt', {'mjölk'}, <String>{}),
    ('daim', 'dubbeldaim', {'mjölk', 'soja', 'trädnötter'}, <String>{}),
    ('asafoetida', 'asafetida', {'gluten'}, <String>{}),
    ('brickdeg', 'kadayif', {'gluten'}, {'soja'}),
    ('matza', 'matzah', {'gluten'}, <String>{}),
  ]) {
    test('"$name" and "$english"', () async {
      for (final word in {name, english}) {
        final row = await read([...base, '2 msk $word'], 'Rör om.');
        final step = await read(base, 'Rör ner $word och låt puttra.');
        for (final allergen in holds) {
          expect(row[allergen], TriState.contains, reason: '$word: $allergen');
          expect(
            step[allergen],
            isNot(TriState.free),
            reason: '$word in a step: $allergen',
          );
        }
        for (final allergen in maybe) {
          expect(row[allergen], TriState.unknown, reason: '$word: $allergen');
        }
      }
    });
  }

  test('fermented black beans count in a step in either order', () async {
    for (final word in const [
      'fermenterade svarta bönor',
      'svarta bönor fermenterade',
    ]) {
      final tags = await read(base, 'Rör ner $word och låt puttra.');
      expect(tags['gluten'], isNot(TriState.free), reason: word);
      expect(tags['soja'], isNot(TriState.free), reason: word);
    }
  });

  test('ice cream with nougat still holds milk', () async {
    for (final row in const ['nougatglass', 'krokantglass', 'daimglass']) {
      final tags = await read([...base, '2 dl $row'], 'Rör om.');
      expect(tags['mjölk'], TriState.contains, reason: row);
      expect(tags['trädnötter'], TriState.contains, reason: row);
    }
    final tags = await read([...base, 'hasselnötskrokant glass'], 'Rör om.');
    expect(tags['mjölk'], isNot(TriState.free));
    expect(tags['trädnötter'], TriState.contains);
  });

  test('no new name takes over an everyday word', () async {
    for (final row in const ['röra', 'sås', 'krydda', 'kola', 'vegetarisk']) {
      final tags = await read([...base, '2 dl $row'], 'Rör om.');
      expect(tags.values, isNot(contains(TriState.contains)), reason: row);
      expect(tags.values, isNot(contains(TriState.free)), reason: row);
    }
  });

  // What each new food holds or can be bought with. Written out, so that a
  // property or a maker's addition that goes missing fails here.
  const neverFree = {
    'doubanjiang': 'gluten soja sesam sulfiter',
    'söt bönsås': 'gluten soja sesam sulfiter',
    'xo-sås':
        'fisk kräftdjur blötdjur jordnötter soja sesam sulfiter fläsk alkohol',
    'mentsuyu': 'gluten fisk kräftdjur blötdjur soja sulfiter alkohol',
    'tonkatsusås': 'gluten fisk blötdjur soja sesam senap sulfiter',
    'okonomiyakisås': 'gluten ägg fisk kräftdjur blötdjur soja sesam sulfiter',
    'unagisås': 'gluten fisk blötdjur soja sesam sulfiter alkohol',
    'bulgogisås': 'gluten fisk blötdjur soja sesam sulfiter alkohol',
    'bagoong': 'fisk kräftdjur blötdjur sulfiter fläsk',
    'muhammara': 'gluten trädnötter soja sesam selleri sulfiter',
    'toum': 'mjölk ägg senap sulfiter',
    'amba': 'gluten selleri senap sulfiter',
    'chermoula': 'soja selleri senap sulfiter',
    'xawaash': 'selleri senap',
    'panch phoron': 'selleri senap',
    'sambarpulver': 'gluten selleri senap',
    'indisk kryddpasta':
        'gluten mjölk ägg trädnötter jordnötter soja sesam selleri senap sulfiter',
    'tomyumpasta':
        'gluten mjölk fisk kräftdjur blötdjur trädnötter jordnötter soja sesam selleri sulfiter',
    'rendangpasta':
        'gluten mjölk ägg fisk kräftdjur blötdjur trädnötter jordnötter soja sesam sulfiter',
    'panang currypasta': 'gluten trädnötter jordnötter',
    'nam prik pao': 'gluten fisk kräftdjur soja sulfiter',
    'nam jim': 'gluten fisk kräftdjur blötdjur soja sulfiter',
    'satésås': 'fisk kräftdjur trädnötter jordnötter soja sesam sulfiter',
    'chili crisp': 'gluten trädnötter jordnötter soja sesam sulfiter',
    'salsa macha': 'trädnötter jordnötter soja sesam selleri sulfiter',
    'mole':
        'gluten mjölk ägg trädnötter jordnötter soja sesam selleri sulfiter fläsk',
    'chimichurri': 'senap sulfiter',
    'branston pickle': 'gluten selleri senap',
    'marmite': 'gluten selleri',
    'vegemite': 'gluten selleri',
    'vegetakrydda': 'gluten mjölk soja selleri senap',
    'old bay': 'selleri senap',
    'bagelkrydda': 'gluten sesam',
    'ranchkrydda': 'gluten mjölk ägg soja selleri senap sulfiter',
    'ranchdressing': 'mjölk ägg sulfiter',
    'thousand island': 'gluten mjölk ägg fisk soja selleri senap sulfiter',
    'ädelostdressing': 'mjölk ägg sulfiter',
    'gribichesås': 'ägg fisk senap sulfiter',
    'ravigotesås': 'senap sulfiter',
    'mornaysås': 'gluten mjölk ägg fisk senap sulfiter',
    'veloutésås': 'gluten mjölk ägg fisk sulfiter fläsk nötkött alkohol',
    'beurre blanc': 'mjölk ägg fisk sulfiter alkohol',
    'bagna cauda': 'mjölk fisk',
    'romescosås': 'trädnötter jordnötter sulfiter',
    'salmorejo': 'gluten ägg sulfiter',
    'pistou': 'mjölk trädnötter sulfiter',
    'ansjovispasta': 'fisk',
    'colatura': 'fisk',
    'kajmak': 'mjölk',
    'kefalotyri': 'mjölk',
    'manouri': 'mjölk',
    'maltmjölkspulver': 'gluten mjölk soja',
    'maltvinäger': 'gluten sulfiter',
    'chinkiangvinäger': 'gluten sulfiter',
    'piadina': 'gluten mjölk soja fläsk',
    'vol-au-vent': 'gluten mjölk ägg soja',
    'amaretti': 'gluten mjölk ägg trädnötter soja sulfiter',
    'saltkex': 'gluten mjölk soja sesam',
    'tarhana': 'gluten mjölk ägg soja selleri',
    'spätzle': 'gluten mjölk ägg soja',
    'okara': 'soja',
    'yuba': 'soja',
    'aburaage': 'gluten soja',
    'natto': 'gluten fisk soja senap sulfiter',
    'kinako': 'soja',
    'lupinbönor': 'lupin sulfiter',
    'gomashio': 'sesam',
    'nougat': 'gluten mjölk ägg trädnötter jordnötter soja sesam',
    'nougatglass': 'mjölk trädnötter jordnötter sesam',
    'krokant': 'gluten mjölk trädnötter jordnötter soja sesam',
    'frangipane': 'gluten mjölk ägg trädnötter',
    'mandelsirap': 'trädnötter',
    'feuilletine': 'gluten mjölk ägg trädnötter soja',
    'dumle': 'gluten mjölk soja',
    'kamaboko': 'gluten mjölk ägg fisk kräftdjur soja selleri sulfiter',
    'taramasalata': 'gluten mjölk ägg fisk soja sulfiter',
    'dijonnaise': 'ägg soja senap sulfiter',
    'honungssenap': 'ägg soja senap sulfiter',
    'sellerisalt': 'selleri',
    'skagenröra': 'mjölk ägg fisk kräftdjur soja senap sulfiter',
    'mostarda': 'gluten senap sulfiter',
  };

  // Made of the rows as often as bought: passed over in a step.
  const passedOver = {
    'toum', 'chermoula', 'xawaash', 'mole', 'chimichurri', 'pistou', //
  };

  test('no new food reads free of what it holds or can hold', () async {
    for (final MapEntry(key: food, value: said) in neverFree.entries) {
      final row = await read([...base, '2 msk $food'], 'Rör om.');
      final step = await read(base, 'Rör ner $food och låt puttra.');
      for (final allergen in said.split(' ')) {
        expect(
          row[allergen],
          isIn([TriState.contains, TriState.unknown]),
          reason: '$food: $allergen',
        );
        if (passedOver.contains(food)) continue;
        expect(
          step[allergen],
          isNot(TriState.free),
          reason: '$food in a step: $allergen',
        );
      }
    }
  });

  test(
    'a sauce the rows make does not cost the recipe a "free from"',
    () async {
      for (final said in const [
        'Mixa chermoulan.',
        'Mixa till en chimichurri.',
        'Blend the zhoug.',
        'Servera med ranchdressing.',
        'Serve with spätzle.',
      ]) {
        final tags = await read(base, said);
        for (final allergen in allergenOf.values) {
          expect(tags[allergen], TriState.free, reason: '$said $allergen');
        }
      }
    },
  );
}
