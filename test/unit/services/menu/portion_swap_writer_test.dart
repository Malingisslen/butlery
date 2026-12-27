/// BUT-2488 del 5: a swap on one person's portion as it is written on the
/// week, saved, read back and taken away.
library;

import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan_serialization.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/services/menu/dish_portions.dart';
import 'package:butlery/services/menu/entry_choice_writer.dart';
import 'package:butlery/viewmodels/menu/week_entry_choices.dart';

import 'entry_choice_fixtures.dart';

WeeklyMenuPlan _week(List<EntryVariant> variants, {String? household}) =>
    WeeklyMenuPlan(
      id: 'u_2026-W50',
      userId: household ?? 'u',
      householdId: household,
      weekStartDate: DateTime(2026, 12, 7),
      entries: [
        WeeklyMenuPlanEntry(
          id: 'e1',
          day: DayOfWeek.mon,
          slot: MealSlot.middag,
          recipeId: 'kaka',
          recipeTitle: 'kaka',
          variants: variants,
        ),
      ],
      createdAt: DateTime(2026, 12),
      updatedAt: DateTime(2026, 12),
    );

void main() {
  final kaka = butterOrMargarine();
  const row = '40 g kokosolja';

  EntryVariant swap(String need, {EntryVariantKind? kind}) => EntryVariant(
    ingredientIndex: 0,
    lineHash: LineChoices.hashOf(smorEllerMargarin),
    chosen: row,
    kind: kind ?? EntryVariantKind.portionSwap,
    reasonKey: kind == null ? need : null,
  );
  final choice = EntryVariant(
    ingredientIndex: 0,
    lineHash: LineChoices.hashOf(smorEllerMargarin),
    chosen: 'margarin',
    reasonKey: 'mjölk',
    auto: true,
  );

  List<EntryVariant> saved(WeeklyMenuPlan week) => weeklyMenuPlanFromMap(
    week.id,
    weeklyMenuPlanToFirestore(week),
  ).entries.single.variants;

  test('one row for each need the swap is for', () {
    final week = EntryChoiceWriter.withSwaps(
      _week(const []),
      'e1',
      kaka,
      {0: row},
      portionFor: {
        0: {'mjölk', 'vegansk'},
      },
    )!;
    expect(week.entries.single.variants, [swap('mjölk'), swap('vegansk')]);
    expect(saved(week), week.entries.single.variants);
  });

  test('refused when a row is for a portion and says no need', () {
    expect(
      EntryChoiceWriter.withSwaps(
        _week(const []),
        'e1',
        kaka,
        {
          0: row,
        },
        portionFor: const {0: {}},
      ),
      isNull,
    );
  });

  test('a row beside it that names no need is swapped for everyone', () {
    final rows = EntryChoiceWriter.variantsWith(
      const [],
      kaka,
      {0: row, 1: 'havremjölk'},
      portionFor: const {
        0: {'mjölk'},
      },
    )!;
    expect(
      [for (final v in rows) v.kind],
      [
        EntryVariantKind.portionSwap,
        EntryVariantKind.swap,
      ],
    );
  });

  test('the others keep the choice on the line, a swap for all takes it', () {
    List<EntryVariant> after(Map<int, Set<String>>? portionFor) =>
        EntryChoiceWriter.withSwaps(
          _week([choice]),
          'e1',
          kaka,
          {0: row},
          portionFor: portionFor,
        )!.entries.single.variants;
    expect(
      after({
        0: {'mjölk'},
      }),
      containsAll([choice, swap('mjölk')]),
    );
    expect(after(null), [swap('', kind: EntryVariantKind.swap)]);
  });

  test('whose portion it is never leaves the phone', () {
    final shown = swap('mjölk').sharedBy((
      group: 0,
      self: false,
      names: ['Elsa'],
      unnamed: 0,
      nth: 1,
      portions: 1,
      total: 4,
    ));
    for (final household in [null, 'h1']) {
      final week = _week([shown], household: household);
      final data = weeklyMenuPlanToFirestore(week);
      final rows = data['variants'] as List;
      expect(jsonEncode(rows), isNot(contains('Elsa')));
      expect((rows.single as Map).keys.toSet(), {
        ...swap('mjölk').toFirestore('e1').keys,
      });
      expect((rows.single as Map)['personId'], isNull);
      expect(saved(week), [swap('mjölk')]);
    }
    expect(shown == swap('mjölk'), isFalse);
  });

  test('a stored row that names a person or no need is not read', () {
    for (final wrong in [
      {'personId': 'elsa'},
      {'reasonKey': null},
    ]) {
      final data = weeklyMenuPlanToFirestore(_week([swap('mjölk')]));
      final rows = [
        {...((data['variants'] as List).single as Map), ...wrong},
      ];
      final read = weeklyMenuPlanFromMap('w', {...data, 'variants': rows});
      expect(
        read.entries.single.variants.where((v) => v.isPortionSwap),
        isEmpty,
        reason: '$wrong',
      );
    }
  });

  group('a need nobody has any more', () {
    final now = DateTime(2026, 12, 20, 12);
    PortionHousehold home(DateTime? readAt, {bool has = false}) =>
        PortionHousehold(
          on: true,
          readAt: readAt,
          eaters: [
            if (has)
              const PortionEater(
                memberId: 'elsa',
                allergens: {'mjölk'},
                diets: {},
              ),
          ],
        );
    final week = _week([
      swap('mjölk'),
      swap('', kind: EntryVariantKind.swap),
    ]);
    List<EntryVariant> after(PortionHousehold? home) => withClock(
      Clock.fixed(now),
      () => WeekEntryChoices(
        recipeFor: (_) => kaka,
        scopeFor: (_) => null,
        portionsFor: (_) => home,
      ).apply(week, week).entries.single.variants,
    );

    test('is taken off at the next save; the swap for all stays', () {
      expect(after(home(now)), [swap('', kind: EntryVariantKind.swap)]);
    });

    test('stays while somebody has it', () {
      expect(after(home(now, has: true)), week.entries.single.variants);
    });

    test('stays when the household was not read, or read long ago', () {
      for (final h in [
        null,
        home(null),
        home(now.subtract(const Duration(hours: 1))),
      ]) {
        expect(after(h), week.entries.single.variants);
      }
    });
  });
}
