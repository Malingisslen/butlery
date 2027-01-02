// meny-inkop 3d: the usual week steers how many middagar the suggestion
// makes and which days they go on.

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/services/menu/recurring_rule_pins.dart';
import 'package:butlery/services/menu/usual_week.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/services/user_service.dart';

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

late Lexicon _lex;

ParsedMenuRequest _parse(String prompt) =>
    MenuConstraintParser.parse(prompt, _lex);

int _middagar(ParsedMenuRequest p) => p.slotRequests
    .where((s) => s.mealType == 'middag')
    .fold(0, (a, s) => a + s.totalCount);

Recipe _recipe(String label, {String meal = 'middag'}) => Recipe.personal(
  title: 'Recipe $label',
  description: '',
  ingredients: const [],
  instructions: const [],
  mealType: meal,
);

const _weekdays = {1, 2, 3, 4, 5};

void main() {
  setUpAll(() async {
    _lex = await const CodeLexiconProvider().load();
  });

  group('UsualWeek.apply', () {
    test('with every day a middag day the request is unchanged', () {
      final parsed = _parse('10 middagar');

      final applied = UsualWeek.apply(
        parsed,
        const {1, 2, 3, 4, 5, 6, 7},
        todayWeekday: 1,
      );

      expect(identical(applied, parsed), isTrue);
      expect(applied.dinnerDays, isNull);
      expect(_middagar(applied), 10);
    });

    test('a count two weeks share is not cut to one week’s days', () {
      final applied = UsualWeek.apply(
        MenuConstraintParser.parse('14 middagar', _lex, readsWeeks: true),
        _weekdays,
        todayWeekday: 1,
      );
      expect(applied.dinnerDays, _weekdays);
      expect(_middagar(applied), 14);
    });

    test('the count is cut to the middag days left this week', () {
      final onMonday = UsualWeek.apply(
        _parse('7 middagar'),
        _weekdays,
        todayWeekday: 1,
      );
      expect(onMonday.dinnerDays, _weekdays);
      expect(_middagar(onMonday), 5);

      final onThursday = UsualWeek.apply(
        _parse('4 middagar'),
        _weekdays,
        todayWeekday: 4,
      );
      expect(_middagar(onThursday), 2, reason: 'Thursday and Friday left');
    });

    test('a smaller count than the days is kept', () {
      final applied = UsualWeek.apply(
        _parse('3 middagar'),
        _weekdays,
        todayWeekday: 1,
      );

      expect(_middagar(applied), 3);
    });

    test('the wish takes days off one week only', () {
      final applied = UsualWeek.apply(
        _parse('7 middagar, ingen middag på fredag'),
        const {1, 2, 3, 4, 5, 6, 7},
        todayWeekday: 1,
      );

      expect(applied.dinnerDays, {1, 2, 3, 4, 6, 7});
      expect(_middagar(applied), 6);
    });

    test('the cut comes off the last part, so named dishes stay', () {
      final applied = UsualWeek.apply(
        _parse('5 middagar varav 2 vegetariska'),
        const {1, 2, 3},
        todayWeekday: 1,
      );

      expect(_middagar(applied), 3);
      final veg = applied.slotRequests
          .expand((s) => s.subRequests)
          .where((c) => !c.isUnconstrained);
      expect(veg.fold(0, (a, c) => a + c.count), 2);
    });

    test('lunches are untouched', () {
      final applied = UsualWeek.apply(
        _parse('3 luncher och 7 middagar'),
        const {1},
        todayWeekday: 1,
      );

      final lunch = applied.slotRequests.where((s) => s.mealType == 'lunch');
      expect(lunch.single.totalCount, 3);
      expect(_middagar(applied), 1);
    });

    test('no middag days left asks for no middag', () {
      final applied = UsualWeek.apply(
        _parse('3 middagar'),
        const {},
        todayWeekday: 1,
      );

      expect(_middagar(applied), 0);
      expect(applied.dinnerDays, isEmpty);
    });
  });

  group('fixed days on a day without middag', () {
    final fishFriday = RecurringDayRule(
      day: DayOfWeek.fri,
      meal: MealSlot.middag,
      text: 'Fisk',
    );

    test('get no pin, while a rule on a middag day still does', () {
      final fishMonday = RecurringDayRule(
        day: DayOfWeek.mon,
        meal: MealSlot.middag,
        text: 'Fisk',
      );
      final parsed = UsualWeek.apply(
        _parse('4 middagar'),
        const {1, 2, 3, 4},
        todayWeekday: 1,
      );

      final merged = RecurringRulePins.merge(parsed, [
        fishFriday,
        fishMonday,
      ], _lex);

      expect(merged.dayPins.map((p) => p.weekdayIndex), [1]);
    });

    test('keep their pin when the usual week has every day', () {
      final merged = RecurringRulePins.merge(_parse('4 middagar'), [
        fishFriday,
      ], _lex);

      expect(merged.dayPins.map((p) => p.weekdayIndex), [5]);
    });

    test('a day the wish names still gets its dish', () {
      final parsed = UsualWeek.apply(
        _parse('3 middagar och tacofredag'),
        _weekdays.difference({5}),
        todayWeekday: 1,
      );

      final merged = RecurringRulePins.merge(parsed, [fishFriday], _lex);

      expect(merged.dayPins.single.weekdayIndex, 5);
      expect(merged.dayPins.single.fromRule, isFalse);
    });
  });

  group('placement', () {
    // Monday of week 15, 2026.
    final mon = DateTime(2026, 4, 6);
    late WeeklyMenuPlanService service;

    setUp(() {
      final userService = _MockUserService();
      when(() => userService.currentUserProfile).thenReturn(null);
      service = WeeklyMenuPlanService(
        repository: _MockRepo(),
        userService: userService,
      );
    });

    test('a middag goes only on the middag days, lunch on any day', () {
      final result = service.distributeFromGeneratedMenu(
        generated: {
          'middag': [_recipe('a'), _recipe('b'), _recipe('c')],
          'lunch': [_recipe('l1', meal: 'lunch'), _recipe('l2', meal: 'lunch')],
        },
        weekStart: mon,
        existing: WeeklyMenuPlan.empty(userId: 'u', date: mon),
        now: mon,
        dinnerDays: const {1, 3, 5},
      );

      final middag = result.plan.entries
          .where((e) => e.slot == MealSlot.middag)
          .map((e) => e.day);
      expect(middag, [DayOfWeek.mon, DayOfWeek.wed, DayOfWeek.fri]);
      final lunch = result.plan.entries
          .where((e) => e.slot == MealSlot.lunch)
          .map((e) => e.day);
      expect(lunch, [DayOfWeek.mon, DayOfWeek.tue]);
      expect(result.overflow, isEmpty);
    });

    test('a middag with no middag day left goes to the tray, not blamed on '
        'allergens', () {
      final result = service.distributeFromGeneratedMenu(
        generated: {
          'middag': [_recipe('a'), _recipe('b')],
        },
        weekStart: mon,
        existing: WeeklyMenuPlan.empty(userId: 'u', date: mon),
        now: mon,
        dinnerDays: const {2},
      );

      expect(result.plan.entries.single.day, DayOfWeek.tue);
      expect(result.overflow, hasLength(1));
      expect(result.overflowReason!.allergenBlocked, isFalse);
    });

    test('without middag days every day is open, as before', () {
      final result = service.distributeFromGeneratedMenu(
        generated: {
          'middag': [for (var i = 0; i < 7; i++) _recipe('$i')],
        },
        weekStart: mon,
        existing: WeeklyMenuPlan.empty(userId: 'u', date: mon),
        now: mon,
      );

      expect(result.plan.entries, hasLength(7));
    });
  });

  group('MenuService reads every wish with the usual week', () {
    test('parsePrompt carries the days and the cut, as generation does', () {
      final service = MenuService(
        lexiconProvider: const CodeLexiconProvider(),
        usualDinnerDays: () => const {1, 2, 3, 5},
      );

      // Wednesday: Wednesday and Friday are the middag days left.
      final parsed = withClock(
        Clock.fixed(DateTime(2026, 4, 8, 9)),
        () => service.parsePrompt('7 middagar'),
      );

      return parsed.then((p) {
        expect(p!.dinnerDays, {1, 2, 3, 5});
        expect(_middagar(p), 2);
      });
    });

    test('a failing source counts as every day', () async {
      final service = MenuService(
        lexiconProvider: const CodeLexiconProvider(),
        usualDinnerDays: () => throw StateError('not ready'),
      );

      final p = await service.parsePrompt('7 middagar');

      expect(p!.dinnerDays, isNull);
      expect(_middagar(p), 7);
    });
  });
}
