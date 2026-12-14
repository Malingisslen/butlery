/// BUT-2483: which alternative the app picks on a dish's choice line when the
/// dish is put in a person's own week, which dishes get one, and when a
/// stored choice still counts.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/entry_choice_writer.dart';
import 'package:butlery/services/menu/entry_choices.dart';

import 'entry_choice_fixtures.dart';

const _avoidsMilk = UserAllergenPreferences(
  trackedAllergens: {'mjölk'},
  trackedDietary: {},
);

WeeklyMenuPlanEntry _entry(
  String id,
  String recipeId, {
  DayOfWeek day = DayOfWeek.mon,
  List<EntryVariant> variants = const [],
}) => WeeklyMenuPlanEntry(
  id: id,
  day: day,
  slot: MealSlot.middag,
  recipeId: recipeId,
  recipeTitle: recipeId,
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

EntryVariant _variant(int index, {String chosen = 'margarin'}) => EntryVariant(
  ingredientIndex: index,
  lineHash: LineChoices.hashOf(smorEllerMargarin),
  chosen: chosen,
  reasonKey: 'mjölk',
  auto: true,
);

void main() {
  final kaka = butterOrMargarine();
  final recipes = <String, Recipe>{
    'kaka': kaka,
    'soppa': butterOrMargarine(
      id: 'soppa',
    ),
  };

  WeeklyMenuPlan apply(
    WeeklyMenuPlan next, {
    WeeklyMenuPlan? previous,
    UserAllergenPreferences avoided = _avoidsMilk,
  }) => EntryChoiceWriter.apply(
    next,
    previous: previous,
    recipeFor: (id) => recipes[id],
    avoidedAt: (_, _) => avoided,
  );

  group('choicesFor', () {
    test('picks the alternative free of milk, for milk, set by the app', () {
      final picks = EntryChoiceWriter.choicesFor(
        kaka,
        allergens: {'mjölk'},
        diets: const {},
      );
      expect(picks, [
        EntryVariant(
          ingredientIndex: 0,
          lineHash: LineChoices.hashOf(smorEllerMargarin),
          chosen: 'margarin',
          reasonKey: 'mjölk',
          auto: true,
        ),
      ]);
      expect(picks.single.personId, isNull);
      expect(picks.single.kind, EntryVariantKind.choice);
    });

    test('the allergen goes before the diet as the reason', () {
      final both = EntryChoiceWriter.choicesFor(
        kaka,
        allergens: {'mjölk'},
        diets: {'vegansk'},
      );
      expect(both.single.reasonKey, 'mjölk');
      final dietOnly = EntryChoiceWriter.choicesFor(
        kaka,
        allergens: const {},
        diets: {'vegansk'},
      );
      expect(dietOnly.single.reasonKey, 'vegansk');
    });

    test('nobody avoiding anything gives no choice', () {
      expect(
        EntryChoiceWriter.choicesFor(
          kaka,
          allergens: const {},
          diets: const {},
        ),
        isEmpty,
      );
    });

    test('a line edited since tagging gives no choice', () {
      final edited = butterOrMargarine(
        ingredients: const ['75 g smör eller margarin', '2 dl vetemjöl'],
        taggedLine: smorEllerMargarin,
      );
      expect(
        EntryChoiceWriter.choicesFor(
          edited,
          allergens: {'mjölk'},
          diets: const {},
        ),
        isEmpty,
      );
    });
  });

  group('apply', () {
    test('a new dish gets its choice', () {
      final next = apply(
        _week([_entry('a', 'kaka')]),
        previous: _week(const []),
      );
      expect(next.entries.single.variants, [_variant(0)]);
    });

    test('a dish that stood with the same recipe keeps having none', () {
      final standing = _week([_entry('a', 'kaka')]);
      final next = apply(standing, previous: standing);
      expect(identical(next, standing), isTrue);
    });

    test('a dish whose recipe was swapped gets the new recipe\'s choice', () {
      final next = apply(
        _week([_entry('a', 'soppa')]),
        previous: _week([_entry('a', 'kaka')]),
      );
      expect(next.entries.single.variants, [_variant(0)]);
    });

    test('a dish that arrives with variants keeps them as they are', () {
      final own = _variant(0, chosen: 'smör');
      final next = apply(
        _week([
          _entry('a', 'kaka', variants: [own]),
        ]),
        previous: _week(const []),
      );
      expect(next.entries.single.variants, [own]);
    });

    test('a dish whose recipe is not loaded gets no choice and shops the '
        'first alternative', () {
      final week = _week([_entry('a', 'kaka')]);
      final next = EntryChoiceWriter.apply(
        week,
        previous: null,
        recipeFor: (_) => null,
        avoidedAt: (_, _) => _avoidsMilk,
      );
      expect(identical(next, week), isTrue);
      expect(next.entries.single.variants, isEmpty);
      expect(
        EntryChoices.shoppingNames(kaka, next.entries.single.variants),
        {0: 'smör'},
      );
    });

    test('a household week never gets choices', () {
      final week = _week([_entry('a', 'kaka')], household: 'h');
      expect(identical(apply(week, previous: null), week), isTrue);
    });

    test('a household that avoids nothing gives the week back as it was', () {
      final week = _week([_entry('a', 'kaka')]);
      final next = apply(
        week,
        previous: null,
        avoided: UserAllergenPreferences.none,
      );
      expect(identical(next, week), isTrue);
    });

    test('the week holds at most kMaxWeekVariants', () {
      final full = [
        for (var i = 0; i < kMaxWeekVariants - 1; i++)
          _entry('old$i', 'kaka', variants: [_variant(0)]),
      ];
      final previous = _week(full);
      final next = apply(
        _week([...full, _entry('x', 'kaka'), _entry('y', 'soppa')]),
        previous: previous,
      );
      final byId = {for (final e in next.entries) e.id: e};
      expect(byId['x']!.variants, hasLength(1));
      expect(byId['y']!.variants, isEmpty);
      expect(
        next.entries.fold<int>(0, (n, e) => n + e.variants.length),
        kMaxWeekVariants,
      );
    });
  });

  group('a dish with two choice lines', () {
    final gratang = butterAndCream();

    test('gets a choice on each line, in line order', () {
      final picks = EntryChoiceWriter.choicesFor(
        gratang,
        allergens: {'mjölk'},
        diets: const {},
      );
      expect(picks.map((v) => (v.ingredientIndex, v.chosen)), [
        (0, 'margarin'),
        (1, 'havregrädde'),
      ]);
    });

    test('gets as many as the week has room for', () {
      recipes['gratang'] = gratang;
      addTearDown(() => recipes.remove('gratang'));
      final full = [
        for (var i = 0; i < kMaxWeekVariants - 1; i++)
          _entry('old$i', 'kaka', variants: [_variant(0)]),
      ];
      final next = apply(
        _week([...full, _entry('x', 'gratang')]),
        previous: _week(full),
      );
      expect(next.entries.last.variants.map((v) => v.ingredientIndex), [0]);
    });
  });

  group('withoutChoice', () {
    test('takes away only that line\'s choice', () {
      final week = _week([
        _entry('a', 'kaka', variants: [_variant(0), _variant(1)]),
        _entry('b', 'kaka', variants: [_variant(0)]),
      ]);
      final next = EntryChoiceWriter.withoutChoice(week, 'a', 0);
      expect(next.entries[0].variants, [_variant(1)]);
      expect(next.entries[1].variants, [_variant(0)]);
    });

    test('gives the week back as it was when there is no such choice', () {
      final week = _week([
        _entry('a', 'kaka', variants: [_variant(0)]),
      ]);
      expect(
        identical(EntryChoiceWriter.withoutChoice(week, 'a', 3), week),
        isTrue,
      );
      expect(
        identical(EntryChoiceWriter.withoutChoice(week, 'z', 0), week),
        isTrue,
      );
    });
  });

  group('EntryChoices.current', () {
    test('a choice on the line as tagged, naming an alternative, holds', () {
      expect(EntryChoices.current(kaka, [_variant(0)]), [_variant(0)]);
    });

    test('a choice whose line text changed no longer holds', () {
      final edited = butterOrMargarine(
        ingredients: const ['75 g smör eller margarin', '2 dl vetemjöl'],
      );
      expect(EntryChoices.current(edited, [_variant(0)]), isEmpty);
    });

    test('a choice naming no alternative on the line does not hold', () {
      expect(
        EntryChoices.current(kaka, [_variant(0, chosen: 'olivolja')]),
        isEmpty,
      );
    });

    test('a choice on a line that offers none does not hold', () {
      expect(EntryChoices.current(kaka, [_variant(1)]), isEmpty);
    });

    test('a swap is not read as a choice', () {
      final swap = EntryVariant(
        ingredientIndex: 0,
        lineHash: LineChoices.hashOf(smorEllerMargarin),
        chosen: 'margarin',
        kind: EntryVariantKind.swap,
      );
      expect(EntryChoices.current(kaka, [swap]), isEmpty);
    });

    test('a tagged line past the recipe\'s last row is no choice line', () {
      final short = butterOrMargarine(ingredients: const [smorEllerMargarin]);
      final pastEnd = short.copyWith(
        tagResult: short.tagResult!.copyWith(
          lineChoices: LineChoices(
            lines: [
              ChoosableLine(
                index: 2,
                hash: LineChoices.hashOf(smorEllerMargarin),
                alternatives:
                    short.tagResult!.lineChoices!.lines.single.alternatives,
              ),
            ],
            freeAllergens: const {'mjölk'},
            freeDiets: const {},
          ),
        ),
      );
      expect(EntryChoices.lineAt(pastEnd, 2), isNull);
      expect(EntryChoices.current(pastEnd, [_variant(2)]), isEmpty);
      expect(EntryChoices.shoppingNames(pastEnd, [_variant(2)]), isEmpty);
    });

    test('the first choice on a line wins', () {
      final second = _variant(0, chosen: 'smör');
      expect(EntryChoices.current(kaka, [_variant(0), second]), [_variant(0)]);
    });
  });

  group('EntryChoices.shoppingNames', () {
    test('the chosen alternative, else the first the line offers', () {
      expect(EntryChoices.shoppingNames(kaka, [_variant(0)]), {0: 'margarin'});
      expect(EntryChoices.shoppingNames(kaka), {0: 'smör'});
    });

    test('a line edited since tagging is not a choice line', () {
      final edited = butterOrMargarine(
        ingredients: const ['75 g smör eller margarin', '2 dl vetemjöl'],
        taggedLine: smorEllerMargarin,
      );
      expect(EntryChoices.shoppingNames(edited, [_variant(0)]), isEmpty);
    });
  });
}
