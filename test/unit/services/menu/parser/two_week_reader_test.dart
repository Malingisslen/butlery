import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/services/menu/week_wishes.dart';
import 'package:butlery/services/search/typed_wish.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final lexicon = CodeLexiconProvider.lexicon;

  ParsedMenuRequest read(String wish, {bool readsWeeks = true}) =>
      MenuConstraintParser.parse(wish, lexicon, readsWeeks: readsWeeks);

  int dinnersIn(ParsedMenuRequest wish) => [
    for (final slot in wish.slotRequests)
      if (slot.mealType == 'middag') slot.totalCount,
  ].fold(0, (a, b) => a + b);

  /// All a wish is read as, without the words that name its weeks.
  String tell(ParsedMenuRequest r) => [
    for (final s in r.slotRequests)
      for (final c in s.subRequests)
        [
          s.mealType, c.count, c.requiredTags, c.dietaryFree, //
          c.allergenFree, c.excludedTags,
        ],
    for (final p in r.dayPins) '${p.weekdayIndex} ${p.constraint.requiredTags}',
    r.globalAllergenAvoid,
    r.globalDietaryRequire,
    r.globalExcludedTags,
    for (final d in r.trace.allergyDoubts) d.phrase,
    r.trace.notUnderstood,
  ].join('\n');

  group('two weeks are asked for with', () {
    for (final wish in [
      'två veckor',
      'meny för två veckor',
      'mat i två veckor',
      'mat för de närmaste två veckorna',
      'planera de två kommande veckorna',
      '2-veckorsmeny tack',
      'tvåveckorsmatsedel',
      'två vekcor',
      '2 vecor framåt',
      'tvp veckor',
      'tva veckor',
      'nästa två veckor',
      'fjorton dagar framåt',
      '10 dagar tack',
      'vecka 2-3',
      'v.2 och v.3',
      'vecka 52 till 1',
      'den här veckan och nästa',
      'denna och nästa vecka',
      'resten av veckan och hela nästa vecka',
      'julveckan och mellandagsveckan',
      'planera båda veckorna',
      'planera två veckor åt oss',
      'två veckomenyer',
      'en eller två veckor',
      'Jag orkar inte planera, två veckor tack',
      'Barnen är lediga i två veckor, gör en matsedel',
      'en vecka, nej två veckor',
      'En vecka räcker inte, ta två',
      'Vi är borta i helgen. Två veckor tack',
      'jag har fått i uppgift att planera två veckor',
      'två veckor, en vecka hemma och en vecka på landet',
    ]) {
      test(wish, () {
        final parsed = read(wish);
        expect(parsed.weeks, 2);
        expect(parsed.weeksAsked, isNull);
        expect(dinnersIn(parsed), 0, reason: 'a week is not a dish');
      });
    }
  });

  group('more than two weeks are two, and the number is kept', () {
    const asked = {
      'tre veckor': 3,
      'två till tre veckor': 3,
      'vecka 2-5': 4,
      'vecka 2, 3 och 4': 3,
      'en månad': 4,
      'månadsmeny': 4,
      'meny för hela månaden': 4,
      'några veckor framåt': 3,
      '28 dagar': 4,
    };
    asked.forEach((wish, weeks) {
      test(wish, () {
        expect(read(wish).weeks, 2);
        expect(read(wish).weeksAsked, weeks);
      });
    });
  });

  group('one week is filled for', () {
    for (final wish in [
      '',
      '5 middagar',
      'veckomeny',
      'en vecka',
      '7 dagar',
      '5 dagar',
      'varannan vecka fisk',
      'var tredje vecka soppa',
      'fisk två dagar i veckan',
      'inte samma rätt på två veckor',
      'inga upprepade rätter på två veckor',
      'gryta som räcker i två veckor',
      'matlådor som håller två veckor',
      'vi är borta i två veckor',
      'om två veckor kommer mormor',
      'inte två veckor, bara en',
      'de senaste två veckorna har vi ätit pasta',
      'soppa som vi åt för två veckor sedan',
      'två veckor tack, eller nej bara en',
      '3 vuxna 2 barn vecka 3',
      'vardagar nästa vecka',
      'två veckor har vi ätit pasta',
      'i två veckor åt vi bara soppa',
      'hur många rätter får plats i kylen, två veckor?',
      'går det att fylla tre veckor i appen?',
      'samma gryta två veckor i rad',
      'jag skrev två veckor, ändra till en vecka',
      'först tänkte jag två veckor, men ge mig en vecka med soppor',
    ]) {
      test(wish, () {
        expect(read(wish).weeks, 1);
        expect(read(wish).weeksAsked, isNull);
      });
    }
  });

  group('what stands beside the weeks is read as in a wish for one', () {
    const same = {
      'fisk på fredag, två veckor': 'fisk på fredag',
      'två veckor med 3 vegetariska middagar': '3 vegetariska middagar',
      '10 middagar på två veckor': '10 middagar',
      '10 middagar på två veckor varav 4 vegetariska':
          '10 middagar varav 4 vegetariska',
      'två veckor utan nötter': 'utan nötter',
      'två veckor utan nötter och mjölk': 'utan nötter och mjölk',
      'utan nötter i två veckor': 'utan nötter',
      'nötfritt i två veckor': 'nötfritt',
      'två vegetariska veckor': 'vegetariskt',
      'två veckor, 5 middagar per vecka': '5 middagar',
      'tacos på fredag i två veckor': 'tacos på fredag',
      'snabbt och två veckor': 'snabbt',
    };
    same.forEach((wish, alone) {
      test(wish, () {
        expect(read(wish).weeks, 2);
        expect(tell(read(wish)), tell(read(alone)));
      });
    });
  });

  group('a no stays on its food', () {
    const kept = {
      'utan nötter två veckor och mjölk': {'nötter'},
      'inga ägg två veckor tack': {'ägg'},
      'två veckor inget med ägg': {'ägg'},
      'min son tål inte mjölk. två veckor tack': {'mjölk'},
      'allergisk mot fisk två veckor': {'fisk'},
      'nötallergi, två veckor': {'nötter'},
    };
    kept.forEach((wish, allergens) {
      test(wish, () {
        final parsed = read(wish);
        expect(parsed.weeks, 2);
        expect(
          {
            ...parsed.globalAllergenAvoid,
            for (final d in parsed.trace.allergyDoubts) d.suggestedAllergen,
          },
          containsAll(allergens),
        );
        expect(dinnersIn(parsed), 0);
      });
    });
  });

  group('a word the reader does not know whole stays in the wish', () {
    for (final (wish, allergens, asked) in [
      ('tvåveckors-nötfritt', {'nötter'}, null),
      ('två veckors-nötallergi', {'nötter'}, null),
      ('14-dagars-glutenfritt', {'gluten'}, null),
      ('två veckorsmjölkfritt', <String>{}, 'veckorsmjölkfritt'),
      ('tvåveckorsmeny-nötfri', {'nötter'}, null),
      ('nötfri-2-veckorsmeny', {'nötter'}, null),
      ('mjölkfriveckan och nästa vecka', <String>{}, 'mjölkfriveckan'),
      ('nästa vecka och mjölkfriveckan', <String>{}, 'mjölkfriveckan'),
      ('vegoveckan och nästa vecka', <String>{}, null),
      ('vecka 42, 3 vegetariska middagar', <String>{}, null),
      ('v 42, 2 utan nötter', {'nötter'}, null),
      ('vecka 3, 4 med fisk', <String>{}, null),
      ('vecka 3 och 4 med fisk', <String>{}, null),
      ('vecka 42, 3-4 rätter', <String>{}, null),
      ('vecka 42, 3.', <String>{}, null),
      ('vecka 2-3 vegetariska middagar', <String>{}, null),
      ('5 rätter per vecka 2-3 med fisk', <String>{}, null),
      ('10 vegetariska dagar', <String>{}, null),
      ('3 middagarna veckorna', <String>{}, null),
    ]) {
      test(wish, () {
        final (on, off) = (read(wish), read(wish, readsWeeks: false));
        expect(on.weeks, 1);
        expect(tell(on), tell(off));
        expect(dinnersIn(on), dinnersIn(off));
        expect({
          ...on.globalAllergenAvoid,
          for (final d in on.trace.allergyDoubts) ?d.suggestedAllergen,
          for (final s in on.slotRequests)
            for (final c in s.subRequests) ...c.allergenFree,
        }, containsAll(allergens));
        if (asked != null) {
          expect(on.trace.allergyDoubts.single.phrase, contains(asked));
        }
      });
    }
  });

  test('a number that is not part of the range keeps its dishes', () {
    expect(read('4 - två veckor').weeks, 2);
    expect(read('4 - två veckor').weeksAsked, isNull);
    expect(read('1-2 veckor').weeks, 2);
  });

  test('weeks between two refused foods are not a food to refuse', () {
    for (final wish in [
      'utan nötter och två veckor och mjölk',
      'utan nötter och 14 dagar och mjölk',
      'utan nötter och tvåveckorsmeny och mjölk',
    ]) {
      final parsed = read(wish);
      expect(parsed.weeks, 2);
      expect(tell(parsed), tell(read('utan nötter och mjölk')), reason: wish);
    }
  });

  test('a wish for one week is read exactly as before', () {
    for (final wish in [
      '3 middagar, gärna fisk',
      'fisk på fredag utan nötter',
      'Snabt på fredga',
    ]) {
      final (on, off) = (read(wish), read(wish, readsWeeks: false));
      expect(on.rawPrompt, wish);
      expect(on.slotRequests.length, off.slotRequests.length);
      expect(on.dayPins.length, off.dayPins.length);
      expect(on.trace.notUnderstood, off.trace.notUnderstood);
      expect(on.trace.understood.length, off.trace.understood.length);
      expect(on.trace.slips.length, off.trace.slips.length);
    }
  });

  test('a wish for two weeks and a dish or two gets the other days too', () {
    expect(read('fisk på fredag, två veckor').fillsWeek, isTrue);
    expect(read('två veckor').onlyChangesTheWeek, isTrue);
    expect(read('två veckor med 3 middagar').fillsWeek, isFalse);
  });

  test('the words are told as understood, as they were typed', () {
    final parsed = read('Meny för två veckor');
    expect(parsed.rawPrompt, 'Meny för två veckor');
    expect(parsed.trace.understood.first.label, 'för två veckor');
    expect(parsed.trace.notUnderstood, isEmpty);
  });

  test('without the flag a wish asks for one week', () {
    expect(read('två veckor', readsWeeks: false).weeks, 1);
  });

  test(
    'a stored wish is read as the week was generated, without weeks',
    () async {
      const wishes = ['två nötfria veckor', 'två veckor utan nötter'];
      final stored = await WeekWishes.read(wishes, () async => lexicon);
      for (final (i, wish) in wishes.indexed) {
        expect(stored.requests[i].weeks, 1);
        expect(
          tell(stored.requests[i]),
          tell(read(wish, readsWeeks: false)),
        );
      }
      expect(
        stored.requests.first.globalAllergenAvoid,
        isEmpty,
        reason: 'a demand on the dishes, which needs a trusted FREE',
      );
    },
  );

  test('a search reads no weeks', () {
    expect(
      TypedWish.read('gryta för två veckor', lexicon).words,
      contains('veckor'),
    );
  });
}
