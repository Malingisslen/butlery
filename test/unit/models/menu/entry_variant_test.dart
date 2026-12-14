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
        _row('e1', {'kind': 'other'}),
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

    test('never writes variants', () {
      final data = weeklyMenuPlanToFirestore(
        household([
          _entry('e1', [_margarin()]),
        ]),
      );
      expect(data, isNot(contains('variants')));
      expect(data.toString(), isNot(contains('margarin')));
    });

    test('never reads variants', () {
      final plan = household([_entry('e1')]);
      final data = weeklyMenuPlanToFirestore(plan)..['variants'] = [_row('e1')];
      expect(
        weeklyMenuPlanFromMap(plan.id, data).entries.single.variants,
        isEmpty,
      );
    });
  });

  test('a moved dish keeps its variants', () {
    final moved = _entry('e1', [_margarin()]).copyWith(day: DayOfWeek.fri);
    expect(moved.variants, [_margarin()]);
    expect(moved.withChanged(null).variants, [_margarin()]);
  });
}
