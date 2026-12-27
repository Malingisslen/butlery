/// BUT-2628: a diet or "snabbt" with no number is about the whole week, and
/// the words that ask for one dish still do.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/services/menu/recurring_rule_pins.dart';
import 'package:butlery/services/menu/usual_week.dart';

void main() {
  late Lexicon lex;
  setUpAll(() async {
    lex = await const CodeLexiconProvider().load();
  });

  ParsedMenuRequest parse(String p) => MenuConstraintParser.parse(p, lex);

  List<RecipeConstraint> subs(ParsedMenuRequest r) => [
    for (final s in r.slotRequests) ...s.subRequests,
  ];

  int dishes(ParsedMenuRequest r) =>
      r.slotRequests.fold(0, (n, s) => n + s.totalCount);

  int vegetarianDishes(ParsedMenuRequest r) => subs(r)
      .where((s) => s.dietaryFree.contains('vegetarisk'))
      .fold(0, (n, s) => n + s.count);

  void expectWholeWeek(
    ParsedMenuRequest r, {
    Set<String> diets = const {},
    int? minutes,
  }) {
    expect(r.slotRequests, isEmpty, reason: 'no single dish');
    expect(r.globalDietaryRequire, diets);
    expect(r.weekMaxTimeMinutes, minutes);
  }

  group('read as the whole week', () {
    test('the reported wish: diet, nuts, almond and time', () {
      final r = parse(
        'vegetarisk veckomeny utan notter och mandel, snabbt med barn',
      );
      expectWholeWeek(r, diets: {'vegetarisk'}, minutes: 30);
      expect(r.globalAllergenAvoid, contains('nötter'));
      expect(
        r.globalAllergenAvoid.contains('mandel') ||
            r.globalExcludedTags.contains('mandel'),
        isTrue,
        reason: 'almond is kept out one way or the other',
      );
    });

    for (final wish in const [
      'vegetariskt',
      'en vegetarisk veckomeny',
      'vegetariska middagar',
    ]) {
      test('"$wish"', () {
        expectWholeWeek(parse(wish), diets: {'vegetarisk'});
      });
    }

    test('a misspelled diet beside an allergen is asked about', () {
      final r = parse('vegetarsk, utan nötter');
      expectWholeWeek(r);
      expect(r.globalAllergenAvoid, {'nötter'});
      expect(r.trace.allergyDoubts.single.suggestedDiet, 'vegetariskt');
    });

    for (final (wish, minutes) in const [
      ('snabbt', 30),
      ('snabba middagar', 30),
      ('middagar på 20 minuter', 20),
    ]) {
      test('"$wish" limits every dish to $minutes min', () {
        expectWholeWeek(parse(wish), minutes: minutes);
      });
    }

    test('"5 middagar, vegetariskt" is five dishes, all vegetarian', () {
      final r = parse('5 middagar, vegetariskt');
      expect(dishes(r), 5);
      expect(vegetarianDishes(r), 5);
    });
  });

  group('still about dishes', () {
    for (final wish in const [
      'något vegetariskt',
      'mer vegetariskt',
      'gärna vegetariskt',
      'en vegetarisk',
      'vegetarisk pasta',
      'vegetarisk korv',
    ]) {
      test('"$wish" asks for one dish, not a vegetarian week', () {
        final r = parse(wish);
        expect(r.globalDietaryRequire, isEmpty);
        expect(dishes(r), 1);
      });
    }

    test('"3 vegetariska" is three dishes, not the week', () {
      final r = parse('3 vegetariska');
      expect(r.globalDietaryRequire, isEmpty);
      expect(dishes(r), 3);
      expect(vegetarianDishes(r), 3);
    });

    test('"4 middagar varav 2 vegetariska" leaves two dishes free', () {
      final r = parse('4 middagar varav 2 vegetariska');
      expect(r.globalDietaryRequire, isEmpty);
      expect(dishes(r), 4);
      expect(vegetarianDishes(r), 2);
    });

    for (final (wish, count) in const [
      ('vegetariskt en dag', 1),
      ('vegetariskt 2 dagar', 2),
      ('vegetariskt två kvällar', 2),
      ('vegetariskt ett par dagar', 2),
      ('halva veckan vegetariskt', 1),
    ]) {
      test('"$wish" is $count dishes, not the week', () {
        final r = parse(wish);
        expect(r.globalDietaryRequire, isEmpty);
        expect(vegetarianDishes(r), count);
      });
    }

    test('"5 middagar, vegetariskt en dag" leaves five dishes free', () {
      final r = parse('5 middagar, vegetariskt en dag');
      expect(vegetarianDishes(r), 1);
      expect(dishes(r) - vegetarianDishes(r), 5);
    });

    test('"snabbt en dag" does not limit the week', () {
      expect(parse('snabbt en dag').weekMaxTimeMinutes, isNull);
    });

    test('"vegetariskt alla dagar" is every day', () {
      expect(vegetarianDishes(parse('vegetariskt alla dagar')), 7);
    });

    for (final wish in const [
      'fisk och vegetariskt',
      'köttbullar och vegetariskt',
    ]) {
      test('"$wish": vegetarian is one dish beside the other', () {
        final r = parse(wish);
        expect(r.globalDietaryRequire, isEmpty);
        expect(vegetarianDishes(r), 1);
      });
    }
  });

  group('a week wish that also names a dish', () {
    const everyDay = {1, 2, 3, 4, 5, 6, 7};

    ParsedMenuRequest padded(String wish) => UsualWeek.withDinnersIfNoneAsked(
      parse(wish),
      everyDay,
      todayWeekday: 1,
    );

    test('"vegetariskt, pasta" fills the week, every dish vegetarian', () {
      expect(parse('vegetariskt, pasta').fillsWeek, isTrue);
      final r = padded('vegetariskt, pasta');
      expect(dishes(r), 7);
      expect(vegetarianDishes(r), 7);
      expect(
        subs(r).where((s) => s.requiredTags.isNotEmpty),
        hasLength(1),
        reason: 'the pasta dish is still asked for',
      );
    });

    test('"2 vegetariska, pasta" stays the dishes that were counted', () {
      final parsed = parse('2 vegetariska, pasta');
      expect(parsed.fillsWeek, isFalse);
      expect(dishes(padded('2 vegetariska, pasta')), dishes(parsed));
    });
  });

  group("the week's diet reaches a dish with a day of its own", () {
    RecipeConstraint pinned(String wish) =>
        parse(wish).dayPins.single.constraint;

    for (final wish in const [
      'veganskt, tacos på tisdag',
      'tacos på tisdag, veganskt',
      'allt veganskt, tacofredag',
      '4 middagar, allt veganskt, tisdag tacos',
    ]) {
      test('"$wish"', () {
        final dish = pinned(wish);
        expect(dish.dietaryFree, {'vegansk'});
        expect(dish.requiredTags, {'taco'});
      });
    }

    test('typed right it reads as after a yes to "Menade du veganskt?"', () {
      final yes = pinned('tacos på tisdag\nTillägg: veganskt');
      expect(yes.dietaryFree, {'vegansk'});
      expect(
        pinned('veganskt, tacos på tisdag').dietaryFree,
        yes.dietaryFree,
      );
    });

    test('a diet the day has itself is kept beside it', () {
      expect(pinned('veganskt, vegetariskt på onsdag').dietaryFree, {
        'vegansk',
        'vegetarisk',
      });
    });

    test('a soft dish keeps the diet as a demand', () {
      final dish = pinned('veganskt, gärna pasta på fredag');
      expect(dish.isSoft, isTrue);
      expect(dish.demanded.dietaryFree, {'vegansk'});
      expect(dish.demanded.requiredTags, isEmpty);
    });

    test('the time limit still comes along', () {
      final dish = pinned('veganskt, max 20 min, tacos på tisdag');
      expect(dish.dietaryFree, {'vegansk'});
      expect(dish.maxTimeMinutes, 20);
    });

    test('a wish for two weeks reads the same', () {
      final r = MenuConstraintParser.parse(
        'två veckor, veganskt, tacos på tisdag',
        lex,
        readsWeeks: true,
      );
      expect(r.weeks, 2);
      expect(r.dayPins.single.constraint.dietaryFree, {'vegansk'});
    });

    group('and a saved fixed day (BUT-2768)', () {
      RecipeConstraint fixed(
        String wish, {
        String text = 'Tacos',
        List<String> need = const [],
      }) {
        final pin = RecurringRulePins.merge(parse(wish), [
          RecurringDayRule(
            day: DayOfWeek.tue,
            meal: MealSlot.middag,
            text: text,
            need: need,
          ),
        ], lex).dayPins.single;
        expect(pin.fromRule, isTrue);
        return pin.constraint;
      }

      test('beside its own text', () {
        final dish = fixed('4 middagar, allt veganskt');
        expect(dish.dietaryFree, {'vegansk'});
        expect(dish.requiredTags, {'taco'});
      });

      test('beside a diet and an allergy of its own', () {
        final dish = fixed(
          '4 middagar, allt veganskt',
          text: 'Vegetariskt, anpassad kost',
          need: ['gluten'],
        );
        expect(dish.dietaryFree, {'vegansk', 'vegetarisk'});
        expect(dish.allergenFree, {'gluten'});
      });

      test('but not a diet about some dishes, nor the time limit', () {
        final some = fixed('4 middagar varav 2 veganska');
        expect(some.dietaryFree, isEmpty);
        expect(fixed('4 middagar, max 20 min').maxTimeMinutes, isNull);
      });
    });

    test('a diet about some dishes stays with them', () {
      final r = parse('2 vegetariska middagar, tacos på tisdag');
      expect(r.globalDietaryRequire, isEmpty);
      expect(r.dayPins.single.constraint.dietaryFree, isEmpty);
    });

    test('a day whose dish was dropped for an allergy is not kept for the '
        'diet alone', () {
      final fishy = lex.mergedWith(
        const Lexicon({
          LexiconCategory.formatStems: {'fisk': 'fisk'},
        }),
      );
      ParsedMenuRequest read(String wish) =>
          MenuConstraintParser.parse(wish, fishy);
      expect(
        read('allt veganskt, fisk på fredag').dayPins,
        hasLength(1),
        reason: 'premise: the day is read when nothing is refused',
      );
      final r = read('allt veganskt, fisk på fredag, utan nötter, inte fisk');
      expect(r.globalDietaryRequire, {'vegansk'});
      expect(r.dayPins, isEmpty);
    });
  });
}
