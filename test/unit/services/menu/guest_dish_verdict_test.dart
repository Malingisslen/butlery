/// SAFETY (V-257): a recipe opened from a party is judged for the guests as
/// the party page judges it, and what nobody knows is never silent.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/guest_needs.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/services/menu/guest_dish_verdict.dart';
import 'package:butlery/services/menu/party_needs_verdict.dart';

import '../../../test_support/party_fixtures.dart';
import '../../../test_support/week_wish_fixtures.dart';

void main() {
  final party = saturdayParty(needs: nutFree);
  WeeklyMenuPlanEntry entry(String id) =>
      party.entries.firstWhere((e) => e.id == id);

  group('what the dish was opened for', () {
    test('the main dish and every course carry the needs', () {
      for (final id in ['e-main', 'e-starter', 'e-dessert']) {
        expect(
          GuestDishVerdict.needsOf(party, entry(id), on: true),
          const GuestNeeds(nutFree),
          reason: id,
        );
      }
    });

    test('so do the day\'s lunch and övrigt, and without a week no dish is '
        'known to have none', () {
      for (final slot in [MealSlot.lunch, MealSlot.ovrigt]) {
        final dish = partyDish('l', DayOfWeek.sat, slot: slot);
        expect(
          GuestDishVerdict.needsOf(party, dish, on: true),
          const GuestNeeds(nutFree),
        );
        expect(
          GuestDishVerdict.needsOf(null, dish, on: true),
          const GuestNeeds.unread(),
        );
      }
    });

    test('nothing with the switch off, without needs, on another day, or '
        'once the day is over', () {
      final main = entry('e-main');
      expect(GuestDishVerdict.needsOf(party, main, on: false), isNull);
      expect(GuestDishVerdict.needsOf(null, main, on: false), isNull);
      expect(GuestDishVerdict.needsOf(saturdayParty(), main, on: true), isNull);
      expect(
        GuestDishVerdict.needsOf(
          party,
          partyDish('l', DayOfWeek.fri, slot: MealSlot.lunch),
          on: true,
        ),
        isNull,
      );
      withClock(
        Clock.fixed(DateTime(2099, 1, 11, 9)),
        () => expect(GuestDishVerdict.needsOf(party, main, on: true), isNull),
      );
    });

    test('a recipe on two parties carries what both need, once their days '
        'are not over', () {
      final week = partyWeek(
        entries: [
          partyDish('sat', DayOfWeek.sat, recipeId: 'r'),
          partyDish('fri', DayOfWeek.fri, recipeId: 'r'),
          partyDish('other', DayOfWeek.sun, recipeId: 'x'),
        ],
        parties: {
          DayOfWeek.fri: nutFree,
          DayOfWeek.sat: {'vegetarisk'},
          DayOfWeek.sun: {'mjölk'},
        },
      );
      expect(
        GuestDishVerdict.needsOfRecipe(week, {'r'}),
        const GuestNeeds({'nötter', 'vegetarisk'}),
      );
      expect(GuestDishVerdict.needsOfRecipe(week, {'none'}), isNull);
      withClock(
        Clock.fixed(DateTime(2099, 1, 10, 9)),
        () => expect(
          GuestDishVerdict.needsOfRecipe(week, {'r'}),
          const GuestNeeds({'vegetarisk'}),
        ),
      );
    });

    group('a recipe that stands in a box', () {
      final swap = [
        EntryVariant(
          ingredientIndex: 0,
          lineHash: LineChoices.hashOf('1 dl grädde'),
          chosen: '1 dl havregrädde',
          kind: EntryVariantKind.swap,
        ),
      ];
      final own = Lunchbox(
        source: LunchboxSource.prepDay,
        recipeId: 'r',
        swaps: swap,
      );
      const leftovers = Lunchbox(
        source: LunchboxSource.leftovers,
        fromDay: DayOfWeek.fri,
      );
      WeeklyMenuPlan week(
        DayOfWeek day,
        Lunchbox box, {
        MealSlot slot = MealSlot.lunch,
        List<WeeklyMenuPlanEntry> entries = const [],
      }) => partyWeek(
        entries: entries,
        parties: {DayOfWeek.sat: nutFree},
      ).copyWith(lunchboxes: {(day: day, slot: slot): box});

      test('at any meal of the party\'s day carries the needs, with the '
          'box\'s own swaps', () {
        for (final slot in MealSlot.values) {
          expect(
            GuestDishVerdict.needsOfRecipe(
              week(DayOfWeek.sat, own, slot: slot),
              {'r'},
            ),
            GuestNeeds(
              nutFree,
              served: {ServedSwaps(swap, alreadyCooked: true)},
            ),
            reason: slot.name,
          );
        }
      });

      test('on another day, once the day is over, or as another recipe '
          'carries none', () {
        final saturday = week(DayOfWeek.sat, own);
        expect(
          GuestDishVerdict.needsOfRecipe(week(DayOfWeek.sun, own), {'r'}),
          isNull,
        );
        expect(GuestDishVerdict.needsOfRecipe(saturday, {'x'}), isNull);
        withClock(
          Clock.fixed(DateTime(2099, 1, 11, 9)),
          () => expect(
            GuestDishVerdict.needsOfRecipe(saturday, {'r'}),
            isNull,
          ),
        );
      });

      test('made from the evening before carries them from there too, opened '
          'from the week or not; the evening\'s övrigt does not', () {
        final friday = partyDish('fri', DayOfWeek.fri, recipeId: 'r');
        final extra = partyDish(
          'extra',
          DayOfWeek.fri,
          slot: MealSlot.ovrigt,
          recipeId: 'x',
        );
        final plan = week(
          DayOfWeek.sat,
          leftovers,
          entries: [friday, extra],
        );

        expect(
          GuestDishVerdict.needsOfRecipe(plan, {'r'}),
          const GuestNeeds(nutFree),
        );
        expect(
          GuestDishVerdict.needsOf(plan, friday, on: true),
          const GuestNeeds(nutFree),
        );
        expect(GuestDishVerdict.needsOfRecipe(plan, {'x'}), isNull);
        expect(GuestDishVerdict.needsOf(plan, extra, on: true), isNull);
      });
    });

    group('a recipe served in several places is judged by the worst', () {
      final recipe = wishRecipe('r', ingredients: ['1 dl grädde']);
      EntryVariant swap(String line) => EntryVariant(
        ingredientIndex: 0,
        lineHash: LineChoices.hashOf(line),
        chosen: '1 dl havregrädde',
        kind: EntryVariantKind.swap,
      );
      Set<String>? unchecked(WeeklyMenuPlan week) => GuestDishVerdict.of(
        recipe,
        GuestDishVerdict.needsOfRecipe(week, {'r'}),
      )?.unchecked;

      /// A box without swaps on Friday, and Saturday's main dish with [swaps],
      /// or the other way round.
      WeeklyMenuPlan week(
        List<EntryVariant> swaps, {
        required bool inBox,
        WeekParties parties = const {
          DayOfWeek.fri: nutFree,
          DayOfWeek.sat: nutFree,
        },
      }) =>
          partyWeek(
            entries: [
              partyDish(
                'e',
                inBox ? DayOfWeek.fri : DayOfWeek.sat,
                recipeId: 'r',
              ).copyWith(variants: inBox ? const [] : swaps),
            ],
            parties: parties,
          ).copyWith(
            lunchboxes: {
              BoxSlots.lunch(inBox ? DayOfWeek.sat : DayOfWeek.fri): Lunchbox(
                source: LunchboxSource.prepDay,
                recipeId: 'r',
                swaps: inBox ? swaps : const [],
              ),
            },
          );

      for (final inBox in [false, true]) {
        test('the later one\'s swap counts, in a box $inBox', () {
          expect(
            unchecked(week([swap('1 dl grädde')], inBox: inBox)),
            nutFree,
          );
          expect(unchecked(week(const [], inBox: inBox)), isNull);
          expect(
            unchecked(
              week(
                [swap('1 dl grädde')],
                inBox: inBox,
                parties: const {DayOfWeek.fri: nutFree},
              ),
            ),
            isNull,
            reason: 'swapped on a day without guests',
          );
        });
      }

      test('a swap on a row since rewritten is still in the box, and lapses '
          'for a dish not cooked yet', () {
        expect(unchecked(week([swap('2 dl mjölk')], inBox: true)), nutFree);
        expect(unchecked(week([swap('2 dl mjölk')], inBox: false)), isNull);
      });

      test('joined weeks keep every need and every swap', () {
        final one = [swap('1 dl grädde')];
        final other = ServedSwaps([swap('x')], alreadyCooked: true);
        for (final isRead in [true, false]) {
          final joined = GuestNeeds.joined([
            const GuestNeeds(nutFree),
            GuestNeeds(const {'sesam'}, variants: one),
            GuestNeeds.partlyRead(const {}, served: {other}),
          ], isRead: isRead);
          expect(joined.keys, {...nutFree, 'sesam'});
          expect(joined.served, {ServedSwaps(one), other});
          expect(joined.isRead, isRead);
        }
      });
    });

    test('a week that could not be read is not the same as no needs', () {
      for (final id in ['e-main', 'e-dessert']) {
        expect(
          GuestDishVerdict.needsOf(null, entry(id), on: true),
          const GuestNeeds.unread(),
          reason: id,
        );
      }
      final verdict = GuestDishVerdict.of(safeDish, const GuestNeeds.unread());
      expect(verdict, isNotNull);
      expect(verdict!.isRead, isFalse);
    });
  });

  group('the dish', () {
    for (final (name, recipe) in [
      ('nuts', nutDish),
      ('unread nuts', unknownDish),
      ('untagged', wishRecipe('raw', tagged: false)),
      ('free', safeDish),
    ]) {
      test('$name: the same answer as the party page', () {
        final main = entry('e-main');
        final onPage = PartyNeedsVerdict.of(party, main, recipe)['nötter'];
        final verdict = GuestDishVerdict.of(
          recipe,
          GuestDishVerdict.needsOf(party, main, on: true),
        );

        expect(
          verdict?.broken ?? const <String>{},
          onPage == PartyNeedState.contains ? nutFree : isEmpty,
        );
        expect(
          verdict?.unchecked ?? const <String>{},
          onPage == PartyNeedState.unchecked ? nutFree : isEmpty,
        );
      });
    }

    test('free says nothing; nuts, unread and untagged do', () {
      GuestDishVerdict? of(Recipe r) =>
          GuestDishVerdict.of(r, const GuestNeeds(nutFree));
      expect(of(safeDish), isNull);
      expect(of(nutDish)!.broken, nutFree);
      expect(of(unknownDish)!.unchecked, nutFree);
      expect(of(wishRecipe('raw', tagged: false))!.unchecked, nutFree);
    });

    test('one need broken and one unknown are both said', () {
      final verdict = GuestDishVerdict.of(
        nutDish,
        const GuestNeeds({'nötter', 'sesam', 'nytt'}),
      )!;
      expect(verdict.broken, nutFree);
      expect(verdict.unchecked, {'sesam', 'nytt'});
    });

    test('the worse of the week\'s swaps and the page\'s own counts, '
        'whichever has them', () {
      final recipe = wishRecipe('r', ingredients: ['1 dl grädde']);
      final swap = [
        EntryVariant(
          ingredientIndex: 0,
          lineHash: LineChoices.hashOf('1 dl grädde'),
          chosen: '1 dl havregrädde',
          kind: EntryVariantKind.swap,
        ),
      ];
      expect(
        GuestDishVerdict.of(recipe, const GuestNeeds(nutFree)),
        isNull,
        reason: 'free as written',
      );
      expect(
        GuestDishVerdict.of(
          recipe,
          const GuestNeeds(nutFree),
          shown: swap,
        )!.unchecked,
        nutFree,
      );
      expect(
        GuestDishVerdict.of(
          recipe,
          GuestNeeds(nutFree, variants: swap),
        )!.unchecked,
        nutFree,
      );
    });
  });
}
