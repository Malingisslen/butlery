import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/import/page_lines/ordinary_step_words.dart';
import 'package:butlery/services/import/page_lines/slipped_food.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';

void main() {
  test('a misspelled word gives the food it is nearest to', () {
    for (final (typed, food) in const [
      ('mjökl', 'mjölk'),
      ('mozarella', 'mozzarella'),
      ('marscapone', 'mascarpone'),
      ('ragmjol', 'rågmjöl'),
      ('hummre', 'hummer'),
      ('shirmp', 'shrimp'),
      ('wheta', 'wheat'),
    ]) {
      expect(SlippedFood.meantBy(typed), contains(food), reason: typed);
    }
  });

  test('a misspelled form gives the food, and so does a right one that the '
      'food lists lack', () {
    for (final (typed, food) in const [
      ('mozarellan', 'mozzarella'),
      ('strömmingen', 'strömming'),
      ('scampin', 'scampi'),
      ('haddock', 'haddock'),
      ('vitvinet', 'vitvin'),
      ('sejen', 'sej'),
    ]) {
      expect(SlippedFood.meantBy(typed), contains(food), reason: typed);
    }
  });

  test(
    'a right form of another food is no slip: "lammfilén" is not "laxfilé"',
    () {
      for (final word in const [
        'lammfilén',
        'kycklingfiléerna',
        'palsternackan',
      ]) {
        expect(SlippedFood.meantBy(word), isEmpty, reason: word);
      }
    },
  );

  test('the slip may be in the first part of a compound', () {
    expect(SlippedFood.meantBy('mozarellaost'), isNotEmpty);
    expect(SlippedFood.meantBy('sojjabuljong'), contains('soja'));
  });

  test('a word of its own is no slip', () {
    for (final word in const [
      'heat', 'what', 'four', 'better', 'dish', 'kort', 'röd', 'tunna', //
      'grädda', 'goda', 'räknat', 'nästan', 'mjöl', 'mjölk', 'mozzarella',
      'potatis', 'servera', 'minuter', 'skrubbad', 'silat', 'wings', 'panera',
    ]) {
      expect(SlippedFood.meantBy(word), isEmpty, reason: word);
    }
  });

  test('a food of several words is known as a whole', () {
    expect(SlippedFood.meantBy('ancho'), isNotEmpty);
    expect(SlippedFood.namedIn('Rör ner ancho chili.'), isEmpty);
  });

  test('no excused word is a food the rule looks for, or a likely slip', () {
    expect(ordinaryStepWords.intersection(SlippedFood.names), isEmpty);
    for (final slip in const [
      'råka', 'raka', 'agg', 'öst', 'pawn', 'pawns', 'vette', 'skorpmjöl', //
      'jogurt', 'medvurst', 'nötmjölk', 'vetebröd', 'humrar',
      'pollack', 'makron', 'glassarna', 'strömningen',
    ]) {
      expect(ordinaryStepWords, isNot(contains(slip)), reason: slip);
    }
  });

  test('an excused word with a food in it is still read by the food lists', () {
    expect(PostFoodWords.isFood('mjöla'), isTrue);
  });
}
