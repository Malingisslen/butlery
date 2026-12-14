/// BUT-2483 D2: the week's wish ("utan mjölk") may take a dish that carries
/// the allergen only on a choice line ("smör eller margarin"), but only when
/// the suggestion asks for it and only for a week-wide wish. A demand per
/// dish ("1 mjölkfri middag") stays strict (Malin 2026-12-04).
library;

import 'dart:math';

import 'package:butlery/models/menu/menu_week_scope.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../test_support/base_unit_test.dart';
import 'menu/entry_choice_fixtures.dart';

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnit();
  });

  // A Monday, so the whole week is open.
  final monday = DateTime(2026, 11, 30, 12);
  const week = MenuWeekScope(
    dinnerDays: {1, 2, 3, 4, 5, 6, 7},
    fromWeekday: 1,
  );

  MenuService service() => MenuService(
    lexiconProvider: const CodeLexiconProvider(),
    random: Random(7),
  );

  Future<(List<String>, ChoiceAdmitted?)> generate(
    String prompt,
    List<Recipe> pool, {
    required MenuWeekScope scope,
  }) async {
    final s = service();
    final menu = await withClock(
      Clock.fixed(monday),
      () => s.generateMenuFromPrompt(prompt, pool, scope: scope),
    );
    return (
      [
        for (final dishes in menu.values)
          for (final r in dishes) r.id,
      ],
      s.lastChoiceAdmitted,
    );
  }

  final kaka = butterOrMargarine();

  test('premise: the wish reads as a week-wide "utan mjölk", the demand as '
      'one per dish', () async {
    final s = service();
    final wish = await withClock(
      Clock.fixed(monday),
      () => s.parsePrompt('1 middag, mjölkfritt', scope: week),
    );
    expect(wish!.globalAllergenAvoid, {'mjölk'});
    final demand = await withClock(
      Clock.fixed(monday),
      () => s.parsePrompt('1 mjölkfri middag', scope: week),
    );
    expect(demand!.globalAllergenAvoid, isEmpty);
    expect(
      demand.slotRequests.expand((r) => r.subRequests).single.allergenFree,
      {'mjölk'},
    );
  });

  test('without the opt-in the wish refuses the dish as before', () async {
    final (ids, admitted) = await generate(
      '1 middag, mjölkfritt',
      [kaka],
      scope: week,
    );
    expect(ids, isEmpty);
    expect(admitted, isNull);
  });

  test('with the opt-in the wish takes the dish and names it as taken by '
      'choice, with the wish it was taken against', () async {
    final (ids, admitted) = await generate(
      '1 middag, mjölkfritt',
      [kaka],
      scope: week.withChoiceAllergens(const {}),
    );
    expect(ids, ['kaka']);
    expect(admitted!.recipeIds, {'kaka'});
    expect(admitted.wishAllergens, {'mjölk'});
  });

  test('a demand per dish stays strict with the opt-in', () async {
    final (ids, admitted) = await generate(
      '1 mjölkfri middag',
      [kaka],
      scope: week.withChoiceAllergens(const {}),
    );
    expect(ids, isEmpty);
    expect(admitted!.recipeIds, isEmpty);
  });

  test('the alternative must be free of the household\'s allergens too: '
      'havregrädde carries gluten, so the cream line has no pick', () async {
    final gratang = butterAndCream();
    final (ids, _) = await generate(
      '1 middag, mjölkfritt',
      [gratang],
      scope: week.withChoiceAllergens(const {'gluten'}),
    );
    expect(ids, isEmpty);
    final (control, admitted) = await generate(
      '1 middag, mjölkfritt',
      [gratang],
      scope: week.withChoiceAllergens(const {}),
    );
    expect(control, ['gratang'], reason: 'control: without gluten it fits');
    expect(admitted!.recipeIds, {'gratang'});
  });

  test('a dish plainly free of the wish is not counted as taken by '
      'choice', () async {
    final base = butterOrMargarine(id: 'fri');
    final free = base.copyWith(
      tagResult: base.tagResult!.copyWith(
        allergenStatus: const {'mjölk': TriState.free},
      ),
    );
    final (ids, admitted) = await generate(
      '1 middag, mjölkfritt',
      [free],
      scope: week.withChoiceAllergens(const {}),
    );
    expect(ids, ['fri']);
    expect(admitted!.recipeIds, isEmpty);
  });

  test('a dish that contains one of the household\'s own allergens is not '
      'taken past the wish', () async {
    final base = butterOrMargarine(id: 'vete');
    final wheat = base.copyWith(
      tagResult: base.tagResult!.copyWith(
        allergenStatus: const {
          'mjölk': TriState.contains,
          'gluten': TriState.contains,
        },
      ),
    );
    final (ids, _) = await generate(
      '1 middag, mjölkfritt',
      [wheat],
      scope: week.withChoiceAllergens(const {'gluten'}),
    );
    expect(ids, isEmpty);
    final (control, _) = await generate(
      '1 middag, mjölkfritt',
      [wheat],
      scope: week.withChoiceAllergens(const {}),
    );
    expect(control, ['vete'], reason: 'control: gluten is what keeps it out');
  });
}
