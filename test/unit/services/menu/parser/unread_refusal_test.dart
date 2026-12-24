// A no the week's wish holds without a word the menu reads as a no. The menu
// used to be made anyway, with the food possibly in it (BUT-2652).
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  ParsedMenuRequest parse(String wish) =>
      MenuConstraintParser.parse(wish, CodeLexiconProvider.lexicon);

  bool asks(String wish) => parse(wish).trace.allergyDoubts.isNotEmpty;

  test('a no the parser cannot read stops the wish', () {
    for (final wish in [
      'räkor ger utslag',
      'räkor utgår',
      '3 middagar, räkor utgår',
      'räkor funkar inte',
      'räkor kliar',
      'räkor strunta i',
      'räkor, usch',
      'låt bli räkor',
      'sesam bränner i munnen',
      'jag dör av jordnötter',
      'mjölk gör mig gasig',
      'räkor får du själv äta',
      'tomat utgår',
      'kyckling utgår',
      'nötsjuka',
      'räkfobiker',
      'laktosfattig',
      'mjölkreducerad',
      'räktrauma',
      'nötdiet',
      'nejtack räkor',
      'aldri räkor',
      'inkte räkor',
      'uten räkor',
      'byt ut räkor',
    ]) {
      expect(asks(wish), isTrue, reason: wish);
    }
  });

  test('a word that is harmless in a week says no beside a food', () {
    for (final wish in [
      'räkor bort',
      'räkor borta',
      'räkorna åker bort',
      'nötter bort',
      'trött på räkor',
      'vi är så trötta på all fisk',
      'räkor är vi trötta på',
      'nog med räkor',
      'det blir nog med räkor',
      'nog av fisk',
      'sluta med räkor',
      'räkor sällan',
      'räkor mindre',
      'mindre räkor',
      'lite mindre fisk',
      'mindre stekta räkor',
      'mindre med räkor',
    ]) {
      expect(asks(wish), isTrue, reason: wish);
    }
  });

  test('a no the parser has cut away from the food is still asked about', () {
    for (final wish in [
      'hellre kyckling än räkor',
      'kyckling före räkor',
      'pasta istället för räkor på fredag',
      'byt fisk till kyckling',
      'ersätt fisken med kyckling',
      'räkor, kasta dem',
      'räkor, tröttnat',
      'räkor, det blir för mycket',
      'för mycket räkor',
      'räkor på måndag, det dör jag av',
      '0 räkor',
      'räkor under inga villkor',
    ]) {
      expect(asks(wish), isTrue, reason: wish);
    }
  });

  test('a no to "dem" is about the food said elsewhere', () {
    for (final wish in [
      'räkor, bort med dem',
      'räkor, ta bort dem',
      'räkor, utan dem',
      'räkor, skippa dem',
      'räkor. Ta bort dem.',
      'räkor (ta bort dem)',
      'räkor, vi skippar dem',
      'räkor, förutom dem',
      'räkor, nej till dem',
      'räkor, dem vill vi inte ha',
      'räkor, undvik sånt',
      'räkor, inga sådana',
      'räkor, ta bort allt',
      'räkor, ta bort maten',
      'fisk, skippa det',
      'fisk utan den',
      'nötter, ta bort dem',
      'mandel, fisk, ta bort bägge',
      '3 middagar, räkor, ta bort dem',
      'skippa det där med räkor',
      'räksoppa på fredag, ta bort den',
      'laxpasta på fredag, skippa den',
      'sushi på fredag, ta bort den',
    ]) {
      expect(asks(wish), isTrue, reason: wish);
    }
    // The food after the pronoun is left out by its own name.
    expect(
      parse('ta bort dem, räkor alltså').globalExcludedTags,
      contains('räkor'),
    );
    expect(asks('räkor på fredag, utan lök'), isFalse);
    expect(asks('utan nötter, ta bort dem'), isFalse);
  });

  test('a no in a clause of its own is about the food before it', () {
    for (final wish in [
      'räkor, nej',
      'nötter, nej',
      'fisk, nej',
      'räkor, nej, nej',
      'räkor, nej nej',
      'räkor. Nej.',
      'räkor; nej',
      'räkor - nej',
      'räkor\nnej',
      'räkor, 👎',
      'räkor, nix',
      'räkor, nope',
      'räkor, nä',
      'räkor, usch',
      'räkor, aldrig',
      'räkor, inte',
      'räkor, stopp',
      'räkor, skippa',
      'nej, räkor',
      'laxpasta, nej',
      'kyckling, nej',
      'kyckling, ta bort den',
      '3 middagar, räkor, nej',
      'räkor, nötter, nej',
      'räkor, nej, tacos på fredag',
      'räkor, nej onsdag',
      'räkor, nej, 3 middagar med tacos',
    ]) {
      expect(asks(wish), isTrue, reason: wish);
    }
    expect(parse('räkor, nej tack').globalExcludedTags, {'räkor'});
    for (final wish in [
      'räkor!!!',
      'räkor, ja tack',
      'räkor på tisdag, nej onsdag',
      '3 middagar med räkor, nej 4',
      'tacos, nej tack till räkor',
    ]) {
      expect(asks(wish), isFalse, reason: wish);
    }
  });

  test('a warning about the food is asked about', () {
    for (final wish in ['se upp med nötter', 'varning för nötter']) {
      expect(asks(wish), isTrue, reason: wish);
    }
  });

  test('a dish named after the food is asked about as the food is', () {
    for (final wish in [
      'laxpasta utgår',
      'torskgratäng kliar',
      'ostpaj utgår',
    ]) {
      expect(asks(wish), isTrue, reason: wish);
    }
    expect(asks('laxpasta på fredag'), isFalse);
  });

  test('another form of a word that may say no is asked about too', () {
    for (final wish in [
      'göra sig av med räkorna',
      'bli av med räkorna',
      'räkor vi passar',
      'räkor spar vi',
      'spar räkor till gästerna',
      'vi är mot räkor',
      'sjuk av räkor',
    ]) {
      expect(asks(wish), isTrue, reason: wish);
    }
    expect(asks('räkor passar bra på fredag'), isFalse);
  });

  test('a word that is not known is asked about wherever it stands', () {
    for (final wish in [
      'hatade räkor',
      'räkor på förbudslistan',
      'räkor till sjukhuset, tacos på fredag',
      'byt räkor mot tofu',
      'räkor kris',
      'räkor 👎',
      '3 middagar, 🚫 räkor',
    ]) {
      expect(asks(wish), isTrue, reason: wish);
    }
  });

  test('a no that lands on a person is about the food before it', () {
    for (final wish in [
      'gluten klarar inte sonen',
      'mjölk går inte ner',
      'fisk är inget för oss',
      'fisk är inte vår grej',
      'pappa äter räkor men inte jag',
    ]) {
      expect(asks(wish), isTrue, reason: wish);
    }
  });

  test('a misspelled food is no ingredient to leave out, so it is asked', () {
    for (final wish in [
      'utan räkkor',
      'utan mandlel',
      'utan glutin',
      'utan skalldjur',
    ]) {
      expect(asks(wish), isTrue, reason: wish);
    }
    expect(asks('utan räkor'), isFalse);
    expect(asks('utan lök'), isFalse);
  });

  test('what goes into a dish is asked about beside an allergy', () {
    for (final wish in [
      'smör, nötallergi',
      'grädde, nötallergi',
      'sojasås, nötallergi',
      'mjölkpulver, äggfritt',
      'jordnötsprodukter, äggallergi',
    ]) {
      expect(asks(wish), isTrue, reason: wish);
    }
    expect(asks('5 middagar utan nötter, gärna med grädde'), isFalse);
    expect(asks('pesto utan nötter'), isFalse);
  });

  test('a food by another name keeps the allergen out', () {
    const names = {
      'peanutsallergi': 'jordnötter',
      'utan peanuts': 'jordnötter',
      'utan trädnöt': 'trädnötter',
      'trädnötallergi': 'trädnötter',
      'mjölkpulverfritt': 'mjölk',
      'jordnötsproduktsfritt': 'jordnötter',
      'utan spannmålsprodukter': 'gluten',
    };
    names.forEach((wish, allergen) {
      expect(parse(wish).globalAllergenAvoid, {allergen}, reason: wish);
      expect(asks(wish), isFalse, reason: wish);
    });
  });

  test('"ta bort" is a no', () {
    expect(parse('ta bort räkor').globalExcludedTags, {'räkor'});
    expect(parse('ta bort nötter').globalAllergenAvoid, {'nötter'});
  });

  test('the question suggests the allergen when it is the only food', () {
    final doubt = parse('nötter ger utslag').trace.allergyDoubts.single;
    expect(doubt.suggestedAllergen, 'nötter');
    expect(
      parse('räkor ger utslag').trace.allergyDoubts.single.suggestedAllergen,
      isNull,
    );
  });

  test('a plain wish for the week is not asked about', () {
    for (final wish in [
      '5 middagar, fisk två gånger och en vegetarisk',
      'fisk på tisdag, kyckling på fredag och tacos på lördag',
      'en vecka med mycket fisk och skaldjur',
      '3 snabba middagar med ägg, resten vad som helst',
      'vi är trötta, något enkelt med räkor på fredag',
      'vi vill äta mer fisk och mindre kött',
      'räkor på fredag och inget krångel',
      'vi åker bort på fredag, fisk på torsdag',
      'fisk på fredag men inte lax',
      'vi får gäster på lördag, bjud på något lyxigt med hummer',
      'använd upp grädden och osten i kylen',
      'det finns lax i frysen',
      'fredagsmys med ostbricka',
      'fisk helst måndag, annars tisdag',
      '4 middagar, max 30 min, laxen ska ätas upp',
      'vi firar min mamma på lördag, hon älskar skaldjur',
      'byt tisdag till pasta, nej onsdag',
      'byt tisdag till räkor',
      'fisk på måndag, byt tisdag till pasta',
      'flytta fisken till torsdag',
      'ta bort fredag, fisk på torsdag',
      'äter ute på fredag, lax på lördag',
      'det blir nog fisk på fredag',
      'räkor istället för kött på fredag',
      'vi åker bort på fredag, räkor på lördag',
      'fyra dagar, billigt, gärna fisk en gång',
      'veckomeny för två vuxna och två barn, fisk minst en gång',
      'snabb lunch med ägg varje dag',
    ]) {
      expect(asks(wish), isFalse, reason: wish);
    }
  });
}
