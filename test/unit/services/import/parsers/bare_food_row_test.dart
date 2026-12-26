import 'package:butlery/services/import/parsers/bare_food_row.dart';
import 'package:butlery/services/import/parsers/never_food_rows.dart';
import 'package:butlery/services/import/parsers/page_text_rows.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('food with only what a row says of it is a bare food row', () {
    for (final line in [
      'räkor',
      '- Räkor',
      'Räkor (skalade)',
      'Lite räkor',
      'ev. räkor',
      'Hackade nötter',
      'räkor, 200 g',
      '1-2 räkor',
      'Räkor att toppa med',
      'Stekta räkor till garnering',
      'mjölk så det räcker',
      'Garnering: räkor',
      'Valfritt: hackade nötter',
      '(räkor)',
      'räkor och hallon',
    ]) {
      expect(BareFoodRow.matches(line), isTrue, reason: line);
    }
  });

  test('a dish, a statement, a step or a page line is not', () {
    for (final line in [
      '',
      'Stekt lax',
      'Krämig räkpasta med dill',
      'Allergener: mjölk',
      'Skala räkorna',
      'Passar till fisk',
      'Facebook',
      'Logga in',
    ]) {
      expect(BareFoodRow.matches(line), isFalse, reason: line);
    }
  });

  test('a long run of one sign is judged quickly and drops no food', () {
    final run = ' ' * 20000;
    expect(BareFoodRow.matches('räkor$run(skalade)'), isTrue);
    final clock = Stopwatch()..start();
    for (final sign in [
      ' ',
      '1',
      '1,',
      '.',
      '!',
      '(',
      '()',
      '/',
      'a',
      'och ',
    ]) {
      final line = 'räkor ${sign * (20000 ~/ sign.length)}x';
      BareFoodRow.matches(line);
      BareFoodRow.opensOnFood(line);
      NeverFoodRows.isLabel(line);
      PageTextRows.isLongRow(line);
    }
    expect(clock.elapsedMilliseconds, lessThan(1500));
  });
}
