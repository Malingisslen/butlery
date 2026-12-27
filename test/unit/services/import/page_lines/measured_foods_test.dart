/// Which foods a line of prose gives an amount for (BUT-2609).
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/import/page_lines/measured_foods.dart';

void main() {
  for (final (line, foods) in [
    ('Till 4 portioner behöver du 1 dl jordnötter', ['1 dl jordnötter']),
    ('Ta 2 dl mjölk och 3 ägg till smeten', ['2 dl mjölk', '3 ägg']),
    ('Häll i 1½ dl hackad mandel.', ['1½ dl hackad mandel']),
    ('Använd 2-3 msk smör eller olja', ['2-3 msk smör eller olja']),
    ('Räkor, 200 g, som du skalar', ['200 g Räkor']),
    ('Rör i 1 msk. smör', ['1 msk. smör']),
    // "About" is no distance between a food and its amount, and "ca." ends no
    // sentence.
    ('Klicka pesto på dem, cirka 1 msk per styck.', ['1 msk pesto']),
    ('Klicka pesto på dem, ca. 1 msk per styck.', ['1 msk pesto']),
    ('Pesto på toppen, ungefär 1 msk.', ['1 msk Pesto']),
    ('Add pesto on top, about 1 tbsp each.', ['1 tbsp pesto']),
    ('Blanda med grädde (ca. 2 dl).', ['2 dl grädde']),
    ('Ca. 2 dl grädde', ['2 dl grädde']),
    ('Koka grädde. Häll på 2 dl.', <String>[]),
    ('Koka grädde i 10 min. Häll på 2 dl.', <String>[]),
    ('Strö över jordnötter, 1 dl max. Servera med ris.', ['1 dl jordnötter']),
    ('Add half a cup of milk', ['half a cup of milk']),
    ('Köp en liter grädde', ['en liter grädde']),
    ('Grädda i 25 minuter', <String>[]),
    ('För 6 personer, servera med ost', <String>[]),
    ('1.6.2 Gräddsås', <String>[]),
    ('En god sås med grädde', <String>[]),
    ('Forma bullar på 40 gram styck och lägg dem på en plåt', <String>[]),
    ('Rör ner 1 msk krydda', ['1 msk krydda']),
    ('Kaféet på 51 Ostgatan', <String>[]),
    ('Rör ner en näve jordnötter', ['en näve jordnötter']),
    ('Rosta några msk jordnötter', ['några msk jordnötter']),
    ('Strö över ett par msk sesamfrön', ['ett par msk sesamfrön']),
    ('Toppa med en rejäl klick smör', ['en rejäl klick smör']),
    ('Strö över näven nötter', ['näven nötter']),
    ('Stir in a few tbsp peanuts', ['a few tbsp peanuts']),
    ('Top with a small handful of almonds', ['a small handful of almonds']),
    (
      'Add a couple of tablespoons of butter',
      [
        'a couple of tablespoons of butter',
      ],
    ),
    // One amount said in two ways stays one amount.
    ('Hacka 1 burk (400 g) jordnötter', ['1 burk (400 g) jordnötter']),
    ('Rosta 1 dl (ca 50 g) mandel', ['1 dl (ca 50 g) mandel']),
    ('Häll av 2 burkar à 400 g kikärter', ['2 burkar à 400 g kikärter']),
    ('Rosta 1 dl mandel (ca 50 g)', ['1 dl mandel']),
    ('Blanda 2 dl mjölk (kall) och 1 dl fil', ['2 dl mjölk', '1 dl fil']),
  ]) {
    test('"$line": $foods', () => expect(MeasuredFoods.of(line), foods));
  }

  test('a row cut out of a line has no bracket on its own', () {
    for (final line in [
      'Häll i (2 dl grädde och 1 dl mjölk) under omrörning',
      '1 dl nötter (gärna 50 g mandel) hackas',
      'Smält 100 g smör (eller 1 dl olja) i en panna',
    ]) {
      for (final food in MeasuredFoods.of(line)) {
        expect(
          '('.allMatches(food).length,
          ')'.allMatches(food).length,
          reason: food,
        );
      }
    }
  });

  test('a measured phrase goes on to the next small word', () {
    String phrases(String line) =>
        MeasuredFoods.phrasesIn(line).map((p) => p.text).join(' | ');

    expect(phrases('Fold in 2 dl lemon sole and bake'), '2 dl lemon sole');
    expect(phrases('Rör ner 2 dl zhoug i smeten'), '2 dl zhoug');
    expect(
      phrases('Mix 1 cup of ghee with 2 tbsp miso'),
      '1 cup of ghee | 2 tbsp miso',
    );
    expect(phrases('Ta 40 g per bulle och 2 dl av degen'), isEmpty);
    expect(phrases('Forma till 12 st bullar'), isEmpty);
  });

  test('a bare count can be left out', () {
    expect(MeasuredFoods.of('8 ägg, 2 dl mjölk', unitsOnly: true), [
      '2 dl mjölk',
    ]);
  });
}
