/// Plan rule 17 (BUT-2488): a food is served apart only when the recipe shows
/// that it is cooked by itself. Unsure is no.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/cooking/divisible_dish.dart';

import '../../../infrastructure/factories/recipe_factory.dart';

bool _apart(
  String row,
  List<String> steps, {
  String title = 'Middag',
  List<String> more = const ['salt'],
}) => DivisibleDish.canServeApart(
  RecipeFactory.build(
    id: 'r',
    title: title,
    ingredients: [row, ...more],
  ).copyWith(instructions: steps),
  0,
);

void main() {
  test('a food fried by itself and served beside is apart', () {
    expect(
      _apart('500 g kycklingfilé', [
        'Koka riset.',
        'Stek kycklingen i olja tills den är genomstekt.',
        'Rör ihop gräddfil, majonnäs och salt i en skål.',
        'Servera kycklingen tillsammans med riset och såsen.',
      ]),
      isTrue,
    );
  });

  test('a side boiled by itself is apart', () {
    expect(
      _apart('3 dl couscous', [
        'Tillaga couscous enligt anvisning på förpackningen.',
        'Servera med couscous.',
      ]),
      isTrue,
    );
  });

  test('a dish that is one pot is never apart, whatever its steps say', () {
    for (final title in [
      'Köttfärssås',
      'Kycklinggryta',
      'Lökosoppa',
      'Potatisgratäng',
      'Lasagne',
    ]) {
      expect(
        _apart('500 g kycklingfilé', ['Stek kycklingen.'], title: title),
        isFalse,
        reason: title,
      );
    }
  });

  test('a food that goes into the rest is not apart', () {
    for (final steps in [
      ['Stek kycklingen.', 'Blanda allt i en skål.'],
      ['Stek kycklingen.', 'Rör ner den i såsen.'],
      ['Stek kycklingen.', 'Häll på grädden och låt sjuda.'],
      ['Lägg kycklingen i marinaden.', 'Stek den.'],
      ['Gör marinaden.', 'Stek kycklingen.'],
      ['Rör ihop kycklingen med majonnäs i en skål.'],
      ['Stek kycklingen.', 'Tillsätt resten av ingredienserna.'],
    ]) {
      expect(_apart('500 g kycklingfilé', steps), isFalse, reason: '$steps');
    }
  });

  test('a food worked into others is not apart', () {
    for (final row in [
      '500 g blandfärs',
      '50 g smör',
      '2 dl grädde',
      '3 dl mjölk',
    ]) {
      expect(_apart(row, ['Stek det.', 'Servera.']), isFalse, reason: row);
    }
  });

  test('a recipe that does not name the food says nothing', () {
    expect(_apart('500 g kycklingfilé', ['Laga maten.']), isFalse);
    expect(_apart('500 g kycklingfilé', const []), isFalse);
  });
}
