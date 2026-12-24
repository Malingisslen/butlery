// A slip of the thumbs in a food someone must avoid is noticed, and an
// ordinary word beside such a food is left alone (BUT-2679).
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/search/risk_slip.dart';
import 'package:butlery/services/search/wish_text.dart';

void main() {
  final slip = RiskSlip(CodeLexiconProvider.lexicon);
  Set<String> near(String word) => slip.near(WishText.fold(word));

  test('a slip gives the food it is nearest to', () {
    for (final (typed, food) in const [
      ('mjökl', 'mjölk'),
      ('jmölk', 'mjölk'),
      ('ätg', 'ägg'),
      ('gäg', 'ägg'),
      ('fsik', 'fisk'),
      ('osja', 'soja'),
      ('glutne', 'gluten'),
      ('rkor', 'räkor'),
      ('rämor', 'räkor'),
      ('mande', 'mandel'),
      ('kötter', 'nötter'),
      ('jordnörtre', 'jordnötter'),
    ]) {
      expect(near(typed), contains(WishText.fold(food)), reason: typed);
    }
  });

  test('a food or a word of its own is no slip', () {
    for (final word in const [
      'mjölk', 'ägg', 'kål', 'lök', 'ris', 'ost', 'älg', 'kola', 'kakor', //
      'disk', 'max', 'nätter', 'lägg', 'länge', 'låt', 'tung', 'stress',
      'krångel', 'senare', 'måndag', 'grädda', 'socker',
    ]) {
      expect(near(word), isEmpty, reason: word);
    }
  });

  test('a no the space is missing after is found', () {
    for (final word in const [
      'utannötter', 'utanvägg', 'inteägg', 'ingabnötter', 'utanräkor', //
      'utannfisk',
    ]) {
      expect(slip.gluedNo(WishText.fold(word)), isNotNull, reason: word);
    }
    for (final word in const [
      'utanför',
      'ingefära',
      'interaktiv',
      'integral',
      'utantill',
      'intensiv',
    ]) {
      expect(slip.gluedNo(WishText.fold(word)), isNull, reason: word);
    }
  });

  test('an allergy word with a slip gives its allergen', () {
    for (final (word, allergen) in const [
      ('glutefnritt', 'gluten'),
      ('nöatllergi', 'nötter'),
      ('nötfriitt', 'nötter'),
      ('laktoisntolerant', 'laktos'),
    ]) {
      expect(slip.nearAllergyWord(WishText.fold(word)), allergen);
    }
    for (final word in const ['sockerfritt', 'fettfritt', 'stressfritt']) {
      expect(slip.nearAllergyWord(word), isNull, reason: word);
    }
  });

  test('an unknown word that begins with an allergen food gives the food', () {
    for (final (word, food) in const [
      ('sojabömor', 'soja'),
      ('mjölkprodukretr', 'mjolk'),
      ('jordnötsmörr', 'jordnot'),
    ]) {
      expect(slip.startOf(WishText.fold(word)), food);
    }
    for (final word in const [
      'äggplanta',
      'köttfärs',
      'nötfärs',
      'morot',
      'smörgåstårta',
    ]) {
      expect(slip.startOf(WishText.fold(word)), isNull, reason: word);
    }
  });
}
