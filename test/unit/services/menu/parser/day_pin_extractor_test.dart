import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/day_pin_extractor.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Lexicon lexicon;
  // The code lexicon maps no allergen to a dish, but an operator overlay
  // could map fish as one: the fish rules below are read under that overlay,
  // where the pin step can make a fish pin at all.
  late Lexicon fishy;
  setUpAll(() async {
    lexicon = await const CodeLexiconProvider().load();
    fishy = lexicon.mergedWith(
      const Lexicon({
        LexiconCategory.formatStems: {
          'fisk': 'fisk',
          'fiskrätt': 'fisk',
          'fiskrätter': 'fisk',
        },
      }),
    );
  });

  ParsedMenuRequest parse(String s) => MenuConstraintParser.parse(s, lexicon);
  ParsedMenuRequest parseFishy(String s) =>
      MenuConstraintParser.parse(s, fishy);

  // The pin step alone, before the parser's last guard can drop a pin.
  List<DayPin> pinsOf(String working) {
    final pins = <DayPin>[];
    extractThingOnDayPins(working, fishy, pins, []);
    return pins;
  }

  // No fish pin from the pin step, no fish asked for by the parser, and the
  // fish kept out or asked about.
  void expectFishNotServed(String wish) {
    expect(pinsOf(wish), isEmpty, reason: wish);
    final r = parseFishy(wish);
    expect(r.dayPins, isEmpty, reason: wish);
    expect(
      r.slotRequests.expand((s) => s.subRequests),
      everyElement(
        isA<RecipeConstraint>().having(
          (c) => c.requiredTags,
          'requiredTags',
          isNot(contains('fisk')),
        ),
      ),
      reason: '$wish must not ask for fish',
    );
    expect(
      r.globalAllergenAvoid.contains('fisk') ||
          r.trace.allergyDoubts.isNotEmpty,
      isTrue,
      reason: '$wish: fish kept out or asked about',
    );
  }

  test('a dish on a day becomes a pin', () {
    final r = parse('pasta på måndag och soppa på onsdag');
    expect(r.dayPins.map((p) => p.weekdayIndex).toSet(), {1, 3});
    expect(
      r.dayPins.map((p) => p.constraint.requiredTags.single).toSet(),
      {'pasta-dish', 'soppa'},
    );
    expect(r.trace.notUnderstood, isEmpty);
  });

  test('a cuisine and a diet on a day become pins', () {
    expect(
      parse('italienskt på lördag').dayPins.single.constraint.requiredCuisines,
      {'italiensk'},
    );
    expect(
      parse('vegetariskt på onsdag').dayPins.single.constraint.dietaryFree,
      {'vegetarisk'},
    );
  });

  test('meal word first and compound day words are read', () {
    expect(parse('middag på måndag med pasta').dayPins.single.weekdayIndex, 1);
    expect(parse('söndagsmiddag med gryta').dayPins.single.weekdayIndex, 7);
  });

  test('a short day form works without a preposition', () {
    expect(parse('pasta mån, soppa ons').dayPins, hasLength(2));
  });

  test('the code lexicon reads no fish dish for the pin step', () {
    final pins = <DayPin>[];
    extractThingOnDayPins('fisk på fredag', lexicon, pins, []);
    expect(pins, isEmpty);
  });

  test('no negation before "X på dag" turns into a pin', () {
    // Control: without a negation the same words are a pin, so each case
    // below reaches the pin rule and is stopped only by its negation.
    expect(pinsOf('fisk på fredag').single.weekdayIndex, 5);
    expect(parseFishy('fisk på fredag').dayPins.single.weekdayIndex, 5);
    expect(parseFishy('fisk fre').dayPins, hasLength(1));
    for (final wish in [
      'ingen fisk på fredag',
      'inte fisk på fredag',
      'utan fisk på fredag',
      'inga fisk på fredag',
      'undvik fisk på fredag',
      'ingen fisk fre',
      '5 middagar, ingen fisk på fredag',
      'ingen fisk på fredag, utan nötter',
    ]) {
      expectFishNotServed(wish);
      expect(parseFishy(wish).globalAllergenAvoid, contains('fisk'));
    }
  });

  test('every negation of the lexicon keeps "fisk på fredag" from a pin', () {
    final wishes = [
      for (final neg in lexicon.of(LexiconCategory.negationWords).keys)
        '$neg fisk på fredag',
      'vi vill inte ha fisk på fredag',
      'vi vill inte ha fisk fre',
    ];
    wishes.forEach(expectFishNotServed);
  });

  test('a dish that goes on a negated list is left out, not pinned', () {
    for (final wish in [
      'utan kött eller fisk på fredag',
      'utan nötter och fisk på fredag',
      'utan rökt lax och fisk på fredag',
      'inga ägg, nötter eller fisk på fredag',
    ]) {
      expectFishNotServed(wish);
      expect(parseFishy(wish).globalAllergenAvoid, contains('fisk'));
    }
  });

  test('a list ends at a day or a comma, so the next dish is pinned', () {
    final afterDay = parse('ingen fisk på fredag och pasta på lördag');
    expect(afterDay.dayPins.single.weekdayIndex, 6);
    expect(afterDay.globalAllergenAvoid, contains('fisk'));

    final afterComma = parse('utan nötter, pasta på fredag');
    expect(afterComma.dayPins.single.constraint.requiredTags, {'pasta-dish'});
    expect(afterComma.globalAllergenAvoid, {'nötter'});
  });

  test('an allergen after any negation in the wish is never pinned', () {
    // Which food a negation reaches is a guess from word order; a wrong
    // guess would serve the allergen, so fish is left out or asked about.
    for (final wish in [
      '5 middagar utan nötter, fisk på fredag',
      'allergisk mot ägg, fisk på fredag',
      'allergisk mot nötter, fisk på fredag',
      'utan gluten, laktos, fisk på fredag',
      'utan lök, ägg, mjölk, nötter, fisk på fredag',
      'utan rökt eller gravad fisk på fredag',
      'ej fisk på fredag',
      'tål ej fisk på fredag',
      'kan ej äta fisk på fredag',
      'utan nötter, ej fisk på fredag',
      'aldrig fisk på fredag',
      'allergisk mot nötter samt fisk på fredag',
      'äggallergi, fisk på fredag',
      'glutenfritt, fisk på fredag',
      'ingen fisk, fiskrätt på fredag',
    ]) {
      expectFishNotServed(wish);
    }
  });

  test('a fish dish word under the overlay is pinned when nothing says no', () {
    expect(pinsOf('fiskrätt på fredag'), hasLength(1));
    expect(pinsOf('fisk på fredag, inga nötter'), hasLength(1));
  });

  test('a later dish that is not an allergen is still pinned', () {
    final r = parse('allergisk mot nötter, pasta på fredag');
    expect(r.dayPins.single.constraint.requiredTags, {'pasta-dish'});
    expect(r.globalAllergenAvoid, {'nötter'});
  });

  test('ordinary words that look like short day forms are left alone', () {
    expect(parse('pasta med son').dayPins, isEmpty);
    expect(parse('en man på tor').dayPins, isEmpty);
  });
}
