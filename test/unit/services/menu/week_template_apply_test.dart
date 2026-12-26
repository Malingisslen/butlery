// BUT-2522: putting a week template on a week. "Fyll tomma platser" touches
// only empty places, "Ersätt allt" only the places the template covers, a
// deleted recipe is never placed, and undo gives back exactly what changed.

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/week_template_entry.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/week_template_apply.dart';

import '../../../infrastructure/factories/recipe_factory.dart';

final _week = DateTime(2026, 4, 6);

WeeklyMenuPlan _plan(List<WeeklyMenuPlanEntry> entries) =>
    WeeklyMenuPlan.empty(userId: 'u', date: _week).copyWith(entries: entries);

WeeklyMenuPlanEntry _planned(DayOfWeek day, MealSlot slot, String id) =>
    WeeklyMenuPlanEntry.create(
      day: day,
      slot: slot,
      recipeId: id,
      recipeTitle: id,
    );

TemplateDish _dish(
  DayOfWeek day,
  MealSlot slot,
  String id, {
  TemplateDishState state = TemplateDishState.found,
  String? currentTitle,
}) => TemplateDish(
  entry: WeekTemplateEntry(
    day: day,
    slot: slot,
    recipeId: id,
    recipeTitle: 'sparat $id',
  ),
  state: state,
  recipe: state == TemplateDishState.found
      ? RecipeFactory.build(id: id, title: currentTitle ?? id)
      : null,
);

List<String> _at(WeeklyMenuPlan plan, DayOfWeek day, MealSlot slot) => [
  for (final e in plan.entries)
    if (e.day == day && e.slot == slot) e.recipeId,
];

void main() {
  group('recipe owner (BUT-2561 del 3a)', () {
    final dish = TemplateDish(
      entry: WeekTemplateEntry(
        day: DayOfWeek.mon,
        slot: MealSlot.middag,
        recipeId: 'lax',
        recipeTitle: 'lax',
      ),
      state: TemplateDishState.found,
      recipe: RecipeFactory.build(id: 'lax', title: 'lax', createdBy: 'me'),
    );

    test('a household week names the recipe owner on a placed dish', () {
      final household = WeeklyMenuPlan.emptyHousehold(
        householdId: 'hh1',
        date: _week,
      );
      final result = WeekTemplateApply.apply(
        plan: household,
        dishes: [dish],
        mode: WeekTemplateApplyMode.fillEmpty,
      );
      expect(result.plan.entries.single.recipeOwnerId, 'me');
    });

    test('a personal week never does', () {
      final result = WeekTemplateApply.apply(
        plan: _plan(const []),
        dishes: [dish],
        mode: WeekTemplateApplyMode.fillEmpty,
      );
      expect(result.plan.entries.single.recipeOwnerId, isNull);
    });
  });

  const mon = DayOfWeek.mon;
  const tue = DayOfWeek.tue;
  const wed = DayOfWeek.wed;
  const middag = MealSlot.middag;
  const ovrigt = MealSlot.ovrigt;

  group('fillEmpty', () {
    test('fills only places with nothing planned', () {
      final plan = _plan([_planned(mon, middag, 'kvar')]);
      final result = WeekTemplateApply.apply(
        plan: plan,
        dishes: [_dish(mon, middag, 'lax'), _dish(tue, middag, 'tacos')],
        mode: WeekTemplateApplyMode.fillEmpty,
      );

      expect(_at(result.plan, mon, middag), ['kvar']);
      expect(_at(result.plan, tue, middag), ['tacos']);
      expect(result.addedEntryIds, hasLength(1));
      expect(result.removedEntries, isEmpty);
    });

    test('övrigt holds several dishes, so only the same recipe is skipped', () {
      final plan = _plan([_planned(mon, ovrigt, 'bullar')]);
      final result = WeekTemplateApply.apply(
        plan: plan,
        dishes: [_dish(mon, ovrigt, 'bullar'), _dish(mon, ovrigt, 'smoothie')],
        mode: WeekTemplateApplyMode.fillEmpty,
      );

      expect(_at(result.plan, mon, ovrigt), ['bullar', 'smoothie']);
    });
  });

  group('replace', () {
    test('overwrites the places the template covers and leaves the rest', () {
      final kept = _planned(wed, middag, 'onsdag');
      final replaced = _planned(mon, middag, 'gammal');
      final plan = _plan([replaced, kept]);

      final result = WeekTemplateApply.apply(
        plan: plan,
        dishes: [_dish(mon, middag, 'lax')],
        mode: WeekTemplateApplyMode.replace,
      );

      expect(_at(result.plan, mon, middag), ['lax']);
      expect(_at(result.plan, wed, middag), ['onsdag']);
      expect(result.removedEntries.map((e) => e.id), [replaced.id]);
    });

    test('a missing recipe does not clear the place it would have taken', () {
      final plan = _plan([_planned(mon, middag, 'kvar')]);
      final result = WeekTemplateApply.apply(
        plan: plan,
        dishes: [
          _dish(mon, middag, 'raderad', state: TemplateDishState.missing),
        ],
        mode: WeekTemplateApplyMode.replace,
      );

      expect(_at(result.plan, mon, middag), ['kvar']);
      expect(result.missingCount, 1);
      expect(result.changed, isFalse);
    });

    test('replaces every övrigt dish of that day once', () {
      final plan = _plan([_planned(mon, ovrigt, 'gammal')]);
      final result = WeekTemplateApply.apply(
        plan: plan,
        dishes: [_dish(mon, ovrigt, 'a'), _dish(mon, ovrigt, 'b')],
        mode: WeekTemplateApplyMode.replace,
      );

      expect(_at(result.plan, mon, ovrigt), ['a', 'b']);
      expect(result.removedEntries, hasLength(1));
    });
  });

  group('names', () {
    test('a renamed recipe is placed under its current title, an unreadable '
        'one under the saved title, and a deleted one not at all', () {
      final result = WeekTemplateApply.apply(
        plan: _plan(const []),
        dishes: [
          _dish(mon, middag, 'r1', currentTitle: 'Nytt namn'),
          _dish(tue, middag, 'r2', state: TemplateDishState.unverified),
          _dish(wed, middag, 'r3', state: TemplateDishState.missing),
        ],
        mode: WeekTemplateApplyMode.fillEmpty,
      );

      final titles = {
        for (final e in result.plan.entries) e.recipeId: e.recipeTitle,
      };
      expect(titles, {'r1': 'Nytt namn', 'r2': 'sparat r2'});
      expect(result.missingCount, 1);
    });
  });

  group('overlaps', () {
    test('true only when a dish would land on a taken place', () {
      final plan = _plan([_planned(mon, middag, 'x')]);
      expect(
        WeekTemplateApply.overlaps(plan, [_dish(tue, middag, 'a')]),
        isFalse,
      );
      expect(
        WeekTemplateApply.overlaps(plan, [_dish(mon, middag, 'a')]),
        isTrue,
      );
      expect(
        WeekTemplateApply.overlaps(plan, [
          _dish(mon, middag, 'a', state: TemplateDishState.missing),
        ]),
        isFalse,
      );
    });
  });

  group('an evening with leftovers of Monday (BUT-2540)', () {
    final stew = _planned(DayOfWeek.mon, MealSlot.middag, 'stew');
    final before = _plan([stew]).withBox(
      (day: DayOfWeek.wed, slot: MealSlot.middag),
      const Lunchbox(
        source: LunchboxSource.leftovers,
        fromDay: DayOfWeek.mon,
        portions: 2,
        dinner: LeftoverDinner.suggested,
      ),
    );
    WeekTemplateApplyResult put(String id) => WeekTemplateApply.apply(
      plan: before,
      dishes: [_dish(DayOfWeek.mon, MealSlot.middag, id)],
      mode: WeekTemplateApplyMode.replace,
    );

    test('goes when the template replaces that dish, and undo brings it '
        'back', () {
      final result = put('fish');

      expect(result.plan.leftoverEvenings, isEmpty);
      final undone = WeekTemplateApply.undo(result.plan, result);
      expect(_at(undone, DayOfWeek.mon, MealSlot.middag), ['stew']);
      expect(undone.leftoverEvenings, before.leftoverEvenings);
    });

    test('stays when the template has the same dish', () {
      expect(put('stew').plan.leftoverEvenings, before.leftoverEvenings);
    });

    test('does not return beside another dish chosen since', () {
      final result = put('fish');
      final edited = result.plan.copyWith(
        entries: [_planned(DayOfWeek.mon, MealSlot.middag, 'prawns')],
      );

      expect(
        WeekTemplateApply.undo(edited, result).leftoverEvenings,
        isEmpty,
      );
    });
  });

  group('a template whose Monday was leftovers on Wednesday (BUT-2540)', () {
    const evening = Lunchbox(
      source: LunchboxSource.leftovers,
      fromDay: DayOfWeek.mon,
      portions: 2,
      dinner: LeftoverDinner.suggested,
    );
    const at = (day: DayOfWeek.wed, slot: MealSlot.middag);
    const dish = TemplateDish(
      entry: WeekTemplateEntry(
        day: DayOfWeek.mon,
        slot: MealSlot.middag,
        recipeId: 'stew',
        recipeTitle: 'stew',
        leftoverDay: DayOfWeek.wed,
      ),
      state: TemplateDishState.unverified,
    );

    test('asks for the evening beside the dish it added, and places none '
        'itself', () {
      final result = WeekTemplateApply.apply(
        plan: _plan(const []),
        dishes: const [dish],
        mode: WeekTemplateApplyMode.fillEmpty,
      );

      expect(result.plan.lunchboxes, isEmpty);
      expect(result.wantedEvenings, [
        (day: DayOfWeek.wed, dishId: result.addedEntryIds.single, asked: false),
      ]);
    });

    test('asks for none when the dish was on the week already', () {
      final result = WeekTemplateApply.apply(
        plan: _plan([_planned(DayOfWeek.mon, MealSlot.middag, 'stew')]),
        dishes: const [dish],
        mode: WeekTemplateApplyMode.replace,
      );

      expect(result.wantedEvenings, isEmpty);
    });

    test('undo takes the evening with the dish, also where the dish it '
        'replaced returns', () {
      final before = _plan([_planned(DayOfWeek.mon, MealSlot.middag, 'fish')]);
      final result = WeekTemplateApply.apply(
        plan: before,
        dishes: const [dish],
        mode: WeekTemplateApplyMode.replace,
      );

      final undone = WeekTemplateApply.undo(
        result.plan.withBox(at, evening),
        result,
      );

      expect(_at(undone, DayOfWeek.mon, MealSlot.middag), ['fish']);
      expect(undone.lunchboxes, isEmpty);
    });
  });

  group('undo', () {
    test('removes what was added, restores what was replaced, keeps later '
        'edits to other places', () {
      final replaced = _planned(mon, middag, 'gammal');
      final result = WeekTemplateApply.apply(
        plan: _plan([replaced]),
        dishes: [_dish(mon, middag, 'lax'), _dish(tue, middag, 'tacos')],
        mode: WeekTemplateApplyMode.replace,
      );
      final later = _planned(wed, middag, 'senare');
      final current = result.plan.copyWith(
        entries: [...result.plan.entries, later],
      );

      final undone = WeekTemplateApply.undo(current, result);

      expect(undone.entries.map((e) => e.id).toSet(), {replaced.id, later.id});
    });

    test('a replaced dish does not return to a place filled again since', () {
      final replaced = _planned(mon, middag, 'gammal');
      final result = WeekTemplateApply.apply(
        plan: _plan([replaced]),
        dishes: [_dish(mon, middag, 'lax')],
        mode: WeekTemplateApplyMode.replace,
      );
      final refilled = _planned(mon, middag, 'nytt');
      final current = result.plan.copyWith(
        entries: [
          for (final e in result.plan.entries)
            if (!result.addedEntryIds.contains(e.id)) e,
          refilled,
        ],
      );

      final undone = WeekTemplateApply.undo(current, result);

      expect(_at(undone, mon, middag), ['nytt']);
    });
  });

  group('a party\'s dishes beside its main one (BUT-2546)', () {
    const sat = DayOfWeek.sat;
    const ovrigt = MealSlot.ovrigt;
    final dessert = _planned(sat, ovrigt, 'tarta').withCourse(
      PartyCourse.dessert,
    );
    final party = _plan([_planned(sat, MealSlot.middag, 'stek'), dessert])
        .copyWith(
          parties: {
            sat: {'nötter'},
          },
        );

    test('are no occupied place for a template', () {
      final only = _plan([dessert]).copyWith(parties: {sat: const {}});

      expect(
        WeekTemplateApply.overlaps(only, [_dish(sat, ovrigt, 'bullar')]),
        isFalse,
      );
    });

    test('stay when a template replaces that day\'s övrigt', () {
      final result = WeekTemplateApply.apply(
        plan: party,
        dishes: [_dish(sat, ovrigt, 'bullar')],
        mode: WeekTemplateApplyMode.replace,
      );

      expect(_at(result.plan, sat, ovrigt), ['tarta', 'bullar']);
      expect(result.removedEntries, isEmpty);
      expect(result.plan.parties, party.parties);
    });

    test('the party stays when a template replaces its main dish, and Ångra '
        'brings the old one back', () {
      final result = WeekTemplateApply.apply(
        plan: party,
        dishes: [_dish(sat, MealSlot.middag, 'lax')],
        mode: WeekTemplateApplyMode.replace,
      );
      expect(_at(result.plan, sat, MealSlot.middag), ['lax']);
      expect(result.plan.parties, party.parties);

      final back = WeekTemplateApply.undo(result.plan, result);
      expect(_at(back, sat, MealSlot.middag), ['stek']);
      expect(_at(back, sat, ovrigt), ['tarta']);
    });
  });
}
