/// The stored form of what a box was cooked with (BUT-2488). A box that has
/// lost its swap reads as the written recipe, so nothing here may turn into
/// "no swap" on the way.
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/box_swaps.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/tagging/line_choices.dart';

final _hash = LineChoices.hashOf('2 dl vispgrädde');
final _row = {
  'ingredientIndex': 0,
  'lineHash': _hash,
  'chosen': '2 dl havregrädde',
};
final _swap = EntryVariant(
  kind: EntryVariantKind.swap,
  ingredientIndex: 0,
  lineHash: _hash,
  chosen: '2 dl havregrädde',
);

void main() {
  test('a swap is written with its row and nothing about who or why', () {
    expect(BoxSwaps.toList([_swap]), [_row]);
    expect(BoxSwaps.fromList([_row]), [_swap]);
  });

  test('no swaps read as none', () {
    expect(BoxSwaps.fromList(null), isEmpty);
    expect(BoxSwaps.fromList(const <Object>[]), isEmpty);
  });

  final broken = <String, Object>{
    'not a list': 'havregrädde',
    'a row that is no map': ['havregrädde'],
    'a row without its hash': [
      {'ingredientIndex': 0, 'chosen': 'x'},
    ],
    'a row of the wrong type': [
      {..._row, 'ingredientIndex': '0'},
    ],
    'a row with something this app does not know': [
      {..._row, 'personId': 'p1'},
    ],
    'the marker': [
      {'unreadable': true},
    ],
  };
  for (final MapEntry(key: what, value: raw) in broken.entries) {
    test('$what reads as unreadable, never as no swap', () {
      final read = BoxSwaps.fromList(raw);
      expect(read.single.kind, EntryVariantKind.unreadable);
      expect(read.single.isChoice, isFalse);
    });
  }

  test('a row this app does not know is written back as it was', () {
    final raw = [
      {..._row, 'personId': 'p1'},
    ];
    expect(BoxSwaps.toList(BoxSwaps.fromList(raw)), raw);
  });

  test('more than the rules take is kept as unreadable, not cut', () {
    expect(BoxSwaps.toList(List.filled(BoxSwaps.maxRows + 1, _swap)), [
      {'unreadable': true},
    ]);
  });

  test('a meal box reads its swaps and copies them', () {
    final box = MealBox.fromMap('b1', {
      'recipeTitle': 'Sås',
      'location': 'freezer',
      'storedOn': Timestamp.fromDate(DateTime(2026, 1, 2)),
      'count': 2,
      'swaps': [_row],
    });
    expect(box.swaps, [_swap]);
    expect(box.copyWith(count: 1).swaps, [_swap]);
  });

  test('a lunchbox carries its swaps through the stored week', () {
    const box = Lunchbox(
      source: LunchboxSource.leftovers,
      fromPreviousWeek: true,
      recipeId: 'r1',
      recipeTitle: 'Sås',
    );
    final stored = box.withSwaps([_swap]).toMap();
    expect(stored['swaps'], [_row]);
    expect(Lunchbox.fromMap(stored).swaps, [_swap]);
    expect(box.toMap().containsKey('swaps'), isFalse);
  });

  test('a leftover evening keeps its mark when it is given swaps', () {
    const evening = Lunchbox(
      source: LunchboxSource.leftovers,
      fromDay: DayOfWeek.mon,
      portions: 2,
      dinner: LeftoverDinner.asked,
    );
    expect(evening.withSwaps([_swap]).dinner, LeftoverDinner.asked);
  });

  test('a lunch of the week\'s middag was cooked as that middag', () {
    final week = WeeklyMenuPlan(
      id: 'u_2026-W50',
      userId: 'u',
      weekStartDate: DateTime(2026, 12, 7),
      entries: [
        WeeklyMenuPlanEntry(
          id: 'e1',
          day: DayOfWeek.mon,
          slot: MealSlot.middag,
          recipeId: 'r1',
          recipeTitle: 'Sås',
          variants: [_swap],
        ),
      ],
      createdAt: DateTime(2026, 12),
      updatedAt: DateTime(2026, 12),
    );
    const box = Lunchbox(
      source: LunchboxSource.leftovers,
      fromDay: DayOfWeek.mon,
    );
    expect(box.variantsIn(week), [_swap]);
  });
}
