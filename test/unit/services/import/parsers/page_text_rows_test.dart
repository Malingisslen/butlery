/// BUT-2629: which lines may be left out of the ingredient list as page text.
/// A line left out is never read for allergens, so most of this file pins
/// what must NOT be left out.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/import/parsers/page_text_rows.dart';
import 'package:butlery/services/import/parsers/recipe_evidence.dart';
import 'package:butlery/services/parsing/parsers/swedish_line_classifier.dart';

const _recipe = [
  'Ingredienser',
  '2 dl mjölk',
  '3 ägg',
  '1 msk smör',
  'Gör så här',
  'Vispa ihop ägg och mjölk i en bunke och stek i smör.',
];

/// Which of [lines] are taken as page text.
List<String> _pageText(List<String> lines) {
  final indices = PageTextRows.find(lines).toList()..sort();
  return [for (final i in indices) lines[i]];
}

/// Rows no word list need know: brands, misspellings, other languages.
const _unlisted = [
  'Nougat',
  'Pistagekräm',
  'Hollandaise',
  '1 ask Philadelphia',
  'Remoulad',
  'Vitor',
  'Gulor',
  'Eier',
  'Creme fraîche',
  'Rømme',
  'Smør',
  'Sahne',
  'Käse',
  'Wraps',
  'Durum',
  'Gomasio',
  'Sambal Oelek',
  'Zzyzx',
  '🥚',
];

void main() {
  test('contact lines, menu words and counters are page text', () {
    const page = [
      'Adress: Provgatan 36',
      'Instagram: @testkrogen',
      'Webb: Testkrogen & Co',
      'hej@testkrogen.example',
      '@testkrogen',
      'https://testkrogen.example/meny',
      'www.testkrogen.example',
      'Om oss',
      'Gör som',
      'Alla',
      'Skip to main content',
      'Fler recept från oss',
      '0',
      '+',
    ];

    expect(_pageText(page), page);
  });

  test('a price is page text, a misread "krm" is a row', () {
    const prices = [
      '24,95 kr',
      '49,90 kr/kg',
      '3,95 krNuvarande pris: 3,95 kr',
    ];

    expect(_pageText([...prices, '2 kr salt', '1 krm salt']), prices);
    for (final price in prices) {
      expect(PageTextRows.opensWithAmountOfFood(price), isFalse);
    }
  });

  test('a row by its own form opens on an amount of something', () {
    for (final row in ['2 dl mjölk', '3 ägg', '- 2 hg räkor', '½ citron']) {
      expect(PageTextRows.opensWithAmountOfFood(row), isTrue, reason: row);
    }
    for (final line in [
      '750 ml',
      '87 kommentarer',
      '21 december 2026',
      'Tillsätt 2 dl mjölk',
      'Räkor',
    ]) {
      expect(PageTextRows.opensWithAmountOfFood(line), isFalse, reason: line);
    }
  });

  test('a card that gives an address takes its own labels with it', () {
    const card = [
      'Prov & Mer',
      'Adress: Prov 1',
      'Typ: Vegansk ramen',
      'Webb: Prov & Mer',
    ];

    expect(_pageText(card), card);
    expect(_pageText(['Typ: Vegansk ramen', '', 'Adress: Prov 1']), [
      'Adress: Prov 1',
    ]);
    // The row beside a card is not its name unless the card repeats it.
    expect(_pageText(['Nougat', ...card]), card);
    expect(_pageText([...card, 'Nougat']), card);
  });

  test('names go only from a list with both its heading and its end', () {
    const names = ['Test Testsson', 'Prov Provsdotter-Mock'];

    expect(
      _pageText(['Skribent', '', 'Alla', ...names, 'Visa alla författare']),
      ['Skribent', 'Alla', ...names, 'Visa alla författare'],
    );
    expect(_pageText(['Skribent', ...names]), ['Skribent']);
    expect(_pageText([...names, 'Visa alla författare']), [
      'Visa alla författare',
    ]);
    expect(
      _pageText(['Skribent', ...names, 'Nougat', 'Visa alla författare']),
      ['Skribent', 'Visa alla författare'],
    );
    // Shaped like a name, but a food: it ends the list and stays.
    expect(
      _pageText([
        'Skribent',
        'Test Testsson',
        'Kokos Mjölk',
        'Visa alla författare',
      ]),
      ['Skribent', 'Visa alla författare'],
    );
  });

  group('a row stays wherever the page puts it', () {
    test('above the ingredient header', () {
      expect(_pageText([..._unlisted, ..._recipe]), isEmpty);
    });

    for (final heading in [
      'Fler recept',
      'Kommentarer',
      'Prenumerera',
      'Visa alla',
      'Mer från oss',
      'Gillade du receptet?',
    ]) {
      test('after "$heading"', () {
        expect(_pageText([..._recipe, heading, ..._unlisted]), [heading]);
        // One at a time as well, with nothing else to vouch for the row.
        for (final row in _unlisted) {
          expect(_pageText([..._recipe, heading, row]), [heading]);
        }
      });
    }

    test('an abbreviation or a missing space is not a web address', () {
      expect(_pageText(['t.ex', 'salt.peppar', 'ägg.mjölk']), isEmpty);
    });

    test('an amount outranks every page word', () {
      expect(
        _pageText(['Prenumerera 2 dl grädde', 'Webb: 2 dl grädde']),
        isEmpty,
      );
    });
  });

  test('no name in the ingredient register is page text', () {
    final register =
        (jsonDecode(
                  File(
                    'scripts/crf/data/firebase_ingredients.json',
                  ).readAsStringSync(),
                )
                as List)
            .cast<Map<String, dynamic>>();
    final names = [
      for (final food in register) ...[
        food['swedish'] as String,
        ...(food['aliasesSv'] as List).cast<String>(),
      ],
    ];

    expect(names.length, greaterThan(5000));
    expect(_pageText([..._recipe, 'Fler recept', ...names]), ['Fler recept']);
  });

  test('the classifier keeps food and drops the page around it', () {
    ClassifiedLine line(String text, LineType type) =>
        ClassifiedLine(text: text, type: type, confidence: 0.6);
    final structure = SwedishLineClassifier.extractStructureFromSections([
      RecipeSection(
        type: LineSectionType.ingredients,
        lines: [
          line('Ingredienser', LineType.sectionHeader),
          for (final row in ['2 dl mjölk', '3 ägg', '1 msk smör'])
            line(row, LineType.ingredient),
        ],
      ),
      RecipeSection(
        type: LineSectionType.instructions,
        lines: [
          line('Gör så här', LineType.sectionHeader),
          line('Vispa ihop ägg och mjölk.', LineType.instruction),
          line('Fler recept', LineType.noise),
          line('Alla', LineType.ingredient),
          line('Räkor', LineType.ingredient),
          line('Adress: Provgatan 36', LineType.ingredient),
        ],
      ),
    ]);

    expect(structure.ingredients, [
      '2 dl mjölk',
      '3 ägg',
      '1 msk smör',
      'Räkor',
    ]);
    expect(structure.ingredientSections, hasLength(4));
  });

  group('RecipeEvidence', () {
    bool holds(
      String text, {
      List<String> ingredients = const [],
      List<String> steps = const [],
    }) => RecipeEvidence.holds(
      pageText: text,
      ingredients: ingredients,
      steps: steps,
    );

    test('amounts of food are a recipe with no header and no method', () {
      expect(holds('', ingredients: ['2 dl mjölk', '3 ägg']), isTrue);
      expect(holds('', ingredients: ['2 cups flour', '1 tsp salt']), isTrue);
    });

    test('one amount of food is not enough on its own', () {
      expect(holds('', ingredients: ['2 dl mjölk']), isFalse);
    });

    test('two foods under an ingredient header are not enough', () {
      expect(
        holds(
          'Ingredienser\nmjölk\nägg',
          ingredients: ['mjölk', 'ägg'],
          steps: ['Blanda allt.'],
        ),
        isFalse,
      );
    });

    test('food under any ingredient header, beside a method, is a recipe', () {
      for (final header in [
        'Ingredienser',
        'Detta behövs:',
        'Det här behöver du',
      ]) {
        expect(
          holds(
            '$header\nmjölk\nägg\nsmör',
            ingredients: ['mjölk', 'ägg', 'smör'],
            steps: ['Blanda allt.'],
          ),
          isTrue,
          reason: header,
        );
      }
    });

    test('dates, counts and minutes are not amounts of food', () {
      expect(
        holds(
          'Nyheter',
          ingredients: [
            '21 december 2026',
            '1 historia',
            '10 kommentarer',
            '10 minuter gratis',
          ],
          steps: ['Gör en budget innan du handlar i år.'],
        ),
        isFalse,
      );
    });

    test('a method header reaches past "Steg 1" and the oven', () {
      const step = 'Blanda smör och mjöl till en smulig deg.';

      expect(
        holds(
          'Gör så här\nSteg 1\nSätt ugnen på 200 grader.\nSteg 2\n$step',
          steps: [step],
        ),
        isTrue,
      );
    });

    test('cooking steps under a method header are a recipe', () {
      const step =
          'Vispa ihop ägg och mjölk i en stor bunke tills det är slätt.';

      expect(holds('Gör så här\n\n$step', steps: [step]), isTrue);
      expect(holds('Nyheter\n\n$step', steps: [step]), isFalse);
      expect(
        holds(
          'Gör så här\nTa kontakt med din bank om du blivit lurad av någon.',
          steps: ['Ta kontakt med din bank om du blivit lurad av någon.'],
        ),
        isFalse,
      );
    });
  });

  test('a date, a byline and the head of a table are page text', () {
    const page = [
      'Publicerad',
      '19 november 2026',
      'Av Britta Ek',
      'Ingrediens Mängd',
    ];

    expect(_pageText([...page, ..._recipe]), containsAll(page));
  });

  test('the age of a comment and an empty box are page text', () {
    const page = [
      '10 years ago',
      '1 month ago',
      'för 3 år sedan',
      'för en vecka sedan',
      'Tips!',
      'Just nu finns det inga tips för detta recept',
    ];

    expect(_pageText([...page, ..._recipe]), containsAll(page));
  });

  test('a blogger who asks to be followed and a cookie box are page text', () {
    const page = [
      'Följ mig då gärna på Instagram',
      'Vill du se mer vegogott från mig?',
      'Godkänn alla',
      'Nödvändiga',
    ];

    expect(_pageText([...page, ..._recipe]), containsAll(page));
  });

  test('links that skip the menu and words about scripts are page text', () {
    const page = [
      'Gå direkt till textinnehållet',
      'Hoppa till huvudinnehåll',
      'Javascript är avstängt',
      'Advertisement',
    ];

    expect(_pageText([...page, ..._recipe]), containsAll(page));
  });

  test('rows that look like a date or a byline stay', () {
    const rows = [
      '2 maj',
      '1 mars',
      'Av smör 50 g',
      'Av vetemjöl',
      'Av Arla grädde',
      'Lax från Norge',
      '2 dagar gammalt bröd',
      '1 vecka gammal surdeg',
    ];

    expect(
      _pageText([..._recipe.take(1), ...rows, ..._recipe.skip(1)]),
      isEmpty,
    );
  });

  test('how long a cookie lasts counts no food', () {
    expect(PageTextRows.countsFood('2 years'), isFalse);
    expect(PageTextRows.countsFood('30 minutes'), isFalse);
    expect(PageTextRows.countsFood('2 pumpernickel'), isTrue);
  });
}
