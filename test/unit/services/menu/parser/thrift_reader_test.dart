/// What a week's wish says about cheap dishes (BUT-2542): the whole week, or
/// some of its dishes; never a demand, and never at the cost of an allergen.
library;

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/services/menu/parser/thrift_reader.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../fixtures/menu_wish_facit.dart';
import '../../../../fixtures/menu_wish_safety_facit.dart';

void main() {
  late Lexicon lex;
  setUpAll(() async => lex = await const CodeLexiconProvider().load());

  ParsedMenuRequest parse(String p) => MenuConstraintParser.parse(p, lex);
  int middagar(ParsedMenuRequest r) => r.slotRequests
      .where((s) => s.mealType == 'middag')
      .fold(0, (n, s) => n + s.totalCount);
  Iterable<RecipeConstraint> constraints(ParsedMenuRequest r) => [
    for (final slot in r.slotRequests) ...slot.subRequests,
    for (final pin in r.dayPins) pin.constraint,
  ];

  group('the whole week', () {
    for (final text in [
      'storsparvecka',
      'Storspar-vecka',
      'stor spar vecka',
      'billig vecka',
      'en billig vecka',
      'billigt',
      'billigt tack',
      'snålt',
      'sparsamt',
      'spara pengar',
      'spara',
      'vi behöver spara pengar',
      'så billigt som möjligt',
      'inget dyrt',
      'inte för dyrt',
      'ont om pengar',
      'gärna billigt',
      '5 middagar, billigt',
      '5 middagar, spara',
      'billigt och vegetariskt',
      'utan nötter, billigt',
      'billitg',
      'storsparveka',
      'lågbudget den här veckan',
      'en ekonomisk vecka',
      'det får inte kosta mycket',
      'vi måste dra ner på matkostnaderna',
      'tight med pengar',
      'plånboken gråter',
      'innan lön',
      'så billigt det går',
    ]) {
      test('"$text"', () {
        final r = parse(text);
        expect(r.cheapWeek, isTrue);
        expect(r.trace.notUnderstood, isEmpty);
        expect(
          r.trace.understood.any((t) => t.category == TraceCategory.novelty),
          isTrue,
          reason: 'the word shows among what was understood',
        );
      });
    }

    test('keeps the number and what else was asked', () {
      final r = parse('5 middagar, billigt och vegetariskt, max 30 min');
      expect(r.cheapWeek, isTrue);
      expect(middagar(r), 5);
      expect(r.globalDietaryRequire, {'vegetarisk'});
      expect(r.weekMaxTimeMinutes, 30);
    });

    test('goes with "säkra kort"', () {
      final r = parse('5 middagar säkra kort och billigt');
      expect(r.cheapWeek, isTrue);
      expect(r.novelty.safeOnly, isTrue);
    });
  });

  group('some dishes only', () {
    for (final (text, cheap, dinners) in [
      ('5 billiga middagar', 5, 5),
      ('1 billig middag', 1, 1),
      ('2 billiga och 3 snabba middagar', 2, 5),
      ('5 middagar varav 2 billiga', 2, 5),
      ('5 middagar, minst 2 billiga', 2, 5),
      ('minst 2 billiga', 2, 2),
      ('5 snåla middagar', 5, 5),
      ('något billigt', 1, 1),
      ('5 middagar, två av dem ska vara billiga', 2, 5),
      ('7 middagar men bara 3 behöver vara billiga', 3, 7),
      ('3 budgetmiddagar', 3, 3),
    ]) {
      test('"$text"', () {
        final r = parse(text);
        expect(r.cheapWeek, isFalse);
        expect(r.thrift.dishes, cheap);
        expect(middagar(r), dinners);
      });
    }

    test('a cheap dish on a day is that dish, and adds none', () {
      final r = parse('5 middagar, billig pasta på fredag');
      expect(middagar(r), 5);
      expect(r.dayPins.single.constraint.cheap, isTrue);
      expect(r.dayPins.single.constraint.requiredTags, {'pasta-dish'});
      expect(r.thrift.dishes, 1);
    });
  });

  group('not about money', () {
    for (final text in [
      'spara tid',
      'spara till fredag',
      '5 middagar, spara till fredag',
      'spara recept',
      'spara rester',
      'laga extra och spara',
      'snål på salt',
      '5 middagar snål på salt',
      'inte billigt',
      'inte särskilt billigt',
      'inte nödvändigtvis billigt',
      'det får inte vara speciellt billigt',
      'vi har lite pengar över',
      'behöver inte vara billigt',
      '5 middagar, behöver inte vara billigt',
    ]) {
      test('"$text"', () => expect(parse(text).thrift.isNone, isTrue));
    }
  });

  test('cheap is never a demand', () {
    for (final text in [
      '5 billiga middagar',
      'billig pasta på fredag',
      'billigt på måndag',
      '2 billiga och 3 snabba middagar',
    ]) {
      for (final c in constraints(parse(text))) {
        expect(c.requiredTags, isNot(contains(cheapTag)), reason: text);
        expect(
          c.demanded.requiredTags,
          isNot(contains(cheapTag)),
          reason: text,
        );
      }
    }
  });

  // The new words before and after every wish the safety facit and the plain
  // facit hold: what is kept out, and what each dish must meet, stays.
  test('a thrift word beside an allergy never loosens it', () {
    Set<String> keptOut(ParsedMenuRequest r) => {
      ...r.globalAllergenAvoid,
      for (final c in constraints(r)) ...c.allergenFree,
    };
    Set<String> diets(ParsedMenuRequest r) => {
      ...r.globalDietaryRequire,
      for (final c in constraints(r)) ...c.dietaryFree,
    };
    Set<String> namedDoubts(ParsedMenuRequest r) => {
      for (final d in r.trace.allergyDoubts) ?d.suggestedAllergen,
    };
    final lost = <String>[];
    final wishes = [
      ...wishSafetyFacit.map((w) => w.text),
      ...wishFacit.where((w) => w.avoid.isNotEmpty).map((w) => w.text),
      ...wishFacit.where((w) => w.diet.isNotEmpty).map((w) => w.text),
    ];
    for (final text in wishes) {
      for (final word in [
        'storsparvecka',
        'billigt',
        'snålt',
        'spara pengar',
        'inget dyrt',
        '5 billiga middagar',
      ]) {
        for (final (both, without) in [
          ('$word, $text', text),
          ('$text, $word', text),
          ('$text, billig pasta på fredag', '$text, pasta på fredag'),
        ]) {
          final plain = parse(without);
          final r = parse(both);
          // Which words it asks about may change, not whether it does, nor
          // an allergen it could name.
          final asks =
              (plain.trace.allergyDoubts.isEmpty ||
                  r.trace.allergyDoubts.isNotEmpty) &&
              namedDoubts(r).containsAll(namedDoubts(plain));
          if (!keptOut(r).containsAll(keptOut(plain)) ||
              !r.globalAllergenAvoid.containsAll(plain.globalAllergenAvoid) ||
              !diets(r).containsAll(diets(plain)) ||
              !r.globalExcludedTags.containsAll(plain.globalExcludedTags) ||
              !asks) {
            lost.add(both);
          }
        }
      }
    }
    expect(wishes, hasLength(greaterThan(60)));
    expect(lost, isEmpty);
  });
}
