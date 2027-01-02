import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/import/page_lines/slipped_food.dart';
import 'package:butlery/services/tagging/tagging_service.dart';

import '../../../import_gate/tag_gate.dart';

/// A food in a step that the food lists do not know as it is written, and that
/// no row has, holds back "free from" (BUT-2844).
void main() {
  late TaggingService tagger;
  setUpAll(() async => tagger = (await buildTagger()).tagger);

  const base = ['500 g potatis', '1 gul lök', '2 msk rapsolja'];

  Future<TriState?> read(
    String allergen,
    String step, {
    List<String> rows = base,
    List<String> swappedOut = const [],
    String title = 'Gryta',
    String description = '',
  }) async {
    final tags = await tagger.readTags(
      Recipe.personal(
        title: title,
        description: description,
        mealType: 'Middag',
        ingredients: rows,
        instructions: ['Koka potatisen.', step],
      ),
      swappedOut: swappedOut,
    );
    return tags!.allergenStatus[allergen];
  }

  test('without the food the recipe is free', () async {
    for (final allergen in const ['gluten', 'mjölk', 'fisk', 'sulfiter']) {
      expect(
        await read(allergen, 'Rör om och låt puttra.'),
        TriState.free,
        reason: allergen,
      );
    }
  });

  for (final (allergen, swedish, english) in const [
    ('gluten', 'spagettti', 'wheta'),
    ('mjölk', 'mozarella', 'buttter'),
    ('ägg', 'majonäsen', 'mayonaise'),
    ('fisk', 'strömingen', 'samlon'),
    ('kräftdjur', 'räkro', 'shirmp'),
    ('blötdjur', 'blåmuslor', 'musssels'),
    ('trädnötter', 'hasselnöttter', 'almnods'),
    ('jordnötter', 'jordnöttter', 'penauts'),
    ('soja', 'sojjasås', 'soybaens'),
    ('sesam', 'seasmfrön', 'seasme'),
    ('selleri', 'sellerri', 'celrey'),
    ('senap', 'sennap', 'mustrad'),
    ('lupin', 'luppinmjöl', 'luppin'),
    ('sulfiter', 'vitvinn', 'wnie'),
  ]) {
    test('$allergen: "$swedish" and "$english"', () async {
      expect(
        await read(allergen, 'Rör ner $swedish och låt puttra.'),
        isNot(TriState.free),
      );
      expect(
        await read(allergen, 'Stir in the $english and simmer.'),
        isNot(TriState.free),
      );
      for (final typed in [swedish, english]) {
        expect(
          await read(allergen, 'Rör om.', rows: [...base, '2 dl $typed']),
          isNot(TriState.free),
          reason: '$typed in the list',
        );
      }
    });
  }

  test('a right form that the food lists lack holds back too', () async {
    for (final step in const [
      'Lägg strömmingen i formen.',
      'Stek scampin hastigt.',
      'Nestle the smoked haddock into the rice.',
    ]) {
      expect(await read('soja', step), isNot(TriState.free), reason: step);
    }
  });

  test(
    'a tip and an optional addition do not, a part of the dish does',
    () async {
      expect(await read('mjölk', 'Servera med mozarella.'), TriState.free);
      expect(
        await read('mjölk', 'Toppa med mozarella om du vill.'),
        TriState.free,
      );
      expect(
        await read('gluten', 'Servera i pittabröd.'),
        isNot(TriState.free),
      );
    },
  );

  test(
    'a food only the steps know by another name holds back (BUT-2849)',
    () async {
      for (final (allergen, step) in const [
        ('fisk', 'Top with herring.'),
        ('fisk', 'Lay the kippers on top.'),
        ('fisk', 'Lägg spättan i formen.'),
        ('blötdjur', 'Stir in the cockles.'),
        ('kräftdjur', 'Stir in the krill.'),
        ('gluten', 'Fold the wonton wrappers around the filling.'),
        ('mjölk', 'Pour in the half-and-half.'),
        ('ägg', 'Fold in the lemon curd.'),
        ('jordnötter', 'Rör ner satésåsen.'),
        ('soja', 'Stir in the kecap manis.'),
        ('sesam', "Stir in the za'atar."),
        ('sulfiter', 'Rör ner de torkade aprikoserna.'),
        ('sulfiter', 'Stir in the golden raisins.'),
        ('sulfiter', 'Stir in the port and simmer.'),
        ('trädnötter', 'Strö över krokanten.'),
      ]) {
        expect(await read(allergen, step), isNot(TriState.free), reason: step);
      }
      for (final (allergen, step) in const [
        ('fisk', 'Char the peppers under the grill.'),
        ('gluten', 'Kavla ut pizzadegen.'),
        ('trädnötter', 'Add the chestnut mushrooms.'),
        ('fisk', 'Serve with kippers.'),
        ('fisk', 'Serve with haddock.'),
        ('sulfiter', 'Koka 4 port ris enligt paketet.'),
      ]) {
        expect(await read(allergen, step), TriState.free, reason: step);
      }
      expect(
        await read(
          'mjölk',
          'Lay the kippers on top.',
          rows: [...base, '2 kippers'],
        ),
        TriState.free,
      );
    },
  );

  test('a food the list has is no doubt', () async {
    expect(
      await read(
        'soja',
        'Strö över mozarellan.',
        rows: [...base, '125 g mozzarella'],
      ),
      TriState.free,
    );
  });

  test('a compound that says its food first is that food, but not in the '
      'name of the dish', () async {
    for (final (allergen, word) in const [
      ('mjölk', 'ostbitarna'),
      ('ägg', 'äggsalladen'),
      ('fisk', 'laxröran'),
      ('kräftdjur', 'räkdip'),
      ('gluten', 'kexsmulorna'),
      ('gluten', 'nudelsalladen'),
      ('soja', 'misodressing'),
      ('sulfiter', 'vitvinskräm'),
      ('trädnötter', 'nötströssel'),
      ('mjölk', 'béchamelsåsen'),
    ]) {
      expect(
        await read(allergen, 'Lägg $word i formen.'),
        isNot(TriState.free),
        reason: word,
      );
    }
    expect(await read('trädnötter', 'Häll upp nötgrytan.'), TriState.free);
    expect(await read('mjölk', 'Skölj smörsalladen.'), TriState.free);
    expect(
      SlippedFood.namedIn(
        'Lägg äggsalladen på brödet.',
        dish: 'Vegansk äggsallad',
      ),
      isEmpty,
    );
  });

  test('a row with the word that reads as free from it is no cover', () async {
    final rows = [...base, '500 g potatis till strömmingen'];
    expect(await read('fisk', 'Rör om.', rows: rows), TriState.free);
    expect(
      await read('fisk', 'Lägg strömmingen i formen.', rows: rows),
      isNot(TriState.free),
    );
  });

  test('every food the word may be has to be in the list', () async {
    expect(SlippedFood.meantBy('mjök'), containsAll(['mjölk', 'mjöl']));
    for (final (allergen, row) in const [
      ('gluten', '2 dl mjölk'),
      ('mjölk', '2 dl vetemjöl'),
    ]) {
      final rows = [...base, row];
      expect(await read(allergen, 'Rör om.', rows: rows), TriState.free);
      expect(
        await read(allergen, 'Rör ner mjök.', rows: rows),
        isNot(TriState.free),
        reason: row,
      );
    }
  });

  test('what the title serves the dish with is not the dish', () async {
    for (final (allergen, title, step) in const [
      ('mjölk', 'Potatis med ostbitar', 'Lägg ostbitarna i formen.'),
      ('kräftdjur', 'Potatis med räkdip', 'Servera i skålar med räkdip på.'),
      ('fisk', 'Potatis & laxröra', 'Rör ner laxröran.'),
    ]) {
      expect(
        await read(allergen, step, title: title),
        isNot(TriState.free),
        reason: title,
      );
    }
  });

  test('a fish and sweets that look like ordinary words', () async {
    for (final (allergen, step) in const [
      ('fisk', 'Top with pollack.'),
      ('trädnötter', 'Strö över en krossad makron.'),
      ('mjölk', 'Blanda ner glassarna.'),
    ]) {
      expect(await read(allergen, step), isNot(TriState.free), reason: step);
    }
  });

  test('ice cream is milk, but not when it is the dish', () async {
    const step = 'Ta fram glassen tio minuter innan.';
    expect(
      await read('mjölk', step, title: 'Pannkakor med glass'),
      isNot(TriState.free),
    );
    expect(
      await read('mjölk', step, title: 'Vegansk hallonglass'),
      TriState.free,
    );
  });

  test(
    'bread in another form than the row has is the bread of the row',
    () async {
      final rows = [...base, '4 glutenfria pitabröd'];
      expect(
        await read('gluten', 'Fyll pittan med potatis.', rows: rows),
        await read('gluten', 'Rör om.', rows: rows),
      );
      for (final word in const ['pitta', 'pittas', 'frallorna', 'baps']) {
        expect(SlippedFood.namedIn('Lägg $word på ett fat.'), isEmpty);
      }
    },
  );

  test('the title is no step to take tips from', () async {
    for (final title in const ['Paj med valfri mozarella', 'Serve with brei']) {
      expect(
        await read('mjölk', 'Rör om.', title: title),
        isNot(TriState.free),
        reason: title,
      );
    }
  });

  test('the sun, a hook and a carpet are no fish', () {
    for (final word in const ['solen', 'haken', 'piken', 'carpet']) {
      expect(SlippedFood.namedIn('Ta bort $word.'), isEmpty, reason: word);
    }
    expect(SlippedFood.namedIn('Fry the sole.'), isNotEmpty);
  });

  test('the title and the description count too', () async {
    expect(
      await read('mjölk', 'Rör om.', title: 'Potatis med mozarella'),
      isNot(TriState.free),
    );
    expect(
      await read('mjölk', 'Rör om.', description: 'Fylld med mozarella.'),
      isNot(TriState.free),
    );
  });

  test('a choice in the list is not the food', () async {
    expect(
      await read(
        'soja',
        'Rör ner smröet.',
        rows: [...base, '50 g smör eller olja'],
      ),
      isNot(TriState.free),
    );
  });

  test('a swapped-out food may stay in the step misspelled, another may '
      'not', () async {
    const rows = [...base, '2 dl havregrädde'];
    expect(
      await read(
        'mjölk',
        'Rör ner mozarellan.',
        rows: rows,
        swappedOut: const ['125 g mozzarella'],
      ),
      TriState.free,
    );
    expect(
      await read(
        'mjölk',
        'Rör ner mozarellan.',
        rows: rows,
        swappedOut: const ['2 dl vetemjöl'],
      ),
      isNot(TriState.free),
    );
  });
}
