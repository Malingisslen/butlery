/// Which step a swap is written under (BUT-2488): a swap is never left unsaid.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/cooking/shown_swaps.dart';

ShownSwap _swap(String original, String name) => ShownSwap(
  index: 0,
  name: name,
  row: name,
  original: original,
  originalRow: original,
);

void main() {
  bool named(String food, String step) => ShownSwaps.inSteps(
    [step],
    [_swap(food, 'x')],
  ).bySteps.single.isNotEmpty;

  test('finds the food however the step writes it', () {
    for (final (food, step) in [
      ('kycklingfilé', 'Skär kycklingen i bitar.'),
      ('kycklingfiléer', 'Bryn filéerna.'),
      ('vispgrädde', 'Häll i grädden.'),
      ('vetemjöl', 'Rör ner mjölet.'),
      ('gul lök', 'Fräs löken mjuk.'),
      ('smör', 'Stek i smör.'),
      ('nötfärs', 'Tillsätt färsen.'),
      ('morötter', 'Skala morötterna.'),
      ('räkor', 'Vänd ner räkorna.'),
      ('laxfilé', 'Lägg laxfiléerna i en form.'),
    ]) {
      expect(named(food, step), isTrue, reason: '$food: $step');
    }
  });

  test('does not take cooking words or other foods for it', () {
    for (final (food, step) in [
      ('stekfläsk', 'Stek på hög värme.'),
      ('vispgrädde', 'Vispa äggen.'),
      ('kokosmjölk', 'Koka riset.'),
      ('vetemjöl', 'Häll i mjölken.'),
      ('smör', 'Skär upp smörgåsarna.'),
    ]) {
      expect(named(food, step), isFalse, reason: '$food: $step');
    }
  });

  test('a swap no step names is handed back to stand above them', () {
    final cream = _swap('grädde', 'havregrädde');
    final cheese = _swap('ost', 'vegansk ost');
    final said = ShownSwaps.inSteps(
      ['Koka upp grädden.', 'Servera.'],
      [cream, cheese],
    );
    expect(said.bySteps, [
      [cream],
      isEmpty,
    ]);
    expect(said.unplaced, [cheese]);
  });
}
