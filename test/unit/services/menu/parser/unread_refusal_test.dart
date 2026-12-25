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

  test('a no in a part of its own suggests its allergen beside a dish', () {
    const suggested = {
      'pasta på fredag, nä fisk': 'fisk',
      'pasta på fredag, no ägg': 'ägg',
      'pasta, soppa, nä fisk': 'fisk',
    };
    suggested.forEach((wish, allergen) {
      final doubt = parse(wish).trace.allergyDoubts.single;
      expect(doubt.suggestedAllergen, allergen, reason: wish);
    });
  });

  test('"varav" beside a no still asks about the food', () {
    const food = {
      '4 middagar varav nä nötter': 'nötter',
      '4 middagar varav ägg utgår': 'ägg',
      '4 middagar varav nä fisk': 'fisk',
      '4 middagar varav noll fisk': 'fisk',
      'pasta varav nä kött och mjölk': 'mjölk',
      'pasta, varav kyckling, nä gluten och fisk': 'fisk',
    };
    food.forEach((wish, named) {
      final r = parse(wish);
      expect(
        r.trace.allergyDoubts.map((d) => d.phrase).join(' '),
        contains(named),
        reason: wish,
      );
    });
  });

  test('a no that may reach another food suggests nothing', () {
    for (final wish in [
      'pasta och fisk ger utslag',
      'pasta, fisk ger utslag',
      'lax på fredag, nä fisk',
      'soppa med räkor, nä fisk',
      'nä fisk, pasta på fredag',
      'nä räkor, nä fisk',
      'pasta på fredag nä fisk',
      'pasta, nä fisk, kyckling på tisdag',
    ]) {
      final doubts = parse(wish).trace.allergyDoubts;
      expect(doubts, isNotEmpty, reason: wish);
      expect(
        doubts.map((d) => d.suggestedAllergen),
        everyElement(isNull),
        reason: wish,
      );
    }
  });

  test('everyday words that together say no stop the wish (BUT-2666)', () {
    for (final wish in [
      'räkor bara för pappa',
      '3 middagar, räkor bara för pappa',
      'bara pappa äter räkor',
      'vad som helst men räkor',
      'räkor kan du ta',
      'kiwi svider',
      '3 middagar, kiwi svider',
      'banan ger blåsor',
      'jag blir röd av tomat',
      'kyckling bara för pappa',
      'svamp mår jag inte bra av',
      'räkor inte gott',
      'räkor, inte mums',
      'fisk aldrig underbart',
      'räkor hatar mamma',
      'räkor slipper pappa gärna',
      'räkor ej puré',
      'räkor aldrig endast',
      'kyckling hatar mamma',
      'räkor vi passar ikväll',
      'räkor, jag passar idag',
      'jag passar på räkorna',
      'räkorna vi passar på',
      'nötter vi passar idag',
      'räkor passar vi på idag',
      'räkor passar på',
      'nötter passar alla vuxna',
      'räkor passar barnen dåligt',
      'räkor passar bäst för vuxna',
      'räkor passar ikväll',
      'räkor passar idag',
      'räkor passar i kväll',
      'räkor passar i dag',
      'jag passar på löken',
      'räkor passar alla utom mig',
      'räkor passar alla förutom oss',
      'alla rätter men räkor',
      'räkor doftar',
      'sur mage av räkor',
      'tofu kliar',
      'räkor inte bollar',
      'räkor inte lår',
      'räkor till alla utom mig',
      'lax till alla förutom mamma',
      'broccoli gasar',
      'räkor när barnen är hos sin pappa',
      'fisk när pappa är borta',
      // Only an opinion is read as a wish for the food.
      'räkor som inte är säkra',
      // Two noes are not read as one.
      'utan nötter tål vi inte',
    ]) {
      expect(asks(wish), isTrue, reason: wish);
    }
    for (final wish in [
      'kyckling, inget krångel',
      'kyckling inte friterad',
      'fiskpinnar när barnen är hemma',
      'kyckling kokar vi på tisdag',
      'mamma är borta på fredag, 3 middagar med fisk',
    ]) {
      expect(asks(wish), isFalse, reason: wish);
    }
  });

  test('"utan räkor" keeps out the allergen, not only the word', () {
    const allergens = {
      'utan räkor': 'kräftdjur',
      '3 middagar, inga scampi': 'kräftdjur',
      'räkor nej tack': 'kräftdjur',
      'utan lök och musslor': 'blötdjur',
      'skippa cashewnötter': 'trädnötter',
      'utan vetemjöl': 'gluten',
    };
    allergens.forEach((wish, allergen) {
      final read = parse(wish);
      expect(read.globalAllergenAvoid, {allergen}, reason: wish);
      expect(read.globalExcludedTags, isNotEmpty, reason: wish);
      expect(
        read.trace.understood.map((e) => e.category),
        contains(TraceCategory.allergen),
        reason: wish,
      );
      expect(asks(wish), isFalse, reason: wish);
    });
    // A dish made of it, or a food that is no allergen, is left out by name.
    for (final wish in ['utan mandelkaka', 'utan lax', 'utan köttfärs']) {
      expect(parse(wish).globalAllergenAvoid, isEmpty, reason: wish);
      expect(parse(wish).globalExcludedTags, isNotEmpty, reason: wish);
    }
  });

  test('a no after the food is read as one before it (BUT-2666)', () {
    const allergens = {
      'nötter vill vi inte ha': 'nötter',
      'nötter tål vi inte': 'nötter',
      '3 middagar, fisk äter vi inte': 'fisk',
      'inte fisk igen': 'fisk',
    };
    allergens.forEach((wish, allergen) {
      expect(parse(wish).globalAllergenAvoid, {allergen}, reason: wish);
      expect(asks(wish), isFalse, reason: wish);
    });
    // Leaving out the word alone would let the rest of the allergen through.
    for (final wish in [
      'jordnötssmör tål vi inte',
      'jordnötssås äter vi inte',
      'räkröra tål vi inte',
      'sushi tål vi inte',
      'tahini tål vi inte',
      'halloumi äter vi inte',
      'kefir vill jag ej ha',
      'glass tål vi inte',
      'tzatziki tål vi inte',
      'bearnaise tål vi inte',
      'hummus tål vi inte',
      'kaviar tål vi inte',
      'ansjovis tål vi inte',
      'pasta tål vi inte',
      '5 middagar, bröd tål vi inte',
      'bulgur tål vi inte',
      'couscous äter vi inte',
      'nudlar tål vi inte',
      'pannkakor tål vi inte',
      'nötter och tahini tål vi inte',
    ]) {
      expect(asks(wish), isTrue, reason: wish);
    }
    // What stands before the comma may be refused as well.
    for (final wish in [
      'laxpasta, lök tål vi inte',
      'sushi, lök tål vi inte',
      'tofu, lök tål vi inte',
      'räkor tål vi inte, jordnötssmör',
      'nötter tål vi inte, tahini',
    ]) {
      expect(asks(wish), isTrue, reason: wish);
    }
    expect(asks('räkor, ägg vill vi inte ha'), isTrue);
    expect(parse('ägg och nötter tål vi inte').globalAllergenAvoid, {
      'ägg',
      'nötter',
    });
  });

  test('a plain wish for the week is not asked about', () {
    for (final wish in [
      'fisk som inte är torr',
      '3 middagar, lax som inte är för dyr',
      'ägg mums',
      'lax passar på fredag',
      'lax passar oss',
      'räkor bara på fredag',
      'utan nötter pasta',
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

  // BUT-2679: the menu was made with the food in it, and nothing was said.
  test('a slip in the no or in the food is asked about', () {
    for (final wish in [
      '5 middagar utan mjökl',
      '5 middagar utan ätg',
      '5 middagar utan fsik',
      '5 middagar utan osja',
      '5 middagar utan rämor',
      '5 middagar utan mande',
      '5 middagar utan jordnötssmår',
      '5 middagar utan jätteräkar',
      '5 middagar utan hummär',
      '5 middagar utannötter',
      '5 middagar utanvägg',
      '5 middagar glutefnritt',
      '5 middagar, nöatllergi',
      '5 middagar tan räkor',
      '5 middagar ite fisk',
      '5 middagar unga nötter',
      '5 middagar tan mjökl',
      '5 middagar utan ägg och glutefnritt',
      'inte för mycket ätg',
      '5 middagar ite fsik',
      '5 middagar utn mjökl',
      '5 middagar ite några nötter',
      '5 middagar tan lök och räkor',
      'ite kyckling och nötter',
    ]) {
      expect(asks(wish), isTrue, reason: wish);
    }
  });

  test('the question names the allergen only when the slip has one', () {
    String? suggested(String wish) =>
        parse(wish).trace.allergyDoubts.single.suggestedAllergen;
    expect(suggested('5 middagar utan mjökl'), 'mjölk');
    expect(suggested('5 middagar utanvägg'), 'ägg');
    expect(suggested('mjöklfritt'), 'mjölk');
    expect(suggested('5 middagar utan rämor'), isNull);
    expect(suggested('sohja ger mig besvär'), 'soja');
    expect(suggested('utan ägg och glutefnritt'), 'gluten');
  });

  test('a yes to a misspelled food keeps its allergen out', () {
    for (final wish in ['vi tål utan mjölk', '5 middagar, utan mjölk']) {
      expect(parse(wish).globalAllergenAvoid, contains('mjölk'), reason: wish);
    }
  });

  test('two misspelled foods in one no are both asked about', () {
    for (final word in ['fsik', 'ätg']) {
      final doubts = parse(
        '$word och sohja ger mig besvär',
      ).trace.allergyDoubts;
      expect(doubts.map((d) => d.phrase), contains(word));
      expect(doubts.map((d) => d.phrase).join(), contains('sohja'));
    }
  });

  // A yes puts "utan soja" in place of the whole phrase, the nuts with it.
  test('no allergen is guessed for a phrase that names another food', () {
    for (final wish in [
      '5 middagar, nötter ger sohja utslag',
      '5 middagar, mjölk ger sohja utslag',
      'räkor och sohja ger mig besvär',
      'fsik och sohja ger mig besvär',
    ]) {
      final doubts = parse(wish).trace.allergyDoubts;
      expect(doubts, isNotEmpty, reason: wish);
      expect(
        doubts.map((d) => d.suggestedAllergen),
        isNot(contains('soja')),
        reason: wish,
      );
    }
  });

  test('an ordinary word after a no is not asked about', () {
    for (final wish in [
      '5 middagar utan kål',
      '5 middagar utan lök',
      '5 middagar utan kola',
      '5 middagar utan stress',
      '5 middagar utan ris',
    ]) {
      expect(asks(wish), isFalse, reason: wish);
    }
  });

  test('a misspelled food in a sentence that may refuse it is asked about', () {
    for (final wish in [
      'jprdnötter är förbjudet hos oss',
      'sohja ger mig besvär',
      'inga mjölkprodukretr',
      '5 middagar utanbötter',
    ]) {
      expect(asks(wish), isTrue, reason: wish);
    }
    for (final wish in [
      '5 middagar, gärna laxx',
      '5 middagar utan äggplanta',
      'ingen smörgåstårta',
    ]) {
      expect(asks(wish), isFalse, reason: wish);
    }
  });
}
