import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan_serialization.dart';
import 'package:flutter_test/flutter_test.dart';

const _hash = '0123456789abcdef';

EntryVariant _margarin({String? reasonKey = 'mjölk', bool auto = true}) =>
    EntryVariant(
      ingredientIndex: 3,
      lineHash: _hash,
      chosen: 'margarin',
      reasonKey: reasonKey,
      auto: auto,
    );

WeeklyMenuPlanEntry _entry(
  String id, [
  List<EntryVariant> variants = const [],
]) => WeeklyMenuPlanEntry(
  id: id,
  day: DayOfWeek.mon,
  slot: MealSlot.middag,
  recipeId: 'r-$id',
  recipeTitle: 'Rätt $id',
  variants: variants,
);

WeeklyMenuPlan _own(List<WeeklyMenuPlanEntry> entries) => WeeklyMenuPlan.empty(
  userId: 'u1',
  date: DateTime(2026, 12, 7),
).copyWith(entries: entries);

Map<String, dynamic> _row(
  String entryId, [
  Map<String, dynamic> over = const {},
]) => {..._margarin().toFirestore(entryId), ...over};

void main() {
  group('a person\'s own week', () {
    test('keeps each dish\'s variants through a save and a read', () {
      final plan = _own([
        _entry('e1', [_margarin()]),
        _entry('e2'),
      ]);
      final data = weeklyMenuPlanToFirestore(plan);
      expect(data['variants'], [_margarin().toFirestore('e1')]);

      final read = weeklyMenuPlanFromMap(plan.id, data);
      expect(read.entries.first.variants, [_margarin()]);
      expect(read.entries.last.variants, isEmpty);
    });

    test('writes no variants key when no dish has one', () {
      expect(
        weeklyMenuPlanToFirestore(_own([_entry('e1')])),
        isNot(contains('variants')),
      );
    });

    test('stores the variants on the week, never inside a dish', () {
      final entries =
          weeklyMenuPlanToFirestore(
                _own([
                  _entry('e1', [_margarin()]),
                ]),
              )['entries']
              as List;
      expect((entries.single as Map).containsKey('variants'), isFalse);
      // The map a group's week and a share are built from.
      expect(_entry('e1', [_margarin()]).toMap(), isNot(contains('variants')));
      expect(
        _entry('e1', [_margarin()]).toMap().toString(),
        isNot(contains('mjölk')),
      );
    });

    test('writes at most $kMaxWeekVariants variants, in dish order', () {
      final plan = _own([
        for (var i = 0; i < kMaxWeekVariants + 1; i++)
          _entry('e$i', [_margarin()]),
      ]);
      final rows = weeklyMenuPlanToFirestore(plan)['variants'] as List;
      expect(rows, hasLength(kMaxWeekVariants));
      expect((rows.last as Map)['entryId'], 'e${kMaxWeekVariants - 1}');
    });

    test('reads at most $kMaxWeekVariants rows', () {
      final plan = _own([
        for (var i = 0; i < kMaxWeekVariants + 1; i++) _entry('e$i'),
      ]);
      final data = weeklyMenuPlanToFirestore(plan)
        ..['variants'] = [
          for (var i = 0; i < kMaxWeekVariants + 1; i++) _row('e$i'),
        ];
      final read = weeklyMenuPlanFromMap(plan.id, data);
      expect(read.entries[kMaxWeekVariants - 1].variants, hasLength(1));
      expect(read.entries[kMaxWeekVariants].variants, isEmpty);
    });

    test('rows naming a removed dish do not use up the read cap', () {
      final plan = _own([
        for (var i = 0; i < kMaxWeekVariants; i++) _entry('live$i'),
      ]);
      final data = weeklyMenuPlanToFirestore(plan)
        ..['variants'] = [
          for (var i = 0; i < 3; i++) _row('gone$i'),
          for (var i = 0; i < kMaxWeekVariants; i++) _row('live$i'),
        ];
      final read = weeklyMenuPlanFromMap(plan.id, data);
      expect(
        read.entries.map((e) => e.variants.length),
        everyElement(1),
      );
    });

    test('does not write a variant outside its bounds', () {
      final tooLong = EntryVariant(
        ingredientIndex: 0,
        lineHash: _hash,
        chosen: 'x' * (kMaxVariantChosenLength + 1),
      );
      final plan = _own([
        _entry('e1', [tooLong, _margarin()]),
      ]);
      expect(weeklyMenuPlanToFirestore(plan)['variants'], [
        _margarin().toFirestore('e1'),
      ]);
    });

    // One row per read: a list longer than the read cap would leave its tail
    // unread, and the test would pass for that reason alone.
    test('drops a malformed row and a row naming no dish on the week', () {
      final plan = _own([_entry('e1')]);
      final rows = <Object>[
        _row('e1', {'note': 'x'}),
        _row('e1', {'ingredientIndex': '3'}),
        _row('e1', {'ingredientIndex': -1}),
        _row('e1', {'ingredientIndex': kMaxVariantIngredientIndex + 1}),
        _row('e1', {'lineHash': 'short'}),
        _row('e1', {'chosen': ''}),
        _row('e1', {'reasonKey': 7}),
        _row('e1', {'reasonKey': 'k' * (kMaxVariantReasonKeyLength + 1)}),
        _row('e1', {'auto': 'yes'}),
        _row('e1', {'personId': 9}),
        _row('e1', {'personId': 'p' * (kMaxVariantIdLength + 1)}),
        _row('elsewhere'),
        {..._row('e1')}..remove('personId'),
        'margarin',
      ];
      for (final row in rows) {
        final data = weeklyMenuPlanToFirestore(plan)..['variants'] = [row];
        expect(
          weeklyMenuPlanFromMap(plan.id, data).entries.single.variants,
          isEmpty,
          reason: '$row',
        );
      }
      // Control: the same read keeps a well-formed row.
      final ok = weeklyMenuPlanToFirestore(plan)..['variants'] = [_row('e1')];
      expect(weeklyMenuPlanFromMap(plan.id, ok).entries.single.variants, [
        _margarin(),
      ]);
    });

    test('keeps a variant at exactly each bound through a save and a read', () {
      final entryId = 'e' * kMaxVariantIdLength;
      final atBounds = EntryVariant(
        ingredientIndex: kMaxVariantIngredientIndex,
        lineHash: _hash,
        chosen: 'x' * kMaxVariantChosenLength,
        reasonKey: 'k' * kMaxVariantReasonKeyLength,
        personId: 'p' * kMaxVariantIdLength,
      );
      final plan = _own([
        _entry(entryId, [atBounds]),
      ]);

      final data = weeklyMenuPlanToFirestore(plan);
      expect(data['variants'], [atBounds.toFirestore(entryId)]);
      expect(weeklyMenuPlanFromMap(plan.id, data).entries.single.variants, [
        atBounds,
      ]);
    });

    // BUT-2488: a dish that lost its swap would be judged as the recipe is
    // written, so a row this version cannot read is kept and never dropped.
    test('a row of a kind from a later version goes back as it was', () {
      final plan = _own([_entry('e1')]);
      final rows = [
        _row('e1', {'kind': 'portionSwap', 'amount': '2 dl'}),
        _row('e1', {'kind': 'swap', 'amount': '2 dl'}),
      ];
      final data = weeklyMenuPlanToFirestore(plan)..['variants'] = rows;
      final read = weeklyMenuPlanFromMap(plan.id, data);
      expect(
        read.entries.single.variants.map((v) => v.kind),
        everyElement(EntryVariantKind.unreadable),
      );
      expect(weeklyMenuPlanToFirestore(read)['variants'], rows);
    });

    test('a swap survives a week that already holds every choice it may', () {
      final plan = _own([
        for (var i = 0; i < kMaxWeekVariants; i++) _entry('e$i'),
        _entry('last'),
      ]);
      final swap = _row('last', {'kind': 'swap', 'auto': false});
      final data = weeklyMenuPlanToFirestore(plan)
        ..['variants'] = [
          for (var i = 0; i < kMaxWeekVariants; i++) _row('e$i'),
          swap,
        ];
      final read = weeklyMenuPlanFromMap(plan.id, data);
      expect(read.entries.last.variants.single.kind, EntryVariantKind.swap);
      final written = weeklyMenuPlanToFirestore(read)['variants'] as List;
      expect(written, contains(equals(swap)));
      expect(written, hasLength(kMaxWeekVariants));
    });

    test('reads a well-formed row with every optional field set', () {
      final plan = _own([_entry('e1')]);
      final data = weeklyMenuPlanToFirestore(plan)
        ..['variants'] = [
          _row('e1', {
            'kind': 'swap',
            'reasonKey': null,
            'auto': false,
            'personId': 'p1',
          }),
        ];
      expect(weeklyMenuPlanFromMap(plan.id, data).entries.single.variants, [
        const EntryVariant(
          ingredientIndex: 3,
          lineHash: _hash,
          chosen: 'margarin',
          kind: EntryVariantKind.swap,
          personId: 'p1',
        ),
      ]);
    });
  });

  group('a household week', () {
    WeeklyMenuPlan household(List<WeeklyMenuPlanEntry> entries) =>
        WeeklyMenuPlan.emptyHousehold(
          householdId: 'h1',
          date: DateTime(2026, 12, 7),
        ).copyWith(entries: entries);

    test('writes a variant made for a reason, with no person', () {
      final data = weeklyMenuPlanToFirestore(
        household([
          _entry('e1', [_margarin()]),
        ]),
      );
      expect(data['variants'], [_margarin().toFirestore('e1')]);
      expect((data['variants'] as List).single['personId'], isNull);
    });

    test('keeps a variant through a save and a read', () {
      final plan = household([
        _entry('e1', [_margarin()]),
      ]);
      final read = weeklyMenuPlanFromMap(
        plan.id,
        weeklyMenuPlanToFirestore(plan),
      );
      expect(read.entries.single.variants, [_margarin()]);
    });

    const swap = EntryVariant(
      kind: EntryVariantKind.swap,
      ingredientIndex: 0,
      lineHash: _hash,
      chosen: '2 dl havregrädde',
    );

    test('keeps a swap made for no reason through a save and a read', () {
      final plan = household([
        _entry('e1', [swap]),
      ]);
      final read = weeklyMenuPlanFromMap(
        plan.id,
        weeklyMenuPlanToFirestore(plan),
      );
      expect(read.entries.single.variants, const [swap]);
    });

    test('writes a swap before the choices when the week is full', () {
      final data = weeklyMenuPlanToFirestore(
        household([
          for (var i = 0; i < kMaxHouseholdWeekVariants; i++)
            _entry('e$i', [_margarin()]),
          _entry('last', [swap]),
        ]),
      );
      final rows = data['variants'] as List;
      expect(rows, hasLength(kMaxHouseholdWeekVariants));
      expect(rows.first, swap.toFirestore('last'));
    });

    // BUT-2488: a swap left out would leave its dish judged as written.
    test('refuses to write more swaps than the week stores, instead of '
        'dropping one', () {
      const swap = EntryVariant(
        kind: EntryVariantKind.swap,
        ingredientIndex: 0,
        lineHash: _hash,
        chosen: '2 dl havregrädde',
      );
      List<WeeklyMenuPlanEntry> swapped(int n) => [
        for (var i = 0; i < n; i++) _entry('e$i', [swap]),
      ];
      for (final (build, cap) in [
        (household, kMaxHouseholdWeekVariants),
        (_own, kMaxWeekVariants),
      ]) {
        expect(
          weeklyMenuPlanToFirestore(build(swapped(cap)))['variants'],
          hasLength(cap),
        );
        expect(
          () => weeklyMenuPlanToFirestore(build(swapped(cap + 1))),
          throwsStateError,
          reason: 'cap $cap',
        );
      }
    });

    test('does not write a variant without a reasonKey', () {
      final data = weeklyMenuPlanToFirestore(
        household([
          _entry('e1', [_margarin(reasonKey: null)]),
        ]),
      );
      expect(data, isNot(contains('variants')));
    });

    test('writes a variant with its person taken off', () {
      final data = weeklyMenuPlanToFirestore(
        household([
          _entry('e1', [
            const EntryVariant(
              ingredientIndex: 3,
              lineHash: _hash,
              chosen: 'margarin',
              reasonKey: 'mjölk',
              personId: 'p-elsa',
            ),
          ]),
        ]),
      );
      expect(data['variants'], [_margarin(auto: false).toFirestore('e1')]);
      expect(data.toString(), isNot(contains('p-elsa')));
    });

    test(
      'writes at most $kMaxHouseholdWeekVariants variants, in dish order',
      () {
        final data = weeklyMenuPlanToFirestore(
          household([
            for (var i = 0; i < kMaxHouseholdWeekVariants + 1; i++)
              _entry('e$i', [_margarin()]),
          ]),
        );
        final rows = data['variants'] as List;
        expect(rows, hasLength(kMaxHouseholdWeekVariants));
        expect(
          (rows.last as Map)['entryId'],
          'e${kMaxHouseholdWeekVariants - 1}',
        );
        expect(kMaxHouseholdWeekVariants, lessThan(kMaxWeekVariants));
      },
    );

    test('reads at most $kMaxHouseholdWeekVariants rows', () {
      final plan = household([
        for (var i = 0; i < kMaxHouseholdWeekVariants + 1; i++) _entry('e$i'),
      ]);
      final data = weeklyMenuPlanToFirestore(plan)
        ..['variants'] = [
          for (var i = 0; i < kMaxHouseholdWeekVariants + 1; i++) _row('e$i'),
        ];
      final read = weeklyMenuPlanFromMap(plan.id, data);
      expect(
        read.entries[kMaxHouseholdWeekVariants - 1].variants,
        hasLength(1),
      );
      expect(read.entries[kMaxHouseholdWeekVariants].variants, isEmpty);
    });

    test('rows naming a removed dish do not use up the read cap', () {
      final plan = household([
        for (var i = 0; i < kMaxHouseholdWeekVariants; i++) _entry('live$i'),
      ]);
      final data = weeklyMenuPlanToFirestore(plan)
        ..['variants'] = [
          for (var i = 0; i < 3; i++) _row('gone$i'),
          for (var i = 0; i < kMaxHouseholdWeekVariants; i++) _row('live$i'),
        ];
      final read = weeklyMenuPlanFromMap(plan.id, data);
      expect(
        read.entries.map((e) => e.variants.length),
        everyElement(1),
      );
    });

    test('drops a row naming a person or no reasonKey on read', () {
      final plan = household([_entry('e1')]);
      for (final over in <Map<String, dynamic>>[
        {'personId': 'p1'},
        {'reasonKey': null},
      ]) {
        final data = weeklyMenuPlanToFirestore(plan)
          ..['variants'] = [_row('e1', over)];
        expect(
          weeklyMenuPlanFromMap(plan.id, data).entries.single.variants,
          isEmpty,
          reason: '$over',
        );
      }
      // Control: the same read keeps a well-formed row.
      final ok = weeklyMenuPlanToFirestore(plan)..['variants'] = [_row('e1')];
      expect(weeklyMenuPlanFromMap(plan.id, ok).entries.single.variants, [
        _margarin(),
      ]);
    });
  });

  test('a moved dish keeps its variants', () {
    final moved = _entry('e1', [_margarin()]).copyWith(day: DayOfWeek.fri);
    expect(moved.variants, [_margarin()]);
    expect(moved.withChanged(null).variants, [_margarin()]);
  });
}
