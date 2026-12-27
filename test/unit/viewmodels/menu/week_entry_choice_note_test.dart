/// BUT-2483 del C: what the row under a dish says, and the way back from
/// "byt tillbaka".
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/entry_choice_writer.dart';
import 'package:butlery/services/menu/entry_choices.dart';
import 'package:butlery/viewmodels/menu/week_entry_choices.dart';

import '../../services/menu/entry_choice_fixtures.dart';

WeeklyMenuPlanEntry _entry(List<EntryVariant> variants, {String id = 'a'}) =>
    WeeklyMenuPlanEntry(
      id: id,
      day: DayOfWeek.mon,
      slot: MealSlot.middag,
      recipeId: 'kaka',
      recipeTitle: 'kaka',
      variants: variants,
    );

WeeklyMenuPlan _week(List<WeeklyMenuPlanEntry> entries) => WeeklyMenuPlan(
  id: 'u_2026-W50',
  userId: 'u',
  weekStartDate: DateTime(2026, 12, 7),
  entries: entries,
  createdAt: DateTime(2026, 12, 1),
  updatedAt: DateTime(2026, 12, 1),
);

void main() {
  final recipe = butterOrMargarine();
  final line = recipe.tagResult!.lineChoices!.lines.first;
  final margarine = EntryVariant(
    ingredientIndex: 0,
    lineHash: line.hash,
    chosen: 'margarin',
    reasonKey: 'mjölk',
    auto: true,
  );

  WeekEntryChoices choices({Recipe? Function(String)? recipeFor}) =>
      WeekEntryChoices(
        recipeFor: recipeFor ?? (id) => id == 'kaka' ? recipe : null,
        scopeFor: (_) => null,
      );

  // BUT-2740: the server takes the reason away when nobody has the need.
  test('a choice whose reason is gone is still read, shown, bought and saved '
      'on the own week', () {
    final bare = EntryVariant(
      ingredientIndex: margarine.ingredientIndex,
      lineHash: margarine.lineHash,
      chosen: margarine.chosen,
      auto: true,
    );
    final stored = _week([
      _entry([margarine]),
    ]).toFirestore();
    ((stored['variants'] as List).single as Map)['reasonKey'] = null;

    final week = WeeklyMenuPlan.fromMap('u_2026-W50', stored);
    final entry = week.entries.single;

    expect(entry.variants, [bare]);
    expect(choices().noteFor(entry, plan: week)?.variant.chosen, 'margarin');
    expect(EntryChoices.picksToCook(recipe, entry.variants), {0: 'margarin'});
    expect(EntryChoices.shoppingNames(recipe, entry.variants)[0], 'margarin');
    expect(
      choices().apply(week, week).toFirestore()['variants'],
      stored['variants'],
    );
  });

  group('noteFor', () {
    test('words the pick against the first alternative', () {
      final note = choices().noteFor(_entry([margarine]));
      expect(note?.variant.chosen, 'margarin');
      expect(note?.original, 'smör');
      expect(note?.more, 0);
    });

    test('counts the other choices the dish needs', () {
      final gratin = butterAndCream(id: 'kaka');
      EntryVariant pick(int index, String chosen) => EntryVariant(
        ingredientIndex: index,
        lineHash: gratin.tagResult!.lineChoices!.lines[index].hash,
        chosen: chosen,
        reasonKey: 'mjölk',
      );
      int? more(EntryVariant second) => choices(
        recipeFor: (_) => gratin,
      ).noteFor(_entry([pick(0, 'margarin'), second]))?.more;

      expect(more(pick(1, 'havregrädde')), 1);
      // Cream holds the milk it was picked against: nothing to follow.
      expect(more(pick(1, 'grädde')), 0);
    });

    test('says nothing for a dish with no choice', () {
      expect(choices().noteFor(_entry(const [])), isNull);
    });

    test('says nothing when the pick is the first alternative itself', () {
      final first = EntryVariant(
        ingredientIndex: 0,
        lineHash: line.hash,
        chosen: 'smör',
      );
      expect(choices().noteFor(_entry([first])), isNull);
    });

    test('says nothing when the recipe is not loaded', () {
      expect(
        choices(recipeFor: (_) => null).noteFor(_entry([margarine])),
        isNull,
      );
    });

    test('says nothing for a choice made on a line that has since changed', () {
      final stale = EntryVariant(
        ingredientIndex: 0,
        lineHash: 'old-hash',
        chosen: 'margarin',
      );
      expect(choices().noteFor(_entry([stale])), isNull);
    });
  });

  group('withChoice', () {
    test('puts the choice back where withoutChoice took it', () {
      final week = _week([
        _entry([margarine]),
      ]);
      final away = EntryChoiceWriter.withoutChoice(week, 'a', 0);
      expect(away.entries.single.variants, isEmpty);
      final back = EntryChoiceWriter.withChoice(away, 'a', margarine);
      expect(back.entries.single.variants, [margarine]);
    });

    test('replaces a choice on the same line rather than doubling it', () {
      final week = _week([
        _entry([margarine]),
      ]);
      final other = EntryVariant(
        ingredientIndex: 0,
        lineHash: line.hash,
        chosen: 'smör',
      );
      final next = EntryChoiceWriter.withChoice(week, 'a', other);
      expect(next.entries.single.variants, [other]);
    });

    test('gives the week back when the dish is gone', () {
      final week = _week([_entry(const [])]);
      expect(
        identical(EntryChoiceWriter.withChoice(week, 'zz', margarine), week),
        isTrue,
      );
    });

    test('refuses a choice the week has no room left for', () {
      final full = [
        for (var i = 0; i < kMaxWeekVariants; i++)
          _entry([
            EntryVariant(
              ingredientIndex: 0,
              lineHash: line.hash,
              chosen: 'margarin',
            ),
          ], id: 'd$i'),
        _entry(const [], id: 'free'),
      ];
      final week = _week(full);
      final next = EntryChoiceWriter.withChoice(week, 'free', margarine);
      expect(identical(next, week), isTrue);
    });

    test('refuses a variant outside the bounds', () {
      final week = _week([_entry(const [])]);
      final tooLong = EntryVariant(
        ingredientIndex: 0,
        lineHash: line.hash,
        chosen: 'x' * (kMaxVariantChosenLength + 1),
      );
      expect(
        identical(EntryChoiceWriter.withChoice(week, 'a', tooLong), week),
        isTrue,
      );
    });
  });
}
