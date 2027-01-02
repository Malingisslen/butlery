import 'package:butlery/models/menu/menu_week_pass.dart';
import 'package:butlery/models/menu/menu_week_scope.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/viewmodels/menu/week_fill_rest.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final lexicon = CodeLexiconProvider.lexicon;

  ParsedMenuRequest wish(String text) => MenuConstraintParser.parse(
    text,
    lexicon,
    readsWeeks: true,
    readsParties: true,
  );

  /// [text] for the first and the second week.
  (ParsedMenuRequest, ParsedMenuRequest) split(
    String text, {
    int from = 1,
    int openInFirst = 7,
    int openInSecond = 7,
    int lunchesInFirst = 7,
    int lunchesInSecond = 7,
  }) {
    MenuWeekPass pass({required bool isFirst}) => MenuWeekPass(
      isFirst: isFirst,
      firstWeekFrom: from,
      openInFirst: openInFirst,
      openInSecond: openInSecond,
      lunchesInFirst: lunchesInFirst,
      lunchesInSecond: lunchesInSecond,
    );
    final parsed = wish(text);
    expect(parsed.weeks, 2, reason: text);
    return (
      parsed.forPass(pass(isFirst: true)),
      parsed.forPass(pass(isFirst: false)),
    );
  }

  int count(ParsedMenuRequest r, {String meal = 'middag'}) => [
    for (final s in r.slotRequests)
      if (s.mealType == meal) s.totalCount,
  ].fold(0, (a, b) => a + b);

  int vegetarian(ParsedMenuRequest r) => [
    for (final s in r.slotRequests)
      for (final c in s.subRequests)
        if (c.dietaryFree.contains('vegetarisk')) c.count,
  ].fold(0, (a, b) => a + b);

  List<int?> eaters(ParsedMenuRequest r) => [
    for (final e in r.eaterCounts) e.count,
  ];

  group('how many dishes each week gets', () {
    test('up to seven dinners are for each week', () {
      final (a, b) = split('7 middagar, två veckor');
      expect((count(a), count(b)), (7, 7));
    });

    test('more than seven are for both together', () {
      final (a, b) = split('10 middagar på två veckor');
      expect((count(a), count(b)), (5, 5));
      final (c, d) = split('9 middagar på två veckor');
      expect((count(c), count(d)), (5, 4));
    });

    test('a week with little room gets less, and the other the rest', () {
      final (a, b) = split('10 middagar på två veckor', openInFirst: 3);
      expect((count(a), count(b)), (3, 7));
      final (c, d) = split('10 middagar på två veckor', openInSecond: 4);
      expect((count(c), count(d)), (6, 4));
    });

    test('what neither has room for is in the week filled last, whose tray '
        'stands', () {
      for (final wish in ['20 middagar på två veckor', '20 middagar']) {
        final (a, b) = split(wish, openInFirst: 3);
        expect((count(a), count(b)), (3, 17), reason: wish);
      }
    });

    test('a week with no room gets none, and the other all', () {
      for (final wish in ['10 middagar på två veckor', '10 middagar']) {
        final (a, b) = split(wish, openInFirst: 0);
        expect((count(a), count(b)), (0, 10), reason: wish);
        final (c, d) = split(wish, openInSecond: 0);
        expect((count(c), count(d)), (10, 0), reason: wish);
      }
    });

    test('without weeks named every count is for both together', () {
      final (a, b) = split('10 middagar, 5 luncher och 3 frukostar');
      expect((count(a), count(b)), (5, 5));
      expect((count(a, meal: 'lunch'), count(b, meal: 'lunch')), (3, 2));
      expect((count(a, meal: 'frukost'), count(b, meal: 'frukost')), (2, 1));
      final (c, d) = split('7 middagar och 9 luncher');
      expect((count(c), count(d)), (4, 3));
      expect((count(c, meal: 'lunch'), count(d, meal: 'lunch')), (5, 4));
    });

    test('and with weeks named a count of up to seven is for each', () {
      final (a, b) = split('5 middagar och 2 luncher i två veckor');
      expect((count(a), count(b)), (5, 5));
      expect((count(a, meal: 'lunch'), count(b, meal: 'lunch')), (2, 2));
    });

    test('luncher go where there is room for them', () {
      final (a, b) = split('8 middagar och 9 luncher', lunchesInFirst: 3);
      expect((count(a, meal: 'lunch'), count(b, meal: 'lunch')), (3, 6));
      final (c, d) = split('8 middagar och 1 lunch', lunchesInFirst: 0);
      expect((count(c, meal: 'lunch'), count(d, meal: 'lunch')), (0, 1));
    });

    test('a sum of kinds is shared out kind by kind', () {
      final (a, b) = split('5 vegetariska middagar och 5 med fisk');
      expect((count(a), count(b)), (5, 5));
      expect(vegetarian(a) + vegetarian(b), 5);
    });

    test('new dishes and cooking times in a total are shared too', () {
      ParsedMenuRequest part(ParsedMenuRequest whole, {required bool first}) =>
          whole.forPass(MenuWeekPass(isFirst: first, firstWeekFrom: 1));
      final wish = MenuConstraintParser.parse(
        '10 middagar varav 3 nya, laga 6 gånger',
        lexicon,
        readsWeeks: true,
        readsLeftovers: true,
      );
      expect(wish.weeks, 2);
      final (a, b) = (part(wish, first: true), part(wish, first: false));
      expect((wish.novelty.minFresh, wish.leftovers.cookTimes), (3, 6));
      expect(a.novelty.minFresh + b.novelty.minFresh, 3);
      expect((a.leftovers.cookTimes, b.leftovers.cookTimes), (3, 3));
    });

    test('the dishes counted inside the total are shared out too', () {
      final (a, b) = split('10 middagar på två veckor varav 4 vegetariska');
      expect((count(a), count(b)), (5, 5));
      expect((vegetarian(a), vegetarian(b)), (2, 2));
      final (c, d) = split(
        '10 middagar på två veckor varav 4 vegetariska',
        openInFirst: 3,
      );
      expect((count(c), count(d)), (3, 7));
      expect(vegetarian(c) + vegetarian(d), 4);
    });

    test('an allergy on some of the dishes follows them into both weeks', () {
      final (a, b) = split('10 middagar på två veckor varav 4 nötfria');
      for (final week in [a, b]) {
        final nutFree = [
          for (final s in week.slotRequests)
            for (final c in s.subRequests)
              if (c.allergenFree.contains('nötter')) c.count,
        ];
        expect(nutFree, [2]);
      }
    });

    test('every meal is judged by its own count', () {
      final (a, b) = split('14 middagar och 2 luncher på två veckor');
      expect((count(a), count(b)), (7, 7));
      expect((count(a, meal: 'lunch'), count(b, meal: 'lunch')), (2, 2));
    });
  });

  group('guests come once, on the nearest day', () {
    test('this Saturday while it has not passed', () {
      final (a, b) = split('vi blir 8 på lördag, två veckor', from: 6);
      expect(
        [eaters(a), eaters(b)],
        [
          [8],
          isEmpty,
        ],
      );
    });

    test('next Saturday once this one has', () {
      final (a, b) = split('vi blir 8 på lördag, två veckor', from: 7);
      expect(
        [eaters(a), eaters(b)],
        [
          isEmpty,
          [8],
        ],
      );
    });

    test('a party too', () {
      final (a, b) = split('bjudning på lördag för 10, två veckor');
      expect(a.eaterCounts.single.isParty, isTrue);
      expect(b.eaterCounts, isEmpty);
    });

    test('and not in the week after when that Saturday is planned', () {
      final planned =
          WeeklyMenuPlan.empty(
            userId: 'u',
            date: DateTime(2026, 12, 28),
          ).copyWith(
            entries: [
              WeeklyMenuPlanEntry(
                id: 'e',
                day: DayOfWeek.sat,
                slot: MealSlot.middag,
                recipeId: 'r',
                recipeTitle: 'Gryta',
              ),
            ],
          );
      final (a, b) = split('vi blir 8 på lördag, två veckor');
      const scope = MenuWeekScope(dinnerDays: {1}, fromWeekday: 1);
      expect(WeekFillRest.narrow(a, planned, scope).eaterCounts, isEmpty);
      expect(b.eaterCounts, isEmpty);
    });
  });

  test('allergies, diets and fixed days hold in both weeks', () {
    final (a, b) = split('två veckor utan nötter, tacos på fredag');
    for (final week in [a, b]) {
      expect(week.globalAllergenAvoid, {'nötter'});
      expect(week.dayPins.single.weekdayIndex, 5);
      expect(week.weeks, 2);
    }
  });

  test('a wish for one week, or with no pass, is left as it is', () {
    const pass = MenuWeekPass(isFirst: false, firstWeekFrom: 1);
    final one = wish('5 middagar, vi blir 8 på lördag');
    expect(identical(one.forPass(pass), one), isTrue);
    final two = wish('10 middagar på två veckor');
    expect(identical(two.forPass(null), two), isTrue);
  });

  test('the number of weeks stays when the wish is narrowed or copied', () {
    final parsed = wish('tre veckor, vi blir 8 på lördag');
    final narrowed = WeekFillRest.narrow(
      parsed,
      WeeklyMenuPlan.empty(userId: 'u', date: DateTime(2026, 12, 28)),
      const MenuWeekScope(dinnerDays: {1, 6}, fromWeekday: 1),
    );
    for (final kept in [
      narrowed,
      parsed.copyWith(),
      parsed.onlyMeal('lunch'),
    ]) {
      expect((kept.weeks, kept.weeksAsked), (2, 3));
    }
    expect(eaters(narrowed), [8]);
  });

  test('a scope keeps its pass in its copies', () {
    const pass = MenuWeekPass(isFirst: true, firstWeekFrom: 3);
    const scope = MenuWeekScope(dinnerDays: {}, fromWeekday: 3, pass: pass);
    expect(scope.admitting((_) => true).pass, same(pass));
    expect(scope.withChoiceAllergens(const {}).pass, same(pass));
  });

  group('MenuService', () {
    MenuWeekScope scope({required bool isFirst}) => MenuWeekScope(
      dinnerDays: isFirst ? {5, 6, 7} : {1, 2, 3, 4, 5, 6, 7},
      fromWeekday: isFirst ? 5 : 1,
      pass: MenuWeekPass(
        isFirst: isFirst,
        firstWeekFrom: 5,
        openInFirst: 3,
      ),
    );

    test('reads each week of the wish by its pass', () async {
      final service = MenuService(
        lexiconProvider: const CodeLexiconProvider(),
        readsWeeks: () => true,
      );
      Future<int> dinners(String text, {required bool isFirst}) async => count(
        (await service.parsePrompt(text, scope: scope(isFirst: isFirst)))!,
      );
      expect(await dinners('två veckor', isFirst: true), 3);
      expect(await dinners('två veckor', isFirst: false), 7);
      const ten = '10 middagar på två veckor';
      expect(await dinners(ten, isFirst: true), 3);
      expect(await dinners(ten, isFirst: false), 7);
    });

    test('reads no weeks until the flag is given', () async {
      final service = MenuService(lexiconProvider: const CodeLexiconProvider());
      final parsed = await service.parsePrompt('10 middagar på två veckor');
      expect(parsed!.weeks, 1);
    });
  });
}
