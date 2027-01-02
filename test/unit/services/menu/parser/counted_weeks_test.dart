/// BUT-2548: a wish that counts more than seven middagar or luncher fills two
/// weeks without naming them, and its counts are for both weeks together.
library;

import 'package:butlery/models/menu/menu_week_pass.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/services/menu/parser/phrase_taking.dart';
import 'package:butlery/services/menu/parser/plain_dish_counts.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../fixtures/menu_wish_facit.dart';
import '../../../../fixtures/menu_wish_safety_facit.dart';

/// Each way of counting, and the middagar and luncher it asks for.
const _twoWeekCounts = [
  ('middagar: 15', 15, 0),
  ('middag x 10', 10, 0),
  ('middagar x 10', 10, 0),
  ('middagar 10 st', 10, 0),
  ('middagar: 10 st', 10, 0),
  ('middagar (10)', 10, 0),
  ('luncher 10 st', 0, 10),
  ('9x middag', 9, 0),
  ('middagar, 10 st', 10, 0),
  ('lunch: 9 st', 0, 9),
  ('middagar: 9, luncher: 4', 9, 4),
  ('en radda middagar, säg 12', 12, 0),
  ('ett gäng middagar, typ 10', 10, 0),
  ('ett förslag på 10 middagar', 10, 0),
  ('en veckomeny med 9 middagar och 3 luncher', 9, 3),
  ('7 middagar, nej förresten 10', 10, 0),
  ('5 vegetariska middagar, nej 9', 9, 0),
  ('sju, nej tio middagar', 10, 0),
  ('inte 7 middagar utan 10', 10, 0),
  ('tolv middagsförslag', 12, 0),
  ('tio kvällsmål', 10, 0),
  ('sexton måltider till middag', 16, 0),
  ('10 matlådor till lunch', 0, 10),
  ('tio mattlådor till lunch', 0, 10),
  ('åtta lunchlådor', 0, 8),
  ('elva middar', 11, 0),
  ('nio lunscher', 0, 9),
  ('fyra soppluncher och fyra salladsluncher', 0, 8),
  ('3 soppor, 3 grytor, 3 pastarätter till middag', 9, 0),
  ('3 soppor, 3 grytor och 3 sallader till lunch', 0, 9),
  ('middagar: 5 vegetariska, 3 fisk, 2 kyckling', 10, 0),
  ('3 fisk 3 kyckling 3 vego', 9, 0),
  ('Middagar:\n- 4 fisk\n- 3 kyckling\n- 2 vego', 9, 0),
  ('10 middagar: 5 vegetariska och 5 med fisk', 10, 0),
  ('ett dussin middagar', 12, 0),
  ('tjugotre middagar', 23, 0),
  ('2 x 5 middagar', 10, 0),
  ('middagar och luncher, 9 av varje', 9, 9),
  ('fler än 7 middagar', 8, 0),
  ('nio middagar för jag jobbar hemma', 9, 0),
  ('eftersom jag jobbar hemma behöver jag nio luncher', 0, 9),
  ('vi har varit sjuka och behöver 9 middagar', 9, 0),
  ('middag nio kvällar', 9, 0),
  ('nine lunches', 0, 9),
  ('dinner ideas, eleven of them', 11, 0),
  ('nine vegetarian dinners', 9, 0),
  ('I want twelve different dinners', 12, 0),
  ('five dinners and nine lunches', 5, 9),
  ('dinner for ten nights', 10, 0),
  ('12 luncher att frysa in', 0, 12),
  ('14 middagar att lägga i frysen', 14, 0),
  ('9 matlådor till jobbet, lunch alltså', 0, 9),
  ('10 mat lådor till lunch', 0, 10),
  ('jag äter lunch på jobbet och behöver 10 matlådor', 0, 10),
  ('nio lådor till lunch', 0, 9),
  ('jobbluncher 9 st', 0, 9),
  ('3 soppor 3 grytor 3 pajer till middagarna', 9, 0),
  ('4 st fisk 5 st vego till middag', 9, 0),
  ('4st fisk 5st vego till middag', 9, 0),
  ('4 x fisk 5 x vego till middag', 9, 0),
  ('middagar 4 st fisk 5 st vego', 9, 0),
  ('tio måltider (middag)', 10, 0),
  ('12 måltider, samtliga luncher', 0, 12),
  ('14 måltider. Alla ska vara middagar', 14, 0),
  ('middag 12ggr', 12, 0),
  ('middag tio gånger', 10, 0),
  ('12ggr middag', 12, 0),
  ('middag åt oss 10 ggr', 10, 0),
  ('tio (10) middagar', 10, 0),
  ('800 kronor, 9 middagar', 9, 0),
];

const _oneWeekCounts = [
  ('middagar: 5', 5, 0),
  ('middagar 5 st', 5, 0),
  ('luncher: 5 st', 0, 5),
  ('6 måltider, alla middag', 6, 0),
  ('800 kronor, 5 middagar', 5, 0),
  ('5 middagar och 3 matlådor till lunch', 5, 3),
  ('lunch 3 ggr i veckan', 0, 1),
  ('middagar: 5, luncher: 5', 5, 5),
  ('ett förslag på 5 middagar', 5, 0),
  ('10 middagar, nej förresten 5', 5, 0),
  ('7 middagar: 3 med fisk och 4 med kyckling', 7, 0),
  ('5 middagar: 2 glutenfria och 3 laktosfria', 5, 0),
  ('två soppluncher och tre salladsluncher', 0, 5),
  ('five dinners', 5, 0),
  ('middag: 18.00', 1, 0),
  ('lunch 11.30, middag 18', 1, 1),
  ('vi är 9 till middag', 1, 0),
];

void main() {
  final lexicon = CodeLexiconProvider.lexicon;

  ParsedMenuRequest read(String wish, {bool readsWeeks = true}) =>
      MenuConstraintParser.parse(
        wish,
        lexicon,
        readsWeeks: readsWeeks,
        readsLeftovers: true,
        readsParties: true,
      );

  group('two weeks', () {
    for (final wish in [
      '10 middagar',
      'tio middagar',
      'Åtta middagar tack',
      '8 middagar',
      '5 vegetariska middagar och 5 med fisk',
      '5 vegetariska och 5 med fisk',
      '10 middagar och 5 luncher',
      '5 middagar och 9 luncher',
      '8 luncher',
      'åtta luncher, gärna soppa',
      '10 snabba och billiga middagar',
      '10 snabba, barnvänliga middagar',
      '10 middagar för 4 personer',
      'vi är fyra personer och vill ha 10 middagar',
      'ge oss tolv nötfria middagar',
      '12 middagar utan gluten',
      '3 pasta, 3 fisk och 4 soppa',
      '4 middagar med kyckling och 4 middagar med fisk',
      '6 middagar med kött, 3 vegetariska',
      '10 middagar varav 4 vegetariska',
      '10 middagar, 4 vegetariska',
      'planera 9 middagar och 3 luncher åt familjen',
      '10 middagar, tacos på fredag',
      '10 middagar med fisk två gånger i veckan',
      '10 middagar, fisk varje vecka',
      '10 middagar med fisk var tredje dag',
      '10 middagar som vi inte har ätit förut',
      '10 middagar som vi har lagat tidigare',
      '10 middagar med fryst fisk',
      '10 middagar från mina sparade recept',
      'förra veckan åt vi bara pasta, nu vill vi ha 10 middagar',
      'Kan du fixa 10 middagar?',
      'hitta på 10 middagar',
      'visa mig 10 middagar med kyckling',
      '8-10 middagar',
      '8 till 10 middagar',
      '14 middagar',
      '10 middagar och 10 luncher',
      '10 vardagsmiddagar',
      '10 midagar',
      'tio vegetariska luncher till jobbet',
      'veckomeny med 10 middagar',
      '10 middagar, max 30 minuter',
      '10 middagar under 30 minuter',
      '10 rätter',
      '10 recept med fisk',
      '10 dinners please',
      '9 middagar och frukost',
      'Vecka 40 och 41',
      'Vecka 40 och 41, 10 middagar',
      '5 middagar i två veckor',
      '14 middagar och 5 luncher',
      '10 middagar och 3 av dem med fisk',
      '10 middagar hemma',
      '10 middagar med vego',
      'jag skulle vilja ha 9 st middagar och 2 st luncher',
      '10 middagar plus 4 luncher',
      '5 middagar med fisk + 5 middagar med kött',
      'mat till 10 middagar',
      'behöver mat till 10 middagar',
      'handla till 10 middagar',
      '5 fiskmiddagar och 5 köttmiddagar',
      '5 köttmiddagar, 5 vegomiddagar',
      'elva middagar till familjen',
      '10 enkla vardagsrätter',
      '9 maträtter',
      '10 middagar framöver',
      '10 middagar framåt, ingen kiwi',
      'vi är trötta på pasta. 10 middagar utan pasta',
      'nötallergi, 10 middagar',
      '10 middagar. Min son är 7 år',
      '10 middagar på 10 dagar',
      'ge mig förslag på 10 middagar',
      'förslag på 10 middagar',
      'jag vill ha 10 förslag på middagar',
      'ge mig idéer till 10 middagar',
      'kan du planera 10 middagar åt oss',
      'planera 10 middagar och 8 luncher, utan gluten',
      'lista 10 middagar',
      '- 10 middagar',
      'Hej! Vi behöver 9 middagar.',
      '5 middagar + 5 middagar med fisk',
      '10 st. middagar',
      '10 middagsrätter',
      'tio middagstips',
      '10 husmanskostmiddagar',
      '10 luncher utan fisk, min son är allergisk',
      '10 middagar. Ingen kiwi, jag är allergisk',
      'åtta eller nio middagar',
      'minst 10 middagar',
      'max 10 middagar',
      'ca 10 middagar',
      'ungefär 9 middagar',
      'drygt 10 middagar',
      '10 middagar till oss två',
      '10 middagar för oss 5',
      '10 glutenfria middagar och 2 luncher',
      '10 fiskrätter',
      '5 soppor och 5 grytor',
      '10 middagar som räcker i två veckor',
      '10 middagar med rester till lunch',
      '10 middagar varav 3 nya',
      '10 middagar, laga 5 gånger',
      '10 middagar, 2 dagar med rester',
      'tre middagar med kyckling, tre med fisk och tre vegetariska',
      'fyra middagar med kyckling, fyra middagar med fisk',
      '5 vegetariska middagar samt 4 med kött',
      'vi vill ha fem vegetariska middagar och fem med kyckling',
      '5 vego och 5 kött',
      '4 vego och 4 kött',
      '5 middagar + 5 luncher + 4 middagar',
      '10 tips på middagar',
      '10 köttfria middagar',
    ]) {
      test(wish, () {
        final parsed = read(wish);
        expect((parsed.weeks, parsed.weeksAsked), (2, null));
        expect(read(wish, readsWeeks: false).weeks, 1);
      });
    }
  });

  group('two weeks, and told that more was asked for', () {
    for (final (wish, asked) in [
      ('17 middagar', 3),
      ('21 middagar', 3),
      ('28 middagar', 4),
      ('15 luncher', 3),
      ('16 middagar och luncher', 3),
      ('tjugo middagar', 3),
      ('sexton måltider, alla middag', 3),
      ('17 middagar och 5 luncher', 3),
    ]) {
      test(wish, () {
        final parsed = read(wish);
        expect((parsed.weeks, parsed.weeksAsked), (2, asked));
      });
    }
  });

  group('one week', () {
    for (final wish in [
      '7 middagar',
      'sju middagar och sju luncher',
      '7 middagar och 5 luncher',
      '4 middagar med kyckling, 2 med fisk',
      '5 middagar, 3 vegetariska',
      '5 middagar varav 3 vegetariska',
      '5 middagar, minst 3 med fisk',
      '5-8 middagar',
      '7-14 middagar',
      '14 middagar och luncher',
      '10 luncher och middagar',
      '10 middagar den här veckan',
      'den här veckan vill vi ha 10 middagar',
      'en vecka med 10 middagar',
      '10 middagar till nästa vecka',
      '10 middagar i veckan',
      '10 middagar per vecka',
      'veckans 10 middagar',
      '10 middagar men bara en vecka',
      '10 middagar, inte två veckor',
      'jag vill inte ha två veckor, bara 10 middagar',
      '10 middagar på en vecka',
      '10 middagar på 7 dagar',
      '10 middagar till helgen',
      '10 middagar på lördag',
      '10 middagar resten av veckan',
      '10 middagar per månad',
      'vecka 40, 10 middagar',
      '10 middagar v 40',
      '12 d vitamin',
      'mat med 12 d-vitamin',
      '12 mg järn',
      'middag för 10 personer',
      'middag för 12',
      'barnen är 10 och 12 år, middagar tack',
      'barn 10 och 12 år, 5 middagar',
      '5 middagar till 10 personer',
      '5 middagar, vi är 12',
      '5 middagar på max 20 minuter och 10 ingredienser',
      '5 middagar under 100 kr',
      '5 middagar med 30 g protein',
      '5 middagar klockan 18',
      '6 middagar för 2 vuxna och 3 barn',
      '5 middagar och 3 barn',
      '5 middagar till 2 vuxna och 8 barn',
      'förra veckan lagade vi 9 middagar',
      'förra månaden åt vi 10 middagar ute',
      '10 middagar förra månaden var fisk',
      'vi har lagat 10 middagar',
      '10 middagar gick åt förra månaden',
      'vi åt 10 middagar med pasta förra månaden, ge oss 5 middagar med fisk',
      'fyll frysen med 10 middagar',
      '10 middagar till frysen',
      'ge mig 10 middagar att välja mellan',
      'vi har 10 middagar kvar',
      'buffé med 10 rätter',
      'bjudning på lördag med 10 rätter',
      '10 rätter till julbordet',
      'inte 10 middagar, bara 5',
      'inte 10 middagar',
      'ta bort 10 middagar',
      'hur lagar jag 10 middagar',
      '10 dinners this week',
      '10 dinners last month',
      '5 middagar och 4 frukostar',
      '10 frukostar',
      'planera varje vecka, fixa 5',
      'planera varje vecka, fixa 5 middagar',
      'planera 5 middagar varje vecka',
      "don't make a two week menu",
      '14 middagar förra månaden var pasta',
      '10 middagar nu i veckan',
      '10 matlådor',
      '5 middagar och 10 matlådor',
      '4 middagar och 4 av dem med fisk',
      '7 middagar och 2 frukostar',
      'recept på 10 minuter',
      '20 minuters middagar',
      '30-minutersmiddagar',
      '5 middagar, budget 800 kr',
      '5 middagar, 2 dagar med fisk',
      '500 kalorier per middag',
      '3 middagar idag',
      'tjugo minuter middagar',
      'middag kl 18 i 5 dagar',
      'ingen mjölk, 5 middagar',
      'sju eller åtta middagar',
      '4 vego och 3 kött',
      '5 middagar utan nötter + 5 luncher',
    ]) {
      test(wish, () {
        final parsed = read(wish);
        expect((parsed.weeks, parsed.countsAreTotals), (1, false));
      });
    }
  });

  group('the week gets as many dishes as the wish counts', () {
    for (final (wish, dinners, lunches) in _twoWeekCounts) {
      test(wish, () {
        final parsed = read(wish);
        expect(parsed.weeks, 2);
        expect(
          (parsed.countOf('middag'), parsed.countOf('lunch')),
          (dinners, lunches),
        );
      });
    }

    for (final (wish, dinners, lunches) in _oneWeekCounts) {
      test('$wish, in one week', () {
        final parsed = read(wish);
        expect(parsed.weeks, 1);
        expect(
          (parsed.countOf('middag'), parsed.countOf('lunch')),
          (dinners, lunches),
        );
      });
    }
  });

  test('dishes the parser left out meet what the others must', () {
    final parsed = read(
      'jag har lovat att laga 9 middagar varav 3 nötfria, max 30 minuter',
    );
    expect(parsed.countOf('middag'), 9);
    for (final slot in parsed.slotRequests) {
      for (final dish in slot.subRequests) {
        expect(dish.allergenFree, {'nötter'});
        expect(dish.maxTimeMinutes, 30);
      }
    }
  });

  test('a diet on some of the dishes is not put on them all', () {
    final parsed = read('vill ha elva middagar varav fyra vegetariska');
    expect(
      [
        for (final s in parsed.slotRequests)
          for (final d in s.subRequests) (d.count, d.dietaryFree.length),
      ],
      [(4, 1), (7, 0)],
    );
  });

  test('only a wish that names no weeks has counts for both together', () {
    for (final wish in ['10 middagar och 5 luncher', '14 middagar']) {
      expect(read(wish).countsAreTotals, isTrue, reason: wish);
    }
    for (final wish in ['5 middagar i två veckor', '10 middagar på 14 dagar']) {
      expect(read(wish).countsAreTotals, isFalse, reason: wish);
    }
  });

  test('a count beside another wish moves no allergy, diet or food', () {
    final broken = <String>[];
    for (final (w, isAboutAllergy) in [
      for (final w in wishFacit) (w, false),
      for (final w in wishSafetyFacit) (w, true),
    ]) {
      final alone = _demands(read(w.text, readsWeeks: false));
      for (final said in [
        '10 middagar, ${w.text}',
        '10 middagar ${w.text}',
        '${w.text}, 10 middagar',
        '5 middagar + 5 luncher, ${w.text}',
        '5 middagar + 5 luncher ${w.text}',
        '${w.text} + 9 luncher',
        if (isAboutAllergy) ...[
          'middagar: 10, ${w.text}',
          'middagar ${w.text}: 10',
          '${w.text}, middag x 10',
          'en radda middagar, säg 12, ${w.text}',
          'en ${w.text} meny med 10 middagar',
          'ett förslag på 10 middagar ${w.text}',
          '7 middagar, nej förresten 10 ${w.text}',
          '7 middagar ${w.text}, nej förresten 10',
          'inte 7 middagar utan 10, ${w.text}',
          '${w.text}, nej 10 middagar',
          '9 ${w.text} middagsförslag',
          '9 ${w.text} middagar',
          '3 soppor, 3 grytor och 3 ${w.text} till middag',
          'middagar: 5 soppor, 4 ${w.text}',
          '9 middagar: 5 soppor, 4 ${w.text}',
          '5 ${w.text}\n5 soppor',
          'nine dinners, ${w.text}',
          // A comma would part the number from its meal.
          if (!w.text.contains(',')) ...[
            'nine ${w.text} dinners',
            'fyra soppluncher och fem ${w.text} luncher',
          ],
          '${w.text}, this week and next week',
          '${w.text} for the next 14 days',
          'inte bara en vecka utan två, ${w.text}',
          '${w.text}, inte bara en vecka utan två',
          '${w.text} två vecka',
          'jul- och nyårsveckan, ${w.text}',
          'v 7, 8 och 9 ${w.text}',
          'fram till lönen om två veckor ${w.text}',
          '800 kr på två veckor ${w.text} men planera bara denna',
          '4 st soppa 5 st ${w.text} till middag',
          '4 x soppa 5 x ${w.text} till middag',
          'middag 12ggr ${w.text}',
          '800 kr ${w.text}, 9 middagar',
          '${w.text}, 800 kr, 9 middagar',
          '12 måltider ${w.text}, alla middag',
          '12 luncher att frysa in, ${w.text}',
          '9 matlådor ${w.text} till jobbet, lunch alltså',
          '${w.text} lunch, 9 matlådor',
        ],
      ]) {
        // Without the flag "utan två, fisk" is two foods refused, so there the
        // wish is held to what it says alone.
        final off = read(
          said.contains('vecka utan två') ? w.text : said,
          readsWeeks: false,
        );
        final on = read(said);
        // A count the reader now reads ("inte 7 middagar utan 10, fisk") is no
        // food to ask about; what the wish itself asks about still is.
        final lost = {
          ..._kept(off),
          ..._demands(off).intersection(alone),
        }.difference(_demands(on));
        if (lost.isNotEmpty) broken.add('$said: $lost');
        // Shared out, each demand is on a dish of one week or the other.
        MenuWeekPass pass({required bool isFirst}) =>
            MenuWeekPass(isFirst: isFirst, firstWeekFrom: 1);
        final shared = {
          ..._demands(on.forPass(pass(isFirst: true))),
          ..._demands(on.forPass(pass(isFirst: false))),
        };
        final gone = _demands(on).difference(shared);
        if (gone.isNotEmpty) broken.add('$said, shared out: $gone');
      }
    }
    expect(broken, isEmpty, reason: '${broken.length}\n${broken.join('\n')}');
  });

  test('what follows a count after a space keeps its demand and the meal', () {
    final broken = <String>[];
    for (final (form, dinners, lunches) in [
      ..._twoWeekCounts,
      ..._oneWeekCounts,
    ]) {
      for (final (follower, demand) in const [
        ('utan nötter', 'utan nötter'),
        ('utan gluten', 'utan gluten'),
        ('utan ägg', 'utan ägg'),
        ('utan mjölk', 'utan mjölk'),
        ('ej fisk', 'utan fisk'),
        ('inga nötter', 'utan nötter'),
        ('allergisk mot ägg', 'utan ägg'),
        ('nötallergi', 'utan nötter'),
      ]) {
        final said = '$form $follower';
        final on = read(said);
        final off = read(said, readsWeeks: false);
        // Kept, not only asked about: nothing here leaves room for doubt.
        final lost = _kept(off).difference(_kept(on));
        if (lost.isNotEmpty || !_demands(on).contains(demand)) {
          broken.add('$said: $demand $lost');
        }
        // The switch may leave a wish unread, never move it to another meal.
        final meals = _meals(on);
        if (meals != (dinners > 0, lunches > 0) && meals != _meals(off)) {
          broken.add('$said: $meals');
        }
      }
    }
    // Where the number ends the phrase, what follows stands right against it.
    for (final form in const [
      'middagar: 10 st',
      'middagar (10)',
      'middag x 10',
      'luncher 10 st',
      'middag 12ggr',
      'tio måltider (middag)',
    ]) {
      for (final w in wishSafetyFacit) {
        final said = '$form ${w.text}';
        final lost = _kept(
          read(said, readsWeeks: false),
        ).difference(_demands(read(said)));
        if (lost.isNotEmpty) broken.add('$said: $lost');
      }
    }
    expect(broken, isEmpty, reason: '${broken.length}\n${broken.join('\n')}');
  });

  test('a rewrite parts the words it stands between', () {
    final gap = RegExp(r'\s*\d+\s*');
    expect('ägg 10 utan'.replaceWords(gap, (_) => ''), 'ägg utan');
    expect('ägg 10 utan'.replaceWords(gap, (_) => 'tio'), 'ägg tio utan');
    expect('jobbluncher'.replaceWords(RegExp('^jobb'), (_) => ''), 'luncher');
    expect(
      withPlainDishCounts('ett dussin avokadomiddagar', lexicon),
      '12 middagar avokado',
    );
    expect(withPlainDishCounts('tio (10)middagar', lexicon), 'tio middagar');
  });
}

(bool, bool) _meals(ParsedMenuRequest r) =>
    (r.countOf('middag') > 0, r.countOf('lunch') > 0);

/// What the wish keeps out, demands or asks about.
Set<String> _demands(ParsedMenuRequest r) => {
  ..._kept(r),
  for (final d in r.trace.allergyDoubts) 'utan ${d.suggestedAllergen}',
};

/// What the wish keeps out or demands without asking.
Set<String> _kept(ParsedMenuRequest r) => {
  for (final a in r.globalAllergenAvoid) 'utan $a',
  for (final d in r.globalDietaryRequire) 'kost $d',
  for (final t in r.globalExcludedTags) 'inte $t',
  for (final c in [
    for (final s in r.slotRequests) ...s.subRequests,
    for (final p in r.dayPins) p.constraint,
  ]) ...[
    for (final a in c.allergenFree) 'utan $a',
    for (final d in c.dietaryFree) 'kost $d',
    for (final t in c.excludedTags) 'inte $t',
  ],
};
