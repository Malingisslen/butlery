/// Step 3c: the suggested week's swap of two new middagar is held back by a
/// pinned day, by where the menu may place a dish and by a dislike, and the
/// leftover box gets the lunch's eater count as portions.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/meal_dislikes.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/viewmodels/menu/leftover_lunch_fill.dart';
import 'package:butlery/viewmodels/menu/stock_lunch_fill.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/fake_swap_reader.dart';

/// Monday 2026-06-08; "now" is the Sunday evening before.
final _weekStart = DateTime(2026, 6, 8);
final _now = DateTime(2026, 6, 7, 18);

const _prefs = UserAllergenPreferences(
  trackedAllergens: {'gluten'},
  trackedDietary: {},
);

const StockLunches _stock = (boxes: {}, readFailed: false, prefs: _prefs);

Recipe _recipe(String id, {Set<String> tags = const {}}) =>
    RecipeFactory.build(id: id, title: id).copyWith(
      tagResult: TagResult(
        tags: tags,
        allergenStatus: const {'gluten': TriState.free},
        dietaryStatus: const {},
        coverage: 1.0,
        generatedAt: DateTime(2026),
        generatorVersion: kTagGeneratorVersion,
      ),
    );

final _recipes = {
  'pizza': _recipe('pizza'),
  'gryta': _recipe('gryta', tags: {'meal-prep'}),
};

WeeklyMenuPlanEntry _middag(DayOfWeek day, String recipeId) =>
    WeeklyMenuPlanEntry(
      id: 'e-$recipeId',
      day: day,
      slot: MealSlot.middag,
      recipeId: recipeId,
      recipeTitle: recipeId,
    );

/// Pizza on Tuesday serves Wednesday's lunch as it stands; the meal-prep
/// gryta on Saturday is the one a swap would bring forward.
WeeklyMenuPlan _week({Map<DayOfWeek, Map<MealSlot, int>> eaters = const {}}) =>
    WeeklyMenuPlan(
      id: 'p',
      userId: 'u',
      weekStartDate: _weekStart,
      entries: [
        _middag(DayOfWeek.tue, 'pizza'),
        _middag(DayOfWeek.sat, 'gryta'),
      ],
      eaterCounts: eaters,
      createdAt: _weekStart,
      updatedAt: _weekStart,
    );

class _AvoidsAt extends MealDislikes {
  _AvoidsAt(this.recipeId, this.day)
    : super(dislikesByMember: const {}, plan: null);

  final String recipeId;
  final DayOfWeek day;

  @override
  bool avoids(Recipe recipe, DayOfWeek day, MealSlot slot) =>
      recipe.id == recipeId && day == this.day && slot == MealSlot.middag;
}

LeftoverLunches _place(
  WeeklyMenuPlan week, {
  List<DayPin> dayPins = const [],
  bool Function(Recipe, DayOfWeek, MealSlot)? allowedAt,
  MealDislikes? dislikes,
}) => LeftoverLunchFill.place(
  week,
  lunchboxDays: {DayOfWeek.wed},
  newIds: {for (final e in week.entries) e.id},
  stock: _stock,
  dayPins: dayPins,
  allowedAt: allowedAt,
  dislikesFor: (_) => dislikes,
  recipeFor: (id) => _recipes[id],
  suitsLunchbox: (id) => id == 'gryta',
  now: _now,
);

void main() {
  test('two new middagar swap so the meal-prep dish comes before the lunch '
      'day, and the box is made of it', () {
    final placed = _place(_week());

    expect(
      placed.plan.entryAt(DayOfWeek.tue, MealSlot.middag)?.recipeId,
      'gryta',
    );
    expect(
      placed.plan.entryAt(DayOfWeek.sat, MealSlot.middag)?.recipeId,
      'pizza',
    );
    final box = placed.plan.lunchboxes[BoxSlots.lunch(DayOfWeek.wed)]!;
    expect(box.source, LunchboxSource.leftovers);
    expect(box.recipeIdIn(placed.plan), 'gryta');
    expect(placed.days, {DayOfWeek.wed});
  });

  group('a middag with a swap (BUT-2488)', () {
    final swap = EntryVariant(
      kind: EntryVariantKind.swap,
      ingredientIndex: 0,
      lineHash: LineChoices.hashOf(
        _recipes['pizza']!.core.ingredients.first,
      ),
      chosen: 'vetemjöl',
    );
    final week = _week();
    final swapped = week.copyWith(
      entries: [
        for (final e in week.entries) e.copyWith(variants: [swap]),
      ],
    );
    for (final (name, reading) in [
      ('is not read', null),
      ('brought the allergen', TriState.contains),
    ]) {
      test('makes no box when the swap $name', () {
        if (reading != null) readSwapsAs({'gluten': reading});
        final placed = _place(swapped);
        expect(placed.plan.lunchboxes, isEmpty);
        expect(placed.days, isEmpty);
        // An unread dish does not move either.
        if (reading == null) {
          expect(
            placed.plan.entryAt(DayOfWeek.tue, MealSlot.middag)?.recipeId,
            'pizza',
          );
        }
      });
    }

    test('makes one when the swap is read and safe', () {
      readSwapsAs(const {'gluten': TriState.free});
      expect(_place(swapped).days, {DayOfWeek.wed});
    });
  });

  test('a dish on a pinned day is not moved', () {
    const pin = DayPin(
      weekdayIndex: 6,
      mealType: 'middag',
      constraint: RecipeConstraint(count: 1),
    );

    final placed = _place(_week(), dayPins: const [pin]);

    expect(
      placed.plan.entryAt(DayOfWeek.sat, MealSlot.middag)?.recipeId,
      'gryta',
    );
    expect(
      placed.plan.lunchboxes[BoxSlots.lunch(DayOfWeek.wed)]!.recipeIdIn(
        placed.plan,
      ),
      'pizza',
    );
  });

  test('no swap puts a dish where the menu may not place it', () {
    final placed = _place(
      _week(),
      allowedAt: (recipe, day, _) =>
          !(recipe.id == 'pizza' && day == DayOfWeek.sat),
    );

    expect(
      placed.plan.entryAt(DayOfWeek.tue, MealSlot.middag)?.recipeId,
      'pizza',
    );
  });

  test('no swap puts a dish on a day someone home dislikes it', () {
    final placed = _place(
      _week(),
      dislikes: _AvoidsAt('pizza', DayOfWeek.sat),
    );

    expect(
      placed.plan.entryAt(DayOfWeek.tue, MealSlot.middag)?.recipeId,
      'pizza',
    );
  });

  test('the box gets the lunch\'s eater count as portions', () {
    final placed = _place(
      _week(
        eaters: const {
          DayOfWeek.wed: {MealSlot.lunch: 3},
        },
      ),
    );

    expect(placed.plan.lunchboxes[BoxSlots.lunch(DayOfWeek.wed)]!.portions, 3);
  });
}
