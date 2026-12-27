// Every food a wish refuses is kept out or asked about by name (BUT-2750).
// "Ägg-fritt" and the eggs of "ägg- och nötallergi" used to be neither.
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/widgets/menu/allergy_doubt_dialog.dart';
import 'package:flutter_test/flutter_test.dart';

ParsedMenuRequest _parse(String wish, {bool readsWeeks = false}) =>
    MenuConstraintParser.parse(
      wish,
      CodeLexiconProvider.lexicon,
      readsWeeks: readsWeeks,
      readsLeftovers: readsWeeks,
      readsParties: readsWeeks,
    );

Set<String> _avoided(ParsedMenuRequest r) => {
  ...r.globalAllergenAvoid,
  for (final slot in r.slotRequests)
    for (final dish in slot.subRequests) ...dish.allergenFree,
};

/// Whether [food] is kept out or named in a question.
bool _isCovered(ParsedMenuRequest r, String food, String allergen) =>
    _avoided(r).contains(allergen) ||
    r.globalExcludedTags.contains(food) ||
    r.trace.allergyDoubts.any(
      (d) => d.phrase.contains(food) || d.suggestedAllergen == allergen,
    );

void main() {
  test('the two wishes of the ticket', () {
    for (final readsWeeks in [false, true]) {
      final soy = _parse('soyfritt i 2 veckor pls', readsWeeks: readsWeeks);
      expect(_avoided(soy), {'soja'});

      final banned = _parse(
        'räkor o musslor o kräftor är bannlysta här hemma (allergi)',
        readsWeeks: readsWeeks,
      );
      expect(
        {
          for (final d in banned.trace.allergyDoubts)
            d.phrase: d.suggestedAllergen,
        },
        containsPair('räkor', 'kräftdjur'),
      );
      expect(_isCovered(banned, 'musslor', 'blötdjur'), isTrue);
      expect(_isCovered(banned, 'kräftor', '-'), isTrue);
    }
  });

  test('an ending after a hyphen belongs to the food before it', () {
    const wishes = {
      'ägg-fritt': {'ägg'},
      'mjölk-fri vecka': {'mjölk'},
      'soja–fritt på fredag': {'soja'},
      'lupin-fria luncher': {'lupin'},
      'selleri- fritt tack': {'selleri'},
      'senap-allergi': {'senap'},
      'laktos-intolerans': {'laktos'},
      'gluten-free': {'gluten'},
      'ägg-fritt och fisk-fritt': {'ägg', 'fisk'},
    };
    for (final MapEntry(key: wish, value: allergens) in wishes.entries) {
      expect(_avoided(_parse(wish)), allergens, reason: wish);
    }
  });

  test('other spellings of an allergen are read as it', () {
    const wishes = {
      'soyafritt': 'soja',
      'soyfria middagar': 'soja',
      'ingen soya tack': 'soja',
      'soyallergi': 'soja',
      'svaveldioxidfritt': 'sulfiter',
      'utan svavel': 'sulfiter',
      'glutenfree': 'gluten',
      'coeliaki': 'gluten',
    };
    for (final MapEntry(key: wish, value: allergen) in wishes.entries) {
      expect(_avoided(_parse(wish)), {allergen}, reason: wish);
    }
  });

  test('"o" and "å" go on with the list as "och" does', () {
    for (final wish in [
      'utan ägg o räkor',
      'allergisk mot ägg å räkor',
      'tål varken ägg o räkor',
    ]) {
      expect(_avoided(_parse(wish)), {'ägg', 'kräftdjur'}, reason: wish);
    }
  });

  group('every food in a refused list is kept out or asked about', () {
    const pairs = [
      (('räkor', 'kräftdjur'), ('musslor', 'blötdjur')),
      (('ägg', 'ägg'), ('fisk', 'fisk')),
      (('soja', 'soja'), ('räkor', 'kräftdjur')),
      (('nötter', 'nötter'), ('mjölk', 'mjölk')),
      (('mandel', 'trädnötter'), ('sesam', 'sesam')),
      (('skaldjur', 'skaldjur'), ('selleri', 'selleri')),
    ];
    for (final form in [
      'A och B är bannlysta',
      'A, B är förbjudna',
      'A o B (allergi)',
      'A, B: allergi',
      'A/B allergi',
      'allergi: A, B',
      'allergier A och B',
      'A, B, vi är allergiska',
      'sonen är allergisk, A och B',
      'bannlyst: A, B',
      'bannlyst är A och B',
      'utan A/B',
      'A och B funkar inte',
      'A och B tål jag ej',
      'A tål vi inte, B tål vi inte heller',
      'A- och B-allergi',
      'A och B-allergi',
      'B-allergi och A',
      'A- och B-fritt',
      'A-, B-fritt',
      'A/B-fritt',
      'A-fritt o B-fritt',
      'A fritt o B fritt',
      '5 middagar, A och B är bannlysta',
      'A är förbjudet, B också',
      'A är bannlysta, B med',
      'A är förbjudet och B också',
      'A är förbjudet. B också',
      'A är förbjudet, B likaså',
      'A är förbjudet, samma med B',
      'A är förbjudet, samma sak gäller B',
      'A är förbjudet, även B',
      'A är förbjudet och även B',
      'A är förbjudet, det gäller B med',
      'A är förbjudet, precis som B',
      'A är förbjudet och så B',
      'A är förbjudet, B',
      'A går bort, B med, och pasta på fredag',
      'A-allergi, samma med B',
      'inga A. B också',
    ]) {
      test(form, () {
        for (final ((a, inA), (b, inB)) in pairs) {
          final wish = form.replaceAll('A', a).replaceAll('B', b);
          final read = _parse(wish);
          expect(_isCovered(read, a, inA), isTrue, reason: '$a in "$wish"');
          expect(_isCovered(read, b, inB), isTrue, reason: '$b in "$wish"');
        }
      });
    }
  });

  test('the foods before the "-fri" word that ends a list are asked about', () {
    const wishes = {
      'ägg och nötfritt': ['ägg'],
      'fisk, ägg och nötfritt': ['fisk', 'ägg'],
      'fisk och nötfritt': ['fisk'],
      'räkor och glutenfritt': ['räkor'],
      'nötfritt, räkor': ['räkor'],
      'nötfritt och räkor': ['räkor'],
      '5 nötfria middagar, räkor': ['räkor'],
      'lax, gluten-free': ['lax'],
      'fisk, nötallergi': ['fisk'],
      'nötallergi, fisk': ['fisk'],
      'fisk, ägg och nötfritt 5 middagar': ['fisk', 'ägg'],
      'laktosfritt ägg och nötfritt': ['ägg'],
      'middagar ägg och nötfria': ['ägg'],
      'ägg och fiskfritt': ['ägg'],
      'ägg samt nötfritt': ['ägg'],
      'ägg, nötfritt': ['ägg'],
      'ägg och helt nötfritt': ['ägg'],
      'fisk, ägg och nöt fritt': ['fisk', 'ägg'],
      'räkor och musselfritt': ['räkor'],
      'fisk och nötfria middagar': ['fisk'],
      'vecka med ägg- och nötfri mat': ['ägg'],
      'pollen- och nötfritt': ['pollen'],
      'egg- and nut-free': ['egg'],
      'egg and nut-free': ['egg'],
      'egg, nut and gluten free': ['egg', 'nut'],
      'soy- and gluten-free': ['soy'],
    };
    for (final MapEntry(key: wish, value: foods) in wishes.entries) {
      final doubts = _parse(wish).trace.allergyDoubts;
      for (final food in foods) {
        expect(
          doubts.expand((d) => d.phrase.split(' ')),
          contains(food),
          reason: '$food in "$wish"',
        );
      }
    }
    final egg = _parse('egg- and nut-free').trace.allergyDoubts.last;
    expect(egg.suggestedAllergen, 'ägg');
  });

  test('"glutenfree" is kept out and not asked about too', () {
    for (final wish in ['glutenfree', 'gluten-free', '5 glutenfree middagar']) {
      final read = _parse(wish);
      expect(_avoided(read), {'gluten'}, reason: wish);
      expect(read.trace.allergyDoubts, isEmpty, reason: wish);
    }
  });

  test('a food no list knows is asked about before "fritt" and "free"', () {
    for (final wish in [
      'socker fritt',
      'gelatin fritt på fredag',
      'baljväxt fritt',
      'soy free',
      'fisk free',
      'nut free',
      'laxfree',
      'no soy',
      'vi har laxförbud',
      'laxkänslig',
    ]) {
      expect(_parse(wish).trace.allergyDoubts, isNotEmpty, reason: wish);
    }
  });

  test('a food of any kind is asked about beside one that is banned', () {
    final doubts = _parse('kiwi och äpple är förbjudet').trace.allergyDoubts;
    expect(doubts.map((d) => d.phrase), ['äpple är förbjudet', 'kiwi']);
  });

  test('one food and its allergy word are one question, and a yes ends it', () {
    for (final wish in [
      'nötter allergi',
      'nötter (allergi)',
      'nötter har vi allergi mot',
      'nötter tål hon inte',
    ]) {
      final doubt = _parse(wish).trace.allergyDoubts.single;
      expect(doubt.suggestedAllergen, 'nötter', reason: wish);
      final answered = _parse(rewriteWishForAllergen(wish, doubt));
      expect(answered.globalAllergenAvoid, {'nötter'}, reason: wish);
      expect(answered.trace.allergyDoubts, isEmpty, reason: wish);
    }
  });

  test('a question about one food does not hide another of its allergen', () {
    final doubts = _parse('allergi: räkor, hummer').trace.allergyDoubts;
    expect(doubts.map((d) => d.phrase), ['räkor', 'hummer', 'allergi']);
  });

  test('an "och" after a no is no food to leave out', () {
    for (final wish in [
      'utan ägg, och nötfritt',
      'utan ägg, och nötter',
      'utan ägg, eller nötter',
    ]) {
      final read = _parse(wish);
      expect(read.globalAllergenAvoid, {'ägg', 'nötter'}, reason: wish);
      expect(read.globalExcludedTags, isEmpty, reason: wish);
      expect(read.trace.allergyDoubts, isEmpty, reason: wish);
    }
  });

  test('a wish for the food keeps nothing out and asks nothing', () {
    for (final wish in [
      'räkor på fredag',
      'pasta med räkor',
      'räkor och ris',
      'räkor o ris',
      'gärna musslor och pasta',
      'lax och räkor på lördag',
      'fisk o grönsaker',
      'ägg och potatis',
      'wok med soya',
      '2 middagar med lax o 3 med kyckling',
    ]) {
      final read = _parse(wish);
      expect(_avoided(read), isEmpty, reason: wish);
      expect(read.globalExcludedTags, isEmpty, reason: wish);
      expect(read.trace.allergyDoubts, isEmpty, reason: wish);
    }
    final weeks = _parse('räkor i 2 veckor', readsWeeks: true);
    expect(weeks.trace.allergyDoubts, isEmpty);
  });

  test('a wish beside an allergy to something else is no question', () {
    for (final wish in [
      'räkor med ris och glutenfritt',
      'pasta med räkor och glutenfritt',
      'räkor på fredag, nötfritt',
      'nötfritt, räkor på fredag',
      'glutenfritt, räkor med ris',
      'nötfritt, gärna räkor',
      'gärna ägg, nötfritt',
      'utan nötter, gärna räkor också',
      'selleriallergi, räkor på fredag',
      'utan lök men med räkor',
      'räkor, inte musslor',
      'ingen fisk, fiskrätt på fredag',
    ]) {
      expect(_parse(wish).trace.allergyDoubts, isEmpty, reason: wish);
    }
  });

  test('after a ban, a food with a wish of its own is no question', () {
    for (final wish in [
      'fisk är bannlyst, räkor på fredag',
      'fisk är bannlyst, vi vill gärna ha räkor också',
    ]) {
      final doubt = _parse(wish).trace.allergyDoubts.single;
      expect(doubt.phrase, 'fisk är bannlyst', reason: wish);
    }
  });

  test('"fri" and "fritt" about something else than food ask nothing', () {
    for (final wish in [
      'fritt val på fredag',
      'välj fritt bland recepten',
      'vi är fria på fredag',
      'fredag är fri',
      'fria händer',
      'helt fritt',
      'pommes frit och biff',
      'stress fri vecka',
      'en fri dag',
    ]) {
      expect(_parse(wish).trace.allergyDoubts, isEmpty, reason: wish);
    }
  });
}
