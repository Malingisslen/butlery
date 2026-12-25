/// BUT-2628: whether a recipe follows what its week was asked to be.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/services/menu/week_wish.dart';

import '../../../test_support/week_wish_fixtures.dart';

void main() {
  late Lexicon lex;
  setUpAll(() async {
    lex = await const CodeLexiconProvider().load();
  });

  WeekWish wish(List<String> texts) => WeekWish([
    for (final t in texts) MenuConstraintParser.parse(t, lex),
  ]);

  bool fits(WeekWish w, Recipe r, [MealSlot slot = MealSlot.middag]) =>
      w.fits(r, slot);

  group('"utan nötter"', () {
    final refused = {
      'contains nuts': cashewWok(),
      'nuts unknown': wishRecipe('u', nuts: TriState.unknown),
      'no nut verdict': wishRecipe('n', nuts: null),
      'untagged': wishRecipe('t', tagged: false),
    };
    refused.forEach((why, recipe) {
      test('refuses a recipe: $why', () {
        final w = wish(['utan nötter']);
        expect(w.keepsOut(recipe), isFalse);
        for (final slot in MealSlot.values) {
          expect(fits(w, recipe, slot), isFalse, reason: slot.name);
        }
      });
    });

    test('admits a recipe proven free', () {
      final w = wish(['utan nötter']);
      expect(w.keepsOut(safeVeg()), isTrue);
      expect(fits(w, safeVeg()), isTrue);
    });

    test('"utan cashewnötter", an ingredient to the parser, holds too', () {
      for (final text in [
        'utan cashewnötter',
        '5 middagar utan cashewnötter',
      ]) {
        final w = wish([text]);
        expect(w.keepsOut(cashewWok()), isFalse, reason: text);
        expect(w.keepsOut(safeVeg()), isTrue, reason: text);
      }
    });

    test('"5 nötfria middagar" holds the allergen too', () {
      expect(wish(['5 nötfria middagar']).keepsOut(cashewWok()), isFalse);
    });
  });

  test('a day\'s own allergen demand holds too', () {
    final w = wish(['5 middagar, nötfri middag på fredag']);
    expect(w.keepsOut(cashewWok()), isFalse);
  });

  test('a cheap week is remembered, and refuses no dish', () {
    final w = wish(['utan nötter', 'storsparvecka']);
    expect(w.thrift.wholeWeek, isTrue);
    expect(fits(w, safeVeg()), isTrue);
    expect(wish(['4 middagar', '2 billiga']).thrift.dishes, 2);
    expect(wish(['4 middagar']).thrift.wholeWeek, isFalse);
  });

  test('one dish added to a week does not bind the others', () {
    final w = wish(['4 middagar', 'en vegetarisk middag']);
    expect(fits(w, meatDish()), isTrue);
  });

  test('dishes added without a demand free none of the counted ones', () {
    for (final more in ['1 middag', '2 middagar', 'en fiskrätt']) {
      final w = wish(['5 vegetariska middagar', more]);
      expect(fits(w, meatDish()), isFalse, reason: more);
      final quick = wish(['5 snabba middagar', more]);
      expect(fits(quick, slowVeg()), isFalse, reason: more);
    }
  });

  group('joins, when the open places are filled', () {
    bool joins(String text, Recipe r, {bool asked = false}) =>
        wish([text]).joins(r, MealSlot.middag, asked: asked);
    Recipe untagged(List<String> ingredients) =>
        wishRecipe('t', tagged: false, ingredients: ingredients);

    test('a dish with nuts never does, whatever is typed', () {
      for (final asked in [false, true]) {
        expect(joins('utan nötter', cashewWok(), asked: asked), isFalse);
        expect(joins('5 nötfria middagar', cashewWok(), asked: asked), isFalse);
      }
    });

    test('something new asked for wins over the diet and the time', () {
      expect(joins('vegetariskt', meatDish()), isFalse);
      expect(joins('vegetariskt', meatDish(), asked: true), isTrue);
      expect(joins('snabbt', slowVeg()), isFalse);
      expect(joins('snabbt', slowVeg(), asked: true), isTrue);
    });

    test('an unlabelled dish does, as when the week was made, unless a left '
        'out ingredient stands in it', () {
      expect(joins('utan nötter', untagged(['1 paprika'])), isTrue);
      expect(
        joins('utan nötter, utan mandel', untagged(['1 dl mandel'])),
        isFalse,
      );
    });

    test('an unlabelled dish never fills a vegetarian week', () {
      for (final text in ['vegetariskt', '5 vegetariska middagar']) {
        expect(joins(text, untagged(['500 g köttfärs'])), isFalse);
      }
    });

    test('an unlabelled dish does not meet "5 nötfria middagar"', () {
      expect(joins('5 nötfria middagar', untagged(['1 paprika'])), isFalse);
    });
  });

  test('a diet for the week binds every meal', () {
    final w = wish(['vegetariskt']);
    for (final slot in MealSlot.values) {
      expect(fits(w, meatDish(), slot), isFalse, reason: slot.name);
      expect(fits(w, safeVeg(), slot), isTrue, reason: slot.name);
    }
  });

  test('"max 30 min" refuses a slower dish and one with no time', () {
    final w = wish(['vegetariskt, max 30 min']);
    expect(fits(w, slowVeg()), isFalse);
    expect(fits(w, wishRecipe('notime', minutes: null)), isFalse);
    expect(fits(w, wishRecipe('exact', minutes: 30)), isTrue);
  });

  test('a left out ingredient binds, read from the ingredient lines', () {
    final w = wish(['utan mandel']);
    final almond = wishRecipe(
      'almond',
      title: 'Grönsaksgryta',
      tagged: false,
      ingredients: const ['50 g mandel'],
    );
    expect(fits(w, almond), isFalse);
    expect(fits(w, safeVeg()), isTrue);
  });

  test('a count for only some dishes does not bind the diet', () {
    final w = wish(['4 middagar varav 2 vegetariska']);
    expect(fits(w, meatDish()), isTrue);
  });

  test('a count where every dish shares the diet binds it', () {
    expect(fits(wish(['3 vegetariska middagar']), meatDish()), isFalse);
  });

  test('a diet that is only wished for does not bind, a demanded one '
      'does', () {
    final wished = wish(['3 middagar, gärna vegetariskt']);
    expect(fits(wished, meatDish()), isTrue);
    final demanded = wish(['3 vegetariska middagar, gärna snabba']);
    expect(fits(demanded, meatDish()), isFalse);
    expect(fits(demanded, slowVeg()), isTrue);
  });

  test('an allergen that is only wished for binds', () {
    expect(fits(wish(['3 middagar gärna nötfria']), cashewWok()), isFalse);
  });

  group('mayStay, for a dish already on screen', () {
    bool stays(String text, Recipe r) =>
        wish([text]).mayStay(r, MealSlot.middag);

    test('a dish with nuts goes when the wish kept nuts out of the meal', () {
      for (final text in [
        'utan nötter',
        '3 nötfria middagar',
        '3 middagar gärna nötfria',
      ]) {
        expect(stays(text, cashewWok()), isFalse, reason: text);
        expect(stays(text, safeVeg()), isTrue, reason: text);
      }
    });

    test('nut-free lunches leave the middagar alone', () {
      expect(stays('3 middagar, 2 nötfria luncher', cashewWok()), isTrue);
    });

    test('an unlabelled dish stays under "utan nötter", as in the week', () {
      expect(stays('utan nötter', wishRecipe('u', tagged: false)), isTrue);
    });
  });

  group('a food taken away, with no wish at all (BUT-2674)', () {
    const noSalmon = WeekWish([], foods: {'laxen'});
    Recipe untagged(String title, List<String> ingredients) => wishRecipe(
      title,
      title: title,
      tagged: false,
      ingredients: ingredients,
    );
    final withSalmon = {
      'in a row': untagged('Middag', ['400 g lax']),
      'in the title alone': untagged('Laxpasta', ['400 g pasta']),
      'tagged': wishRecipe('tagged', ingredients: ['400 g lax']),
    };
    withSalmon.forEach((where, recipe) {
      test('salmon $where: every answer is no', () {
        expect(noSalmon.keepsOut(recipe), isFalse);
        for (final slot in MealSlot.values) {
          expect(noSalmon.fits(recipe, slot), isFalse, reason: slot.name);
          for (final asked in [false, true]) {
            expect(
              noSalmon.joins(recipe, slot, asked: asked),
              isFalse,
              reason: '${slot.name}, asked: $asked',
            );
          }
        }
        expect(WeekWish.none.keepsOut(recipe), isTrue, reason: 'premise');
      });
    });

    test('a dish without it is offered, unlabelled or not', () {
      for (final recipe in [
        untagged('Gryta', ['1 paprika']),
        safeVeg(),
      ]) {
        expect(noSalmon.keepsOut(recipe), isTrue);
        expect(noSalmon.fits(recipe, MealSlot.middag), isTrue);
        expect(noSalmon.joins(recipe, MealSlot.middag, asked: false), isTrue);
      }
    });
  });

  test('two wishes both bind', () {
    final w = wish(['vegetariskt', 'utan nötter']);
    expect(fits(w, safeVeg()), isTrue);
    expect(fits(w, meatDish()), isFalse);
    expect(fits(w, cashewWok()), isFalse);
  });

  test('no wish admits everything, the untagged included', () {
    for (final r in [
      cashewWok(),
      meatDish(),
      slowVeg(),
      wishRecipe('untagged', tagged: false),
    ]) {
      expect(WeekWish.none.fits(r, MealSlot.middag), isTrue, reason: r.id);
    }
  });
}
