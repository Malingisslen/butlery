import 'package:butlery/services/import/text_import_strategy.dart';
import 'package:flutter_test/flutter_test.dart';

/// A pasted list with neither amounts nor a heading over it (BUT-2781).
void main() {
  Future<List<String>> rows(String text) async =>
      (await TextImportStrategy().import(text)).recipe!.ingredients;

  const step = 'Blanda och baka i ugnen i 20 minuter.';

  group('every food in a list without amounts is a row', () {
    for (final (name, text, expected) in [
      (
        'below the title',
        'Lax i ugn\n\nsenap\nlax\nhonung\nsmör\n\n$step',
        ['senap', 'lax', 'honung', 'smör'],
      ),
      (
        'right under the title',
        'Lax i ugn\nSenap\nLax\nHonung\n$step',
        ['senap', 'lax', 'honung'],
      ),
      (
        'with a blank line between them',
        'Lax i ugn\n\nSenap\n\nLax\n\nHonung\n\n$step',
        ['senap', 'lax', 'honung'],
      ),
      (
        'with a food no list knows',
        'Lax i ugn\n\nZhoug\nsenap\nlax\n\n$step',
        ['zhoug', 'senap', 'lax'],
      ),
      (
        'with a longer row first and in the middle',
        'Pytt\n\nSojafärs eller annan vegetarisk färs\nägg\n'
            'överbliven stek eller korv\ngul lök\n\n$step',
        [
          'sojafärs eller annan vegetarisk färs',
          'ägg',
          'överbliven stek eller korv',
          'gul lök',
        ],
      ),
      (
        'in two parts',
        'Lax i ugn\n\nSenap\nLax\n\nSås\nCrème fraiche\nSesamfrön\n\n$step',
        ['senap', 'lax', 'crème fraiche', 'sesamfrön'],
      ),
      (
        'when the title holds the first food',
        'Pasta pesto\npasta\nsmör\n$step',
        ['pasta', 'smör'],
      ),
      (
        'when the title is one of the foods',
        'Pasta\nsesamfrön\npasta\nsmör\n$step',
        ['sesamfrön', 'pasta', 'smör'],
      ),
      (
        'when the title is one of the foods, in capitals',
        'Pasta\nSesamfrön\nPasta\nSmör\n$step',
        ['sesamfrön', 'pasta', 'smör'],
      ),
      (
        'in English',
        'Salmon bake\n\nMustard\nSalmon\nHoney\nButter\n\n'
            'Mix and bake for 20 minutes.',
        ['mustard', 'salmon', 'honey', 'butter'],
      ),
      (
        'in English over a second list the app knows',
        'Salmon bake\n\nMustard\nSalmon\nHoney\nButter\n\n'
            'Mix and bake for 20 minutes.\n\nServe with:\nris\nsallad',
        ['mustard', 'salmon', 'honey', 'butter', 'ris', 'sallad'],
      ),
      (
        'with no title over it',
        'Senap\nLax\nHonung\n$step',
        ['senap', 'lax', 'honung'],
      ),
      (
        'in English with no title over it',
        'Mustard\nSalmon\nHoney\nMix and bake for 20 minutes.',
        ['mustard', 'salmon', 'honey'],
      ),
      (
        'in English with no title over it, in lower case',
        'mustard\nsalmon\nhoney\nMix and bake for 20 minutes.',
        ['mustard', 'salmon', 'honey'],
      ),
      (
        'in English when the title is one of the foods',
        'Salmon\nMustard\nSalmon\nButter\nMix and bake for 20 minutes.',
        ['mustard', 'salmon', 'butter'],
      ),
      (
        'in English with a multi-word food and no title',
        'Soy sauce\nSalmon\nHoney\nMix and bake for 20 minutes.',
        ['soy sauce', 'salmon', 'honey'],
      ),
      (
        'when a condiment containing an allergen stands first with no title',
        'Sojasås\nLax\nHonung\n$step',
        ['sojasås', 'lax', 'honung'],
      ),
      (
        'when soy sauce stands over tofu in English',
        'Soy sauce\nTofu\nRice\nMix and cook.',
        ['soy sauce', 'tofu', 'rice'],
      ),
      (
        'when soy sauce stands over tofu in Swedish',
        'Sojasås\nTofu\nRis\nBlanda och stek.',
        ['sojasås', 'tofu', 'ris'],
      ),
      (
        'when tzatziki stands first with no title',
        'Tzatziki\nCucumber\nTomato\nMix and serve.',
        ['tzatziki', 'cucumber', 'tomato'],
      ),
      (
        'when peanut sauce stands first in Swedish',
        'Jordnötssås\nKyckling\nRis\nBlanda och stek.',
        ['jordnötssås', 'kyckling', 'ris'],
      ),
      (
        'when peanut sauce stands first in English',
        'Peanut sauce\nChicken\nRice\nMix and cook.',
        ['peanut sauce', 'chicken', 'rice'],
      ),
      (
        'when oyster sauce stands first in English',
        'Oyster sauce\nChicken\nRice\nMix and cook.',
        ['oyster sauce', 'chicken', 'rice'],
      ),
      (
        'when crab sauce stands first in English',
        'Crab sauce\nPasta\nGarlic\nMix and cook.',
        ['crab sauce', 'pasta', 'garlic'],
      ),
      (
        'when fish sauce stands first in English',
        'Fish sauce\nRice\nLime\nMix and serve.',
        ['fish sauce', 'rice', 'lime'],
      ),
      (
        'in English with only two foods',
        'Salmon bake\n\nMustard\nSalmon\n\nMix and bake for 20 minutes.',
        ['mustard', 'salmon'],
      ),
      (
        'in English with a blank line between them',
        'Salmon bake\n\nMustard\n\nSalmon\n\nHoney\n\n'
            'Mix and bake for 20 minutes.',
        ['mustard', 'salmon', 'honey'],
      ),
    ]) {
      test(name, () async => expect(await rows(text), expected));
    }
  });

  group('a food over its list is a row when no other has it (BUT-2819)', () {
    for (final (text, expected) in [
      ('Lax\nris\nvitlök\n$step', ['lax', 'ris', 'vitlök']),
      ('Räkor\n1 msk olja\n$step', ['räkor', '1 msk olja']),
      ('Lax\n\nsmör\n\n$step', ['lax', 'smör']),
      (
        'Tahini\n200 g ris\n2 morötter\n$step',
        [
          'tahini',
          '200 g ris',
          '2 morötter',
        ],
      ),
      (
        'Salmon\n200 g rice\n1 lemon\nMix and bake for 20 minutes.',
        [
          'salmon',
          '200 g rice',
          '1 lemon',
        ],
      ),
    ]) {
      test(text, () async => expect(await rows(text), expected));
    }

    for (final (text, expected) in [
      ('Lax\n400 g laxfilé\nvitlök\n$step', ['400 g laxfilé', 'vitlök']),
      ('Lax\nsmör\nlax\n$step', ['smör', 'lax']),
      ('Kyckling\nris\nvitlök\n$step', ['ris', 'vitlök']),
      ('Pannkakor\n2 ägg\n3 dl mjölk\n$step', ['2 ägg', '3 dl mjölk']),
      (
        'Pasta\n400 g kyckling\n2 dl grädde\n$step',
        [
          '400 g kyckling',
          '2 dl grädde',
        ],
      ),
    ]) {
      test('not "$text"', () async => expect(await rows(text), expected));
    }
  });

  group('what stands around the list is no row', () {
    for (final (name, text, expected) in [
      (
        'a line to the reader',
        'Lax i ugn\n\nSå gott!\n\nsenap\nlax\n\n$step',
        ['senap', 'lax'],
      ),
      (
        'a sentence over it',
        'Lax i ugn\nEn snabb rätt.\nsenap\nlax\nGör så här:\n$step',
        ['senap', 'lax'],
      ),
      (
        'short lines in a text with amounts',
        'Lax i ugn\n\n2 msk senap\n400 g lax\n\n'
            'Snabb middag\nBarnens favorit\nEn vardag\n$step',
        ['2 msk senap', '400 g lax'],
      ),
      (
        'the name of the dish right over the list',
        'Pannkakor\nÄgg\nMjölk\nVetemjöl\n$step',
        ['ägg', 'mjölk', 'vetemjöl'],
      ),
      (
        'the English name of the dish right over the list',
        'Salmon bake\nMustard\nSalmon\nHoney\nMix and bake for 20 minutes.',
        ['mustard', 'salmon', 'honey'],
      ),
      (
        'an English dish word right over the list',
        'Pancakes\nEggs\nMilk\nFlour\nMix and bake for 20 minutes.',
        ['eggs', 'milk', 'flour'],
      ),
      (
        'a composite dish whose allergens are already in the list',
        'Räksallad\nRäkor\nMajonnäs\nDill\n$step',
        ['räkor', 'majonnäs', 'dill'],
      ),
    ]) {
      test(name, () async => expect(await rows(text), expected));
    }

    test('a menu in a text with no recipe', () async {
      final result = await TextImportStrategy().import(
        'Min sommar\n\nVi åkte till landet. Det var fint.\n\n'
        'Hem\nOm oss\nKontakt',
      );
      expect(result.recipe?.ingredients ?? const [], isEmpty);
    });
  });

  test('a text of one line is still read', () async {
    for (final text in ['Senap, lax, honung, smör', 'Vispgrädde']) {
      final result = await TextImportStrategy().import(text);
      expect(result.recipe?.title, text, reason: '${result.errorMessage}');
    }
  });

  test('a heading in styled letters is a heading', () async {
    expect(
      await rows(
        'Sås\n\n𝐈𝐧𝐠𝐫𝐞𝐝𝐢𝐞𝐧𝐬𝐞𝐫\nSmör, 75 g\nVetemjöl, 1 dl\n\n𝐆ö𝐫 𝐬å 𝐡ä𝐫\n$step',
      ),
      ['smör, 75 g', 'vetemjöl, 1 dl'],
    );
  });
}
