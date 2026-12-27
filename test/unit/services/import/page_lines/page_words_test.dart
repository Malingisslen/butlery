/// The page's own words for what the AI pointed at (BUT-2609): never a word
/// the page does not have, never another amount.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/import/page_lines/page_words.dart';

void main() {
  group('of', () {
    for (final (quote, line, found) in [
      ('2 ägg', 'Ta 2 ägg och 3 dl mjölk', '2 ägg'),
      ('3 DL Mjölk', 'Ta 2 ägg och 3 dl  mjölk', '3 dl  mjölk'),
      ('1 dl ris', 'Koka 1 dl av det torra riset', '1 dl av det torra riset'),
      ('2 eggs', 'Beat 1 egg', null),
      ('2 onions', 'Chop 2 large onions finely', '2 large onions'),
      // Another amount is another ingredient.
      ('5 dl mjölk', 'Värm 2,5 dl mjölk', null),
      ('5 dl mjölk', 'Värm 1/5 dl mjölk', null),
      // A piece of a word is another word.
      ('1 dl mjöl', '1 dl mjölk', null),
      ('smör', 'jordnötssmör', null),
      ('nötter', '2 dl russin', null),
      // What the page adds of the food comes along.
      (
        '12,5 g jäst',
        '12,5 g jäst (en kvarts bit), 5 dl vatten',
        '12,5 g jäst (en kvarts bit)',
      ),
      ('100 g smör', '100 g smör (eller olja)', '100 g smör (eller olja)'),
    ]) {
      test('"$quote" on "$line" is ${found ?? 'not there'}', () {
        expect(PageWords.of(quote, line), found);
      });
    }
  });

  group('foodAt', () {
    for (final (food, line, found) in [
      ('grädde', 'häll i 2 dl grädde och rör', '2 dl grädde'),
      ('grädde', 'häll i 2–3 dl grädde', '2–3 dl grädde'),
      ('smör', 'stek i smör', 'smör'),
      ('smör', '2 dl mjölk, smör', 'smör'),
      ('ägg', 'stek i smör', null),
    ]) {
      test('"$food" in "$line" is ${found ?? 'not there'}', () {
        expect(PageWords.foodAt(food, line), found);
      });
    }
  });
}
