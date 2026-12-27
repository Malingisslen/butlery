/// SAFETY (BUT-2546): a dish a party's guests are served is free of what they
/// need only when that is known. Unknown never reads as free.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/party_needs_verdict.dart';
import 'package:butlery/services/tagging/swapped_dish.dart';
import 'package:butlery/services/tagging/swapped_rows.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../test_support/party_fixtures.dart';
import '../../../test_support/week_wish_fixtures.dart';
import '../../viewmodels/menu/dish_swap_fixtures.dart';

/// A recipe the tagger read as [state] for [key] and nothing else.
Recipe _read(
  String key,
  TriState state, {
  double coverage = 1.0,
  String version = kTagGeneratorVersion,
}) {
  final base = RecipeFactory.build(id: 'r-$key', mealType: 'Middag');
  final diet = PartyNeeds.diets.contains(key);
  return Recipe(
    core: base.core.copyWith(
      tagResult: TagResult(
        tags: const {},
        allergenStatus: diet ? const {} : {key: state},
        dietaryStatus: diet ? {key: state} : const {},
        coverage: coverage,
        generatedAt: DateTime(2026),
        generatorVersion: version,
        hasCoverageAnomaly: false,
      ),
    ),
    type: base.type,
  );
}

PartyNeedState _state(Recipe recipe, String need) =>
    PartyNeedsVerdict.judge(recipe, needs: {need})[need]!;

void main() {
  group('every need key', () {
    for (final key in PartyNeeds.keys) {
      test('$key: free, unknown, contains and untagged', () {
        expect(_state(_read(key, TriState.free), key), PartyNeedState.free);
        expect(
          _state(_read(key, TriState.unknown), key),
          PartyNeedState.unchecked,
        );
        expect(
          _state(_read(key, TriState.contains), key),
          PartyNeedState.contains,
        );
        expect(
          _state(RecipeFactory.build(id: 'raw'), key),
          PartyNeedState.unchecked,
        );
      });
    }

    test('a free that is stale or covers only part of the recipe is not '
        'free', () {
      expect(
        _state(_read('nötter', TriState.free, coverage: 0.9), 'nötter'),
        PartyNeedState.unchecked,
      );
      expect(
        _state(_read('nötter', TriState.free, version: '0.0.1'), 'nötter'),
        PartyNeedState.unchecked,
      );
    });

    test('a key this app does not know is never free, however the recipe is '
        'tagged', () {
      expect(_state(safeDish, 'nytt'), PartyNeedState.unchecked);
    });
  });

  test('a swap the app cannot read leaves a free dish unchecked', () {
    final recipe = wishRecipe('r', ingredients: ['1 dl grädde']);
    final states = PartyNeedsVerdict.judge(
      recipe,
      needs: nutFree,
      variants: [
        EntryVariant(
          ingredientIndex: 0,
          lineHash: LineChoices.hashOf('1 dl grädde'),
          chosen: '1 dl havregrädde',
          kind: EntryVariantKind.swap,
        ),
      ],
    );

    expect(states['nötter'], PartyNeedState.unchecked);
  });

  test('a swap on one person\'s portion leaves a free dish unchecked: nobody '
      'has said which portion a guest gets', () {
    final recipe = wishRecipe('r', ingredients: ['1 dl grädde']);
    final states = PartyNeedsVerdict.judge(
      recipe,
      needs: nutFree,
      variants: [
        EntryVariant(
          ingredientIndex: 0,
          lineHash: LineChoices.hashOf('1 dl grädde'),
          chosen: '1 dl havregrädde',
          kind: EntryVariantKind.portionSwap,
          reasonKey: 'mjölk',
        ),
      ],
    );

    expect(states['nötter'], PartyNeedState.unchecked);
  });

  test('a food the guests avoid that a swap takes off one portion only is '
      'still served to the others', () async {
    final rig = await SwapRig.create();
    addTearDown(rig.dispose);
    const cream = '2 dl grädde';
    final recipe = await rig.dish('r', [cream, '4 dl ris']);
    final swap = EntryVariant(
      ingredientIndex: 0,
      lineHash: LineChoices.hashOf(cream),
      chosen: '2 dl havregrädde',
      kind: EntryVariantKind.portionSwap,
      reasonKey: 'mjölk',
    );
    await SwappedDish.whenRead(recipe, [swap]);
    await SwappedDish.whenRead(
      recipe,
      SwappedRows.withPortion([swap], [swap]),
    );

    final states = PartyNeedsVerdict.judge(
      recipe,
      needs: {'mjölk'},
      variants: [swap],
    );

    expect(states['mjölk'], PartyNeedState.contains);
  });

  group('which dishes are asked about', () {
    final party = saturdayParty(needs: nutFree, main: 'nut', starter: 'nut');
    final recipes = {
      for (final r in [nutDish, wishRecipe('cake'), unknownDish]) r.id: r,
    };

    test('every dish of the day, lunch and övrigt too, and no other day', () {
      final week = party.copyWith(
        entries: [
          ...party.entries,
          for (final (id, day) in [
            ('before', DayOfWeek.fri),
            ('after', DayOfWeek.sun),
          ])
            for (final slot in MealSlot.values)
              partyDish('$id-${slot.name}', day, slot: slot, recipeId: 'nut'),
          partyDish(
            'lunch',
            DayOfWeek.sat,
            slot: MealSlot.lunch,
            recipeId: 'nut',
          ),
          partyDish(
            'snack',
            DayOfWeek.sat,
            slot: MealSlot.ovrigt,
            recipeId: 'nut',
          ),
        ],
      );

      final marks = PartyNeedsVerdict.marks(week, (id) => recipes[id]);

      expect(marks.unsafe, {'e-main', 'e-starter', 'lunch', 'snack'});
      expect(marks.unchecked, isEmpty);
    });

    test('a lunch and an övrigt dish nobody has checked are said to be so', () {
      final week = partyWeek(
        entries: [
          for (final slot in [MealSlot.lunch, MealSlot.ovrigt])
            for (final id in ['unknown', 'gone', 'safe'])
              partyDish(
                '${slot.name}-$id',
                DayOfWeek.sat,
                slot: slot,
                recipeId: id,
              ),
        ],
        parties: {DayOfWeek.sat: nutFree},
      );

      final marks = PartyNeedsVerdict.marks(
        week,
        (id) => {'unknown': unknownDish, 'safe': safeDish}[id],
      );

      expect(marks.unsafe, isEmpty);
      expect(marks.unchecked, {
        'lunch-unknown',
        'lunch-gone',
        'ovrigt-unknown',
        'ovrigt-gone',
      });
    });

    test('a swap on one person\'s portion does not make the lunch right for '
        'the guests', () async {
      final rig = await SwapRig.create();
      addTearDown(rig.dispose);
      const cream = '2 dl grädde';
      final recipe = await rig.dish('r', [cream, '4 dl ris']);
      final swap = EntryVariant(
        ingredientIndex: 0,
        lineHash: LineChoices.hashOf(cream),
        chosen: '2 dl havregrädde',
        kind: EntryVariantKind.portionSwap,
        reasonKey: 'mjölk',
      );
      await SwappedDish.whenRead(recipe, [swap]);
      await SwappedDish.whenRead(
        recipe,
        SwappedRows.withPortion([swap], [swap]),
      );
      final lunch = partyDish(
        'lunch',
        DayOfWeek.sat,
        slot: MealSlot.lunch,
        recipeId: 'r',
      ).copyWith(variants: [swap]);

      final marks = PartyNeedsVerdict.marks(
        partyWeek(
          entries: [lunch],
          parties: {
            DayOfWeek.sat: {'mjölk'},
          },
        ),
        (_) => recipe,
      );

      expect(marks.unsafe, {'lunch'});
    });

    test('a dish whose recipe cannot be found is not checked', () {
      final marks = PartyNeedsVerdict.marks(party, (_) => null);

      expect(marks.unchecked, {'e-main', 'e-starter', 'e-dessert'});
      expect(marks.unsafe, isEmpty);
    });

    test('a party without needs marks nothing', () {
      final marks = PartyNeedsVerdict.marks(saturdayParty(), (_) => null);

      expect(marks.unsafe, isEmpty);
      expect(marks.unchecked, isEmpty);
    });
  });

  group('allows', () {
    test('only a dish known to be free goes on a party\'s day by itself', () {
      final week = saturdayParty(needs: nutFree);
      bool allows(Recipe r, DayOfWeek day, MealSlot slot) =>
          PartyNeedsVerdict.allows(week, r, day, slot);

      expect(allows(safeDish, DayOfWeek.sat, MealSlot.middag), isTrue);
      expect(allows(nutDish, DayOfWeek.sat, MealSlot.middag), isFalse);
      expect(allows(unknownDish, DayOfWeek.sat, MealSlot.middag), isFalse);
      expect(allows(nutDish, DayOfWeek.mon, MealSlot.middag), isTrue);
      for (final slot in [MealSlot.lunch, MealSlot.ovrigt]) {
        expect(allows(safeDish, DayOfWeek.sat, slot), isTrue);
        expect(allows(nutDish, DayOfWeek.sat, slot), isFalse);
        expect(allows(unknownDish, DayOfWeek.sat, slot), isFalse);
      }
    });
  });

  group('a box on the party\'s day', () {
    final recipes = {
      for (final r in [nutDish, unknownDish, safeDish]) r.id: r,
    };
    const satLunch = (day: DayOfWeek.sat, slot: MealSlot.lunch);

    Lunchbox boxOf(String? id) =>
        Lunchbox(source: LunchboxSource.prepDay, recipeId: id);

    test('is what its dish is, and never free without a dish or a recipe', () {
      final week = saturdayParty(needs: nutFree);
      PartyNeedState? state(String? id) => PartyNeedsVerdict.ofBox(
        week,
        satLunch,
        boxOf(id),
        (id) => recipes[id],
      )['nötter'];

      expect(state('safe'), PartyNeedState.free);
      expect(state('nut'), PartyNeedState.contains);
      expect(state('unknown'), PartyNeedState.unchecked);
      expect(state('gone'), PartyNeedState.unchecked);
      expect(state(null), PartyNeedState.unchecked);
    });

    test('is marked at every meal of that day, and on no other day', () {
      final week = saturdayParty(needs: nutFree).copyWith(
        lunchboxes: {
          for (final day in [DayOfWeek.fri, DayOfWeek.sat, DayOfWeek.sun])
            (day: day, slot: MealSlot.lunch): boxOf('nut'),
          (day: DayOfWeek.sat, slot: MealSlot.ovrigt): boxOf('unknown'),
        },
      );

      final marks = PartyNeedsVerdict.boxMarks(week, (id) => recipes[id]);

      expect(marks.unsafe, {satLunch});
      expect(marks.unchecked, {(day: DayOfWeek.sat, slot: MealSlot.ovrigt)});
    });

    test('of leftovers is judged with the swaps its middag was cooked with, '
        'and an unread swap is not checked', () {
      final swap = EntryVariant(
        ingredientIndex: 0,
        lineHash: LineChoices.hashOf('1 paprika'),
        chosen: '1 dl jordnötter',
        kind: EntryVariantKind.swap,
      );
      final week = saturdayParty(needs: nutFree);
      PartyNeedState? state(List<EntryVariant> variants) =>
          PartyNeedsVerdict.ofBox(
            week.copyWith(
              entries: [
                ...week.entries,
                partyDish(
                  'e-fri',
                  DayOfWeek.fri,
                  recipeId: 'safe',
                ).copyWith(variants: variants),
              ],
            ),
            satLunch,
            const Lunchbox(
              source: LunchboxSource.leftovers,
              fromDay: DayOfWeek.fri,
            ),
            (id) => recipes[id],
          )['nötter'];

      expect(state(const []), PartyNeedState.free);
      expect(state([swap]), PartyNeedState.unchecked);
    });

    test('made from another evening gives that evening\'s dish the same '
        'needs', () {
      final week = saturdayParty(needs: nutFree).copyWith(
        lunchboxes: {
          satLunch: const Lunchbox(
            source: LunchboxSource.leftovers,
            fromDay: DayOfWeek.fri,
          ),
        },
      );

      bool allows(Recipe r, DayOfWeek day) =>
          PartyNeedsVerdict.allows(week, r, day, MealSlot.middag);
      expect(allows(nutDish, DayOfWeek.fri), isFalse);
      expect(allows(unknownDish, DayOfWeek.fri), isFalse);
      expect(allows(safeDish, DayOfWeek.fri), isTrue);
      expect(allows(nutDish, DayOfWeek.thu), isTrue);
    });
  });

  group('beside the household\'s own check', () {
    const lenient = UserAllergenPreferences(
      trackedAllergens: {},
      trackedDietary: {},
      includeUnknownInMenu: true,
    );
    final scope = MealAllergenScope(household: lenient);
    final week = saturdayParty(needs: nutFree, main: 'nut', starter: 'unknown');
    final recipes = {
      for (final r in [nutDish, unknownDish, wishRecipe('cake')]) r.id: r,
    };

    test('a household that lets unknown dishes through does not decide for a '
        'guest', () {
      final verdicts = scope.entryVerdicts(week, (id) => recipes[id]);

      expect(verdicts.unsafe, {'e-main'});
      expect(verdicts.unchecked, {'e-starter'});
    });

    test('a dish the household can eat but a guest cannot is not safe with a '
        'week wish either', () {
      final main = week.entries.firstWhere((e) => e.id == 'e-main');
      final starter = week.entries.firstWhere((e) => e.id == 'e-starter');

      expect(
        scope.entrySafeWith(nutDish, main, const {}, plan: week),
        isFalse,
      );
      expect(
        scope.entrySafeWith(unknownDish, starter, const {}, plan: week),
        isFalse,
      );
      expect(
        scope.entrySafeWith(safeDish, main, const {}, plan: week),
        isTrue,
      );
    });
  });
}
