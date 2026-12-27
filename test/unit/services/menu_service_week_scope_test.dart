// BUT-2530: a suggestion with a MenuWeekScope fills only the open middagar
// of the week on screen, counts a later week from Monday, and never picks a
// dish the week already holds.
import 'dart:math';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/menu_week_scope.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/menu_scoring.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu_service.dart';

import '../../infrastructure/factories/recipe_factory.dart';
import '../../test_support/base_unit_test.dart';
import '../../test_support/week_wish_fixtures.dart';

final _thursday = DateTime(2026, 4, 16, 9);

List<Recipe> _pool(int n) => [
  for (var i = 0; i < n; i++)
    RecipeFactory.build(id: 'r$i', title: 'Rätt $i', mealType: 'middag'),
];

int _middagar(ParsedMenuRequest p) => p.slotRequests
    .where((s) => s.mealType == 'middag')
    .fold(0, (sum, s) => sum + s.totalCount);

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnit();
  });

  MenuService service({
    List<RecurringDayRule> rules = const [],
    int seed = 1,
  }) => MenuService(
    lexiconProvider: const CodeLexiconProvider(),
    random: Random(seed),
    recurringRules: () => rules,
  );

  Future<T> onThursday<T>(Future<T> Function() body) =>
      withClock(Clock.fixed(_thursday), body);

  test('the middagar are cut to the open days, which become the middag '
      'days', () async {
    const scope = MenuWeekScope(dinnerDays: {4, 6, 7}, fromWeekday: 4);
    await onThursday(() async {
      final parsed = await service().parsePrompt('7 middagar', scope: scope);
      final menu = await service().generateMenuFromPrompt(
        '7 middagar',
        _pool(12),
        scope: scope,
      );

      expect(parsed!.dinnerDays, {4, 6, 7});
      expect(_middagar(parsed), 3);
      expect(menu['middag'], hasLength(3));
    });
  });

  test('without a scope the wish is read as before', () async {
    await onThursday(() async {
      final parsed = await service().parsePrompt('7 middagar');
      expect(_middagar(parsed!), 7);
      expect(parsed.dinnerDays, isNull);
    });
  });

  test('a later week is counted from Monday, not from today', () async {
    const scope = MenuWeekScope(dinnerDays: {1, 2, 3, 4, 5}, fromWeekday: 1);
    await onThursday(() async {
      final parsed = await service().parsePrompt('7 middagar', scope: scope);
      expect(_middagar(parsed!), 5);
    });
  });

  test(
    'a wish that only changes the week gets one middag per open day',
    () async {
      const scope = MenuWeekScope(dinnerDays: {5, 7}, fromWeekday: 4);
      await onThursday(() async {
        final parsed = await service().parsePrompt('utan nötter', scope: scope);
        expect(_middagar(parsed!), 2);
      });
    },
  );

  test('no open middag means no middag, not every day', () async {
    const scope = MenuWeekScope(dinnerDays: {}, fromWeekday: 4);
    await onThursday(() async {
      final parsed = await service().parsePrompt('4 middagar', scope: scope);
      final menu = await service().generateMenuFromPrompt(
        '4 middagar',
        _pool(12),
        scope: scope,
      );
      expect(_middagar(parsed!), 0);
      expect(menu['middag'] ?? const <Recipe>[], isEmpty);
    });
  });

  test('a fixed day pins only an open middag', () async {
    final rules = [
      for (final day in [DayOfWeek.fri, DayOfWeek.sat])
        RecurringDayRule(day: day, meal: MealSlot.middag, text: 'Fisk'),
    ];
    const scope = MenuWeekScope(dinnerDays: {4, 6, 7}, fromWeekday: 4);
    await onThursday(() async {
      final parsed = await service(
        rules: rules,
      ).parsePrompt('3 middagar', scope: scope);
      expect(
        parsed!.dayPins.where((p) => p.fromRule).map((p) => p.weekdayIndex),
        [6],
      );
    });
  });

  test('a dish the week already holds is never picked', () async {
    final excluded = {'r0', 'r1', 'r2'};
    final scope = MenuWeekScope(
      dinnerDays: const {4, 5, 6, 7},
      fromWeekday: 4,
      excludeRecipeIds: excluded,
    );
    await onThursday(() async {
      for (var seed = 0; seed < 20; seed++) {
        final menu = await service(seed: seed).generateMenuFromPrompt(
          '4 middagar',
          _pool(7),
          scope: scope,
        );
        final picked = {for (final r in menu['middag']!) r.id};
        expect(picked, hasLength(4), reason: 'seed $seed');
        expect(picked.intersection(excluded), isEmpty, reason: 'seed $seed');
      }
    });
  });

  test('a fixed day takes a lately eaten dish before the one the other week '
      'of the two holds', () async {
    final rules = [
      RecurringDayRule(
        day: DayOfWeek.fri,
        meal: MealSlot.middag,
        text: 'tacos',
      ),
    ];
    final tacos = [
      for (final id in ['taco1', 'taco2'])
        wishRecipe(id, title: 'Tacos $id', tags: {'taco'}),
    ];
    const scope = MenuWeekScope(dinnerDays: {5}, fromWeekday: 4);
    await onThursday(() async {
      for (var seed = 0; seed < 20; seed++) {
        final menuService = service(rules: rules, seed: seed);
        await menuService.generateMenuFromPrompt(
          '1 middag',
          tacos,
          scope: scope,
          recentlyUsedRecipeIds: {'taco2'},
          scoringContext: const MenuScoringContext(
            repeatRecipeIds: {'taco1'},
          ),
        );
        expect(menuService.lastRuleDishIds, {'taco2'}, reason: '$seed');
      }
    });
  });
}
