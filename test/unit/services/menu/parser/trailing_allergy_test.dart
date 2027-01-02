// Trailing bare allergy clauses ("ingen kiwi, jag är allergisk", "ingen kiwi,
// Lisa är allergisk", "no kiwi, I'm allergic") bind to the single refused food
// before them, keep the week's suggestions safe, never guess when ambiguous,
// and only offer the user's own first-person singular tracked allergens
// (BUT-2548, Malin 2026-12-28).
import 'dart:math';

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/services/menu/parser/trailing_allergy.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../infrastructure/builders/recipe_builder.dart';

void main() {
  final lexicon = CodeLexiconProvider.lexicon;

  ParsedMenuRequest parse(String wish, {bool readsWeeks = false}) =>
      MenuConstraintParser.parse(wish, lexicon, readsWeeks: readsWeeks);

  group('unambiguous trailing allergy clause binds to the refused food', () {
    for (final wish in [
      'ingen kiwi, jag är allergisk',
      'ingen kiwi. jag är allergisk',
      'ingen kiwi (jag är allergisk)',
      'ingen kiwi, är allergisk',
      'ingen kiwi, allergisk mot den',
      'ingen kiwi, jag är överkänslig',
      'ingen kiwi, Lisa är allergisk',
      'ingen kiwi, min gäst är allergisk',
      'ingen kiwi, min son är allergisk',
      '5 middagar, ingen kiwi, jag är allergisk',
      'vi vill ha pasta, ingen kiwi, jag är allergisk',
      'no kiwi, I am allergic',
      "no kiwi, I'm allergic",
      'No kiwi. I am allergic.',
      "No kiwi (I'm allergic)",
      "without kiwi, I'm allergic",
      'no kiwi, my guest is allergic',
      'no kiwi, Lisa is allergic',
      'I am allergic to kiwi',
      'ingen kiwi, allergic to it',
      'ingen kiwi, jag är väldigt allergisk',
      'ingen kiwi, jag är jätteallergisk',
      'ingen kiwi, för jag är allergisk',
      'ingen kiwi för jag är allergisk',
      'ingen kiwi eftersom min son är allergisk',
      'ingen kiwi pga allergi',
      'ingen kiwi, allergi',
      'ingen kiwi (allergi)',
      '5 middagar utan kiwi på grund av allergi, tacos på fredag',
    ]) {
      test(wish, () {
        for (final readsWeeks in [false, true]) {
          final parsed = parse(wish, readsWeeks: readsWeeks);
          expect(
            parsed.globalExcludedTags,
            {'kiwi'},
            reason: '$wish (readsWeeks=$readsWeeks): only kiwi excluded',
          );
          expect(
            parsed.trace.allergyDoubts,
            isEmpty,
            reason: '$wish (readsWeeks=$readsWeeks): no "allergisk" doubt',
          );
          expect(
            parsed.trace.notUnderstood,
            isNot(contains('allergisk')),
            reason: '$wish (readsWeeks=$readsWeeks)',
          );
        }
      });
    }

    test('tracked allergens keep globalAllergenAvoid protection', () {
      for (final (wish, allergen) in [
        ('inga nötter, jag är allergisk', 'nötter'),
        ('ingen fisk, jag är allergisk', 'fisk'),
        ('inga jordnötter, jag är allergisk', 'jordnötter'),
        ('ingen mandel, jag är allergisk', 'trädnötter'),
        ('inga nötter, Lisa är allergisk', 'nötter'),
        ('inga nötter, min gäst är allergisk', 'nötter'),
        ("I'm allergic to peanuts", 'jordnötter'),
        ('no peanuts, I am allergic', 'jordnötter'),
        ('No peanuts. I am allergic.', 'jordnötter'),
        ("No peanuts (I'm allergic)", 'jordnötter'),
      ]) {
        final parsed = parse(wish);
        expect(parsed.globalAllergenAvoid, {allergen}, reason: wish);
        expect(parsed.trace.allergyDoubts, isEmpty, reason: wish);
      }
    });

    test(
      'behaves the same as "tål inte kiwi" in real menu generation',
      () async {
        final recipes = [
          RecipeBuilder()
              .withId('with-kiwi')
              .withTitle('Fruktsallad')
              .withMealType('Middag')
              .withIngredients(['2 kiwi', '1 äpple'])
              .build(),
          RecipeBuilder()
              .withId('safe-pasta')
              .withTitle('Tomatpasta')
              .withMealType('Middag')
              .withIngredients(['pasta', 'tomat'])
              .build(),
        ];
        final service = MenuService(
          lexiconProvider: const CodeLexiconProvider(),
          random: Random(1),
        );
        for (final wish in [
          'tål inte kiwi',
          'ingen kiwi, jag är allergisk',
          'no kiwi, I am allergic',
        ]) {
          final menu = await service.generateMenuFromPrompt(
            wish,
            recipes,
          );
          final ids = [
            for (final list in menu.values) ...list.map((r) => r.id),
          ];
          expect(ids, isNot(contains('with-kiwi')), reason: wish);
        }
      },
    );
  });

  group('ambiguous allergy clauses keep existing rules and ask the user', () {
    for (final (wish, expectedExcluded, expectedAvoid) in [
      ('jag är allergisk', <String>{}, <String>{}),
      ('pasta på fredag, jag är allergisk', <String>{}, <String>{}),
      ('ingen kiwi och banan, jag är allergisk', {'kiwi', 'banan'}, <String>{}),
      ('ingen lök, utan kiwi, jag är allergisk', {'lök', 'kiwi'}, <String>{}),
      (
        'inga nötter och inget ägg, jag är allergisk',
        <String>{},
        {'nötter', 'ägg'},
      ),
      ('ingen kiwi, pasta på fredag, jag är allergisk', {'kiwi'}, <String>{}),
      ('ingen lök och kiwi, allergisk mot den', {'lök', 'kiwi'}, <String>{}),
      ('allergisk mot den', <String>{}, <String>{}),
      ('pasta för jag är allergisk', <String>{}, <String>{}),
      ('ingen kiwi, jag är inte väldigt allergisk', {'kiwi'}, <String>{}),
      ('ingen kiwi och banan pga allergi', {'kiwi', 'banan'}, <String>{}),
      ('ingen kiwi, pasta på fredag pga allergi', {'kiwi'}, <String>{}),
      ('ingen kiwi, son allergi', {'kiwi'}, <String>{}),
      ('ingen kiwi, ägg allergi', {'kiwi'}, {'ägg'}),
    ]) {
      test(wish, () {
        final parsed = parse(wish);
        expect(
          parsed.globalExcludedTags,
          containsAll(expectedExcluded),
          reason: wish,
        );
        expect(
          parsed.globalAllergenAvoid,
          containsAll(expectedAvoid),
          reason: wish,
        );
        expect(parsed.trace.allergyDoubts, isNotEmpty, reason: wish);
      });
    }
  });

  group('selfAllergensToOffer only returns first-person singular tracked '
      'allergens', () {
    for (final (wish, expected) in [
      ('inga nötter, jag är allergisk', {'nötter'}),
      ('jag är allergisk mot nötter', {'nötter'}),
      ('inga jordnötter, jag är allergisk', {'jordnötter'}),
      ("I'm allergic to peanuts", {'jordnötter'}),
      ('no peanuts, I am allergic', {'jordnötter'}),
      ('No peanuts. I am allergic.', {'jordnötter'}),
      ("No peanuts (I'm allergic)", {'jordnötter'}),
      ('glutenfri pasta på fredag, inga nötter, jag är allergisk', {'nötter'}),
      ('ingen kiwi, jag är allergisk', <String>{}),
      ('laktosfri meny, ingen kiwi, jag är allergisk', <String>{}),
      ('glutenfri pasta på fredag, ingen kiwi, jag är allergisk', <String>{}),
      ('nötallergi, ingen kiwi, jag är allergisk', <String>{}),
      ('inga nötter, Lisa är allergisk', <String>{}),
      ('inga nötter, min gäst är allergisk', <String>{}),
      ('inga nötter, min son är allergisk', <String>{}),
      ('inga nötter, vi är allergiska', <String>{}),
      ('inga nötter, my guest is allergic', <String>{}),
      ('inga nötter, jag är inte allergisk', <String>{}),
      ('Jag var allergisk mot nötter förut', <String>{}),
      ('inga nötter och inget ägg, jag är allergisk', <String>{}),
    ]) {
      test(wish, () {
        final parsed = parse(wish);
        expect(
          selfAllergensToOffer(wish, parsed, lexicon),
          expected,
          reason: wish,
        );
      });
    }
  });

  test(
    'negated and multi-sentence English allergy statements behave safely',
    () {
      for (final negated in [
        'I am not allergic to peanuts',
        "I'm not allergic to peanuts",
        "Lisa isn't allergic to peanuts",
        'never allergic to peanuts',
      ]) {
        final parsed = parse(negated);
        expect(parsed.globalAllergenAvoid, isEmpty, reason: negated);
        expect(
          parsed.trace.allergyDoubts.map((d) => d.phrase),
          isNot(contains('not')),
          reason: negated,
        );
        expect(selfAllergensToOffer(negated, parsed, lexicon), isEmpty);
      }

      final multi = parse('I am allergic to peanuts. Make 5 dinners.');
      expect(multi.globalAllergenAvoid, {'jordnötter'});
      expect(multi.globalExcludedTags, isEmpty);
      expect(multi.slotRequests.single.totalCount, 5);
      expect(multi.trace.allergyDoubts, isEmpty);

      final compoundAndKiwi = parse(
        'laktosfri meny, ingen kiwi, jag är allergisk',
      );
      expect(compoundAndKiwi.globalAllergenAvoid, {'laktos'});
      expect(compoundAndKiwi.globalExcludedTags, {'kiwi'});
      expect(compoundAndKiwi.trace.allergyDoubts, isEmpty);
    },
  );

  test('standalone English "no soy" and "without eggs" still ask', () {
    expect(parse('no soy').trace.allergyDoubts, isNotEmpty);
    expect(
      parse(
        'a two-week vegan meal plan without eggs',
        readsWeeks: true,
      ).trace.allergyDoubts.single.phrase,
      'without eggs',
    );
  });
}
