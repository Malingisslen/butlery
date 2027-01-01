/// Step text run together with a recipe's list is no row of it (BUT-2609): the
/// search cuts a long line in pieces, and a piece that opens on a number and
/// holds a food word somewhere is not a measured food.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/import/page_lines/pointed_recipe.dart';
import 'package:butlery/services/import/page_lines/skipped_food_search.dart';
import 'package:butlery/services/llm/llm_models.dart';

List<String> _head = [
  'Vegetarisk pasta',
  'Ingredienser',
  '400 g pasta',
  '2 dl grädde',
  'Gör så här',
];

/// What the search would add for the page [_head] + [paragraph], with the
/// paragraph as line 5. [pointedAt] is how the AI pointed at it, if at all.
List<String> _asked(String paragraph, {PointedRow? pointedAt}) {
  final page = [..._head, paragraph];
  final reading = PointedReading.of(
    PointedRecipe(
      title: const [0],
      groups: [
        PointedGroup(1, [
          const PointedRow([2]),
          const PointedRow([3]),
          ?pointedAt,
        ]),
      ],
    ),
    page,
  );
  final search = SkippedFoodSearch(page, reading)..readPage();
  return [
    for (final rows in search.found.values)
      for (final r in rows) r.text,
  ];
}

void main() {
  group('a paragraph beside the list that nobody pointed at', () {
    const paragraph =
        'Värm ugnen, 125 grader. koka pastan enligt förpackningen, lägg '
        'tomaterna på en plåt och rosta dem i 20 minuter. Blanda 2 msk smör '
        'med pastan och servera med 1 dl riven parmesan över.';

    test('adds no row for the oven heat or the step after it', () {
      final rows = _asked(paragraph);
      expect(rows.where((r) => r.contains('125')), isEmpty, reason: '$rows');
      expect(rows.where((r) => r.contains('koka')), isEmpty, reason: '$rows');
    });

    test('still adds every food it measures, without the step after it', () {
      expect(
        _asked(paragraph),
        containsAll(['2 msk smör', '1 dl riven parmesan']),
      );
    });

    test('cuts a measured food off from the sentence that follows', () {
      final rows = _asked(
        'Rosta nötterna i ugnen, 2 dl hasselnötter. Blanda allt och servera '
        'med en klick crème fraîche som du har gjort kvällen före.',
      );
      expect(rows, contains('2 dl hasselnötter'), reason: '$rows');
      expect(rows.where((r) => r.contains('Blanda')), isEmpty, reason: '$rows');
    });

    test(
      'cuts a lowercase verb sentence after a dot ("1 dl riven parmesan. koka pastan")',
      () {
        final rows = _asked(
          'Värm ugnen, 125 grader. koka pastan och vänd ner 1 dl riven parmesan. '
          'koka pastan enligt förpackningen och servera med 1 msk. smör.',
        );
        expect(
          rows,
          containsAll(['1 dl riven parmesan', '1 msk. smör']),
          reason: '$rows',
        );
        expect(rows.where((r) => r.contains('koka')), isEmpty, reason: '$rows');
      },
    );
  });

  group('a paragraph the AI took a quoted row from', () {
    const paragraph =
        'Värm ugnen, 125 grader. koka pastan enligt förpackningen, lägg '
        'tomaterna på en plåt och rosta dem i 20 minuter. Blanda 2 msk smör '
        'med pastan och servera med 1 dl riven parmesan och ett ägg över.';
    final row = const PointedRow(
      [5],
      [
        PointedQuote('2 msk smör', [5]),
      ],
    );

    test('takes no cooking verb for a food', () {
      final rows = _asked(paragraph, pointedAt: row);
      expect(rows, isNot(contains('lägg')), reason: '$rows');
      expect(rows.where((r) => r.contains('125')), isEmpty, reason: '$rows');
    });

    test('still asks about the foods it left standing, measured or not', () {
      expect(
        _asked(paragraph, pointedAt: row),
        containsAll(['1 dl riven parmesan', 'ägg']),
      );
    });

    test('an egg named without an amount is still asked about', () {
      final rows = _asked(
        'Värm ugnen, 125 grader. Lägg pastan i formen, rör ihop med ägg och '
        'lägg på tomaterna. Blanda 2 msk smör med pastan och servera.',
        pointedAt: row,
      );
      expect(rows, contains('ägg'), reason: '$rows');
      expect(rows, isNot(contains('lägg')), reason: '$rows');
    });

    test(
      'rejects heat/time prefix before "lägg" and short-line "Lägg", keeps "20 minuter med ägg"',
      () {
        final longRows = _asked(
          'Värm ugnen till 125 grader och lägg tomaterna på en plåt, koka i '
          '20 minuter med ägg. Blanda 2 msk smör med pastan och servera.',
          pointedAt: row,
        );
        expect(
          longRows.where((r) => r.contains('lägg')),
          isEmpty,
          reason: '$longRows',
        );
        expect(
          longRows.where((r) => r.contains('ägg')),
          isNotEmpty,
          reason: '$longRows',
        );

        final shortRows = _asked(
          '2 msk smör. Lägg pastan i formen.',
          pointedAt: row,
        );
        expect(
          shortRows.where((r) => r.toLowerCase().contains('lägg')),
          isEmpty,
          reason: '$shortRows',
        );
      },
    );
  });

  group('a time, a heat or a size opens no row, but food does', () {
    test('"3 minitomater" is not 3 minutes', () {
      final rows = _asked(
        'Vänd ner 3 minitomater i såsen när pastan är klar, och servera '
        'direkt med riven ost över hela rätten på tallriken.',
      );
      expect(rows.join('|'), contains('3 minitomater'));
    });

    test('English heat and time inflections do not open a row', () {
      for (final phrase in [
        '20 minutes',
        '1 minute',
        '15 mins',
        '30 seconds',
        '15 secs',
        '350 degrees',
        '2 hrs',
      ]) {
        final rows = _asked(
          'Bake the pasta for $phrase until golden, then toss with olive oil '
          'and serve warm in bowls for everyone at the table.',
        );
        expect(rows, isEmpty, reason: '$phrase -> $rows');
      }
    });
  });
}
