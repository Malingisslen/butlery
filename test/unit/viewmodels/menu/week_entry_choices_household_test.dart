/// H-56/H-57/H-82: on a household week the choices come only from what the
/// household's members share, and the row under a dish says who it is for.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/viewmodels/menu/household_choice_sources.dart';
import 'package:butlery/viewmodels/menu/week_entry_choices.dart';

import '../../services/menu/entry_choice_fixtures.dart';

WeeklyMenuPlanEntry _entry(
  String id, {
  List<EntryVariant> variants = const [],
}) => WeeklyMenuPlanEntry(
  id: id,
  day: DayOfWeek.mon,
  slot: MealSlot.middag,
  recipeId: 'kaka',
  recipeTitle: 'kaka',
  variants: variants,
);

WeeklyMenuPlan _week(List<WeeklyMenuPlanEntry> entries, {String? household}) =>
    WeeklyMenuPlan(
      id: 'u_2026-W50',
      userId: 'u',
      weekStartDate: DateTime(2026, 12, 7),
      entries: entries,
      createdAt: DateTime(2026, 12, 1),
      updatedAt: DateTime(2026, 12, 1),
      householdId: household,
    );

HouseholdChoiceSource _source(
  Set<String> allergens, {
  String? name,
  bool self = false,
}) => HouseholdChoiceSource(
  allergens: allergens,
  diets: const {},
  name: name,
  isSelf: self,
);

final _readAt = DateTime(2026, 12, 20, 12);

void main() {
  final recipe = butterOrMargarine();
  final line = recipe.tagResult!.lineChoices!.lines.first;
  EntryVariant variantFor(String key) => EntryVariant(
    ingredientIndex: 0,
    lineHash: line.hash,
    chosen: 'margarin',
    reasonKey: key,
    auto: true,
  );

  var scopeAsked = 0;
  setUp(() => scopeAsked = 0);

  WeekEntryChoices choices(HouseholdChoiceSnapshot? snapshot) =>
      WeekEntryChoices(
        recipeFor: (id) => id == 'kaka' ? recipe : null,
        scopeFor: (_) {
          scopeAsked++;
          return null;
        },
        householdFor: (_) => snapshot,
      );

  group('apply on a household week', () {
    test('chooses against what the sources avoid, not the wish', () {
      final snapshot = HouseholdChoiceSnapshot([
        _source({'mjölk'}, name: 'Elsa'),
      ]);
      final next = choices(snapshot).apply(
        _week([_entry('a')], household: 'h'),
        _week(const [], household: 'h'),
        wish: {'ägg'},
      );
      expect(next.entries.single.variants.map((v) => v.chosen), ['margarin']);
      expect(next.entries.single.variants.single.reasonKey, 'mjölk');
    });

    test('a wish for milk-free adds nothing the sources do not avoid', () {
      final snapshot = HouseholdChoiceSnapshot([
        _source({'ägg'}),
      ]);
      final week = _week([_entry('a')], household: 'h');
      final next = choices(snapshot).apply(
        week,
        _week(const [], household: 'h'),
        wish: {'mjölk'},
      );
      expect(next.entries.single.variants, isEmpty);
    });

    test('never asks the allergen scope', () {
      choices(
        HouseholdChoiceSnapshot([
          _source({'mjölk'}),
        ]),
      ).apply(
        _week([_entry('a')], household: 'h'),
        null,
      );
      expect(scopeAsked, 0);
    });

    test('with no snapshot read yet gives the week back as it was', () {
      final week = _week([_entry('a')], household: 'h');
      expect(identical(choices(null).apply(week, null), week), isTrue);
    });

    test('without a household reader gives the week back as it was', () {
      final week = _week([_entry('a')], household: 'h');
      final bare = WeekEntryChoices(
        recipeFor: (_) => recipe,
        scopeFor: (_) => null,
      );
      expect(identical(bare.apply(week, null), week), isTrue);
    });

    test(
      'takes away a choice no source explains while the sources are fresh',
      () {
        final old = _entry('old', variants: [variantFor('ägg')]);
        final week = _week([old], household: 'h');
        final snapshot = HouseholdChoiceSnapshot([
          _source({'nötter'}),
        ], readAt: _readAt);
        final next = withClock(
          Clock.fixed(_readAt.add(const Duration(minutes: 1))),
          () => choices(snapshot).apply(week, week),
        );
        expect(next.entries.single.variants, isEmpty);
      },
    );

    test('keeps a choice another source still needs, under its key', () {
      final old = _entry('old', variants: [variantFor('laktos')]);
      final week = _week([old], household: 'h');
      final snapshot = HouseholdChoiceSnapshot([
        _source({'mjölk'}),
      ], readAt: _readAt);
      final next = withClock(
        Clock.fixed(_readAt),
        () => choices(snapshot).apply(week, week),
      );
      expect(next.entries.single.variants, [variantFor('mjölk')]);
    });

    test('keeps a choice a source explains', () {
      final old = _entry('old', variants: [variantFor('mjölk')]);
      final week = _week([old], household: 'h');
      final snapshot = HouseholdChoiceSnapshot([
        _source({'mjölk'}),
      ], readAt: _readAt);
      final next = withClock(
        Clock.fixed(_readAt),
        () => choices(snapshot).apply(week, week),
      );
      expect(next.entries.single.variants, [variantFor('mjölk')]);
    });

    test('keeps every choice when the snapshot may be behind', () {
      final old = _entry('old', variants: [variantFor('ägg')]);
      final week = _week([old], household: 'h');
      final stale = HouseholdChoiceSnapshot([
        _source({'mjölk'}),
      ], readAt: _readAt);
      final next = withClock(
        Clock.fixed(_readAt.add(const Duration(hours: 1))),
        () => choices(stale).apply(week, week),
      );
      expect(next.entries.single.variants, [variantFor('ägg')]);

      final inMemory = HouseholdChoiceSnapshot([
        _source({'mjölk'}),
      ]);
      expect(
        choices(inMemory).apply(week, week).entries.single.variants,
        [variantFor('ägg')],
      );
    });
  });

  group('noteFor on a household week', () {
    final household = _week([_entry('a')], household: 'h');
    final dish = _entry('a', variants: [variantFor('mjölk')]);

    test('names who the choice is for', () {
      final snapshot = HouseholdChoiceSnapshot([
        _source({'mjölk'}, name: 'Elsa'),
        _source({'mjölk'}, self: true),
      ]);
      final note = choices(snapshot).noteFor(dish, plan: household);
      expect(note?.variant.chosen, 'margarin');
      expect(note?.original, 'smör');
      expect(note?.who?.names, ['Elsa']);
      expect(note?.who?.self, isTrue);
    });

    test('counts a choice nobody at home explains, without a name', () {
      final gratin = butterAndCream(id: 'kaka');
      final guest = EntryVariant(
        ingredientIndex: 1,
        lineHash: gratin.tagResult!.lineChoices!.lines[1].hash,
        chosen: 'havregrädde',
        reasonKey: 'laktos',
      );
      final note =
          WeekEntryChoices(
            recipeFor: (_) => gratin,
            scopeFor: (_) => null,
            householdFor: (_) => HouseholdChoiceSnapshot([
              _source({'mjölk'}, name: 'Elsa'),
            ]),
          ).noteFor(
            _entry('a', variants: [variantFor('mjölk'), guest]),
            plan: household,
          );
      expect(note?.variant.chosen, 'margarin');
      expect(note?.who?.names, ['Elsa']);
      expect(note?.more, 1);
    });

    test('says nothing with no snapshot', () {
      expect(choices(null).noteFor(dish, plan: household), isNull);
    });

    test('says nothing when no source avoids the choice\'s key any more', () {
      final snapshot = HouseholdChoiceSnapshot([
        _source({'ägg'}),
      ]);
      expect(choices(snapshot).noteFor(dish, plan: household), isNull);
    });

    test(
      'a person\'s own week still words it "i stället för", with no who',
      () {
        final snapshot = HouseholdChoiceSnapshot([
          _source({'mjölk'}),
        ]);
        final note = choices(
          snapshot,
        ).noteFor(dish, plan: _week([dish]));
        expect(note?.who, isNull);
        expect(note?.original, 'smör');
      },
    );
  });
}
