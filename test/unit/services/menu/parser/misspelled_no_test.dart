// A no with a slip, or a short one, beside a food people are allergic to must
// stop the week's wish with a question. "4 middagar nä nötter" used to make a
// menu that could hold nuts (BUT-2703).
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/services/search/typed_wish.dart';
import 'package:butlery/widgets/menu/allergy_doubt_dialog.dart';
import 'package:flutter_test/flutter_test.dart';

final _lexicon = CodeLexiconProvider.lexicon;

ParsedMenuRequest _parse(String wish) =>
    MenuConstraintParser.parse(wish, _lexicon);

bool _asks(String wish) => _parse(wish).trace.allergyDoubts.isNotEmpty;

bool _isSafe(String wish) {
  final read = _parse(wish);
  return read.trace.allergyDoubts.isNotEmpty ||
      read.globalAllergenAvoid.isNotEmpty ||
      read.globalExcludedTags.isNotEmpty ||
      read.slotRequests
          .expand((slot) => slot.subRequests)
          .any((dish) => dish.allergenFree.isNotEmpty);
}

void main() {
  const wishes = [
    '4 middagar NEJ MAT',
    '4 middagar, NEJ MAT',
    'NEJ MAT 4 middagar',
    'NEJ MAT, 4 middagar',
    'NEJ MAT',
    '4 snabba middagar NEJ MAT',
    '4 middagar MAT NEJ',
  ];
  const slips = [
    'nä', 'nää', 'näe', 'na', 'ne', 'naj', 'no', 'fy', 'ut', 'nå', 'ehj', //
    'itne', 'int', 'ine', 'ina', 'igna', 'inag', 'ingna', 'inge', 'ignet',
    'uttan', 'utn', 'utna', 'uten', 'aldri', 'slpp', 'undivk', 'skipa',
  ];
  // These are words of their own, so they are a no only before the food.
  const slipsBeforeFood = ['igen', 'jä', 'hä', 'nät', 'kippa', 'varen'];
  const foods = ['nötter', 'räkor', 'lax', 'ost', 'ägg', 'vetemjöl', 'tofu'];

  for (final no in [...slips, ...slipsBeforeFood]) {
    test('"$no" beside a food is never passed over', () {
      final missed = [
        for (final wish in wishes)
          if (!wish.endsWith('MAT NEJ') || slips.contains(no))
            for (final food in foods)
              if (wish.replaceAll('NEJ', no).replaceAll('MAT', food)
                  case final typed when !_isSafe(typed))
                typed,
      ];
      expect(missed, isEmpty);
    });
  }

  test('"nä" beside every allergen the menu knows is asked about', () {
    final nouns = _lexicon.of(LexiconCategory.allergenNounStems).keys;
    expect(nouns, isNotEmpty);
    expect([
      for (final noun in nouns)
        if (!_asks('4 middagar nä $noun')) noun,
    ], isEmpty);
  });

  test('the question names the no with its food and suggests the allergen', () {
    for (final (wish, phrase) in const [
      ('4 middagar nä nötter', 'nä nötter'),
      ('nä nötter 4 middagar', 'nä nötter'),
      ('4 middagar uttan nötter', 'uttan nötter'),
      ('4 middagar fy för nötter', 'fy för nötter'),
    ]) {
      final doubt = _parse(wish).trace.allergyDoubts.single;
      expect(doubt.phrase, phrase, reason: wish);
      expect(doubt.suggestedAllergen, 'nötter', reason: wish);
    }
  });

  test('a yes to the question keeps the allergen out and asks no more', () {
    for (final wish in [
      '4 middagar nä nötter',
      'nä nötter 4 middagar',
      '4 middagar nä. nötter',
      '4 middagar nä,  nötter',
      '4 middagar nä - nötter',
      '4 middagar itne nötter',
    ]) {
      final answered = _parse(
        rewriteWishForAllergen(wish, _parse(wish).trace.allergyDoubts.single),
      );
      expect(answered.globalAllergenAvoid, {'nötter'}, reason: wish);
      expect(answered.trace.allergyDoubts, isEmpty, reason: wish);
    }
  });

  test('both foods are asked about, and a slip in the food as well', () {
    for (final wish in [
      '4 middagar nä nötter och räkor',
      '4 middagar nä nötter nä räkor',
    ]) {
      final asked = _parse(
        wish,
      ).trace.allergyDoubts.map((d) => d.phrase).join(' ');
      expect(asked, allOf(contains('nötter'), contains('räkor')), reason: wish);
    }
    expect(_asks('4 middagar nä nöter'), isTrue);
    expect(_asks('4 middagar nä kyckling'), isTrue);
  });

  test('a no before a day is a new day only when one was named', () {
    for (final no in ['nej', 'nä', 'nää', 'näh', 'ne', 'naj']) {
      for (final food in [...foods, 'fsik', 'mjökl', 'kyckling', 'pasta']) {
        for (final wish in [
          '$food $no fredag',
          '4 middagar $food, $no fredag',
          '4 middagar $no fredag $food',
        ]) {
          expect(_asks(wish), isTrue, reason: wish);
        }
      }
    }
    for (final no in ['nej', 'nä']) {
      final moved = '4 middagar nötter på tisdag $no onsdag';
      expect(_asks(moved), isFalse, reason: moved);
    }
    expect(_asks('tisdag lax nej onsdag'), isFalse);
  });

  test('a no beside a food with a day after it is no change of day', () {
    for (final wish in [
      '4 middagar fsik nää till fredag',
      '4 middagar nötter fy fredag',
      '4 middagar lax ut fredag',
      '4 middagar räkor no fredag',
      'pasta på tisdag, nej onsdag, nötter fy fredag',
      'tisdag pasta, nötter nä fredag',
      'nötter på tisdag, nä onsdag',
      'tisdag kyckling ne fredag',
    ]) {
      expect(_asks(wish), isTrue, reason: wish);
    }
  });

  test('a no between two foods is asked about when only one is a risk', () {
    expect(_asks('4 middagar nötter fy pasta'), isTrue);
    expect(_asks('4 middagar nötter nä pasta'), isTrue);
  });

  test('an ordinary wish for the food is not asked about', () {
    for (final food in [...foods, 'fisk', 'mjölk', 'kyckling']) {
      for (final wish in [
        '4 middagar med $food',
        '4 middagar $food',
        '4 middagar, gärna med $food',
        '4 middagar med 12 $food',
        'vi har 12 $food hemma, 4 middagar',
        '4 middagar med $food igen',
        '4 middagar igen, gärna $food',
        'mycket $food, 4 middagar',
        'hej, 4 middagar med $food',
        'nu $food, 4 middagar',
        '4 middagar med massor av $food',
        '4 middagar på max 30 min med $food',
        'vi äter ute på fredag, 4 middagar med $food',
      ]) {
        expect(_asks(wish), isFalse, reason: wish);
      }
    }
    expect(_asks('4 middagar räkor på tisdag nä onsdag'), isFalse);
  });

  test('a number or a short word before the food is no no in a search', () {
    for (final wish in ['12 ägg', 'recept med 10 räkor', 'in lax i ugnen']) {
      expect(TypedWish.read(wish, _lexicon).unclear, isNull, reason: wish);
    }
  });

  test('a no that looks like another word is asked about in a search too', () {
    for (final wish in ['igen nötter', 'jä räkor']) {
      expect(TypedWish.read(wish, _lexicon).unclear, isNotNull, reason: wish);
    }
  });
}
