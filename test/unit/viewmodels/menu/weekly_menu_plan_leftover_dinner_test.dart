/// BUT-2540: a suggested week may make an evening of leftovers.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/household_dish_wish.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/novelty_wish.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/menu_generator/dish_wish_placement.dart';

import 'leftover_dinner_vm_harness.dart';

const _mon = DayOfWeek.mon;
const _tue = DayOfWeek.tue;
const _wed = DayOfWeek.wed;

ParsedMenuRequest _request({
  List<SlotRequest> slots = const [],
  List<DayPin> pins = const [],
  NoveltyWish novelty = const NoveltyWish(),
}) => ParsedMenuRequest(
  slotRequests: slots,
  globalAllergenAvoid: const {},
  globalDietaryRequire: const {},
  dayPins: pins,
  novelty: novelty,
  trace: const ExtractionTrace(),
  rawPrompt: '',
);

DayPin _pin(int weekday) => DayPin(
  weekdayIndex: weekday,
  mealType: 'middag',
  constraint: const RecipeConstraint(count: 1),
);

void main() {
  final h = LeftoverVmHarness();

  setUpAll(LeftoverVmHarness.setUpAll);
  tearDownAll(LeftoverVmHarness.tearDownAll);
  tearDown(h.close);

  test('with the switch off the suggested week is placed as it was', () async {
    await h.open(on: false);

    expect(await h.suggest([stew, soup, bake]), 3);

    expect(
      [h.recipeOn(_mon), h.recipeOn(_tue), h.recipeOn(_wed)],
      ['stew', 'soup', 'bake'],
    );
    expect(h.vm.plan!.lunchboxes, isEmpty);
    expect(h.saves.single.lunchboxes, isEmpty);
  });

  test('with the switch on an evening takes the place of a new dish, which '
      'leaves the week and the newly placed', () async {
    await h.open();

    final placed = await h.suggest([stew, soup, bake]);

    expect(placed, 2);
    expect(h.recipeOn(_wed), isNull);
    final evening = h.eveningOn(_wed)!;
    expect(evening.fromDay, _mon);
    expect(evening.portions, 2);
    expect(evening.dinner, LeftoverDinner.suggested);
    expect(h.vm.isRecentlyPlaced(h.entryOn(_mon).id), isTrue);
    expect(h.vm.isRecentlyPlaced(h.entryOn(_tue).id), isTrue);
    expect(h.vm.overflow, isEmpty);
    expect(h.saves.single.lunchboxes.keys, [
      (day: _wed, slot: MealSlot.middag),
    ]);
  });

  test('a dish on a fixed day is never replaced', () async {
    await h.open();

    await h.suggest([stew, soup, bake], request: _request(pins: [_pin(3)]));

    expect(h.recipeOn(_wed), isNotNull);
    expect(h.vm.plan!.leftoverEvenings.keys, isNot(contains(_wed)));
    expect(h.vm.plan!.leftoverEvenings, hasLength(1));
  });

  test('a wished dish is never replaced', () async {
    await h.open();

    await h.suggest(
      [stew, soup, bake],
      wishes: const DishWishPlacementResult(
        householdId: 'hh1',
        placed: [
          HouseholdDishWish(
            id: 'u_bake',
            recipeId: 'bake',
            recipeOwnerId: 'u',
            recipeTitle: 'Lasagne',
            proposedBy: 'bob',
            votedInBy: ['bob'],
            forProfileIds: [],
          ),
        ],
      ),
    );

    expect(h.recipeOn(_wed), 'bake');
    expect(h.vm.plan!.leftoverEvenings.keys, [_tue]);
  });

  test(
    'the one dish that answers "varav 1 vegansk" is never replaced',
    () async {
      final vegan = dish('vegan', 'Lasagne', tags: {'vegansk'});
      const slots = [
        SlotRequest(
          mealType: 'middag',
          subRequests: [
            RecipeConstraint(count: 2),
            RecipeConstraint(count: 1, requiredTags: {'vegansk'}),
          ],
        ),
      ];
      await h.open(library: [stew, soup, vegan, bake]);

      await h.suggest([stew, soup, vegan], request: _request(slots: slots));
      expect(h.recipeOn(_wed), 'vegan');
      expect(h.vm.plan!.leftoverEvenings.keys, [_tue]);
    },
  );

  test('a dish somebody eating that evening dislikes gives no leftovers '
      'then', () async {
    final funghi = dish(
      'funghi',
      'Svampgryta',
      ingredients: ['200 g champinjoner'],
    );
    final dishes = [funghi, fish, spare];
    // Only u eats on Monday, so the dish stands there whatever m dislikes.
    final aloneOnMonday = WeeklyMenuPlan.empty(userId: 'u', date: leftoverMon)
        .copyWith(
          presenceBySlot: const {
            _mon: {
              MealSlot.middag: ['u'],
            },
          },
        );
    Future<DayOfWeek?> source({
      Map<String, Set<String>> disliked = const {},
    }) async {
      await h.open(
        stored: aloneOnMonday,
        library: dishes,
        disliked: disliked,
      );
      await h.suggest(dishes);
      expect(h.recipeOn(_mon), 'funghi', reason: 'premise');
      return h.eveningOn(_wed)?.fromDay;
    }

    expect(await source(), _mon);
    await h.close();
    expect(
      await source(
        disliked: {
          'm': {'svamp'},
        },
      ),
      isNull,
    );
    expect(h.vm.plan!.leftoverEvenings, isEmpty);
  });

  test('a suggestion with dishes left over gets no evening', () async {
    final eight = [
      for (var i = 0; i < 8; i++) dish('s$i', 'Linsgryta $i'),
    ];
    await h.open(library: eight);

    await h.suggest(eight.take(7).toList());
    expect(h.vm.plan!.leftoverEvenings, isNotEmpty, reason: 'premise');

    await h.close();
    await h.open(library: eight);
    await h.suggest(eight);

    expect(h.vm.overflow, hasLength(1));
    expect(h.vm.plan!.leftoverEvenings, isEmpty);
    expect(h.vm.plan!.entries, hasLength(7));
  });

  test(
    'a week asked to hold a number of safe dishes gets no evening',
    () async {
      await h.open();

      await h.suggest(
        [stew, soup, bake],
        request: _request(novelty: const NoveltyWish(safeCount: 3)),
      );

      expect(h.vm.plan!.leftoverEvenings, isEmpty);
      expect(h.vm.plan!.entries, hasLength(3));
    },
  );

  test('an allergen someone avoids that evening keeps the dish from being '
      'leftovers then', () async {
    final wheatStew = dish('stew', 'Linsgryta', gluten: TriState.contains);
    final scope = MealAllergenScope(
      household: avoidsNothing,
      byMeal: {(_wed, MealSlot.middag): avoidsGluten},
    );
    await h.open(scope: scope, library: [wheatStew, soup, bake]);

    await h.suggest([wheatStew, fish, bake]);

    expect(h.vm.plan!.leftoverEvenings.keys, isNot(contains(_wed)));
    expect(h.recipeOn(_wed), 'bake');
  });

  test('the same evening with nothing to avoid is leftovers', () async {
    await h.open(scope: MealAllergenScope(household: avoidsNothing));

    await h.suggest([stew, fish, bake]);

    expect(h.vm.plan!.leftoverEvenings.keys, [_wed]);
  });

  test('allergens not read yet give no evening', () async {
    await h.open(scopeArrives: false);

    await h.suggest([stew, soup, bake]);

    expect(h.vm.plan!.leftoverEvenings, isEmpty);
    expect(h.vm.plan!.entries, hasLength(3));
  });

  group('what the wish says', () {
    ParsedMenuRequest wish(String text) => MenuConstraintParser.parse(
      text,
      CodeLexiconProvider.lexicon,
      readsLeftovers: true,
    );

    test('"inga rester" gives a week of cooked dishes', () async {
      await h.open();

      expect(
        await h.suggest([stew, soup, bake], request: wish('inga rester')),
        3,
      );

      expect(h.vm.plan!.lunchboxes, isEmpty);
    });

    test('a day asked for gets the leftovers, also when the suggestion has '
        'no middag there', () async {
      await h.open();

      await h.suggest([
        stew,
        soup,
        bake,
      ], request: wish('3 middagar, rester på torsdag'));

      expect(h.eveningOn(DayOfWeek.thu)?.dinner, LeftoverDinner.asked);
      expect(h.recipeOn(DayOfWeek.thu), isNull);
    });
  });

  group('replacing the week', () {
    test(
      'removes an evening whose dish goes, with the switch off too',
      () async {
        await h.open(stored: weekWithEvening(), on: false);

        await h.suggest([fish], replace: true);

        expect(h.vm.plan!.lunchboxes, isEmpty);
      },
    );

    test('keeps an evening whose dish was already cooked', () async {
      await h.open(stored: weekWithEvening(), on: false);

      await h.suggest([fish], replace: true, now: DateTime(2026, 4, 7, 8));

      expect(h.recipeOn(_mon), 'stew', reason: 'premise: Monday has passed');
      expect(h.vm.plan!.leftoverEvenings.keys, [_wed]);
    });
  });
}
