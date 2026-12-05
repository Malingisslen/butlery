// Which references in an imported recipe become a missing part, which a
// related recipe, and which nothing (BUT-2518/2519 del 5). When in doubt a
// reference is a part: a needless "ej kontrollerat" costs one tap, a missed
// part could read "fri från".

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/page_reference_classifier.dart';
import 'package:butlery/services/import/page_reference_cleaner.dart';

RecipeIngredient _row(
  String raw, {
  String? name,
  String? unit,
  String? section,
}) => RecipeIngredient(
  amount: null,
  unit: unit,
  name: name ?? raw,
  raw: raw,
  section: section,
);

Recipe _recipe({
  String title = 'Rätt',
  List<RecipeIngredient> rows = const [],
  List<String>? lines,
  List<String> steps = const ['Blanda.'],
}) => Recipe(
  core: RecipeCore(
    id: 'r',
    title: title,
    description: '',
    mealType: 'Middag',
    ingredients: lines ?? [for (final r in rows) r.raw],
    structuredIngredients: lines == null ? rows : null,
    instructions: steps,
  ),
  type: RecipeType.personal,
);

PageReferenceClassification _classify(Recipe recipe) =>
    PageReferenceClassifier.classify(
      recipe,
      PageReferenceCleaner.clean(recipe),
    );

void main() {
  group('ingredient rows', () {
    test('a row with a page reference is a part', () {
      final c = _classify(
        _recipe(
          rows: [
            _row(
              '1 sats vaniljkräm, sidan 90',
              name: 'vaniljkräm',
              unit: 'sats',
            ),
            _row('4 ägg', name: 'ägg'),
          ],
        ),
      );
      expect(c.bakeIn, ['Vaniljkräm']);
      expect(c.related, isEmpty);
    });

    test('"1 sats vaniljkräm" without a page number is a part', () {
      final c = _classify(
        _recipe(
          rows: [_row('1 sats vaniljkräm', name: 'vaniljkräm', unit: 'sats')],
        ),
      );
      expect(c.bakeIn, ['Vaniljkräm']);
    });

    test('"sats" anywhere but as the unit is not a part', () {
      final c = _classify(
        _recipe(
          rows: [_row('2 dl socker, en hel sats', name: 'socker', unit: 'dl')],
        ),
      );
      expect(c.bakeIn, isEmpty);
    });

    test('a referenced row under Tillbehör is a related recipe', () {
      final c = _classify(
        _recipe(
          rows: [
            _row(
              'pressgurka, sidan 40',
              name: 'pressgurka',
              section: 'Tillbehör',
            ),
          ],
        ),
      );
      expect(c.bakeIn, isEmpty);
      expect(c.related, ['Pressgurka']);
    });

    test('a row that says "till servering" is a related recipe', () {
      final c = _classify(
        _recipe(
          rows: [
            _row('ratatouille till servering, se s. 10', name: 'ratatouille'),
          ],
        ),
      );
      expect(c.related, ['Ratatouille']);
    });

    test('without structured rows the heading is unknown, so it is a part', () {
      final c = _classify(_recipe(lines: ['pressgurka, sidan 40']));
      expect(c.bakeIn, ['Pressgurka']);
      expect(c.related, isEmpty);
    });

    group('a reference that names nothing is still a part', () {
      for (final raw in [
        'Se sidan 90',
        'Recept på sidan 90',
        '(se sidan 90)',
        '(sidan 90)',
      ]) {
        test('"$raw" under a heading is named after the heading', () {
          final c = _classify(
            _recipe(rows: [_row(raw, section: 'Fyllning')]),
          );
          expect(c.bakeIn, ['Fyllning']);
          expect(c.related, isEmpty);
        });

        test('"$raw" without a heading is "Del som saknas"', () {
          final c = _classify(_recipe(rows: [_row(raw)]));
          expect(c.bakeIn, [PageReferenceClassifier.unnamedPart]);
        });
      }

      test('a step that only points at a page is a part', () {
        for (final step in ['Se sidan 90.', '(se sidan 90)', '(sidan 90)']) {
          expect(_classify(_recipe(steps: [step])).bakeIn, [
            PageReferenceClassifier.unnamedPart,
          ], reason: step);
        }
      });

      test('a nameless side-dish row is a part, not related', () {
        final c = _classify(
          _recipe(rows: [_row('Se sidan 90', section: 'Tillbehör')]),
        );
        expect(c.bakeIn, ['Tillbehör']);
        expect(c.related, isEmpty);
      });
    });

    test('the name loses its amount, "eller …" and what follows a comma', () {
      final c = _classify(
        _recipe(
          rows: [
            _row(
              '400 g mandelmassa, färdigköpt eller hemgjord, se sidan 86',
              name: 'mandelmassa, färdigköpt eller hemgjord',
              unit: 'g',
            ),
          ],
        ),
      );
      expect(c.bakeIn, ['Mandelmassa']);
    });
  });

  group('steps', () {
    test('"Gör krämen till fyllningen, se sidan 90" is a part', () {
      final c = _classify(
        _recipe(
          rows: [_row('4 ägg', name: 'ägg')],
          steps: ['Gör krämen till fyllningen, se sidan 90.'],
        ),
      );
      expect(c.bakeIn, hasLength(1));
      expect(c.related, isEmpty);
    });

    test('"Följ receptet till pot au feu" without a page is a part', () {
      final c = _classify(
        _recipe(
          rows: [_row('2 msk ättika', name: 'ättika')],
          steps: [
            'Följ receptet till Pot au feu, men uteslut selleri och timjan.',
          ],
        ),
      );
      expect(c.bakeIn, ['Pot au feu']);
    });

    test('"Servera … med X" is a related recipe', () {
      const step =
          'Servera fisken med nykokt potatis och gärna en god sås, t.ex. '
          'grön sås eller kryddgårdssåsen på sidan 77.';
      final c = _classify(_recipe(steps: [step]));
      expect(c.bakeIn, isEmpty);
      expect(c.related, ['Grön sås']);
    });

    test('"passar bra till" and "se också" are related recipes', () {
      final c = _classify(
        _recipe(
          steps: [
            'Eller med cous-cous-gryn (se s. 38) som passar bra till grytor.',
            'Se också receptet på den gröna lasagnen på sidan 37.',
          ],
        ),
      );
      expect(c.bakeIn, isEmpty);
      expect(c.related, containsAll(['Cous-cous-gryn', 'Gröna lasagnen']));
    });

    test('a serving phrase in another clause leaves the part a part', () {
      final c = _classify(
        _recipe(steps: ['Bred nougaten (se sidan 87) och servera med grädde.']),
      );
      expect(c.bakeIn, ['Nougat']);
      expect(c.related, isEmpty);
    });

    test('"och" with a new verb ends the serving clause', () {
      final c = _classify(
        _recipe(steps: ['Servera med grädde och bred nougaten, se sidan 87.']),
      );
      expect(c.bakeIn, hasLength(1));
      expect(c.related, isEmpty);
    });

    test('a reference in brackets starts its own clause', () {
      final c = _classify(
        _recipe(
          steps: [
            'Servera kakan med grädde (pensla först med nougaten, se sidan 87).',
          ],
        ),
      );
      expect(c.bakeIn, hasLength(1));
      expect(c.related, isEmpty);
    });

    test('a name not found word for word is judged on itself alone', () {
      const step =
          'Servera med grädde. '
          'Blanda smör (se s. 4) och vaniljkräm, se sidan 90.';
      final c = _classify(
        _recipe(
          rows: [_row('100 g smör', name: 'smör')],
          steps: [step],
        ),
      );
      expect(c.bakeIn, ['Smör och vaniljkräm']);
      expect(c.related, isEmpty);
    });

    test('"eller täck med" stays in the serving clause', () {
      const step =
          'Servera kakan ogarnerad eller med vispad grädde och bär eller '
          'täck med citronglasyr, sidan 85.';
      final c = _classify(_recipe(steps: [step]));
      expect(c.bakeIn, isEmpty);
      expect(c.related, ['Citronglasyr']);
    });

    test('"se också" inside the reference\'s own brackets is related', () {
      const step =
          'Nässlor är också fina i en vanlig grönsakssoppa eller som ensam '
          'grönsaksrätt i stället för spenat eller mangold (se också '
          'receptet på den gröna lasagnen på sidan 37).';
      final c = _classify(_recipe(steps: [step]));
      expect(c.bakeIn, isEmpty);
      expect(c.related, ['Gröna lasagnen']);
    });

    test('the title never covers a step\'s reference', () {
      final c = _classify(
        _recipe(
          title: 'Bullar med vaniljkräm',
          rows: [_row('4 dl mjöl', name: 'mjöl')],
          steps: ['Fyll med vaniljkrämen, sidan 90.'],
        ),
      );
      expect(c.bakeIn, ['Vaniljkräm']);
    });

    test('"servera kakan fylld med" is not a serving phrase', () {
      final c = _classify(
        _recipe(steps: ['Servera kakan fylld med vaniljkrämen (se sidan 90).']),
      );
      expect(c.bakeIn, ['Vaniljkräm']);
      expect(c.related, isEmpty);
    });

    test('more than two words between "servera" and "med" is no phrase', () {
      final c = _classify(
        _recipe(steps: ['Servera tårtan på ett fat med vaniljkräm, sidan 90.']),
      );
      expect(c.bakeIn, ['Vaniljkräm']);
      expect(c.related, isEmpty);
    });

    test('two words between "servera" and "med" still serve', () {
      final c = _classify(
        _recipe(steps: ['Servera fisken gärna med ratatouille, se sidan 10.']),
      );
      expect(c.bakeIn, isEmpty);
      expect(c.related, ['Ratatouille']);
    });

    test('"enligt receptet" is not part of the name, and gives one part', () {
      Recipe withStep(String step) => _recipe(steps: [step]);
      expect(
        _classify(
          withStep('Gör fyllningen enligt receptet på sidan 87.'),
        ).bakeIn,
        ['Fyllning'],
      );
      expect(
        _classify(withStep('Gör fyllningen enligt receptet, sidan 87.')).bakeIn,
        ['Fyllning'],
      );
    });

    test('a step on a food already among the ingredients names no part', () {
      final c = _classify(
        _recipe(
          rows: [_row('2 dl nötter', name: 'nötter')],
          steps: ['Rosta nötterna, sidan 87, rostade nötter smakar mer.'],
        ),
      );
      expect(c.bakeIn, isEmpty);
      expect(c.related, isEmpty);
    });

    test('an ingredient that only contains the word does not cover it', () {
      final c = _classify(
        _recipe(
          rows: [_row('100 g hela hasselnötskärnor', name: 'hasselnötskärnor')],
          steps: ['Rosta nötterna, sidan 87.'],
        ),
      );
      expect(c.bakeIn, ['Nötter']);
    });

    test('"ost" is not covered by "rostad", but is by "ost"', () {
      Recipe withRow(String row) => _recipe(
        rows: [_row(row)],
        steps: ['Tillsätt osten, sidan 12.'],
      );
      expect(_classify(withRow('1 dl rostad lök')).bakeIn, ['Ost']);
      expect(_classify(withRow('100 g ost')).bakeIn, isEmpty);
    });

    test('only the last word counts: "smör och vaniljkräm" is a part', () {
      final c = _classify(
        _recipe(
          rows: [_row('100 g smör', name: 'smör')],
          steps: ['Blanda smör och vaniljkräm, se sidan 90.'],
        ),
      );
      expect(c.bakeIn, ['Smör och vaniljkräm']);
    });

    test('two foods joined by "och" are a part even when the last is in', () {
      final c = _classify(
        _recipe(
          rows: [_row('100 g smör', name: 'smör')],
          steps: ['Vispa vaniljkräm och smör, sidan 90.'],
        ),
      );
      expect(c.bakeIn, hasLength(1));
    });

    test('a food before "med" makes the step a part', () {
      final c = _classify(
        _recipe(
          rows: [_row('100 g smör', name: 'smör')],
          steps: ['Toppa vaniljkrämen med smör, sidan 90.'],
        ),
      );
      expect(c.bakeIn, hasLength(1));
    });

    test('a longer name never matches a shorter ingredient', () {
      final c = _classify(
        _recipe(
          rows: [_row('100 g smör', name: 'smör')],
          steps: ['Gör smörkrämen, sidan 92.'],
        ),
      );
      expect(c.bakeIn, ['Smörkräm']);
    });

    test('the step\'s verb is not part of the name', () {
      final c = _classify(
        _recipe(steps: ['Gör i ordning nougaten, sid 87.']),
      );
      expect(c.bakeIn, ['Nougat']);
    });

    test('a picture reference is nothing', () {
      final c = _classify(_recipe(steps: ['Bild på sidan 3.', 'Blanda.']));
      expect(c.bakeIn, isEmpty);
      expect(c.related, isEmpty);
    });

    test('the same name twice is one part, and a part wins over related', () {
      final c = _classify(
        _recipe(
          rows: [
            _row(
              '1 sats vaniljkräm, sidan 90',
              name: 'vaniljkräm',
              unit: 'sats',
            ),
          ],
          steps: ['Servera med vaniljkräm, sidan 90.'],
        ),
      );
      expect(c.bakeIn, ['Vaniljkräm']);
      expect(c.related, isEmpty);
    });
  });

  group('normalizeName', () {
    test('trims, drops trailing punctuation and capitalises', () {
      expect(
        PageReferenceClassifier.normalizeName(' vaniljkräm. '),
        'Vaniljkräm',
      );
    });

    test('caps at 60 characters', () {
      expect(
        PageReferenceClassifier.normalizeName('a' * 80).length,
        PageReferenceClassifier.maxNameLength,
      );
    });

    test('a bare pointer word is no name', () {
      expect(PageReferenceClassifier.normalizeName('Receptet'), '');
    });
  });
}
