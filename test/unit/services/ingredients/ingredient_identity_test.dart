import 'package:butlery/services/ingredients/free_from_marks.dart';
import 'package:butlery/services/ingredients/ingredient_identity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('IngredientIdentity.same', () {
    const same = [
      ('hackad lök', 'lök'),
      ('tomater', 'tomat'),
      ('Lök', 'lok'),
      ('gul lök (ca 1 st)', 'gul lök'),
      ('finhackad persilja', 'persilja'),
      ('stora potatisar', 'potatis'),
      ('Arla mellanmjölk', 'mellanmjölk'),
      ('krossade tomater Mutti', 'krossade tomater'),
      ('ICA Basic gul lök', 'lök'),
      ('Zeta kapris', 'kapris'),
      ('röd lök', 'rödlök'),
      ('röda lökar', 'rödlök'),
      ('gullök', 'lök'),
      ('gula lökar', 'lök'),
      ('matlök', 'lök'),
      ('svarta bönor', 'svart böna'),
      ('gul stor lök', 'lök'),
      ('svart peppar', 'peppar'),
      ('mjölk (laktosfri)', 'laktosfri mjölk'),
      ('mjölk, laktosfri', 'laktosfri mjölk'),
      ('mjölk utan laktos', 'laktosfri mjölk'),
      ('Mjölk (minus L)', 'laktosfri mjölk'),
      ('Valio laktosfri mjölk', 'laktosfri mjölk'),
      ('glutenfritt mjöl', 'mjöl (gluten-fri)'),
      ('flour (gluten free)', 'gluten-free flour'),
      ('yoghurt (Alpro)', 'Alpro yoghurt'),
      ('Alpro sojayoghurt', 'sojayoghurt'),
      ('ost (veganskt)', 'vegansk ost'),
      ('vatten (till riset)', 'vatten'),
      ('citron (till fisk)', 'citron'),
      ('lök (ärtstora bitar)', 'lök'),
      ('salt (till mandelmassan)', 'salt'),
      ('grädde (valfri sort)', 'grädde'),
      ('mjölk (Arla)', 'mjölk'),
      ('grädde, L', 'grädde (L)'),
      ('grädde (l)', 'grädde (L)'),
      ('pasta (L, G)', 'pasta G/L'),
      ('mjölk (L-fri)', 'laktosfri mjölk'),
      ('laktosfri mjölk (L)', 'laktosfri mjölk'),
      ('korv (VE)', 'vegansk korv'),
      // An amount, a size, "med" and "med mera" are not marks.
      ('mjölk (1 l)', 'mjölk'),
      ('mjölk (ca 1,5 l)', 'mjölk'),
      ('smör (500 g)', 'smör'),
      ('mjöl (5 dl/300 g)', 'mjöl'),
      ('salt (10 g/l)', 'salt'),
      ('ägg (L)', 'ägg'),
      ('ägg (M/L)', 'ägg'),
      ('räkor (strl L)', 'räkor'),
      ('lax (m skinn)', 'lax'),
      ('persilja (m.m.)', 'persilja'),
      ('persilja (o.l.)', 'persilja'),
      ('kryddor (t.ex. m.fl.)', 'kryddor'),
      ('pasta (innehåller G)', 'pasta'),
    ];
    for (final (a, b) in same) {
      test('"$a" is "$b"', () => expect(IngredientIdentity.same(a, b), isTrue));
    }

    const different = [
      ('mjölk', 'mjöl'),
      ('ägg', 'äggula'),
      ('socker', 'sock'),
      ('rökt lax', 'lax'),
      ('soltorkade tomater', 'tomater'),
      ('torkade tomater', 'tomater'),
      ('krossade tomater', 'tomat'),
      ('Felix ketchup', 'Felix'),
      ('röd lök', 'lök'),
      ('rödlök', 'lök'),
      ('rödlök', 'gul lök'),
      ('svarta bönor', 'vita bönor'),
      ('röd paprika', 'grön paprika'),
      ('mörk choklad', 'ljus choklad'),
      ('vit lök', 'vitlök'),
      ('vitpeppar', 'peppar'),
      ('mjölk (laktosfri)', 'mjölk'),
      ('mjölk (gärna laktosfri)', 'mjölk'),
      ('mjölk (laktosfri', 'mjölk'),
      ('mjölk (fri från laktos)', 'mjölk'),
      ('mjölk (mjölkfri)', 'laktosfri mjölk'),
      ('mjölk (havre)', 'mjölk'),
      ('mjölk (havredryck)', 'mjölk'),
      ('mjölk (Oatly)', 'mjölk'),
      ('grädde (soja)', 'grädde'),
      ('grädde (soja, till såsen)', 'grädde'),
      ('grädde (växtbaserad)', 'grädde'),
      ('grädde (växtbaserad)', 'laktosfri grädde'),
      ('Alpro yoghurt', 'yoghurt'),
      ('yoghurt (Alpro)', 'yoghurt'),
      ('Valio yoghurt', 'yoghurt'),
      ('pasta (glutenfri)', 'pasta'),
      ('pasta (utan gluten)', 'pasta'),
      ('majonnäs (äggfri)', 'majonnäs'),
      ('milk (dairy-free)', 'milk'),
      ('glass (mjölk- och äggfri)', 'glass (äggfri)'),
      ('kaka (nöt- och glutenfri)', 'kaka (glutenfri)'),
      ('glass (utan mjölk och ägg)', 'glass (mjölkfri)'),
      ('glass (fri från mjölk och ägg)', 'glass (mjölkfri)'),
      ('kaka (utan gluten, ägg)', 'kaka (glutenfri)'),
      ('mjölk (ej laktosfri)', 'laktosfri mjölk'),
      ('färs (vegofärs)', 'färs'),
      ('färs (quorn)', 'färs'),
      ('mjölk (ärtdryck)', 'mjölk'),
      ('grädde (risgrädde)', 'grädde'),
      ('grädde (Planti)', 'grädde'),
      ('grädde (L)', 'grädde'),
      ('sojasås (G)', 'sojasås'),
      ('sojasås (G)', 'laktosfri sojasås'),
      ('pasta (L, G)', 'pasta (G)'),
      ('pasta (LG)', 'pasta (G)'),
      // "V" and "VG" mean vegan to some and vegetarian to others.
      ('korv (V)', 'korv'),
      ('korv (V)', 'vegansk korv'),
      ('korv (V)', 'vegetarisk korv'),
      ('korv (VG)', 'vegansk korv'),
      ('korv (VG)', 'vegetarisk korv'),
      ('mjölk 1 l (L)', 'mjölk 1 l'),
      ('ägg (G)', 'ägg'),
      ('cake (without milk and eggs)', 'cake (without milk)'),
    ];
    for (final (a, b) in different) {
      test(
        '"$a" is not "$b"',
        () => expect(IngredientIdentity.same(a, b), isFalse),
      );
    }
  });

  group('IngredientIdentity.sameItem', () {
    test('the same id is one item although the names differ', () {
      // "rödlök" and "lök" have different name keys; only the id joins them.
      expect(IngredientIdentity.same('rödlök', 'lök'), isFalse);
      expect(
        IngredientIdentity.sameItem('rödlök', 'onion', 'lök', 'onion'),
        isTrue,
      );
    });

    test('without ids the names decide, as before rows carried an id', () {
      expect(IngredientIdentity.sameItem('gul lök', null, 'lök', null), isTrue);
      expect(IngredientIdentity.sameItem('rödlök', null, 'lök', null), isFalse);
      expect(
        IngredientIdentity.sameItem('rödlök', 'onion', 'lök', null),
        isFalse,
      );
      expect(
        IngredientIdentity.sameItem('rödlök', null, 'lök', 'onion'),
        isFalse,
      );
    });

    test('a shared id does not join an ordinary and a free-from product', () {
      expect(
        IngredientIdentity.sameItem('mjölk (laktosfri)', 'm', 'mjölk', 'm'),
        isFalse,
      );
      expect(
        IngredientIdentity.sameItem('Alpro yoghurt', 'y', 'yoghurt', 'y'),
        isFalse,
      );
      for (final joined in ['veganmajonnäs', 'gf-majonnäs', 'äggfrimajonnäs']) {
        expect(
          IngredientIdentity.sameItem(joined, 'm', 'majonnäs', 'm'),
          isFalse,
          reason: joined,
        );
      }
    });

    test('a mark keeps its product apart however it is written', () {
      const marks = [
        ...['glutenfri', 'mjölkfri', 'laktosfri', 'äggfri', 'nötfri'],
        ...['vegansk', 'vegan', 'mejerifri', 'sojafri', 'växtbaserad'],
        ...['L', 'G', 'M', 'V', 'VG', 'VE', 'VL', 'GF', 'DF', 'LF'],
        ...['lactose-free', 'gluten free', 'dairy-free', 'egg-free'],
        ...['glutenfree', 'dairyfree', 'plant-based', 'plantbased'],
        ...['non-dairy', 'no lactose'],
      ];
      for (final written in marks) {
        for (final mark in {written, written.toLowerCase()}) {
          for (final name in [
            'pasta ($mark)',
            'pasta($mark)',
            'pasta ($mark.)',
            'pasta ($mark, eko)',
            'pasta (gärna $mark)',
            'pasta ($mark',
            'pasta [$mark]',
            'pasta, $mark',
            'pasta,$mark',
            'pasta $mark',
            'pasta $mark, kokt',
            'pasta $mark,kokt',
            'pasta $mark; ekologisk',
            'pasta $mark riven',
            'pasta ($mark) riven',
            'pasta - $mark',
            'pasta/$mark',
            'pasta-$mark',
            '$mark pasta',
            '$mark-pasta',
            '($mark) pasta',
          ]) {
            expect(
              IngredientIdentity.sameItem(name, 'x', 'pasta', 'x'),
              isFalse,
              reason: name,
            );
          }
        }
      }
      for (final joined in ['glutenfripasta', 'veganpasta', 'gfpasta']) {
        expect(
          IngredientIdentity.sameItem(joined, 'x', 'pasta', 'x'),
          isFalse,
          reason: joined,
        );
      }
    });

    test('no letter in a run of letters is lost', () {
      for (final first in ['L', 'M', 'V']) {
        for (final between in [' ', ', ', ',', '/', ' / ', ' & ', '&', '+']) {
          for (final rest in ['G', 'G, kokt', 'G riven']) {
            final name = 'pasta $first$between$rest';
            for (final fewer in ['pasta', 'pasta G', 'pasta $first']) {
              expect(
                IngredientIdentity.sameItem(name, 'x', fewer, 'x'),
                isFalse,
                reason: '$name / $fewer',
              );
            }
          }
        }
        for (final name in [
          'pasta $first och G',
          'pasta ($first och G)',
          'pasta $first.G.',
        ]) {
          expect(
            IngredientIdentity.sameItem(name, 'x', 'pasta (G)', 'x'),
            isFalse,
            reason: name,
          );
        }
      }
    });

    test('a letter written together with its food is a product apart', () {
      for (final (name, others) in [
        ('Lgrädde', ['grädde', 'laktosfri grädde', 'Ggrädde']),
        ('lmjölk', ['mjölk', 'laktosfri mjölk']),
        ('Lfilmjölk', ['filmjölk', 'laktosfri filmjölk']),
        ('Gpasta', ['pasta', 'glutenfri pasta']),
        ('Gmajsmjöl', ['majsmjöl', 'glutenfritt majsmjöl']),
        ('Grismjöl', ['rismjöl', 'glutenfritt rismjöl']),
        ('Mglass', ['glass', 'mjölkfri glass']),
        ('pasta (Lgrädde)', ['pasta']),
      ]) {
        for (final other in others) {
          expect(
            IngredientIdentity.sameItem(name, 'x', other, 'x'),
            isFalse,
            reason: '$name / $other',
          );
        }
      }
      expect(IngredientIdentity.same('Lgrädde', 'lgrädde'), isTrue);
    });

    test('ordinary words that begin with the letters carry no mark', () {
      for (final name in [
        ...['glass', 'gris', 'grädde', 'lättgrädde', 'margarin', 'makaroner'],
        ...['lost', 'most', 'lägg', 'lchf bröd', 'mlgrädde', 'mskgrädde'],
        ...['dlgrädde', 'lasagne', 'grahamsmjöl', 'mjölk', '1 M ägg'],
        ...['salt (200 mg)', 'koffein 200 (mg)', 'salt (mg/100 g)'],
        ...['salt (mg per dag)', 'pasta (innehåller mg)', 'lax m skinn'],
      ]) {
        expect(FreeFromMarks.of(name).marks, isEmpty, reason: name);
      }
    });

    test('M before words about the food is a mark, before a food "med"', () {
      for (final name in [
        'glass M ekologisk',
        'glass M eko krav',
        'glass (M ekologisk)',
        'glass M ekologisk; fryst',
        'glass M ekologisk riven',
      ]) {
        expect(FreeFromMarks.of(name).marks, ['mbokstav'], reason: name);
      }
      for (final (name, free) in [
        ('glass m ekologisk, mörk choklad', 'mjölkfri glass'),
        ('glass m ekologisk och mörk choklad', 'mjölkfri glass'),
        ('yoghurt m svensk, flytande honung', 'mjölkfri yoghurt'),
        ('yoghurt m naturell, rostad müsli', 'mjölkfri yoghurt'),
      ]) {
        expect(FreeFromMarks.of(name).marks, isEmpty, reason: name);
        expect(
          IngredientIdentity.sameItem(name, 'x', free, 'x'),
          isFalse,
          reason: name,
        );
      }
      // Either reading is possible, so it is neither product.
      for (final (name, plain) in [
        ('glass m mörk choklad', 'glass'),
        ('ost M riven, lagrad', 'ost'),
      ]) {
        for (final other in [plain, 'mjölkfri $plain']) {
          expect(
            IngredientIdentity.sameItem(name, 'x', other, 'x'),
            isFalse,
            reason: '$name / $other',
          );
        }
      }
    });

    test('a lone (MG) is two letters, not an amount', () {
      for (final name in [
        ...['pasta (MG)', 'pasta (mg)', 'pasta [MG]', 'pasta (MG.)'],
        ...['pasta (MG, eko)', 'pasta (GM)', '(MG) pasta', 'pasta (MG'],
      ]) {
        expect(
          FreeFromMarks.of(name).marks,
          ['gbokstav', 'mbokstav'],
          reason: name,
        );
      }
    });

    test('MG without a parenthesis is two letters, except as an amount', () {
      for (final name in [
        ...['pasta MG', 'MG pasta', 'pasta mg', 'pasta, MG', 'pasta MG, kokt'],
        ...['pasta MG ekologisk', '400 g pasta MG', '400 g MG pasta'],
      ]) {
        expect(
          FreeFromMarks.of(name).marks,
          ['gbokstav', 'mbokstav'],
          reason: name,
        );
      }
      for (final name in [
        ...['salt 200 mg', 'salt mg/100 g', 'salt mg per dag', 'salt mg/dag'],
        ...['koffein 200 mg, tablett', 'pasta (innehåller mg)'],
      ]) {
        expect(FreeFromMarks.of(name).marks, isEmpty, reason: name);
      }
    });

    test('"Lfri" is neither the ordinary, the free nor the "(L)" product', () {
      for (final (mark, letter, word, spellings) in [
        ('lfri', 'L', 'laktosfri', ['Lfri', 'lfri', 'Lfritt', 'Lfria']),
        ('lfri', 'L', 'laktosfri', ['Lfree', 'L.fri', 'L–fri']),
        ('gfri', 'G', 'glutenfri', ['Gfri', 'gfri', 'Gfritt', 'Gfria']),
        ('mfri', 'M', 'mjölkfri', ['Mfri', 'mfri', 'Mfritt', 'Mfria']),
      ]) {
        for (final said in spellings) {
          for (final name in [
            ...['$said grädde', 'grädde $said', 'grädde ($said)'],
            ...['grädde, $said', '2 dl $said grädde', '$said-grädde'],
          ]) {
            expect(FreeFromMarks.of(name).marks, [mark], reason: name);
            for (final other in [
              ...['grädde', '$word grädde', 'grädde ($letter)'],
            ]) {
              expect(
                IngredientIdentity.sameItem(name, 'x', other, 'x'),
                isFalse,
                reason: '$name / $other',
              );
            }
          }
        }
      }
      for (final name in ['L-fri grädde', 'grädde (l-fri)']) {
        expect(FreeFromMarks.of(name).marks, ['laktosfri'], reason: name);
      }
    });

    // "Low fat", "milk fat" and "non-fat" are written LF, MF and NF too.
    test('LF, MF and NF are neither the ordinary nor the free product', () {
      for (final (code, word) in [
        ('LF', 'laktosfri'),
        ('MF', 'mjölkfri'),
        ('NF', 'nötfri'),
      ]) {
        final mark = code.toLowerCase();
        for (final said in [code, mark, '${code[0]}.F.']) {
          for (final name in [
            ...['$said yoghurt', 'yoghurt $said', 'yoghurt ($said)'],
            ...['yoghurt, $said', '2 dl $said yoghurt', 'yoghurt $said, kall'],
          ]) {
            expect(FreeFromMarks.of(name).marks, [mark], reason: name);
          }
        }
        for (final name in ['$code-yoghurt', '${mark}yoghurt']) {
          expect(FreeFromMarks.of(name).marks, [mark], reason: name);
        }
        for (final name in [
          ...['yoghurt ($code)', '$code yoghurt', '$code-yoghurt'],
          ...['yoghurt (ej $code)', 'ej $code-yoghurt'],
        ]) {
          for (final other in ['yoghurt', '$word yoghurt']) {
            expect(
              IngredientIdentity.sameItem(name, 'x', other, 'x'),
              isFalse,
              reason: '$name / $other',
            );
          }
        }
        expect(
          IngredientIdentity.sameItem(
            'yoghurt ($code)',
            'x',
            'yoghurt (ej $code)',
            'x',
          ),
          isFalse,
        );
      }
      // The word beside the code says it.
      expect(FreeFromMarks.of('laktosfri mjölk (LF)').marks, ['laktosfri']);
    });

    test('GF, DF and EF are free, and not after "ej"', () {
      for (final (code, mark) in [
        ('GF', 'glutenfri'),
        ('DF', 'mejerifri'),
        ('EF', 'äggfri'),
      ]) {
        expect(FreeFromMarks.of('våffla ($code)').marks, [mark]);
        expect(FreeFromMarks.of('våffla (ej $code)').marks, ['ej$mark']);
        expect(FreeFromMarks.of('ej $code våffla').marks, ['ej$mark']);
      }
    });

    test('an M between the amount and the food is a mark', () {
      for (final name in ['2 dl M glass', '1/2 l M glass', '1 förp M glass']) {
        expect(FreeFromMarks.of(name).marks, ['mbokstav'], reason: name);
      }
      expect(FreeFromMarks.of('2 dl glass m nötter').marks, isEmpty);
    });

    // "(l)" and "(g)" can be litres and grams, "(L)" and "(M)" sizes.
    test('a letter by itself is neither the ordinary nor the free product', () {
      const free = {'L': 'laktosfri', 'G': 'glutenfri', 'M': 'mjölkfri'};
      for (final food in ['mjölk', 'grädde', 'mjöl', 'sojasås', 'tortilla']) {
        for (final MapEntry(key: capital, value: word) in free.entries) {
          for (final letter in [capital, capital.toLowerCase()]) {
            for (final name in [
              ...['$food ($letter)', '$food [$letter]', '$food ($letter.)'],
              ...['$food $letter', '$food, $letter', '$food/$letter'],
              ...['($letter) $food', '$letter-$food', '$food $letter, kall'],
              ...['$food (500 g, $letter)', '2 dl $food ($letter)'],
              ...['$food (ej $letter)', '$food ($letter/V)'],
            ]) {
              expect(
                FreeFromMarks.of(name).marks,
                allOf(isNotEmpty, isNot(contains(word))),
                reason: name,
              );
              for (final other in [food, '$word $food']) {
                expect(
                  IngredientIdentity.sameItem(name, 'x', other, 'x'),
                  isFalse,
                  reason: '$name / $other',
                );
              }
            }
          }
        }
      }
    });

    test('two uncertain spellings are not one product', () {
      for (final (a, b) in [
        // "1 lmjölk" can be a litre of ordinary milk.
        ('mjölk (L)', '1 lmjölk'),
        ('glass M', 'glass m mörk choklad'),
        ('grädde (L)', 'grädde (ej L)'),
        ('L-grädde', 'ej L-grädde'),
      ]) {
        expect(
          IngredientIdentity.sameItem(a, 'x', b, 'x'),
          isFalse,
          reason: '$a / $b',
        );
      }
    });

    test('an amount, a size and "med" are not marks before more text', () {
      for (final (name, plain) in [
        ('mjölk 1 l, kall', 'mjölk'),
        ('mjölk en halv l, kall', 'mjölk'),
        ('räkor strl L, skalade', 'räkor'),
        ('räkor strl M/L', 'räkor'),
        ('räkor (strl M eller L)', 'räkor'),
        ('ägg L, kokta', 'ägg'),
        ('ägg M/L, kokta', 'ägg'),
        ('L-ägg, kokta', 'ägg'),
        ('lax m skinn', 'lax'),
        ('persilja m.m., hackad', 'persilja'),
      ]) {
        expect(
          IngredientIdentity.sameItem(name, 'x', plain, 'x'),
          isTrue,
          reason: name,
        );
      }
      expect(IngredientIdentity.sameItem('ägg L, G', 'x', 'ägg', 'x'), isFalse);
    });

    test('a plant brand or low lactose counts outside a parenthesis too', () {
      for (final (special, ordinary) in [
        ('Planti yoghurt', 'yoghurt'),
        ('Violife ost', 'ost'),
        ('Naturli smör', 'smör'),
        ('Oatly grädde', 'grädde'),
        ('laktosreducerad mjölk', 'mjölk'),
        ('låglaktos mjölk', 'mjölk'),
        ('laktosbefriad grädde', 'grädde'),
        ('laktosreducerad mjölk', 'laktosfri mjölk'),
      ]) {
        expect(
          IngredientIdentity.sameItem(special, 'x', ordinary, 'x'),
          isFalse,
          reason: '$special / $ordinary',
        );
      }
      expect(
        IngredientIdentity.same('laktosbefriad grädde', 'grädde (laktosfri)'),
        isTrue,
      );
      expect(IngredientIdentity.same('Oatly havredryck', 'havredryck'), isTrue);
    });

    test('different ids do not keep two rows of one name apart', () {
      expect(
        IngredientIdentity.sameItem(
          'bringa',
          'beef-brisket',
          'bringa',
          'lamb-brisket',
        ),
        isTrue,
      );
    });
  });

  group('IngredientIdentity.nameKey', () {
    test('folds diacritics last', () {
      expect(IngredientIdentity.nameKey('Lök'), 'lok');
    });

    test('keeps words that singularising would otherwise cut', () {
      expect(IngredientIdentity.nameKey('peppar'), 'peppar');
      expect(IngredientIdentity.nameKey('socker'), 'socker');
      expect(IngredientIdentity.nameKey('bakpulver'), 'bakpulver');
    });

    test('an empty name has an empty key', () {
      expect(IngredientIdentity.nameKey('  '), '');
    });
  });
}
