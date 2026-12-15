// No allergen word may come out of the wish parser as a dish to serve: the
// code lexicon reads none as one, aversion words keep the allergen out, and
// the parser's last guard holds should a lexicon overlay map one anyway.
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/allergy_words.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/services/menu/parser/parser_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Lexicon lex;
  setUpAll(() async {
    lex = await const CodeLexiconProvider().load();
  });

  ParsedMenuRequest parse(String p) => MenuConstraintParser.parse(p, lex);

  group('no allergen word can be asked for as a dish', () {
    test('in the code lexicon, under any spelling it reads', () {
      final nouns = lex.of(LexiconCategory.allergenNounStems);
      bool isAllergen(String w) =>
          nouns.containsKey(w) ||
          nouns.containsValue(w) ||
          inflectedAllergenNoun(w, lex) != null;
      final demandWords = {
        for (final cat in [
          LexiconCategory.formatStems,
          LexiconCategory.themeStems,
          LexiconCategory.cuisineStems,
        ])
          cat: lex.of(cat),
      };
      for (final MapEntry(key: cat, value: map) in demandWords.entries) {
        for (final e in map.entries) {
          expect(isAllergen(e.key), isFalse, reason: '$cat key ${e.key}');
          expect(isAllergen(e.value), isFalse, reason: '$cat tag ${e.value}');
        }
        // The lookup forgives one slip, so no allergen may sit one slip
        // from a dish word either.
        for (final noun in nouns.keys) {
          expect(lexiconLookup(noun, map), isNull, reason: '$cat ~ $noun');
        }
      }
      for (final tag in [
        ...lex.of(LexiconCategory.verbObjectMap).values,
        for (final v in lex.of(LexiconCategory.dayIdioms).values)
          v.split('|')[1],
      ]) {
        expect(isAllergen(tag), isFalse, reason: tag);
      }
    });

    Iterable<String> fishDemands(ParsedMenuRequest r) => [
      for (final s in r.slotRequests)
        for (final c in s.subRequests) ...c.requiredTags,
      for (final p in r.dayPins) ...p.constraint.requiredTags,
    ].where((t) => t == 'fisk');

    test('a wish for fish with no no in it asks for fish', () {
      final dinners = parse('3 middagar med fisk').slotRequests.single;
      expect(dinners.subRequests.single.count, 3);
      expect(dinners.subRequests.single.requiredTags, {'fisk'});
      expect(parse('fisk på tisdag').dayPins.single.weekdayIndex, 2);
      expect(parse('fisk på tisdag').dayPins.single.constraint.requiredTags, {
        'fisk',
      });
      expect(
        parse('fiskrätter').slotRequests.single.subRequests.single.requiredTags,
        {'fisk'},
      );
      final both = parse('kyckling och fisk').slotRequests.single.subRequests;
      expect(both.map((c) => c.requiredTags), [
        {'kyckling'},
        {'fisk'},
      ]);
      for (final wish in [
        '3 middagar med fisk',
        'fisk på tisdag',
        'fiskrätter',
        'kyckling och fisk',
      ]) {
        final r = parse(wish);
        expect(r.trace.notUnderstood, isEmpty, reason: wish);
        expect(r.trace.allergyDoubts, isEmpty, reason: wish);
        expect(r.globalAllergenAvoid, isEmpty, reason: wish);
      }
    });

    test('any no or allergy word in the wish keeps fish from a request', () {
      for (final wish in [
        'utan fisk, 3 middagar med fisk',
        'inte fisk men 3 middagar med fisk',
        'fisk på fredag, allergisk mot fisk',
        'nötallergi och fisk',
        'fisk nej tack',
        'vi tål varken nötter eller fisk',
        // A no about something else, before or after the fish.
        'fisk på fredag, inga nötter',
        '3 middagar med fisk, glutenfritt',
        // A no the rewrite takes away ("inte så stark" -> "milt") still
        // counts: the wish as typed says no.
        'fisk, inte så stark',
      ]) {
        expect(fishDemands(parse(wish)), isEmpty, reason: wish);
      }
    });

    test('an allergen after a no is still asked about', () {
      for (final wish in ['utan lök, en massa nötter', 'nötallergi och fisk']) {
        expect(
          parse(wish).trace.allergyDoubts.map((d) => d.phrase),
          isNotEmpty,
          reason: wish,
        );
      }
    });

    test('aversion and hypersensitivity words keep the fish out', () {
      for (final wish in [
        'överkänslig mot fisk',
        'vi tål varken nötter eller fisk',
        'minus fisk',
        'bortsett från fisk',
        'bort med fisk',
        'fisk nej tack',
        'fisk, nej tack',
        'skippar fisk',
        'hoppar över fisk',
        'överkänslig för fisk',
        'mår illa av fisk',
        'reagerar på fisk',
        'vi hatar fisk',
        'ogillar fisk fiskrätt på fredag',
        'mår dåligt av fisk',
        'skippa fisk',
        'hoppa över fisk',
        'fria från fisk',
      ]) {
        final r = parse(wish);
        expect(r.dayPins, isEmpty, reason: wish);
        expect(r.slotRequests, isEmpty, reason: wish);
        expect(r.globalAllergenAvoid, contains('fisk'), reason: wish);
      }
      for (final wish in [
        'vi tål varken nötter eller fisk',
        'varken nötter eller fisk',
      ]) {
        final r = parse(wish);
        expect(r.globalAllergenAvoid, {'nötter', 'fisk'}, reason: wish);
        expect(r.trace.notUnderstood, isEmpty, reason: wish);
      }
      // "nej tack till" says no before the food, like "nej till".
      for (final (wish, allergen) in [
        ('5 middagar, nej tack till fisk', 'fisk'),
        ('3 middagar nej tack till nötter', 'nötter'),
      ]) {
        final r = parse(wish);
        expect(r.globalAllergenAvoid, {allergen}, reason: wish);
        expect(r.globalExcludedTags, isEmpty, reason: wish);
      }
      // A skipped breakfast is no food left out.
      for (final wish in [
        'skippar frukost, 3 middagar',
        'hoppar över frukost, 3 middagar',
      ]) {
        final r = parse(wish);
        expect(
          r.trace.understood.map((e) => e.label),
          contains('ingen frukost'),
          reason: wish,
        );
        expect(r.globalExcludedTags, isEmpty, reason: wish);
      }
      // "nej tack" after the food leaves it out, and is no dish of its own.
      final pasta = parse('pasta nej tack, 3 middagar');
      expect(pasta.globalExcludedTags, {'pasta-dish'});
      expect(
        pasta.slotRequests
            .expand((s) => s.subRequests)
            .map((c) => c.requiredTags),
        everyElement(isEmpty),
      );
    });
  });

  test('"celiaki" and "celiaker" keep gluten out', () {
    for (final wish in ['celiaki', 'jag har celiaki', 'celiaker i familjen']) {
      expect(parse(wish).globalAllergenAvoid, {'gluten'}, reason: wish);
    }
    final pasta = parse('celiaki, pasta på fredag');
    expect(pasta.globalAllergenAvoid, {'gluten'});
    expect(pasta.dayPins.single.constraint.requiredTags, {'pasta-dish'});
    expect(pasta.trace.allergyDoubts, isEmpty);
    // An unread form still stops the wish.
    expect(
      parse('celiakisk mat').trace.allergyDoubts.map((d) => d.phrase),
      contains('celiakisk'),
    );
  });

  group('the last guard, should a lexicon overlay map fish as a dish', () {
    late Lexicon fishy;
    setUpAll(() {
      fishy = lex.mergedWith(
        const Lexicon({
          LexiconCategory.formatStems: {
            'fisk': 'fisk',
            'fiskrätt': 'fisk',
            'fiskrätter': 'fisk',
          },
        }),
      );
    });
    ParsedMenuRequest parseFishy(String p) =>
        MenuConstraintParser.parse(p, fishy);

    // No fish is asked for, on a day or as a dish; the fish is kept out or
    // the app asks about it.
    void expectNoFishServed(String wish, {required bool asks}) {
      final r = parseFishy(wish);
      final demands = [
        for (final s in r.slotRequests) ...s.subRequests,
        for (final p in r.dayPins) p.constraint,
      ];
      expect(
        demands.expand((c) => c.requiredTags),
        isNot(contains('fisk')),
        reason: wish,
      );
      if (asks) {
        expect(
          r.trace.allergyDoubts.map((d) => d.suggestedAllergen),
          contains('fisk'),
          reason: wish,
        );
      } else {
        expect(r.globalAllergenAvoid, contains('fisk'), reason: wish);
      }
    }

    test('the overlay does ask for fish when nothing says no', () {
      expect(parseFishy('fisk på fredag').dayPins.single.weekdayIndex, 5);
    });

    test('is asked about, whatever joins them', () {
      for (final wish in [
        'allergisk mot nötter & fisk',
        'allergisk mot nötter + fisk',
        'allergisk mot nötter / fisk',
        'allergisk mot nötter ; fisk',
        'allergisk mot nötter - fisk',
        'allergisk mot nötter fisk',
        'allergisk mot nötter och/eller fisk',
        'ingen nötter & fisk på fredag',
        'jag har nötallergi & fisk',
        'äggallergi, fisk på fredag',
        'utan lök, 2 fiskrätter',
        'utan nötter, fredag fisk',
        // The no is made by the rewrite of "nej tack", not typed before it.
        'nötter nej tack & fisk',
      ]) {
        expectNoFishServed(wish, asks: true);
      }
      // A day pin left with nothing to ask for is no pin.
      expect(parseFishy('utan nötter, fredag fisk').dayPins, isEmpty);
    });

    test('the new negation words keep the fish out', () {
      for (final wish in [
        'vi vill slippa fisk på fredag',
        'icke fisk på fredag',
        'förutom fisk på fredag',
        'allt utom fisk på fredag',
        'nej till fisk på fredag',
        'fri från fisk',
        'ingenting med fisk på fredag',
        'vi vill undvika fisk på fredag',
      ]) {
        expectNoFishServed(wish, asks: false);
        expect(parseFishy(wish).trace.allergyDoubts, isEmpty, reason: wish);
      }
    });

    test('is dropped without a question when the fish is kept out', () {
      for (final wish in [
        'fiskallergi, fisk på fredag',
        'ingen fisk, fiskrätt på fredag',
      ]) {
        expectNoFishServed(wish, asks: false);
        expect(parseFishy(wish).trace.allergyDoubts, isEmpty, reason: wish);
      }
    });

    test('a fish asked for before any no, or with none, is kept', () {
      expect(
        parseFishy('fisk på fredag, inga nötter').dayPins.single.weekdayIndex,
        5,
      );
      expect(parseFishy('utanför stan, fisk på fredag').dayPins, hasLength(1));
      final tags = parseFishy(
        'kyckling och fisk',
      ).slotRequests.expand((s) => s.subRequests).expand((c) => c.requiredTags);
      expect(tags, containsAll(['kyckling', 'fisk']));
    });
  });
}
