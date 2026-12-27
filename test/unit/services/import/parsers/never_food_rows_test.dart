/// Only a line that can never be food leaves an ingredient list by its words
/// alone (BUT-2697): what leaves is never read by the allergen check.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/constants/known_ingredients.dart';
import 'package:butlery/services/import/parsers/line_role.dart';
import 'package:butlery/services/import/parsers/never_food_rows.dart';
import 'package:butlery/services/import/parsers/recipe_section_detector.dart';

void main() {
  test('matches the whole line, in any case and with a colon', () {
    for (final line in [
      'Dekoration',
      ' TILL SERVERING ',
      'Garnering:',
      'cocotteformar',
      'Bakplåtspapper',
    ]) {
      expect(NeverFoodRows.matches(line), isTrue, reason: line);
    }
  });

  test('a line that is or may hold food is not matched', () {
    for (final line in [
      '',
      'Dekorationssocker',
      'dekoration, strössel',
      'Garnering: räkor',
      'Till servering: vitlöksbröd',
      'potatismos, till servering',
      'Tillbehörssallad',
      'Krustader',
      'Pesto',
      'Sås',
      'Deg',
      'Fyllning',
      'Topping',
      'Råg:',
      'Formar',
      'Grillspett',
      'Glasspinnar',
      '4 portioner ris',
    ]) {
      expect(NeverFoodRows.matches(line), isFalse, reason: line);
    }
  });

  test('no word on the list is a food the app knows', () {
    const words = {...NeverFoodRows.headings, ...NeverFoodRows.utensils};
    expect(words.intersection(KnownIngredients.all), isEmpty);
  });

  test('a heading groups the rows below it, a utensil does not', () {
    for (final heading in NeverFoodRows.headings) {
      expect(LineRoles.of(heading).kind, LineRoleKind.heading, reason: heading);
    }
    for (final utensil in NeverFoodRows.utensils) {
      expect(
        LineRoles.of(utensil).kind,
        LineRoleKind.undecided,
        reason: utensil,
      );
      expect(RecipeSectionDetector.isGarbage(utensil), isTrue, reason: utensil);
    }
  });

  test('a label says what the recipe is, and never names a food', () {
    for (final line in [
      'Glutenfri',
      'LAKTOSFRITT',
      'Vegansk',
      'Glutenfri, laktosfri',
      'Vegetariskt | Glutenfritt',
      'Dessert',
    ]) {
      expect(NeverFoodRows.isLabel(line), isTrue, reason: line);
    }
    for (final line in [
      '',
      'Glutenfri pasta',
      'Laktosfri mjölk',
      'Vegansk majonnäs',
      'Glutenfri, mjölk',
      'Dessertost',
      'Dessertchoklad',
      'Valfri',
      'Mjölk',
      'Oatly',
    ]) {
      expect(NeverFoodRows.isLabel(line), isFalse, reason: line);
    }
    expect(NeverFoodRows.meals.intersection(KnownIngredients.all), isEmpty);
  });

  test('an English pan is a utensil, and food with "pan" in it is not', () {
    for (final line in ['Pyrex 26cm Sautepan', 'Frying pan', 'saucepan']) {
      expect(NeverFoodRows.isUtensil(line), isTrue, reason: line);
    }
    for (final line in [
      'Pan',
      'Pan de cristal',
      '200 ml milk, warmed in a saucepan',
      '2 eggs fried in a frying pan',
      'butter saucepan',
      '1 marzipan',
      'Pan drippings',
    ]) {
      expect(NeverFoodRows.isUtensil(line), isFalse, reason: line);
    }
  });
}
