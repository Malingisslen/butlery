/// Hushållet del 8: what settling a week takes from the pantry and which cook
/// events it writes, as pure functions over what the service has read.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/week_review.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/week_review_repository.dart';
import 'package:butlery/services/menu/week_review/week_review_plan.dart';

import '../../../../test_support/invited_recipes.dart';

final _monday = DateTime(2026, 12, 14);

WeeklyMenuPlanEntry _entry(
  String id,
  DayOfWeek day,
  String recipeId, {
  MealSlot slot = MealSlot.middag,
  String? ownerId,
}) => WeeklyMenuPlanEntry(
  id: id,
  day: day,
  slot: slot,
  recipeId: recipeId,
  recipeTitle: 'Rätt $recipeId',
  recipeOwnerId: ownerId,
);

WeeklyMenuPlan _plan(
  List<WeeklyMenuPlanEntry> entries, {
  Set<String> cooked = const {},
  String? householdId,
}) => WeeklyMenuPlan(
  id: 'u_2026-W51',
  userId: 'u',
  weekStartDate: _monday,
  entries: entries,
  createdAt: DateTime(2026, 12, 1),
  updatedAt: DateTime(2026, 12, 1),
  cooked: WeekCookedMarks({for (final id in cooked) id: true}),
  householdId: householdId,
);

({String recipeId, DateTime cookedAt}) _event(String recipeId, DateTime at) =>
    (recipeId: recipeId, cookedAt: at);

Recipe _recipe(
  String id,
  List<RecipeIngredient> rows, {
  DateTime? lastCookedAt,
}) => Recipe(
  core: RecipeCore(
    id: id,
    title: id,
    description: '',
    ingredients: rows.map((e) => e.raw).toList(),
    structuredIngredients: rows,
    instructions: const ['x'],
    mealType: 'Middag',
    portions: 4,
    lastCookedAt: lastCookedAt,
  ),
  type: RecipeType.personal,
);

RecipeIngredient _ing(double amount, String unit, String name) =>
    RecipeIngredient(
      amount: amount,
      unit: unit,
      name: name,
      raw: '$amount $unit $name',
    );

PantryItem _item(String id, String name, double qty, String unit) => PantryItem(
  id: id,
  ingredientName: name,
  quantity: qty,
  unit: unit,
  location: PantryLocation.pantry,
  addedAt: DateTime.utc(2026, 1, 1),
);

WeekReviewDinner _dinner(
  String id,
  DayOfWeek day,
  String recipeId, {
  DateTime? cookedOn,
}) => WeekReviewDinner(
  entry: _entry(id, day, recipeId),
  date: DateTime(_monday.year, _monday.month, _monday.day + day.index),
  cookedOn: cookedOn,
);

List<WeekReviewPantryTake> _takes(
  List<Recipe> recipes,
  List<PantryItem> pantry,
) => weekReviewTakes([
  for (final recipe in recipes)
    (recipe: recipe, variants: const [], portions: null),
], pantry);

void main() {
  group('weekReviewDinners', () {
    test('lists only dinners with a recipe, in weekday order whatever the '
        'storage order', () {
      final plan = _plan([
        _entry('fri', DayOfWeek.fri, 'r3'),
        _entry('lunch', DayOfWeek.tue, 'r9', slot: MealSlot.lunch),
        _entry('mon', DayOfWeek.mon, 'r1'),
        _entry('empty', DayOfWeek.wed, ''),
        _entry('wed', DayOfWeek.wed, 'r2'),
      ]);

      final dinners = weekReviewDinners(plan, const []);

      expect([for (final d in dinners) d.entry.id], ['mon', 'wed', 'fri']);
      expect(dinners.first.date, DateTime(2026, 12, 14));
      expect(dinners.last.date, DateTime(2026, 12, 18));
      expect(dinners.every((d) => !d.alreadyCooked), isTrue);
    });

    test('a household mark locks the dinner on its planned day', () {
      final plan = _plan(
        [
          _entry('tue', DayOfWeek.tue, 'r1'),
        ],
        cooked: {'tue'},
      );

      final d = weekReviewDinners(plan, const []).single;

      expect(d.alreadyCooked, isTrue);
      expect(d.cookedOn, DateTime(2026, 12, 15));
    });

    test('a cook event of the same recipe in the week locks the dinner at '
        'the event time; another recipe does not', () {
      final plan = _plan([
        _entry('mon', DayOfWeek.mon, 'r1'),
        _entry('tue', DayOfWeek.tue, 'r2'),
      ]);
      final at = DateTime(2026, 12, 15, 19);

      final dinners = weekReviewDinners(plan, [_event('r2', at)]);

      expect(dinners[0].alreadyCooked, isFalse);
      expect(dinners[1].cookedOn, at);
    });

    test('one event locks one dinner: the same recipe twice needs two '
        'events', () {
      final plan = _plan([
        _entry('mon', DayOfWeek.mon, 'r1'),
        _entry('thu', DayOfWeek.thu, 'r1'),
      ]);

      final one = weekReviewDinners(plan, [
        _event('r1', DateTime(2026, 12, 14, 18)),
      ]);
      final two = weekReviewDinners(plan, [
        _event('r1', DateTime(2026, 12, 14, 18)),
        _event('r1', DateTime(2026, 12, 17, 18)),
      ]);

      expect(one.where((d) => d.alreadyCooked), hasLength(1));
      expect(two.where((d) => d.alreadyCooked), hasLength(2));
      expect(two[0].cookedOn, DateTime(2026, 12, 14, 18));
      expect(two[1].cookedOn, DateTime(2026, 12, 17, 18));
    });

    test('an event on a dinner\'s own day goes to that dinner, not to an '
        'earlier open dinner of the recipe', () {
      final plan = _plan([
        _entry('mon', DayOfWeek.mon, 'r1'),
        _entry('thu', DayOfWeek.thu, 'r1'),
      ]);

      final d = weekReviewDinners(plan, [
        _event('r1', DateTime(2026, 12, 17, 18)),
      ]);

      expect(d[0].alreadyCooked, isFalse);
      expect(d[1].cookedOn, DateTime(2026, 12, 17, 18));
    });

    test('with two events the one nearest the dinner day is used for it', () {
      final plan = _plan([_entry('wed', DayOfWeek.wed, 'r1')]);
      final far = DateTime(2026, 12, 14, 18);
      final near = DateTime(2026, 12, 16, 20);

      final d = weekReviewDinners(plan, [
        _event('r1', far),
        _event('r1', near),
      ]);

      expect(d.single.cookedOn, near);
    });

    test('a household mark does not use up an event: it still locks a '
        'second dinner of the recipe', () {
      final plan = _plan(
        [
          _entry('mon', DayOfWeek.mon, 'r1'),
          _entry('thu', DayOfWeek.thu, 'r1'),
        ],
        cooked: {'mon'},
      );
      final at = DateTime(2026, 12, 17, 19);

      final d = weekReviewDinners(plan, [_event('r1', at)]);

      expect(d[0].cookedOn, DateTime(2026, 12, 14));
      expect(d[1].cookedOn, at);
    });
  });

  group('weekReviewMissedMarks', () {
    WeeklyMenuPlanEntry erik(String id, DayOfWeek day, {MealSlot? slot}) =>
        _entry(id, day, 'r', ownerId: 'erik', slot: slot ?? MealSlot.middag);

    List<String> missed(
      List<WeeklyMenuPlanEntry> entries, {
      required List<int> cookedOn,
      Set<String> marked = const {},
      String? householdId = 'h1',
      List<String> marks = const [],
    }) {
      final plan = _plan(entries, cooked: marked, householdId: householdId);
      final dinners = weekReviewDinners(plan, [
        for (final day in cookedOn) _event('r', DateTime(2026, 12, day, 18)),
      ]);
      return weekReviewMissedMarks(plan, dinners, writer: 'u', marks: marks);
    }

    test('names a cooked dish of another member that has no mark, also when '
        'it was cooked another day', () {
      final tue = [erik('tue', DayOfWeek.tue)];

      expect(missed(tue, cookedOn: [15]), ['tue']);
      expect(missed(tue, cookedOn: [16]), ['tue']);
    });

    test('names none for a mark that stands, a dish nobody cooked, the '
        "writer's own dish or a week of one's own", () {
      final tue = [erik('tue', DayOfWeek.tue)];

      expect(missed(tue, cookedOn: [15], marked: {'tue'}), isEmpty);
      expect(missed(tue, cookedOn: []), isEmpty);
      expect(missed(tue, cookedOn: [15], householdId: null), isEmpty);
      for (final owner in ['u', null]) {
        final own = _entry('tue', DayOfWeek.tue, 'r', ownerId: owner);
        expect(missed([own], cookedOn: [15]), isEmpty);
      }
    });

    test('one cook never marks two dishes: a dinner locked by the cook another '
        "dish's mark stands for gets none", () {
      for (final slot in [MealSlot.middag, MealSlot.lunch]) {
        final twice = [
          erik('tue', DayOfWeek.tue, slot: slot),
          erik('thu', DayOfWeek.thu),
        ];

        expect(missed(twice, cookedOn: [15], marked: {'tue'}), isEmpty);
        expect(missed(twice, cookedOn: [15, 17], marked: {'tue'}), ['thu']);
      }
    });

    test('a week never gets more than the marks the rules take', () {
      final tue = [erik('tue', DayOfWeek.tue)];
      List<String> answered(int n) => [for (var i = 0; i < n; i++) 'm$i'];

      expect(
        missed(tue, cookedOn: [15], marks: answered(kMaxWeekCookedMarks - 1)),
        ['tue'],
      );
      expect(
        missed(tue, cookedOn: [15], marks: answered(kMaxWeekCookedMarks)),
        isEmpty,
      );
    });
  });

  group('weekReviewTakes', () {
    test('a dish cooked for two evenings takes that many portions '
        '(BUT-2540)', () {
      final recipe = _recipe('a', [_ing(2, 'dl', 'grädde')]);
      final pantry = [_item('cream', 'grädde', 50, 'dl')];
      double taken(int? portions) => weekReviewTakes([
        (recipe: recipe, variants: const [], portions: portions),
      ], pantry).single.amount;

      expect(
        taken(recipe.portions! * 2),
        closeTo(taken(null) * 2, 1e-9),
      );
    });

    test('a dinner cooked with a swap takes the substitute, not what the '
        'recipe says', () {
      final recipe = _recipe('a', [_ing(2, 'dl', 'grädde')]);

      final takes = weekReviewTakes(
        [
          (
            portions: null,
            recipe: recipe,
            variants: [
              EntryVariant(
                kind: EntryVariantKind.swap,
                ingredientIndex: 0,
                lineHash: LineChoices.hashOf(recipe.core.ingredients.single),
                chosen: '2 dl havregrädde',
              ),
            ],
          ),
        ],
        [
          _item('cream', 'grädde', 5, 'dl'),
          _item('oat', 'havregrädde', 5, 'dl'),
        ],
      );

      expect(takes.map((t) => t.itemId), ['oat']);
      expect(takes.single.amount, closeTo(2, 1e-9));
    });

    test('two dinners using one pantry row take it once with both amounts '
        'and empty it when nothing is left', () {
      final recipes = [
        _recipe('a', [_ing(5, 'dl', 'mjöl')]),
        _recipe('b', [_ing(3, 'dl', 'mjöl')]),
      ];

      final takes = _takes(recipes, [_item('flour', 'Mjöl', 8, 'dl')]);

      expect(takes, hasLength(1));
      expect(takes.single.itemId, 'flour');
      expect(takes.single.amount, closeTo(8, 1e-9));
      expect(takes.single.emptiesRow, isTrue);
    });

    test('the second dinner is capped by what the first left: never below '
        'zero', () {
      final recipes = [
        _recipe('a', [_ing(5, 'dl', 'mjöl')]),
        _recipe('b', [_ing(5, 'dl', 'mjöl')]),
      ];

      final takes = _takes(recipes, [_item('flour', 'Mjöl', 7, 'dl')]);

      expect(takes.single.amount, closeTo(7, 1e-9));
      expect(takes.single.emptiesRow, isTrue);
    });

    test('a row with something left is not emptied', () {
      final takes = _takes(
        [
          _recipe('a', [_ing(2, 'dl', 'mjöl')]),
        ],
        [_item('flour', 'Mjöl', 10, 'dl')],
      );

      expect(takes.single.amount, closeTo(2, 1e-9));
      expect(takes.single.emptiesRow, isFalse);
    });

    test('the take carries what puts the row back if it is gone by Ångra', () {
      final takes = _takes(
        [
          _recipe('a', [_ing(2, 'dl', 'mjöl')]),
        ],
        [_item('flour', 'Mjöl', 10, 'dl')],
      );

      expect(takes.single.row['ingredientName'], 'Mjöl');
      expect(takes.single.row['unit'], 'dl');
      expect(takes.single.row['location'], PantryLocation.pantry.name);
    });

    // BUT-2491: a row the settling removes would come back with no age.
    test('only a row that is emptied carries its dates', () {
      final added = DateTime.utc(2026, 12, 1, 8);
      final expiry = DateTime.utc(2100, 1, 1);
      PantryItem flour(double quantity) => PantryItem(
        id: 'flour',
        ingredientName: 'Mjöl',
        quantity: quantity,
        unit: 'dl',
        location: PantryLocation.pantry,
        addedAt: added,
        expiryDate: expiry,
      );
      final recipes = [
        _recipe('a', [_ing(2, 'dl', 'mjöl')]),
      ];

      final emptied = _takes(recipes, [flour(2)]).single.row;
      final kept = _takes(recipes, [flour(10)]).single.row;

      expect(emptied['addedAtMs'], added.millisecondsSinceEpoch);
      expect(emptied['expiryDateMs'], expiry.millisecondsSinceEpoch);
      expect(kept.keys, isNot(contains('addedAtMs')));
      expect(kept.keys, isNot(contains('expiryDateMs')));
    });

    test('an emptied row with no stored date carries none', () {
      final takes = _takes(
        [
          _recipe('a', [_ing(2, 'dl', 'mjöl')]),
        ],
        [
          PantryItem.fromMap(const {
            'ingredientName': 'Mjöl',
            'quantity': 2,
            'unit': 'dl',
          }, 'flour'),
        ],
      );

      expect(takes.single.emptiesRow, isTrue);
      expect(takes.single.row.keys, isNot(contains('addedAtMs')));
    });

    test('nothing in the pantry, or no recipes, takes nothing', () {
      expect(_takes(const [], [_item('f', 'Mjöl', 5, 'dl')]), isEmpty);
      expect(
        _takes([
          _recipe('a', [_ing(2, 'dl', 'mjöl')]),
        ], const []),
        isEmpty,
      );
    });
  });

  group('weekReviewEventId', () {
    final shape = RegExp(r'^[A-Za-z0-9]{1,128}$');

    test(
      'has the shape the recipe undo rule accepts, whatever the ids hold',
      () {
        for (final id in [
          'abc',
          '3f2a1c9e-77aa-4b1e-9d2c-0123456789ab',
          'with spaces/and_slashes-åäö',
        ]) {
          expect(weekReviewEventId('2026-W51', id), matches(shape));
        }
      },
    );

    test('is cut to 128 characters and still matches', () {
      final id = weekReviewEventId('2026-W51', 'x' * 300);
      expect(id.length, 128);
      expect(id, matches(shape));
    });

    test('is the same for the same dinner and differs between dinners and '
        'weeks, so a retry never doubles and two dinners never collide', () {
      expect(
        weekReviewEventId('2026-W51', 'e1'),
        weekReviewEventId('2026-W51', 'e1'),
      );
      expect(
        weekReviewEventId('2026-W51', 'e1'),
        isNot(weekReviewEventId('2026-W51', 'e2')),
      );
      expect(
        weekReviewEventId('2026-W51', 'e1'),
        isNot(weekReviewEventId('2026-W50', 'e1')),
      );
    });
  });

  group('weekReviewCooks', () {
    final afterWeek = DateTime(2026, 12, 21, 12);

    List<WeekReviewCook> cooks(
      List<WeekReviewDinner> ticked, {
      DateTime? now,
      Map<String, Recipe> own = const {},
    }) => weekReviewCooks(
      weekKey: '2026-W51',
      ticked: ticked,
      now: now ?? afterWeek,
      libraryRecipe: (id) => own[id],
    );

    test('a cook is dated 18:00 on the dinner day', () {
      final c = cooks([_dinner('tue', DayOfWeek.tue, 'r1')]);

      expect(c.single.cookedAt, DateTime(2026, 12, 15, 18));
      expect(c.single.recipeId, 'r1');
    });

    test('an invited recipe is counted on the copy, and the one kept from it, '
        'which has another id, on none', () {
      final c = cooks(
        [
          _dinner('a', DayOfWeek.tue, 'r1'),
          _dinner('b', DayOfWeek.wed, 'gone'),
        ],
        own: {
          'r1': invitedRecipe('r1', lastCookedAt: DateTime(2026, 12, 1)),
          'gone': invitedRecipe('kept'),
        },
      );

      expect([for (final x in c) x.recipeId], ['r1', 'gone']);
      expect([for (final x in c) x.bumpsRecipe], [true, false]);
      expect([for (final x in c) x.invitedCopyId], ['anna_r1', null]);
      expect(c.first.previousLastCookedAt, DateTime(2026, 12, 1));
      expect(c.last.previousLastCookedAt, isNull);
    });

    test('never later than now: Sunday answered on Sunday afternoon is '
        'today, not 18:00', () {
      final now = DateTime(2026, 12, 20, 15, 30);

      final c = cooks([_dinner('sun', DayOfWeek.sun, 'r1')], now: now);

      expect(c.single.cookedAt, now);
    });

    test('at most one cook per day even with two ticked dinners that day', () {
      final c = cooks([
        _dinner('a', DayOfWeek.tue, 'r1'),
        _dinner('b', DayOfWeek.tue, 'r2'),
        _dinner('c', DayOfWeek.wed, 'r3'),
      ]);

      expect([for (final x in c) x.recipeId], ['r1', 'r3']);
    });

    test('a dinner already cooked gets no event', () {
      final c = cooks([
        _dinner('a', DayOfWeek.tue, 'r1', cookedOn: DateTime(2026, 12, 15)),
        _dinner('b', DayOfWeek.wed, 'r2'),
      ]);

      expect([for (final x in c) x.recipeId], ['r2']);
    });

    test('a recipe cooked twice is counted once, on the first cook; the '
        'second event is still written', () {
      final own = {'r1': _recipe('r1', const [])};

      final c = cooks([
        _dinner('a', DayOfWeek.mon, 'r1'),
        _dinner('b', DayOfWeek.thu, 'r1'),
      ], own: own);

      expect(c, hasLength(2));
      expect(c[0].bumpsRecipe, isTrue);
      expect(c[1].bumpsRecipe, isFalse);
    });

    test('only the person\'s own recipe is counted; another member\'s is '
        'an event without a bump and without a previous time', () {
      final own = {
        'mine': _recipe('mine', const [], lastCookedAt: DateTime(2026, 11, 1)),
      };

      final c = cooks([
        _dinner('a', DayOfWeek.mon, 'mine'),
        _dinner('b', DayOfWeek.tue, 'theirs'),
      ], own: own);

      expect(c[0].bumpsRecipe, isTrue);
      expect(c[0].previousLastCookedAt, DateTime(2026, 11, 1));
      expect(c[1].bumpsRecipe, isFalse);
      expect(c[1].previousLastCookedAt, isNull);
    });

    test('each event gets its own id derived from week and dinner', () {
      final c = cooks([
        _dinner('a', DayOfWeek.mon, 'r1'),
        _dinner('b', DayOfWeek.tue, 'r1'),
      ]);

      expect(c[0].eventId, weekReviewEventId('2026-W51', 'a'));
      expect(c[1].eventId, weekReviewEventId('2026-W51', 'b'));
      expect(c[0].eventId, isNot(c[1].eventId));
    });
  });

  // BUT-2546: a party's starter and dessert are stored as övrigt rows and are
  // part of that evening's dinner.
  group('a party evening', () {
    WeeklyMenuPlanEntry course(String id, PartyCourse part) =>
        _entry(id, DayOfWeek.sat, id, slot: MealSlot.ovrigt).withCourse(part);

    final plan = _plan([
      course('cake', PartyCourse.dessert),
      _entry('snack', DayOfWeek.sat, 'bun', slot: MealSlot.ovrigt),
      _entry('roast', DayOfWeek.sat, 'roast'),
      course('soup', PartyCourse.starter),
    ]);

    test('every dish of the party is asked about, the main one first, and an '
        'ordinary övrigt dish is not', () {
      final dinners = weekReviewDinners(plan, const []);

      expect([for (final d in dinners) d.entry.id], ['roast', 'soup', 'cake']);
    });

    test('each ticked dish of the party is one cook event, though an ordinary '
        'day gives only one', () {
      final cooks = weekReviewCooks(
        weekKey: '2026-W51',
        ticked: weekReviewDinners(plan, const []),
        now: DateTime(2026, 12, 27),
        libraryRecipe: (_) => null,
      );

      expect([for (final c in cooks) c.recipeId], ['roast', 'soup', 'cake']);
      expect({for (final c in cooks) c.eventId}, hasLength(3));
      expect(
        {for (final c in cooks) c.cookedAt},
        {DateTime(2026, 12, 19, kWeekReviewDinnerHour)},
      );
    });
  });
}
