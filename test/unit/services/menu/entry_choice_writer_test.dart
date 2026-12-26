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

import '../../../infrastructure/mocks/fake_swap_reader.dart';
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

    test('a household week gets choices too', () {
      final week = _week([_entry('a', 'kaka')], household: 'h');
      final next = apply(week, previous: null);
      expect(next.entries.single.variants.map((v) => v.chosen), ['margarin']);
    });

    test('a household week holds at most kMaxHouseholdWeekVariants', () {
      final full = [
        for (var i = 0; i < kMaxHouseholdWeekVariants - 1; i++)
          _entry('old$i', 'kaka', variants: [_variant(0)]),
      ];
      final next = apply(
        _week([
          ...full,
          _entry('x', 'kaka'),
          _entry('y', 'soppa'),
        ], household: 'h'),
        previous: _week(full, household: 'h'),
      );
      final byId = {for (final e in next.entries) e.id: e};
      expect(byId['x']!.variants, hasLength(1));
      expect(byId['y']!.variants, isEmpty);
      expect(
        next.entries.fold<int>(0, (n, e) => n + e.variants.length),
        kMaxHouseholdWeekVariants,
      );
    });

    test('a person\'s own week still has room up to kMaxWeekVariants', () {
      final eight = [
        for (var i = 0; i < kMaxHouseholdWeekVariants; i++)
          _entry('old$i', 'kaka', variants: [_variant(0)]),
      ];
      final next = apply(
        _week([...eight, _entry('x', 'kaka')]),
        previous: _week(eight),
      );
      expect(next.entries.last.variants, hasLength(1));
      expect(
        EntryChoiceWriter.maxVariantsOn(_week(const [], household: 'h')),
        kMaxHouseholdWeekVariants,
      );
      expect(
        EntryChoiceWriter.maxVariantsOn(_week(const [])),
        kMaxWeekVariants,
      );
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

  test('a swap is never taken away with the choices around it (BUT-2488)', () {
    final swap = EntryVariant(
      kind: EntryVariantKind.swap,
      ingredientIndex: 0,
      lineHash: LineChoices.hashOf(smorEllerMargarin),
      chosen: 'olivolja',
    );
    final week = _week([
      _entry('a', 'kaka', variants: [swap, _variant(0)]),
    ]);
    expect(
      EntryChoiceWriter.withoutChoice(week, 'a', 0).entries.single.variants,
      [swap],
    );
    expect(
      EntryChoiceWriter.withoutUnexplained(
        _week([
          _entry('a', 'kaka', variants: [swap]),
        ]),
        avoided: const UserAllergenPreferences(
          trackedAllergens: {},
          trackedDietary: {},
        ),
        recipeFor: (id) => recipes[id],
      ).entries.single.variants,
      [swap],
    );
  });

  group('a swap beside a choice on the same dish (BUT-2488)', () {
    final swap = EntryVariant(
      kind: EntryVariantKind.swap,
      ingredientIndex: 1,
      lineHash: LineChoices.hashOf('2 dl vetemjöl'),
      chosen: 'bovetemjöl',
    );
    final week = _week([
      _entry('a', 'kaka', variants: [_variant(0), swap]),
    ]);
    WeeklyMenuPlan withNothingAvoided() => EntryChoiceWriter.withoutUnexplained(
      week,
      avoided: const UserAllergenPreferences(
        trackedAllergens: {},
        trackedDietary: {},
      ),
      recipeFor: (id) => recipes[id],
    );

    test('stays when the choice no longer has a reason', () {
      readSwapsAs(const {});
      expect(withNothingAvoided().entries.single.variants, [swap]);
    });

    test('keeps the choice too while the swap is unread, and the week is the '
        'same one', () {
      expect(identical(withNothingAvoided(), week), isTrue);
    });

    test('stays when a choice is put back on its own line', () {
      final onLine = EntryVariant(
        kind: EntryVariantKind.swap,
        ingredientIndex: 0,
        lineHash: LineChoices.hashOf(smorEllerMargarin),
        chosen: 'olivolja',
      );
      final next = EntryChoiceWriter.withChoice(
        _week([
          _entry('a', 'kaka', variants: [onLine]),
        ]),
        'a',
        _variant(0),
      );
      expect(
        next.entries.single.variants,
        unorderedEquals([onLine, _variant(0)]),
      );
    });
  });

  group('withChoice', () {
    WeeklyMenuPlan full(String? household, int rows) => _week([
      for (var i = 0; i < rows; i++)
        _entry('old$i', 'kaka', variants: [_variant(0)]),
      _entry('a', 'kaka'),
    ], household: household);

    test('a household week refuses a row past its last', () {
      final week = full('h', kMaxHouseholdWeekVariants);
      expect(
        identical(EntryChoiceWriter.withChoice(week, 'a', _variant(0)), week),
        isTrue,
      );
    });

    test('a household week takes its last row', () {
      final week = full('h', kMaxHouseholdWeekVariants - 1);
      final next = EntryChoiceWriter.withChoice(week, 'a', _variant(0));
      expect(next.entries.last.variants, [_variant(0)]);
    });

    test('a person\'s own week takes a row more than that', () {
      final week = full(null, kMaxHouseholdWeekVariants);
      final next = EntryChoiceWriter.withChoice(week, 'a', _variant(0));
      expect(next.entries.last.variants, [_variant(0)]);
    });

    test('a full household week takes a replacement on the same line', () {
      final week = _week([
        for (var i = 0; i < kMaxHouseholdWeekVariants; i++)
          _entry('old$i', 'kaka', variants: [_variant(0)]),
      ], household: 'h');
      final next = EntryChoiceWriter.withChoice(
        week,
        'old0',
        _variant(0, chosen: 'smör'),
      );
      expect(next.entries.first.variants.single.chosen, 'smör');
    });
  });

  group('withoutUnexplained', () {
    EntryVariant forKey(int index, String key) => EntryVariant(
      ingredientIndex: index,
      lineHash: LineChoices.hashOf(smorEllerMargarin),
      chosen: 'margarin',
      reasonKey: key,
      auto: true,
    );

    WeeklyMenuPlan without(
      WeeklyMenuPlan week,
      Set<String> allergens, {
      Set<String> diets = const {},
    }) => EntryChoiceWriter.withoutUnexplained(
      week,
      avoided: UserAllergenPreferences(
        trackedAllergens: allergens,
        trackedDietary: diets,
      ),
      recipeFor: (id) => recipes[id],
    );

    test('a choice that also serves a key still avoided stays, under that '
        'key', () {
      final week = _week([
        _entry('a', 'kaka', variants: [forKey(0, 'laktos')]),
      ], household: 'h');
      final kept = without(week, {'mjölk'}).entries.single.variants.single;
      expect(kept.reasonKey, 'mjölk');
      expect(kept.chosen, 'margarin');
      expect(kept.auto, isTrue);
    });

    test('a choice that also serves a diet still followed stays, under the '
        'diet', () {
      final week = _week([
        _entry('a', 'kaka', variants: [forKey(0, 'laktos')]),
      ], household: 'h');
      final next = without(week, const {}, diets: {'vegansk'});
      expect(next.entries.single.variants.single.reasonKey, 'vegansk');
    });

    test('a choice that serves none of the keys still avoided goes, and so '
        'does one whose recipe is not in memory', () {
      WeeklyMenuPlan weekOf(String recipe) => _week([
        _entry('a', recipe, variants: [forKey(0, 'laktos')]),
      ], household: 'h');
      expect(
        without(weekOf('kaka'), {'nötter'}).entries.single.variants,
        isEmpty,
      );
      expect(
        without(weekOf('okänd'), {'mjölk'}).entries.single.variants,
        isEmpty,
      );
    });

    test(
      'takes away a choice whose key no source explains, keeps the rest',
      () {
        final week = _week([
          _entry('a', 'kaka', variants: [forKey(0, 'mjölk'), forKey(1, 'ägg')]),
          _entry('b', 'kaka', variants: [forKey(1, 'ägg')]),
        ], household: 'h');
        final next = without(week, {'mjölk'});
        expect(next.entries[0].variants.map((v) => v.reasonKey), ['mjölk']);
        expect(next.entries[1].variants, isEmpty);
      },
    );

    test('gives the week back as it was when every choice is explained', () {
      final week = _week([
        _entry('a', 'kaka', variants: [forKey(0, 'mjölk')]),
        _entry('b', 'kaka'),
      ], household: 'h');
      expect(
        identical(
          without(week, {'mjölk', 'ägg'}),
          week,
        ),
        isTrue,
      );
    });

    test('with nothing explained takes every choice away', () {
      final week = _week([
        _entry('a', 'kaka', variants: [forKey(0, 'mjölk')]),
      ], household: 'h');
      final next = without(week, const {});
      expect(next.entries.single.variants, isEmpty);
    });

    test('a choice made for no reason is not explained by any key', () {
      final week = _week([
        _entry(
          'a',
          'kaka',
          variants: [
            const EntryVariant(
              ingredientIndex: 0,
              lineHash: '0123456789abcdef',
              chosen: 'margarin',
            ),
          ],
        ),
      ], household: 'h');
      final next = without(week, {'mjölk'});
      expect(next.entries.single.variants, isEmpty);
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

  // BUT-2488: what a dish holds decides what it is judged as, so a swap is
  // made whole or not at all.
  group('withSwaps', () {
    const row = '50 g kokosolja';
    EntryVariant swapOf(String chosen, {int at = 0}) => EntryVariant(
      kind: EntryVariantKind.swap,
      ingredientIndex: at,
      lineHash: LineChoices.hashOf(kaka.core.ingredients[at]),
      chosen: chosen,
    );
    WeeklyMenuPlan full(int elsewhere, {String? household}) => _week([
      _entry('e1', kaka.id),
      _entry(
        'e2',
        'other',
        variants: [for (var i = 0; i < elsewhere; i++) _variant(i)],
      ),
    ], household: household);

    test('the swap takes the place of the row\'s choice, for no named reason '
        'or person', () {
      final week = _week([
        _entry('e1', kaka.id, variants: [_variant(0)]),
      ]);
      final next = EntryChoiceWriter.withSwaps(week, 'e1', kaka, {0: ' $row '});
      expect(next!.entries.single.variants, [swapOf(row)]);
    });

    test('another row\'s variant stays, in row order', () {
      final week = _week([
        _entry('e1', kaka.id, variants: [swapOf('2 dl havremjölk', at: 1)]),
      ]);
      final next = EntryChoiceWriter.withSwaps(week, 'e1', kaka, {0: row});
      expect(next!.entries.single.variants, [
        swapOf(row),
        swapOf('2 dl havremjölk', at: 1),
      ]);
    });

    test('nothing is swapped when one of the rows cannot be', () {
      final week = _week([_entry('e1', kaka.id)]);
      for (final bad in [
        {0: row, 99: 'x'},
        {0: row, 1: ''},
        {0: row, 1: 'x' * 61},
      ]) {
        expect(
          EntryChoiceWriter.withSwaps(week, 'e1', kaka, bad),
          isNull,
          reason: '$bad',
        );
      }
    });

    test('nothing is swapped on a dish that is gone or has another recipe', () {
      final week = _week([_entry('e1', 'soppa')]);
      expect(EntryChoiceWriter.withSwaps(week, 'e1', kaka, {0: row}), isNull);
      expect(EntryChoiceWriter.withSwaps(week, 'e9', kaka, {0: row}), isNull);
    });

    test('an own week and a household\'s take each their own number', () {
      WeeklyMenuPlan? swap(WeeklyMenuPlan week) =>
          EntryChoiceWriter.withSwaps(week, 'e1', kaka, {0: row});
      expect(swap(full(kMaxWeekVariants - 1)), isNotNull);
      expect(swap(full(kMaxWeekVariants)), isNull);
      expect(
        swap(full(kMaxHouseholdWeekVariants - 1, household: 'h')),
        isNotNull,
      );
      expect(swap(full(kMaxHouseholdWeekVariants, household: 'h')), isNull);
    });

    test('taken away again, on one row or on all', () {
      final choice = _variant(2);
      final week = _week([
        _entry(
          'e1',
          kaka.id,
          variants: [swapOf(row), swapOf('2 dl vatten', at: 1), choice],
        ),
      ]);
      expect(
        EntryChoiceWriter.withoutSwaps(
          week,
          'e1',
          rows: {0},
        ).entries.single.variants,
        [swapOf('2 dl vatten', at: 1), choice],
      );
      expect(
        EntryChoiceWriter.withoutSwaps(week, 'e1').entries.single.variants,
        [choice],
      );
      final none = _week([_entry('e1', kaka.id)]);
      expect(
        identical(EntryChoiceWriter.withoutSwaps(none, 'e1'), none),
        isTrue,
      );
    });
  });
}
