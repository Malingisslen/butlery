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
      'mat 14 dgr',
      '14-dagsmeny tack',
      'gör dubbla veckor den här gången',
      'dubbla veckor, en för nu och en för sen',
      'en dubbelvecka tack',
      'matsedel för en halv månad',
      'en och en halv vecka',
      'veckomeny x 2',
      '2 x veckomeny',
      'veckomatsedel gånger två, tack',
      'både den här veckan och veckan därpå',
      'nästa vecka och den efter det',
      'denna vecka och den efterföljande',
      'en meny för den här veckan och en för nästa',
      'two weeks please',
      'next two weeks',
      'plan the next two weeks, no nuts',
      'this week and next week',
      'plan this and next week please',
      'next 14 days',
      'easy food, next ten days',
      'one of the kids has a nut allergy, two weeks please',
      'two weeks, no shellfish',
      'we need something quick for two weeks',
      'v 3 och 4',
      'v. 3 och 4 med mycket fisk',
      'veckan ut och nästa',
      'en plan som räcker 2 veckor',
      'matsedel som håller i två veckor',
      'menu for the next two weeks',
      'a fortnight',
      'jag orkar inte planera varje vecka så gör två på en gång',
      'planera varje vecka, gör två i ett svep',
      'jag orkar inte planera varje vecka, fixa 2',
      'Vecka 40 och 41',
      'Vecka 40 och 41 utan nötter',
      'Vecka 40 och 41 i rad',
      'week 40 and 41',
      'week 40 and 41 without nuts',
      'sist blev det en vecka, vi ville ha två',
      'två vecka tack',
      '2 vecka utan nötter',
      'två veckas meny',
      'tvåvecka',
      'inte bara en vecka utan två',
      'inte en vecka som vanligt utan två',
      'inte en utan två veckor',
      'inte bara denna vecka utan även nästa',
      'den här veckan men också nästa',
      'jul och nyårsveckan, båda två',
      'jul- och nyårsveckan',
      'sportlovet och veckan efter',
      'påskveckan och veckan före',
      'meny fram till julafton om två veckor',
      'om två veckor kommer gäster, fixa mat fram till dess',
      'maten ska räcka fram till lönen om två veckor',
      'mat som räcker i 14 dagar',
      'en vecka räcker inte, två behövs',
      'inte bara denna vecka, två veckor',
      'två veckor, bara vegetariskt',
      'två veckor, bara den här gången',
      'max 1200 kr för två veckor, utan nötter',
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
      'tre vecka': 3,
      'tjugoen dagar': 3,
      'tjugotvå dagar framåt': 4,
      'vecka 7, 8 och 9': 3,
      'v 7, 8 och 9 utan fisk': 3,
      'vecka 20, 21 och 22 med mycket grönt': 3,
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
      'en gryta som håller 2 veckor i kylen',
      'mat som håller två veckor',
      'we are going to spain for two weeks',
      'the lasagna keeps for two weeks',
      'this week only',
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
      '7d matplan',
      'om 14 d kommer mamma',
      'dubbla veckomenyn, vi är åtta',
      'dubbla veckans portioner',
      'inte dubbla veckor, bara en',
      'en halv månad kvar till lön',
      'veckomeny x2 pers',
      'veckomeny x2 fiskrätter',
      'veckomeny x4',
      'fisk i veckan x2',
      'fisk 2x vecka',
      'nästa vecka och den som kommer på lördag är glutenfri',
      'nästa vecka och veckan efter är vi bortresta',
      'två veckor är vi borta, sen vill vi ha soppa',
      'en rätt för nu och en för sen',
      'a one week menu',
      'in two weeks we have guests, plan dinner',
      'menu every two weeks',
      'we ate a two week menu',
      'we were away for two weeks, make a menu',
      "don't make a two week menu",
      'do not make a two-week menu',
      "don't plan two weeks",
      'never generate a two week plan',
      'skip the two week menu',
      'fisk varje vecka, ta två',
      'planera varje vecka, två fiskrätter',
      'planera varje vecka, fixa 5',
      'planera varje vecka, ta 2',
      'jag orkar inte planera varje vecka, fixa 5',
      '12 d vitamin',
      '12d vitamin',
      '10 d batterier',
      '12 d kupa',
      'en vecka tack, vi ville ha två barnstolar',
      'jag ska vara glutenfri i två veckor som test, gör veckans matsedel',
      'jag äter mjölkfri mat i två veckor, planera veckans middagar',
      'middagar: 5 vecka 42',
      'vecka 7, 8 personer',
      'vecka 3, 4 med fisk',
      'matlådor som klarar sig 14 dagar i frysen',
      'bröd som är färskt 14 dagar',
      'något som står sig två veckor i kylen',
      'rätter som funkar två veckor i frysen',
      'vi har mat som räcker två veckor',
      'maten räcker fram till löning om två veckor',
      'om två veckor har vi kalas',
      '800 kr på två veckor men planera bara denna',
      'två veckor semester, bara denna vecka behöver mat',
      'jag är ledig två veckor men vill bara ha mat för nästa vecka',
      'jul och nyår',
    ]) {
      test(wish, () {
        expect(read(wish).weeks, 1);
        expect(read(wish).weeksAsked, isNull);
      });
    }
  });

  group('dinners enough for two weeks or more ask for them', () {
    for (final (wish, dinners, asked) in [
      ('14 snabba middagar åt fyra personer', 14, null),
      ('fjorton glutenfria middagar', 14, null),
      ('14 middagar, gärna fisk varje vecka', 14, null),
      ('14 middagar och 5 frukostar', 14, null),
      ('14 middagar på två veckor', 14, null),
      ('21 middagar tack', 21, 3),
    ]) {
      test(wish, () {
        final parsed = read(wish);
        expect(parsed.weeks, 2);
        expect(parsed.weeksAsked, asked);
        expect(
          dinnersIn(parsed),
          dinners,
          reason: 'the dishes are still asked',
        );
      });
    }
  });

  group('as many dinners, dishes or people for something else do not', () {
    for (final wish in [
      '7-14 middagar',
      '14 måltider',
      '14 middagar och luncher',
      'vecka 14 middagar med fisk',
      'v.14 middagar',
      '14 middagar nästa vecka',
      'en vecka, 14 middagar',
      '14 middagar per vecka',
      '14 middagar i månaden räcker',
      '14 middagar förra månaden var pasta',
      '14 middagar i januari var vegetariska',
      'förra månaden lagade vi 14 middagar',
      '14 middagar kostade 500 kr',
      '14 middagar på en söndag',
      'fyll frysen med 14 middagar',
      'vi har 14 middagar kvar',
      'jag har lagat 14 middagar',
      'ge mig 14 middagar att välja mellan',
      'inte 14 middagar, bara 7',
      'jag jobbar 14 kvällar',
      '14 middagsgäster på lördag',
      'laga för 14, middagar med kyckling',
    ]) {
      test(wish, () {
        final (on, off) = (read(wish), read(wish, readsWeeks: false));
        expect(on.weeks, 1);
        expect(tell(on), tell(off));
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
      '14 d utan nötter': {'nötter'},
      'inga ägg veckomeny x2': {'ägg'},
      'veckomeny x2 glutenfritt': {'gluten'},
      'dubbla veckor nötfritt och utan mjölk': {'nötter', 'mjölk'},
      'utan nötter och dubbla veckor och mjölk': {'nötter', 'mjölk'},
      'inte mjölk nästa vecka och den därpå': {'mjölk'},
      'jag ska äta glutenfritt i två veckor, planera mat': {'gluten'},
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
      ('vecka 3 och 4 stekt fisk', <String>{}, null),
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

  test('Vecka 40 och 41 with modifiers never reads 41 as dinners', () {
    for (final wish in [
      'Vecka 40 och 41 med fisk',
      'vecka 52 och 1 med fisk',
      'Vecka 40 och 41 utan nötter',
      'vecka 3 och 4 med fisk',
      'v 3 och 4',
      'planera vecka 40 och 41 med 5 middagar',
    ]) {
      final parsed = read(wish);
      expect(parsed.weeks, 2, reason: wish);
      expect(dinnersIn(parsed), lessThanOrEqualTo(5), reason: wish);
    }
    expect(read('Vecka 40 och 41 utan nötter').globalAllergenAvoid, {'nötter'});
  });

  test('a number that is not part of the range keeps its dishes', () {
    expect(read('4 - två veckor').weeks, 2);
    expect(read('4 - två veckor').weeksAsked, isNull);
    expect(read('1-2 veckor').weeks, 2);
  });

  test('words between English weeks and the menu stay in the wish', () {
    final parsed = read('a two-week vegan meal plan without eggs');
    expect(parsed.weeks, 2);
    expect(
      parsed.slotRequests.single.subRequests.single.dietaryFree,
      contains('vegansk'),
    );
    expect(parsed.trace.allergyDoubts.single.phrase, 'without eggs');
    expect(
      read('a two week nut free menu').trace.notUnderstood.single,
      contains('nut free'),
    );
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
